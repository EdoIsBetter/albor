// Licensed under GPL-3.0. See LICENSE.
//
//  AlborCalls.swift
//  Albor
//
//  Offers to write down a call when one begins (owner, 25 Dec 2026: "like Whisper does"): in one of Albor's tabs, or in an
//  app people call with. A meeting page needs only the microphone, as with Wispr Flow; elsewhere there has to be sound both ways. A small card at the top right of the screen, over every app, once per call; it never records by
//  itself. Recording goes into a new note, as a lecture does, with both sides of the call, and stops when the call does.

import AppKit
import CoreAudio
import SwiftUI
import WebKit
import NookDesign
import NookUI
import NookWeb
import YabDesign
import AlborYabPanel

@MainActor @Observable
final class AlborCalls {
    static let shared = AlborCalls()
    /// Also in Settings (AlborSettingsPages, AlborSettingsIndex).
    static let offerKey = "albor.calls.offer"
    /// A call has to last this long. Searching by voice in a tab looks the same at first, so there it takes longer.
    /// A page made for meetings needs no such doubt.
    private static let settled = 4, settledTab = 8, settledMeeting = 2
    /// Gone for this many seconds: it is over, not a dropped connection.
    private static let over = 20
    private static let stays = 20

    struct Call: Equatable {
        /// One call: its app, or its meeting's address.
        var id: String
        /// "Zoom"; nil in a tab.
        var app: String?
        var title: String
        var objects: [AudioObjectID]
    }

    private(set) var call: Call?
    @ObservationIgnored private weak var browserManager: BrowserManager?
    @ObservationIgnored private weak var windows: WindowRegistry?
    @ObservationIgnored private var watch: AlborMicrophoneWatch?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var hovered = false
    /// You closed this call's card: it doesn't come back.
    @ObservationIgnored private var declined = false
    /// The note this call is recorded into.
    @ObservationIgnored private var note: String?
    #if DEBUG
    @ObservationIgnored private var pretend: [AlborAudioUser]?
    @ObservationIgnored private var logged = ""
    @ObservationIgnored private(set) var debugVoice: String?
    #endif

    var on: Bool { UserDefaults.standard.object(forKey: Self.offerKey) as? Bool ?? true }

    func open(_ manager: BrowserManager, _ registry: WindowRegistry) {
        guard watch == nil, AlborLectures.available else { return }
        (browserManager, windows) = (manager, registry)
        watch = AlborMicrophoneWatch(played: {
            // Every sound on the Mac comes by here, so only the tabs are asked.
            MainActor.assumeIsolated { if AlborCalls.shared.clock == nil, AlborCalls.shared.meeting() != nil { AlborCalls.shared.look() } }
        }) { MainActor.assumeIsolated { AlborCalls.shared.look() } }
        look()
        expect()
        #if DEBUG
        NotificationCenter.default.addObserver(forName: .alborDebugCommand, object: nil, queue: .main) { said in
            guard let word = said.object as? String, word.hasPrefix("call:") else { return }
            MainActor.assumeIsolated { AlborCalls.shared.debug(String(word.dropFirst(5))) }
        }
        #endif
    }

    // MARK: Watching

    private func users() -> [AlborAudioUser] {
        #if DEBUG
        if let pretend { return pretend }
        #endif
        return AlborAudioUsers.all()
    }

    /// What is going on now, and how long it has to last before it counts.
    private struct Found { var call: Call; var plays: Bool; var settled: Int }

    /// The call going on. The one that already counts comes first, so another tab or app can't take its place.
    private func find(in users: [AlborAudioUser]) -> Found? {
        let process = browserManager?.alborTabSoundProcess, pages = users.first { $0.pid == process }
        if let call {
            if let app = call.app {
                if let objects = AlborCallApps.goesOn(app, in: users) { return Found(call: Call(id: app, app: app, title: app, objects: objects), plays: true, settled: 0) }
            } else if let pages, let page = meeting(call.id) {
                return Found(call: Call(id: page.id, app: nil, title: page.title, objects: [pages.object]), plays: page.plays, settled: 0)
            }
        }
        if let pages, let page = meeting() {
            return Found(call: Call(id: page.id, app: nil, title: page.title, objects: [pages.object]), plays: page.plays, settled: Self.settledMeeting)
        }
        return AlborCallApps.call(in: users, tabs: process).map {
            Found(call: Call(id: $0.name ?? "tab", app: $0.name, title: $0.name ?? tab() ?? "In a tab", objects: $0.objects), plays: true, settled: $0.name == nil ? Self.settledTab : Self.settled)
        }
    }

    /// The tab with a meeting in it: this one, or any. Its microphone is on, or it plays and there can be no doubt.
    private func meeting(_ known: String? = nil) -> (id: String, title: String, plays: Bool)? {
        #if DEBUG
        if pretend != nil { return nil }
        #endif
        guard let browserManager else { return nil }
        for session in browserManager.tabs.sessions {
            for web in browserManager.webViewCoordinator?.getAllWebViews(for: session.itemID) ?? [] {
                guard let meeting = AlborMeetingSites.meeting(web.url), known == nil || known == meeting.id else { continue }
                let plays = web.alborPlaysSound
                if web.microphoneCaptureState != .none || plays && (meeting.sure || known != nil) {
                    return (meeting.id, web.title.flatMap { $0.isEmpty ? nil : $0 } ?? web.url?.host() ?? "In a tab", plays)
                }
            }
        }
        return nil
    }

    /// A meeting's page is open. All tabs share one sound process, so one that already plays or listens for another tab
    /// says nothing when the call begins: with such a page open, Albor looks by itself.
    private var expected: Bool {
        browserManager?.tabs.sessions.contains { AlborMeetingSites.meeting($0.url)?.sure == true } == true
    }

    /// Looks as soon as a meeting's page opens.
    private func expect() {
        withObservationTracking { _ = expected } onChange: { Task { @MainActor in AlborCalls.shared.look(); AlborCalls.shared.expect() } }
    }

    /// Someone uses the microphone, or a meeting is open: looks once a second for as long as that lasts.
    private func look() {
        guard clock == nil, expected || meeting() != nil || users().contains(where: \.hears) else { return }
        clock = Task {
            var lasted = 0, gone = 0, voices = 0, offered = false, alone = false
            while !Task.isCancelled {
                let users = users()
                if let found = find(in: users) {
                    if let call, call.id != found.call.id { ended(); (lasted, voices, offered, alone) = (0, 0, false, false) }
                    gone = 0
                    lasted += 1
                    voices = found.plays ? voices + 1 : 0
                    if call != nil, call != found.call { moved(to: found.call) }
                    if lasted >= found.settled {
                        call = found.call
                        if !offered {
                            (offered, alone) = (true, voices == 0)
                            offer()
                        } else if alone, voices >= Self.settled {
                            // You waited in the lobby, or alone, and the card has gone by: once more, now that someone is there.
                            alone = false
                            if panel == nil, !declined { offer() }
                        }
                    }
                } else {
                    gone += 1
                    if call == nil { lasted = 0 }
                    if gone == Self.over { ended(); (lasted, voices, offered, alone) = (0, 0, false, false) }
                    if call == nil, !expected, !users.contains(where: \.hears) { break }
                }
                #if DEBUG
                note(users)
                #endif
                try? await Task.sleep(for: .seconds(1))
            }
            ended()
            clock = nil
        }
    }

    /// Its app began to use another process: the recording follows.
    private func moved(to now: Call) {
        let other = Set(now.objects) != Set(call?.objects ?? [])
        call = now
        if other, let note, AlborLectures.shared.current == note { AlborLectures.shared.listenAgain() }
    }

    private func ended() {
        hide()
        if let note, AlborLectures.shared.current == note { AlborLectures.shared.stop() }
        (call, note, declined) = (nil, nil, false)
    }

    /// The title of the tab that uses the microphone.
    private func tab() -> String? {
        guard let browserManager else { return nil }
        for session in browserManager.tabs.sessions {
            for web in browserManager.webViewCoordinator?.getAllWebViews(for: session.itemID) ?? [] where web.microphoneCaptureState != .none {
                return web.title.flatMap { $0.isEmpty ? nil : $0 } ?? web.url?.host()
            }
        }
        return nil
    }

    // MARK: The offer

    private func offer() {
        guard on, AlborLectures.shared.current == nil, call != nil else { return }
        show()
    }

    func record() {
        hide()
        guard let call, AlborLectures.shared.current == nil,
              let window = windows?.activeWindow ?? windows?.windows.values.first else { return }
        let ui = AlborWindowUI.of(window.id)
        ui.newNote()
        let id = ui.noteShown
        ui.notesOpen = true
        // Opening Notes can bring up the note of the page you are on.
        if ui.noteShown != id { ui.newNote() }
        let into = ui.noteShown
        note = into
        Task { if await !AlborLectures.shared.start(call: call.app, into: into) { note = nil } }
    }

    func turnDown() { declined = true; hide() }

    func never() {
        hide()
        UserDefaults.standard.set(false, forKey: Self.offerKey)
        AlborToastCenter.shared.post(AlborToast(key: "calls", windowID: nil, leading: .icon(.mic), title: "Calls won't be offered",
                                                detail: "Turn it on again in Settings, General.", wraps: true, duration: AlborToastCenter.actionSeconds))
    }

    fileprivate func hover(_ on: Bool) { hovered = on }

    // MARK: The card

    private func show() {
        guard panel == nil else { return }
        // As the floating Focus timer: over every app, and it takes no focus from the call.
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: AlborCallCard())
        let size = host.fittingSize   // before the options go: without them it has none
        host.sizingOptions = []
        p.contentView = host
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let room = screen?.visibleFrame ?? .zero, edge = 16 - AlborCallCard.around
        p.setFrame(NSRect(x: room.maxX - size.width - edge, y: room.maxY - size.height - edge, width: size.width, height: size.height), display: true)
        p.orderFrontRegardless()
        (panel, hovered) = (p, false)
        Task {
            var left = Self.stays
            while left > 0, panel === p { try? await Task.sleep(for: .seconds(1)); if !hovered { left -= 1 } }
            if panel === p { hide() }
        }
    }

    func hide() {
        guard let p = panel else { return }
        panel = nil
        NSAnimationContext.runAnimationGroup { $0.duration = 0.18; p.animator().alphaValue = 0 } completionHandler: { p.orderOut(nil) }
    }

    #if DEBUG
    /// When each sign of a call came and when the card showed, in `calls.log`.
    private func note(_ users: [AlborAudioUser]) {
        guard let directory = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"], let browserManager else { return }
        let pages = browserManager.tabs.sessions.flatMap { browserManager.webViewCoordinator?.getAllWebViews(for: $0.itemID) ?? [] }
            .compactMap { web in AlborMeetingSites.meeting(web.url).map { "\($0.id) mic=\(web.microphoneCaptureState.rawValue) plays=\(web.alborPlaysSound)" } }
        let tabs = users.first { $0.pid == browserManager.alborTabSoundProcess }
        let line = "hears=\(tabs?.hears ?? false) plays=\(tabs?.plays ?? false) \(pages) call=\(call?.id ?? "none") card=\(panel != nil)"
        guard line != logged else { return }
        logged = line
        let url = URL(fileURLWithPath: directory + "/calls.log"), old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (old + "\(Date().formatted(.dateTime.hour().minute().second())) \(line)\n").write(to: url, atomically: true, encoding: .utf8)
    }

    /// `call:<pid>|<recording>`: that process is on the phone with Zoom, and the recording is your side of it. `call:end`,
    /// `call:record`, `call:never`, `call:close`; `call:state` writes how things are, and the card's picture.
    func debug(_ word: String) {
        switch word {
        case "record": record()
        case "never": never()
        case "close": turnDown()
        case "end": pretend = pretend.map { _ in [] }
        case "real": (pretend, debugVoice) = (nil, nil)
        case "state":
            guard let directory = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] else { return }
            let words = "call=\(call.map { "\($0.app ?? "tab") \($0.title) \($0.objects)" } ?? "none") card=\(panel?.windowNumber ?? 0) \(panel.map { NSStringFromRect($0.frame) } ?? "") recording=\(note != nil && AlborLectures.shared.current == note) on=\(on)"
            try? words.write(toFile: directory + "/call.txt", atomically: true, encoding: .utf8)
            if let view = panel?.contentView, let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: picture)
                try? picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory + "/call.png"))
            }
        default:
            let parts = word.split(separator: "|").map(String.init)
            guard let pid = parts.first.flatMap({ pid_t($0) }) else { return }
            debugVoice = parts.count > 1 ? parts[1] : nil
            let object = AlborAudioUsers.all().first { $0.pid == pid }?.object ?? 0
            pretend = [AlborAudioUser(object: object, pid: pid, bundle: "us.zoom.xos", hears: true, plays: true)]
            look()
        }
    }
    #endif
}

private struct AlborCallCard: View {
    /// Room for the glass's own shadow.
    static let around: CGFloat = 24
    @Environment(\.accessibilityReduceTransparency) private var solid
    @State private var shown = false

    var body: some View {
        let calls = AlborCalls.shared, shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Record this call?").font(.system(size: 13, weight: .semibold))
                    Text(calls.call?.title ?? "").font(.system(size: 13)).foregroundStyle(YabDesign.Palette.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button { calls.turnDown() } label: { AlborNotesSymbol("xmark", size: 11) }
                    .buttonStyle(.yab(.quiet, .small, icon: .round))
                    .accessibilityLabel("Not this call")
            }
            HStack(spacing: 6) {
                Button { calls.record() } label: { HStack(spacing: 6) { AlborLectureDot(on: true); Text("Record") } }
                Button("Don't Offer Again") { calls.never() }
            }
            .buttonStyle(.yab(.secondary, .regular, capsule: true))
            Text("Ask before you record someone.").font(.system(size: 11.5)).foregroundStyle(YabDesign.Palette.muted)
        }
        .focusable(false)
        .padding(.vertical, 12)
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .frame(width: 280, alignment: .leading)
        .background { if #available(macOS 26, *), !solid { Color.clear.alborGlass(.regular, in: shape) } else { shape.fill(.ultraThickMaterial) } }
        .contentShape(shape)
        .onHover { calls.hover($0) }
        .opacity(shown ? 1 : 0)
        .offset(x: shown || YabPanelMotion.still ? 0 : 20)
        .padding(Self.around)
        .environment(\.colorScheme, .dark)
        .onAppear { withAnimation(YabPanelMotion.still ? .easeOut(duration: 0.15) : .spring(duration: 0.4, bounce: 0.15)) { shown = true } }
    }
}
