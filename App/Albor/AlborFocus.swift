// Licensed under GPL-3.0. See LICENSE.
//
//  AlborFocus.swift
//  Albor
//
//  The focus (pomodoro) timer behind the new tab's focus widget and everything it shows while you
//  browse (owner, 6 Dec 2026; sketch docs/albor/sketches/widgets-reach.html, plan docs/albor/widgets-plan.md):
//  the toolbar timer, its popover, the floating timer, the edge glow, the chime and notification,
//  and quiet sites. One timer for the whole app, so every window shows the same session.
//
//  Sessions: 25 min focus, 5 min break, a 15 min break after every 4th session. When one ends the
//  next waits for a click, or starts by itself when "Start the next one by itself" is on.
//

import AppKit
import NookWeb
import SwiftUI
@preconcurrency import UserNotifications

/// Settings keys; read by the timer and bound by the popover and Customize.
enum AlborFocusKeys {
    static let toolbar = "albor.focus.toolbar"        // timer in the toolbar (default on)
    static let glow = "albor.focus.glow"              // AlborFocusGlowMode raw value (default screen)
    static let sound = "albor.focus.sound"            // chime and notification (default on)
    static let autoStart = "albor.focus.autoStart"    // next one starts by itself (default on)
    static let quiet = "albor.focus.quiet"            // quiet sites during focus (default on)
    static let quietList = "albor.focus.quietList"    // hosts, one per line
    static let style = "albor.widgets.focusStyle"     // new tab widget: A ring, B bar, C sunset

    static let defaultQuietList = "youtube.com\nx.com\nreddit.com\ninstagram.com"

    static func register() {
        AlborWidgetKeys.register()
        UserDefaults.standard.register(defaults: [
            toolbar: true, glow: AlborFocusGlowMode.screen.rawValue, sound: true,
            autoStart: true, quiet: true, quietList: defaultQuietList, style: "A",
        ])
    }
}

enum AlborFocusGlowMode: String, CaseIterable, Identifiable {
    case screen, window, off
    var id: String { rawValue }
    var title: String {
        switch self {
        case .screen: "Screen"
        case .window: "Window"
        case .off: "Off"
        }
    }
}

@MainActor
@Observable
final class AlborFocus {
    static let shared = AlborFocus()

    enum Phase: Equatable {
        case idle, focus, shortBreak, longBreak
        var isBreak: Bool { self == .shortBreak || self == .longBreak }
        var minutes: Double {
            switch self {
            case .idle, .focus: 25
            case .shortBreak: 5
            case .longBreak: 15
            }
        }
    }

    static let sessionsPerSet = 4

    private(set) var phase: Phase = .idle
    /// Not counting down: paused by hand, or waiting for a click after a phase ended.
    private(set) var isPaused = false
    /// The last phase ended and the next one waits for a click; the toolbar timer glows until then.
    private(set) var isWaiting = false
    /// 1 to 4: which focus session of the set this is (or the break after it).
    private(set) var session = 1
    private(set) var remaining: TimeInterval = 25 * 60
    private(set) var total: TimeInterval = 25 * 60
    /// The floating timer is open.
    var isFloating = false { didSet { AlborFocusFloat.shared.update(open: isFloating) } }

    private var endDate: Date?
    private var ticker: Timer?
    /// Hosts let through "Open anyway" during this session.
    private var passedHosts: Set<String> = []
    /// The quiet page being shown; its own load passes the gate once.
    private var quietPending: URL?

    var isActive: Bool { phase != .idle }
    var isRunning: Bool { isActive && !isPaused }
    /// Time left as a share of the phase, 1 → 0.
    var fraction: Double { total > 0 ? max(0, min(1, remaining / total)) : 0 }

    var timeLabel: String { Self.label(remaining) }
    static func label(_ t: TimeInterval) -> String {
        let s = max(0, Int(t.rounded(.up)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    var phaseTitle: String {
        switch phase {
        case .idle: "Focus"
        case .focus: "Focus"
        case .shortBreak: "Break"
        case .longBreak: "Long break"
        }
    }

    /// "Session 2 of 4 · break next"
    var detail: String {
        switch phase {
        case .idle: return "25 minutes"
        case .focus: return "Session \(session) of \(Self.sessionsPerSet) · \(session == Self.sessionsPerSet ? "long break" : "break") next"
        case .shortBreak, .longBreak: return "\(isWaiting ? "Break ready" : "Break") · session \(min(session + 1, Self.sessionsPerSet)) next"
        }
    }

    private init() {
        AlborFocusKeys.register()
        #if DEBUG
        NotificationCenter.default.addObserver(forName: .alborDebugCommand, object: nil, queue: .main) { note in
            guard let word = note.object as? String else { return }
            MainActor.assumeIsolated { AlborFocus.shared.debug(word) }
        }
        #endif
    }

    // MARK: - Controls

    func start() {
        if phase == .idle { begin(.focus) } else { resume() }
    }

    /// Pause or resume; from a waiting state, starts the next phase.
    func toggle() {
        if phase == .idle { return begin(.focus) }
        isPaused ? resume() : pause()
    }

    func pause() {
        guard isRunning else { return }
        remaining = max(0, endDate?.timeIntervalSinceNow ?? remaining)
        endDate = nil
        isPaused = true
        stopTicker()
    }

    func resume() {
        guard isActive, isPaused else { return }
        isWaiting = false
        isPaused = false
        endDate = Date().addingTimeInterval(remaining)
        startTicker()
    }

    /// Back to the start of the current phase, paused.
    func reset() {
        guard isActive else { return }
        stopTicker()
        remaining = total
        endDate = nil
        isPaused = true
    }

    /// Ends this phase now and moves on, without the glow or chime.
    func skip() {
        guard isActive else { return }
        advance(announce: false)
    }

    func stop() {
        stopTicker()
        phase = .idle
        isPaused = false
        isWaiting = false
        session = 1
        total = 25 * 60
        remaining = total
        endDate = nil
        passedHosts = []
        isFloating = false
        updateGate()
    }

    // MARK: - Phases

    private func begin(_ next: Phase) {
        if phase == .idle { requestNotifications() }
        phase = next
        total = next.minutes * 60
        remaining = total
        isWaiting = false
        isPaused = false
        endDate = Date().addingTimeInterval(total)
        if next == .focus { passedHosts = [] }
        startTicker()
        updateGate()
    }

    private func advance(announce: Bool) {
        stopTicker()
        let ended = phase
        let next: Phase
        switch ended {
        case .focus: next = session >= Self.sessionsPerSet ? .longBreak : .shortBreak
        case .shortBreak, .longBreak:
            session = ended == .longBreak ? 1 : min(session + 1, Self.sessionsPerSet)
            next = .focus
        case .idle: return
        }
        if announce { announceEnd(of: ended) }
        if UserDefaults.standard.bool(forKey: AlborFocusKeys.autoStart) {
            begin(next)
        } else {
            phase = next
            total = next.minutes * 60
            remaining = total
            endDate = nil
            isPaused = true
            isWaiting = true
            updateGate()
        }
    }

    private func startTicker() {
        stopTicker()
        let t = Timer(timeInterval: 0.25, repeats: true) { _ in
            MainActor.assumeIsolated { AlborFocus.shared.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    private func tick() {
        guard let endDate else { return }
        let left = endDate.timeIntervalSinceNow
        // Only publish when the shown second changes, so views redraw once a second.
        if Int(left.rounded(.up)) != Int(remaining.rounded(.up)) { remaining = max(0, left) }
        if left <= 0 { advance(announce: true) }
    }

    // MARK: - The end of a phase: glow, chime, notification

    private func announceEnd(of ended: Phase) {
        let defaults = UserDefaults.standard
        let mode = AlborFocusGlowMode(rawValue: defaults.string(forKey: AlborFocusKeys.glow) ?? "") ?? .screen
        if mode != .off { AlborEdgeGlow.flash(breakOver: ended.isBreak, mode: mode) }
        guard defaults.bool(forKey: AlborFocusKeys.sound) else { return }
        // One soft note (a system sound, so it follows the Mac's alert volume).
        NSSound(named: NSSound.Name("Glass"))?.play()
        let content = UNMutableNotificationContent()
        if ended.isBreak {
            content.title = "Break over"
            content.body = "Session \(session) of \(Self.sessionsPerSet) is next."
        } else {
            content.title = "Focus done"
            content.body = "Time for a \(session >= Self.sessionsPerSet ? "15" : "5") minute break."
        }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "albor.focus.end", content: content, trigger: nil))
    }

    private func requestNotifications() {
        guard UserDefaults.standard.bool(forKey: AlborFocusKeys.sound) else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // MARK: - Quiet sites

    var quietHosts: [String] {
        (UserDefaults.standard.string(forKey: AlborFocusKeys.quietList) ?? "")
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }
            .filter { !$0.isEmpty }
    }

    /// Installs the page gate only while a focus session counts down.
    func updateGate() {
        AlborFocusGate.handle = phase == .focus ? { url, page in AlborFocus.shared.gate(url, page) } : nil
    }

    private func quietHost(of url: URL) -> String? {
        guard let host = url.host?.lowercased() else { return nil }
        return quietHosts.first { host == $0 || host.hasSuffix("." + $0) }
    }

    /// True when the timer took the load (to show its quiet page, or to let a page through once).
    private func gate(_ url: URL, _ page: PageSession) -> Bool {
        guard phase == .focus, UserDefaults.standard.bool(forKey: AlborFocusKeys.quiet),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
        if url == quietPending { quietPending = nil; return false }
        guard let match = quietHost(of: url) else { return false }
        if url.fragment == Self.passFragment {
            passedHosts.insert(match)
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
            parts?.fragment = nil
            if let clean = parts?.url { DispatchQueue.main.async { page.webView?.load(URLRequest(url: clean)) } }
            return true
        }
        guard !passedHosts.contains(match) else { return false }
        quietPending = url
        let html = quietPage(for: url, host: match)
        DispatchQueue.main.async { page.webView?.loadHTMLString(html, baseURL: url) }
        return true
    }

    private static let passFragment = "albor-quiet-pass"

    /// The calm page a quiet site shows first: the ring, the time left, Back and Open anyway.
    private func quietPage(for url: URL, host: String) -> String {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.fragment = Self.passFragment
        let through = (parts?.url?.absoluteString ?? url.absoluteString)
            .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
        let left = Int(remaining.rounded(.up)), whole = Int(total)
        return """
        <!doctype html><html><head><meta charset="utf-8"><meta name="color-scheme" content="light dark"><title>You're focusing</title>
        <style>
        :root{--bg:#FFFDF9;--ink:#1E1B17;--ink2:rgba(30,27,23,.58);--ctl:rgba(30,27,23,.05);--edge:rgba(30,27,23,.08);--track:rgba(30,27,23,.09)}
        @media (prefers-color-scheme:dark){:root{--bg:#1F1D1B;--ink:rgba(255,250,242,.94);--ink2:rgba(255,250,242,.58);--ctl:rgba(255,255,255,.07);--edge:rgba(255,255,255,.08);--track:rgba(255,250,242,.10)}}
        html,body{height:100%;margin:0;background:var(--bg);color:var(--ink);font:500 13px/18px -apple-system,system-ui,sans-serif;-webkit-font-smoothing:antialiased}
        main{height:100%;display:grid;place-items:center}
        .c{width:380px;text-align:center;display:flex;flex-direction:column;align-items:center;gap:12px}
        h1{font:600 15px/20px -apple-system,system-ui,sans-serif;margin:0}
        .t{font:300 56px/1 ui-rounded,-apple-system,sans-serif;font-variant-numeric:tabular-nums;letter-spacing:-.02em}
        p{margin:0;color:var(--ink2);max-width:300px}
        .b{display:flex;gap:8px;margin-top:8px}
        a{height:36px;border-radius:18px;padding:0 16px;display:inline-flex;align-items:center;font-weight:600;text-decoration:none;color:var(--ink);background:var(--ctl);box-shadow:inset 0 0 0 1px var(--edge);cursor:default}
        svg{transform:rotate(-90deg)}
        </style></head><body><main><div class="c">
        <svg width="44" height="44" viewBox="0 0 44 44"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#EC7446"/><stop offset="1" stop-color="#F4B04B"/></linearGradient></defs>
        <circle cx="22" cy="22" r="20" fill="none" stroke="var(--track)" stroke-width="4"/>
        <circle id="r" cx="22" cy="22" r="20" fill="none" stroke="url(#g)" stroke-width="4" stroke-linecap="round" stroke-dasharray="0 126"/></svg>
        <h1>You're focusing</h1><div class="t" id="t"></div>
        <p>\(host) is on your quiet list. It'll be here after the session.</p>
        <div class="b"><a href="#" onclick="history.length>1?history.back():window.close();return false">Back</a><a href="\(through)">Open anyway</a></div>
        </div></main><script>
        const end=Date.now()+\(left)*1000,whole=\(whole),C=2*Math.PI*20;
        function f(){const s=Math.max(0,Math.ceil((end-Date.now())/1000));document.getElementById('t').textContent=Math.floor(s/60)+':'+String(s%60).padStart(2,'0');
        document.getElementById('r').setAttribute('stroke-dasharray',(C*s/whole).toFixed(2)+' '+C.toFixed(2));}
        f();setInterval(f,1000);
        </script></body></html>
        """
    }

    #if DEBUG
    /// scripts/albor/cmd focus-start | focus-pause | focus-end | focus-stop | focus-float | focus-glow | focus-glow-break
    private func debug(_ word: String) {
        switch word {
        case "focus-start": start()
        case "focus-pause": toggle()
        case "focus-end": if isActive { endDate = Date(); tick() }
        case "focus-stop": stop()
        case "focus-float": if !isActive { start() }; isFloating = true
        case "focus-glow": AlborEdgeGlow.flash(breakOver: false, mode: .screen)
        case "focus-glow-break": AlborEdgeGlow.flash(breakOver: true, mode: .screen)
        default: break
        }
    }
    #endif
}
