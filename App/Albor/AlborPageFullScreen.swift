// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPageFullScreen.swift
//  Albor
//
//  A page's full screen inside Albor's window, as in Chrome and Dia (owner, 5 Dec 2026), growing
//  out of the element's spot: snappy, a touch of spring, satisfying (owner, 5 Dec 2026). The rules
//  it follows are in docs/albor/motion.md.
//
//  How it moves:
//  - The page lays itself out for the full screen first, unseen, in a clipping view at the spot
//    (about 0.15 s; the blur starts at the click meanwhile). Then the real full-screen page grows
//    from the spot, scaled by that view's bounds (shared-element / FLIP), so its controls are their
//    true size all the way and nothing swaps when it lands.
//  - The system blur fades in over the live window, lighter than its full strength (owner, 5 Dec
//    2026), then the window takes the screen behind it through AppKit's custom full-screen hooks.
//    No picture of the window or page is taken going in: WebKit needs about 450 ms for one.
//  - The player's corners follow how far it has grown: round most of the way, square only as it
//    reaches the edges (owner, 5 Dec 2026: "shift to sharp", not cut). Going back, they round early.
//  - Every value is a spring, kept in screen points, so a new target (the window going full screen
//    mid-motion) keeps the speed it has. In: quick with a small overshoot. Out: quicker and calmer.
//  - Going back, a still of the full-screen page shrinks into the spot while the page returns to its
//    tab under the blur; it moves to where the element really is, then the blur clears.
//  The compositor leaves a held view alone (WebsiteView.updateCompositor).
//

import AppKit
import SwiftUI
import WebKit
import NookUI
import NookWeb

func fsLog(_ s: String) {
    #if DEBUG
    let path = (ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()) + "/fs-log.txt"
    let line = String(format: "%.3f ", ProcessInfo.processInfo.systemUptime) + s + "\n"
    if let h = FileHandle(forWritingAtPath: path) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile() }
    else { try? line.write(toFile: path, atomically: true, encoding: .utf8) }
    #endif
}

@MainActor
enum AlborPageFullScreen {
    // MARK: Tuning (docs/albor/motion.md)
    /// Growing out of the spot: quick, with a small overshoot at the end.
    fileprivate static let enterSpring = SpringStyle(response: 0.42, damping: 0.86)
    /// Going back: quicker and calmer, since the person is done.
    fileprivate static let exitSpring = SpringStyle(response: 0.34, damping: 0.95)
    /// The blur coming in over the chrome: gradual, no overshoot.
    fileprivate static let blurSpring = SpringStyle(response: 0.26, damping: 1)
    /// The still picture's crossfade to the sharp page.
    private static let crossfade: TimeInterval = 0.16
    /// The blur leaving at the end, slower than a crossfade so it reads as clearing.
    private static let blurOut: TimeInterval = 0.26
    /// The backdrop's corners at the start: the window's own.
    private static let windowCornerRadius: CGFloat = 16
    private static let toastSeconds: TimeInterval = 3

    private enum Phase { case entering, shown, leaving }

    private final class Entry {
        weak var webView: WKWebView?
        weak var window: NSWindow?
        let cover: NSView
        let backdrop: BackdropView
        let clip: ClipView
        let tookWindowFullScreen: Bool
        /// The window's frame before full screen, and the element's spot on screen then.
        let windowFrame: NSRect
        let spot: NSRect
        let spotRadius: CGFloat
        var phase = Phase.entering
        var motion: Motion?
        var proxy: FullScreenDelegateProxy?
        var exitQueued = false
        init(webView: WKWebView, window: NSWindow, cover: NSView, backdrop: BackdropView, clip: ClipView,
             tookWindowFullScreen: Bool, windowFrame: NSRect, spot: NSRect, spotRadius: CGFloat) {
            self.webView = webView; self.window = window; self.cover = cover; self.backdrop = backdrop
            self.clip = clip; self.tookWindowFullScreen = tookWindowFullScreen
            self.windowFrame = windowFrame; self.spot = spot; self.spotRadius = spotRadius
        }
    }

    /// One per window, keyed by the window.
    private static var entries: [ObjectIdentifier: Entry] = [:]
    private static var observers: [NSObjectProtocol] = []

    /// Called once at launch.
    static func install() {
        guard observers.isEmpty else { return }
        AlborFullScreenBridge.shared.onRequest = { webView, entering, spot in
            if entering { enter(webView, spot: spot) } else { exit(webView) }
        }
        let center = NotificationCenter.default
        // The person left the window's full screen some other way (green button, ⌃⌘F): the page
        // leaves too, at once, since the window has already moved.
        observers.append(center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let window = note.object as? NSWindow, let entry = entries[ObjectIdentifier(window)] else { return }
                if let proxy = entry.proxy { proxy.startIfNeeded(entering: false) } else { finish(entry, tellPage: true) }
            }
        })
        // Should AppKit skip the custom animation, the motion still gets its new targets.
        observers.append(center.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let window = note.object as? NSWindow else { return }
                entries[ObjectIdentifier(window)]?.proxy?.startIfNeeded(entering: true)
            }
        })
        observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let window = note.object as? NSWindow, let entry = entries.removeValue(forKey: ObjectIdentifier(window)) else { return }
                entry.motion?.stop()
                entry.proxy?.restore()
                entry.cover.removeFromSuperview()
            }
        })
    }

    /// The web view a window shows full screen, if any. Once it has gone back to its tab (leaving),
    /// the compositor may place it again.
    static func webView(in window: NSWindow?) -> WKWebView? {
        guard let window, let entry = entries[ObjectIdentifier(window)], let webView = entry.webView,
              webView.isDescendant(of: entry.cover) else { return nil }
        return webView
    }

    /// The frame AppKit gives a full-screen window on this screen (below a camera housing).
    private static func fullScreenFrame(for window: NSWindow) -> NSRect? {
        guard let screen = window.screen else { return nil }
        var frame = screen.frame
        frame.size.height -= screen.safeAreaInsets.top
        return frame
    }

    // MARK: Entering

    static func enter(_ webView: WKWebView, spot pageSpot: AlborFullScreenBridge.FullScreenSpot? = nil) {
        guard let window = webView.window, webView.superview != nil,
              (webView as? FocusableWKWebView)?.owningSession?.isAgentPage != true else { return }
        if let entry = entries[ObjectIdentifier(window)] {
            if entry.webView === webView { return }
            finish(entry, tellPage: true)
        }
        begin(webView, window: window, spot: pageSpot)
    }

    /// The page goes full screen first, out of sight; then the real full-screen page grows from the
    /// spot, so its controls are their true size all the way and nothing swaps at the end.
    private static func begin(_ webView: WKWebView, window: NSWindow, spot pageSpot: AlborFullScreenBridge.FullScreenSpot?) {
        guard let content = window.contentView else { return }
        let key = ObjectIdentifier(window)

        // Where the element sits in the page (the web view's points, top-left origin).
        let zoom = webView.pageZoom * webView.magnification
        var inPage = webView.bounds
        if let r = pageSpot?.rect {
            inPage = NSRect(x: r.minX * zoom, y: r.minY * zoom, width: r.width * zoom, height: r.height * zoom)
                .intersection(webView.bounds)
            if inPage.width < 8 || inPage.height < 8 { inPage = webView.bounds }
        }
        let spotRadius = pageSpot.map { $0.cornerRadius * zoom } ?? 0
        let spot = window.convertToScreen(webView.convert(inPage, to: nil))
        let take = !window.styleMask.contains(.fullScreen)

        // In the window's frame view, above everything there (the SwiftUI content view and the
        // window's buttons): a view added inside the hosting view sits under SwiftUI's own drawing.
        let host = content.superview ?? content
        let cover = CoverView(frame: host === content ? content.bounds : content.frame)
        cover.autoresizingMask = [.width, .height]
        cover.wantsLayer = true
        let full = take ? (fullScreenFrame(for: window)?.size ?? cover.bounds.size) : cover.bounds.size

        // The blur over the live window (no picture of it: one takes WebKit about 450 ms).
        let backdrop = BackdropView()
        let clip = ClipView()
        cover.addSubview(backdrop)
        cover.addSubview(clip)
        host.addSubview(cover)

        // The page moves into the clip at its full-screen size, unseen, and lays itself out.
        webView.removeFromSuperview()
        webView.autoresizingMask = []
        webView.alphaValue = 0
        webView.frame = NSRect(origin: .zero, size: full)
        clip.addSubview(webView)
        let aspect = inPage.width / max(inPage.height, 1)
        // The element as it fills the screen; the clip widens to the rest as it grows.
        clip.show(aspectFit(aspect, in: webView.bounds))
        window.makeFirstResponder(webView)

        let entry = Entry(webView: webView, window: window, cover: cover, backdrop: backdrop, clip: clip,
                          tookWindowFullScreen: take, windowFrame: window.frame, spot: spot, spotRadius: spotRadius)
        entries[key] = entry

        let screen = take ? fullScreenFrame(for: window) : nil
        let motion = Motion(entry: entry, style: enterSpring)
        entry.motion = motion
        motion.set(backdropFrame: window.frame, radius: take ? windowCornerRadius : 0, blur: 0, immediately: true)
        motion.set(clip: spot, radius: spotRadius, immediately: true)
        // The corners square off over the last part of the whole way, to the screen's edges.
        motion.corners = .init(fromWidth: spot.width, toWidth: (screen ?? window.frame).width,
                               fromRadius: spotRadius, toRadius: 0, roundsLate: true)
        // The blur answers the click at once; the player waits in its spot, black, while the page
        // lays itself out for the full screen.
        motion.set(blur: 1)
        motion.start()
        fsLog("enter spot=\(spot) inPage=\(inPage) take=\(take) win=\(window.frame) full=\(full)")

        webView.evaluateJavaScript(AlborFullScreenBridge.goScript, in: nil, in: .page) { _ in }
        let laidOut = CACurrentMediaTime()
        whenPainted(webView, frames: 2) {
            Timing.note("enter: page laid out full screen", since: laidOut)
            guard entries[key] === entry, entry.phase == .entering else { return }
            fade(webView, to: 1, duration: 0.1)
            motion.set(clip: window.frame, radius: 0)
            if take, let screen {
                // The window asks for full screen now; it takes the screen frame once the blur
                // covers the chrome, and the window's picture and the page carry on to the edges.
                let proxy = FullScreenDelegateProxy(window: window)
                entry.proxy = proxy
                var started = false, covered = false
                let grow = {
                    guard started, covered else { return }
                    fsLog("grow to screen \(screen)")
                    window.setFrame(screen, display: true)
                    motion.set(backdropFrame: screen, radius: 0)
                    motion.set(clip: screen, radius: 0)
                    motion.layout()
                }
                proxy.onStart = { started = true; grow() }
                motion.whenBackdropCovers { covered = true; grow() }
                window.toggleFullScreen(nil)
            }
            motion.whenSettled { land(entry) }
            motion.start()
        }
    }

    /// Grown: the clip now shows the page at its own size, so the page simply moves out of it.
    private static func land(_ entry: Entry) {
        fsLog("landed entering")
        guard let webView = entry.webView, let window = entry.window, entries[ObjectIdentifier(window)] === entry else { return }
        window.contentView?.isHidden = false
        entry.proxy?.restore()
        entry.proxy = nil
        webView.removeFromSuperview()
        webView.frame = entry.cover.bounds
        webView.autoresizingMask = [.width, .height]
        webView.alphaValue = 1
        entry.cover.addSubview(webView, positioned: .above, relativeTo: entry.backdrop)
        entry.clip.isHidden = true
        window.makeFirstResponder(webView)
        entry.phase = .shown
        Timing.report()
        if entry.exitQueued { exit(webView) } else { showToast(on: entry.cover) }
    }

    // MARK: Leaving

    /// The page left full screen (exitFullscreen, Esc) or the app is ending it: a still of the
    /// full-screen page shrinks into the spot while the page goes back to its tab under the blur.
    static func exit(_ webView: WKWebView) {
        guard let entry = entries.values.first(where: { $0.webView === webView }) else { return }
        fsLog("exit phase=\(entry.phase)")
        switch entry.phase {
        case .entering: entry.exitQueued = true; return
        case .leaving: return
        case .shown: break
        }
        entry.phase = .leaving
        entry.cover.subviews.filter { $0 is NSHostingView<FullScreenExitToast> }.forEach { $0.removeFromSuperview() }
        let config = WKSnapshotConfiguration()
        config.rect = webView.bounds
        config.afterScreenUpdates = false
        let asked = CACurrentMediaTime()
        webView.takeSnapshot(with: config) { image, _ in
            MainActor.assumeIsolated {
                Timing.note("exit: page still", since: asked)
                shrink(entry, still: image)
            }
        }
    }

    private static func shrink(_ entry: Entry, still image: NSImage?) {
        guard let window = entry.window, let webView = entry.webView, entries[ObjectIdentifier(window)] === entry else { return }
        // The still fills the clip, which covers the screen: nothing on screen changes.
        let full = webView.bounds
        let still = layerView(color: .black)
        still.layer?.contents = image
        still.layer?.contentsGravity = .resize
        still.frame = NSRect(origin: .zero, size: full.size)
        entry.clip.subviews.forEach { $0.removeFromSuperview() }
        entry.clip.addSubview(still)
        entry.clip.isHidden = false
        let aspect = entry.spot.width / max(entry.spot.height, 1)
        entry.clip.show(aspectFit(aspect, in: still.frame))

        let motion = Motion(entry: entry, style: exitSpring)
        entry.motion?.stop()
        entry.motion = motion
        let screenFrame = window.convertToScreen(entry.cover.convert(entry.cover.bounds, to: nil))
        motion.set(backdropFrame: screenFrame, radius: 0, blur: 1, immediately: true)
        motion.set(clip: screenFrame, radius: 0, immediately: true)
        motion.layout()

        // The page goes back to its tab now, unseen, and lays itself out there while the still moves.
        let take = entry.tookWindowFullScreen && window.styleMask.contains(.fullScreen)
        webView.alphaValue = 0
        handBack(webView)
        webView.evaluateJavaScript(AlborFullScreenBridge.exitScript, in: nil, in: .page) { _ in }

        motion.set(clip: entry.spot, radius: entry.spotRadius)
        // The corners round early on the way back.
        motion.corners = .init(fromWidth: screenFrame.width, toWidth: entry.spot.width,
                               fromRadius: 0, toRadius: entry.spotRadius, roundsLate: false)
        motion.start()
        if take {
            let proxy = FullScreenDelegateProxy(window: window)
            entry.proxy = proxy
            proxy.onStart = { motion.set(backdropFrame: entry.windowFrame, radius: windowCornerRadius) }
            window.toggleFullScreen(nil)
        }
        motion.whenSettled { landBack(entry) }
    }

    /// Back in the spot: the window returns to its frame, the page shows in its tab, and if the
    /// element now sits a little elsewhere the still moves there before the blur clears.
    private static func landBack(_ entry: Entry) {
        fsLog("landed leaving")
        guard let window = entry.window, let webView = entry.webView else { finish(entry, tellPage: false); return }
        if entry.tookWindowFullScreen, window.frame != entry.windowFrame {
            window.setFrame(entry.windowFrame, display: true)
        }
        entry.motion?.layout()
        entry.motion?.stop()
        window.contentView?.isHidden = false
        entry.proxy?.restore()
        entry.proxy = nil
        // The compositor may not have placed the page while the window was moving.
        if !(webView.superview.map { $0.isDescendant(of: window.contentView ?? $0) } ?? false) { handBack(webView) }
        let settled = CACurrentMediaTime()
        whenPainted(webView, frames: 2) {
            Timing.note("exit: page laid out in tab", since: settled)
            webView.evaluateJavaScript(AlborFullScreenBridge.spotScript, in: nil, in: .page) { outcome in
                MainActor.assumeIsolated {
                    let result = try? outcome.get()
                    guard entries[ObjectIdentifier(window)] === entry else { return }
                    let parts = ((result as? String) ?? "").split(separator: ",").compactMap { Double($0) }.map { CGFloat($0) }
                    let current = window.convertToScreen(entry.cover.convert(entry.clip.frame, to: nil))
                    guard parts.count == 5, webView.window === window else { reveal(entry); return }
                    let zoom = webView.pageZoom * webView.magnification
                    let inPage = NSRect(x: parts[0] * zoom, y: parts[1] * zoom, width: parts[2] * zoom, height: parts[3] * zoom)
                    let real = window.convertToScreen(webView.convert(inPage, to: nil))
                    fsLog("spot then=\(entry.spot) now=\(real)")
                    let off = max(abs(real.minX - current.minX), abs(real.minY - current.minY),
                                  abs(real.width - current.width), abs(real.height - current.height))
                    guard off > 1, real.width > 8, real.height > 8 else { reveal(entry); return }
                    // A short move to where it really is, keeping the still's look.
                    let motion = Motion(entry: entry, style: exitSpring)
                    entry.motion = motion
                    let screenFrame = window.convertToScreen(entry.cover.convert(entry.cover.bounds, to: nil))
                    motion.set(backdropFrame: screenFrame, radius: 0, blur: 1, immediately: true)
                    motion.set(clip: current, radius: entry.clip.layer?.cornerRadius ?? 0, immediately: true)
                    motion.set(clip: real, radius: parts[4] * zoom)
                    motion.start()
                    motion.whenSettled { reveal(entry) }
                }
            }
        }
    }

    /// The page shows in its tab under the blur; the blur clears and the still of the player fades.
    private static func reveal(_ entry: Entry) {
        guard let window = entry.window, let webView = entry.webView else { finish(entry, tellPage: false); return }
        webView.alphaValue = 1
        let motion = Motion(entry: entry, style: blurSpring)
        entry.motion = motion
        let screenFrame = window.convertToScreen(entry.cover.convert(entry.cover.bounds, to: nil))
        let clipFrame = window.convertToScreen(entry.cover.convert(entry.clip.frame, to: nil))
        motion.set(backdropFrame: screenFrame, radius: 0, blur: 1, immediately: true)
        motion.set(clip: clipFrame, radius: entry.clip.layer?.cornerRadius ?? 0, immediately: true)
        motion.set(blur: 0)
        motion.start()
        fade(entry.clip, to: 0, duration: blurOut)
        motion.whenSettled {
            Timing.report()
            finish(entry, tellPage: false)
        }
    }

    /// Ends it now, with no motion (another tab was chosen).
    static func end(_ webView: WKWebView) {
        guard let entry = entries.values.first(where: { $0.webView === webView }) else { return }
        finish(entry, tellPage: true)
    }

    /// Ends it now, with no motion: the window closed, another tab was chosen mid-way, or the
    /// window's own full screen was left another way.
    private static func finish(_ entry: Entry, tellPage: Bool) {
        guard let window = entry.window, entries[ObjectIdentifier(window)] === entry else { return }
        entries.removeValue(forKey: ObjectIdentifier(window))
        entry.motion?.stop()
        entry.proxy?.restore()
        window.contentView?.isHidden = false
        guard let webView = entry.webView else { entry.cover.removeFromSuperview(); return }
        webView.alphaValue = 1
        let held = webView.isDescendant(of: entry.cover)
        entry.cover.removeFromSuperview()
        if tellPage { webView.evaluateJavaScript(AlborFullScreenBridge.exitScript, in: nil, in: .page) { _ in } }
        if held || webView.superview == nil { handBack(webView) }
        window.makeFirstResponder(webView)
    }

    // MARK: Helpers

    /// The compositor puts the view back where its tab shows.
    private static func handBack(_ webView: WKWebView) {
        webView.removeFromSuperview()
        webView.autoresizingMask = [.width, .height]
        if let session = (webView as? FocusableWKWebView)?.owningSession {
            session.controller?.refreshWindows(showing: session.itemID)
        }
    }

    private static func layerView(color: NSColor) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = color.cgColor
        view.layer?.cornerCurve = .continuous
        return view
    }

    /// A few animation frames after the page's last change, so what shows is what it painted.
    private static func whenPainted(_ webView: WKWebView, frames: Int, _ then: @escaping @MainActor () -> Void) {
        var done = false
        let go = { if !done { done = true; then() } }
        let wait = String(repeating: "await new Promise(r => requestAnimationFrame(r));", count: frames)
        webView.callAsyncJavaScript(wait, arguments: [:], in: nil, in: .defaultClient) { _ in MainActor.assumeIsolated { go() } }
        // A page in the background may never paint: don't wait on it for long.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { go() }
    }

    private static func fade(_ view: NSView, to alpha: CGFloat, duration: TimeInterval = crossfade, then: (@MainActor () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0, 0, 1)
            view.animator().alphaValue = alpha
        }, completionHandler: { MainActor.assumeIsolated { then?() } })
    }

    nonisolated fileprivate static func aspectFit(_ aspect: CGFloat, in rect: NSRect) -> NSRect {
        guard aspect > 0, rect.width > 0, rect.height > 0 else { return rect }
        var size = NSSize(width: rect.width, height: rect.width / aspect)
        if size.height > rect.height { size = NSSize(width: rect.height * aspect, height: rect.height) }
        return NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// "Press Esc to exit full screen" at the top centre, fading after a few seconds.
    private static func showToast(on cover: NSView) {
        guard cover.superview != nil else { return }
        let toast = NSHostingView(rootView: FullScreenExitToast())
        toast.frame.size = toast.fittingSize
        let inset: CGFloat = 24
        toast.frame.origin = NSPoint(x: (cover.bounds.width - toast.frame.width) / 2,
                                     y: cover.bounds.height - toast.frame.height - inset)
        toast.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin]
        toast.alphaValue = 0
        cover.addSubview(toast)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; toast.animator().alphaValue = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + toastSeconds) {
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.4; toast.animator().alphaValue = 0 },
                                                 completionHandler: { toast.removeFromSuperview() })
        }
    }

    // MARK: Motion

    /// Springs for the backdrop's frame, corners and opacity and the clip's frame and corners, in
    /// screen points, stepped on the window's display link.
    @MainActor private final class Motion: NSObject {
        private unowned let entry: Entry
        private let style: SpringStyle
        private var springs: [String: Spring] = [:]
        private var link: CADisplayLink?
        private var last: CFTimeInterval = 0
        private var gaps: [Double] = []
        private var work: [Double] = []
        private var settled: (@MainActor () -> Void)?
        private var covers: (@MainActor () -> Void)?

        init(entry: Entry, style: SpringStyle) {
            self.entry = entry
            self.style = style
        }

        private func spring(_ key: String, style: SpringStyle? = nil) -> Spring {
            if let s = springs[key] { return s }
            let s = Spring(style: style ?? self.style)
            springs[key] = s
            return s
        }

        private func set(rect: NSRect, prefix: String, immediately: Bool) {
            for (k, v) in [("x", rect.minX), ("y", rect.minY), ("w", rect.width), ("h", rect.height)] {
                spring(prefix + k).set(v, immediately: immediately)
            }
        }

        func set(backdropFrame: NSRect, radius: CGFloat, blur: CGFloat? = nil, immediately: Bool = false) {
            set(rect: backdropFrame, prefix: "b", immediately: immediately)
            spring("br").set(radius, immediately: immediately)
            if let blur { spring("blur", style: AlborPageFullScreen.blurSpring).set(blur, immediately: immediately) }
        }

        func set(blur: CGFloat) { spring("blur", style: AlborPageFullScreen.blurSpring).set(blur) }

        /// The clip's corners as a function of its width: `fromRadius` at `fromWidth`, `toRadius`
        /// at `toWidth`, eased so the change comes late (growing) or early (going back).
        struct Corners { let fromWidth, toWidth, fromRadius, toRadius: CGFloat; let roundsLate: Bool }
        var corners: Corners?

        func set(clip: NSRect, radius: CGFloat, immediately: Bool = false) {
            set(rect: clip, prefix: "c", immediately: immediately)
            spring("cr").set(radius, immediately: immediately)
        }

        func whenSettled(_ then: @escaping @MainActor () -> Void) { settled = then }
        func whenBackdropCovers(_ then: @escaping @MainActor () -> Void) { covers = then }

        func start() {
            guard link == nil else { return }
            layout()
            link = entry.cover.displayLink(target: self, selector: #selector(step(_:)))
            link?.add(to: .main, forMode: .common)
        }

        func stop() {
            if link != nil { Timing.frames(style.response < 0.3 ? "blur clearing" : "motion", gaps: gaps, work: work) }
            gaps.removeAll(); work.removeAll()
            link?.invalidate(); link = nil
        }

        @objc private func step(_ link: CADisplayLink) {
            MainActor.assumeIsolated {
                let now = link.timestamp
                let dt = last == 0 ? 1.0 / 120 : min(now - last, 1.0 / 30)
                if last != 0 { gaps.append((now - last) * 1000) }
                last = now
                var resting = true
                for s in springs.values { s.step(dt); resting = resting && s.resting }
                let began = CACurrentMediaTime()
                layout()
                work.append((CACurrentMediaTime() - began) * 1000)
                if let covers, (springs["blur"]?.value ?? 1) > 0.97 {
                    self.covers = nil
                    covers()
                }
                if resting, covers == nil, (entry.proxy?.waiting ?? false) == false {
                    stop()
                    let then = settled
                    settled = nil
                    then?()
                }
            }
        }

        private func rect(_ prefix: String) -> NSRect {
            NSRect(x: springs[prefix + "x"]?.value ?? 0, y: springs[prefix + "y"]?.value ?? 0,
                   width: max(1, springs[prefix + "w"]?.value ?? 0), height: max(1, springs[prefix + "h"]?.value ?? 0))
        }

        /// Puts the views where the springs are, converting screen points into the cover's.
        func layout() {
            guard let window = entry.window else { return }
            func local(_ screen: NSRect) -> NSRect { entry.cover.convert(window.convertFromScreen(screen), from: nil) }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            entry.backdrop.frame = local(rect("b"))
            entry.backdrop.layer?.cornerRadius = max(0, springs["br"]?.value ?? 0)
            entry.backdrop.blur = min(1, max(0, springs["blur"]?.value ?? 1))
            let clip = rect("c")
            var radius = springs["cr"]?.value ?? 0
            if let k = corners, abs(k.toWidth - k.fromWidth) > 1 {
                let p = min(1, max(0, (clip.width - k.fromWidth) / (k.toWidth - k.fromWidth)))
                let eased = k.roundsLate ? p * p : 1 - (1 - p) * (1 - p)
                radius = k.fromRadius + (k.toRadius - k.fromRadius) * eased
            }
            entry.clip.frame = local(clip)
            entry.clip.layer?.cornerRadius = max(0, radius)
            CATransaction.commit()
        }
    }

    // MARK: The window's own full-screen animation

    /// Stands in as the window's delegate for one transition: it asks AppKit for a custom full-screen
    /// animation and passes every other delegate message on to the real delegate.
    @MainActor private final class FullScreenDelegateProxy: NSObject, NSWindowDelegate {
        private weak var window: NSWindow?
        private weak var original: NSWindowDelegate?
        /// AppKit started the transition: the window may change its frame now.
        var onStart: (() -> Void)?
        /// AppKit is between asking and starting: the motion waits for the window before landing.
        private(set) var waiting = true

        init(window: NSWindow) {
            self.window = window
            self.original = window.delegate
            super.init()
            window.delegate = self
        }

        func restore() {
            guard let window, window.delegate === self else { return }
            window.delegate = original
        }

        override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || (original?.responds(to: selector) ?? false)
        }

        override func forwardingTarget(for selector: Selector!) -> Any? {
            original?.responds(to: selector) == true ? original : nil
        }

        func customWindowsToEnterFullScreen(for window: NSWindow) -> [NSWindow]? { [window] }
        func customWindowsToExitFullScreen(for window: NSWindow) -> [NSWindow]? { [window] }

        func window(_ window: NSWindow, startCustomAnimationToEnterFullScreenWithDuration duration: TimeInterval) {
            fsLog("startCustomEnter \(duration)")
            startIfNeeded(entering: true)
        }

        func window(_ window: NSWindow, startCustomAnimationToExitFullScreenWithDuration duration: TimeInterval) {
            fsLog("startCustomExit \(duration)")
            startIfNeeded(entering: false)
        }

        /// Also called when AppKit went ahead without asking for the custom animation.
        func startIfNeeded(entering: Bool) {
            guard waiting else { return }
            waiting = false
            onStart?()
        }

        func windowDidFailToEnterFullScreen(_ window: NSWindow) {
            startIfNeeded(entering: true)
            original?.windowDidFailToEnterFullScreen?(window)
        }

        func windowDidFailToExitFullScreen(_ window: NSWindow) {
            startIfNeeded(entering: false)
            original?.windowDidFailToExitFullScreen?(window)
        }
    }
}

// MARK: - Springs

/// Apple's two numbers for a spring: `response` (seconds, how quick) and `damping` (1 = no
/// overshoot; 0.86 overshoots by a hair, which reads as a settle).
fileprivate struct SpringStyle {
    let response: Double
    let damping: Double
}

/// A spring stepped by its exact solution, so any frame rate gives the same curve, and a new
/// target keeps the current speed.
fileprivate final class Spring {
    private(set) var value: CGFloat = 0
    private var velocity: CGFloat = 0
    private var target: CGFloat = 0
    private let omega: CGFloat
    private let zeta: CGFloat
    init(style: SpringStyle) {
        omega = 2 * .pi / CGFloat(style.response)
        zeta = CGFloat(min(1, max(0.1, style.damping)))
    }

    func set(_ newTarget: CGFloat, immediately: Bool = false) {
        target = newTarget
        if immediately { value = newTarget; velocity = 0 }
    }

    func step(_ dt: CFTimeInterval) {
        let t = CGFloat(dt), x0 = value - target, v0 = velocity
        if zeta >= 0.999 {
            let e = exp(-omega * t)
            value = target + (x0 + (v0 + omega * x0) * t) * e
            velocity = (v0 - omega * t * (v0 + omega * x0)) * e
        } else {
            let wd = omega * sqrt(1 - zeta * zeta), e = exp(-zeta * omega * t)
            let c = cos(wd * t), s = sin(wd * t)
            value = target + e * (x0 * c + (v0 + zeta * omega * x0) / wd * s)
            velocity = e * (v0 * c - (zeta * omega * v0 + omega * omega * x0) / wd * s)
        }
    }

    var resting: Bool { abs(value - target) < 0.5 && abs(velocity) < 2 }
}

// MARK: - Views

/// The cover takes no clicks of its own; the page inside it does.
private final class CoverView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
}

/// What's behind the player: the system blur over the live window with a slight dim, coming in
/// together as `blur` goes from 0 to 1. Lighter than the system's full strength (owner, 5 Dec 2026:
/// "the blur is too strong"): it stops part way.
private final class BackdropView: NSView {
    /// How far the blur comes in, 0 to 1.
    static let strength: CGFloat = 0.7
    /// The dim at full strength.
    static let dim: CGFloat = 0.15
    private let effect = NSVisualEffectView()
    private let shade = NSView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerCurve = .continuous
        effect.blendingMode = .withinWindow
        effect.material = .fullScreenUI
        effect.state = .active
        effect.appearance = NSAppearance(named: .darkAqua)
        shade.wantsLayer = true
        shade.layer?.backgroundColor = NSColor.black.cgColor
        for view in [effect, shade] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        blur = 0
    }
    convenience init() { self.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }

    var blur: CGFloat = 0 {
        didSet {
            effect.alphaValue = blur * Self.strength
            shade.alphaValue = blur * Self.dim
        }
    }
}

/// How long each step takes and how smooth the motion runs, logged in Debug builds
/// (build/snap/fs-log.txt), to see what costs the most.
@MainActor enum Timing {
    private static var lines: [String] = []
    static func note(_ what: String, since start: CFTimeInterval) {
        #if DEBUG
        lines.append(String(format: "%@: %.1f ms", what, (CACurrentMediaTime() - start) * 1000))
        #endif
    }
    /// Frame gaps of one motion, in ms.
    static func frames(_ label: String, gaps: [Double], work: [Double]) {
        #if DEBUG
        guard !gaps.isEmpty else { return }
        let slow = gaps.filter { $0 > 1000.0 / 120 * 1.5 }.count
        lines.append(String(format: "%@: %d frames, gap avg %.1f max %.1f ms, %d late; layout avg %.2f max %.2f ms",
                            label, gaps.count, gaps.reduce(0, +) / Double(gaps.count), gaps.max() ?? 0, slow,
                            work.reduce(0, +) / Double(max(work.count, 1)), work.max() ?? 0))
        #endif
    }
    static func report() {
        lines.forEach { fsLog("timing " + $0) }
        lines.removeAll()
    }
}

/// Clips to its frame and scales its contents by its bounds: `show(_:)` makes a region of the page
/// (web view points, top-left origin) fill the clip, whatever size the clip is.
private final class ClipView: NSView {
    override var isFlipped: Bool { true }
    private var region: NSRect = .zero

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = NSColor.black.cgColor
    }
    convenience init() { self.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ region: NSRect) {
        self.region = region
        applyBounds()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        applyBounds()
    }

    /// The region, widened to the clip's shape so the scale stays uniform, centred.
    private func applyBounds() {
        guard region.width > 0, region.height > 0, frame.width > 0, frame.height > 0 else { return }
        let scale = min(frame.width / region.width, frame.height / region.height)
        let size = NSSize(width: frame.width / scale, height: frame.height / scale)
        bounds = NSRect(x: region.midX - size.width / 2, y: region.midY - size.height / 2, width: size.width, height: size.height)
    }
}
