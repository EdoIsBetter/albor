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
//  - At the click a quick picture of the page is taken (one pixel per point, about 0.1 s). It
//    stands in the tab while the page itself lays itself out for the full screen, unseen, in a
//    clipping view at the spot (0.2–0.4 s), with the player's part of it dimmed a little in the spot.
//    Then the real full-screen page grows from the spot, scaled by that view's bounds (shared
//    element / FLIP), so its controls are their true size all the way and nothing swaps when it
//    lands. Nothing behind the player goes blank or grey (owner, 5 Dec 2026).
//  - The window takes the screen meanwhile through AppKit's custom full-screen hooks, in the pause
//    before the growth, so its heavy redraw never lands in the motion.
//  - The player's corners follow how far it has grown: round most of the way, square only as it
//    reaches the edges (owner, 5 Dec 2026: "shift to sharp", not cut). Going back, they round early.
//  - Every value is a spring, kept in screen points, so a new target (the window going full screen
//    mid-motion) keeps the speed it has. In: quick with a small overshoot. Out: quicker and calmer.
//  - Going back, the live player shrinks into the spot over the page's picture. There the video's
//    own current frame stands in for it while the page goes back to its tab unseen; once the page
//    has really resized and drawn there, the picture and the frame give way to it, the frame moving
//    to where the element really is.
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
    /// The clock the window waits on before it takes the screen (it was the blur's, which the
    /// owner removed): gradual, no overshoot.
    fileprivate static let blurSpring = SpringStyle(response: 0.26, damping: 1)
    /// The still picture's crossfade to the sharp page.
    private static let crossfade: TimeInterval = 0.16
    /// The page's picture and the player's frame giving way to the live page at the end.
    private static let blurOut: TimeInterval = 0.26
    /// The player dimming in its spot before the page leaves it.
    private static let dimIn: TimeInterval = 0.07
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
        /// Going back: a still of the full-screen page, taken while the live page shrinks.
        var still: NSImage?
        var stillDone = false
        var whenStill: (@MainActor () -> Void)?
        /// The live page has started to show again on the way back.
        var clearing = false
        /// A picture of the page taken at the click, with where the page sat in the cover then as
        /// distances from the cover's edges. It stands under the player while the
        /// page itself is away, going in and coming back. Nil when there was none that matched.
        var picture: NSImage?
        var pictureInsets = NSEdgeInsetsZero
        var pictureView: NSView?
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
                // AppKit's own notice after our exit has the window back: nothing to do.
                if let proxy = entry.proxy { proxy.startIfNeeded(entering: false) }
                else if entry.phase != .leaving { finish(entry, tellPage: true) }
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

    // MARK: The page's picture

    /// A picture of the page at one pixel per point: about 70 ms while the page is idle (5 Dec
    /// 2026), against 450 ms at full resolution. Taken at the click, before the window moves (a
    /// full-screen video makes it slow). `then` gets nil if it takes over `atMost`.
    private static func takePicture(of webView: WKWebView, atMost: TimeInterval, _ then: @escaping @MainActor (NSImage?) -> Void) {
        var done = false
        let go: @MainActor (NSImage?) -> Void = { image in if !done { done = true; then(image) } }
        let config = WKSnapshotConfiguration()
        config.rect = webView.bounds
        config.afterScreenUpdates = false
        config.snapshotWidth = NSNumber(value: Double(webView.bounds.width))
        webView.takeSnapshot(with: config) { image, _ in MainActor.assumeIsolated { go(image) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + atMost) { go(nil) }
    }

    /// The largest video's current frame in the page's top frame, as the page shows it right now,
    /// at most 1600 px wide. Nil for no video, one in an iframe, or a protected one (DRM), or
    /// after 0.25 s.
    private static func videoFrame(of webView: WKWebView, _ then: @escaping @MainActor (NSImage?) -> Void) {
        var done = false
        let go: @MainActor (NSImage?) -> Void = { image in if !done { done = true; then(image) } }
        let script = "let best = null, area = 0;"
            + "for (const v of document.querySelectorAll('video')) { const r = v.getBoundingClientRect();"
            + " if (v.videoWidth && r.width * r.height > area) { area = r.width * r.height; best = v; } }"
            + "if (!best) return '';"
            + "const k = Math.min(1, 1600 / best.videoWidth), c = document.createElement('canvas');"
            + "c.width = Math.round(best.videoWidth * k); c.height = Math.round(best.videoHeight * k);"
            + "try { c.getContext('2d').drawImage(best, 0, 0, c.width, c.height); return c.toDataURL('image/jpeg', 0.9); }"
            + "catch (e) { return ''; }"
        webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .defaultClient) { result in
            MainActor.assumeIsolated {
                guard let url = (try? result.get()) as? String, let comma = url.firstIndex(of: ","),
                      let data = Data(base64Encoded: String(url[url.index(after: comma)...])),
                      let image = NSImage(data: data) else { go(nil); return }
                go(image)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { go(nil) }
    }

    /// Puts the page's picture (taken at the click) where the page sat (or sits again when the
    /// window is back), under the player: the page itself is away meanwhile (owner, 5 Dec 2026: no
    /// blank page). It keeps its distances to the cover's edges as the window changes size,
    /// as the page itself does, so no blank band opens beside it.
    private static func showPicture(_ entry: Entry) {
        guard let image = entry.picture, entry.pictureView == nil else { return }
        let view = layerView(color: .clear)
        view.layer?.contents = image
        view.layer?.contentsGravity = .resize
        let b = entry.cover.bounds, i = entry.pictureInsets
        view.frame = NSRect(x: i.left, y: i.bottom, width: max(1, b.width - i.left - i.right), height: max(1, b.height - i.top - i.bottom))
        view.autoresizingMask = [.width, .height]
        entry.cover.addSubview(view, positioned: .below, relativeTo: entry.backdrop)
        entry.pictureView = view
    }

    private static func hidePicture(_ entry: Entry, fading: TimeInterval? = nil) {
        guard let view = entry.pictureView else { return }
        entry.pictureView = nil
        if let fading { fade(view, to: 0, duration: fading) { view.removeFromSuperview() } }
        else { view.removeFromSuperview() }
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

        // The backdrop (now invisible: the window's shape in the motion); the page's picture goes
        // under it once taken.
        let backdrop = BackdropView()
        let clip = ClipView()
        cover.addSubview(backdrop)
        cover.addSubview(clip)
        host.addSubview(cover)

        clip.isHidden = true
        let aspect = inPage.width / max(inPage.height, 1)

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
        // The clock starts at the click; the player waits in its spot, dimmed, while the page
        // lays itself out for the full screen.
        motion.set(blur: 1)
        motion.start()
        fsLog("enter spot=\(spot) inPage=\(inPage) take=\(take) win=\(window.frame) full=\(full)")

        // The player grows once the page has laid itself out and the window has taken the screen.
        // The window does that in the pause, before anything moves, so its one heavy redraw (up to
        // 130 ms of the main thread) never lands in the motion.
        var laidOut = false, grown = !take, growing = false
        let startGrowing = {
            guard laidOut, grown, !growing, entries[key] === entry, entry.phase == .entering else { return }
            growing = true
            fade(webView, to: 1, duration: 0.1)
            motion.set(clip: screen ?? window.frame, radius: 0)
            motion.whenSettled { land(entry) }
            motion.start()
        }
        if take, let screen {
            let proxy = FullScreenDelegateProxy(window: window)
            entry.proxy = proxy
            var started = false, covered = false
            let takeScreen = {
                guard started, covered, !grown else { return }
                fsLog("grow to screen \(screen)")
                let began = CACurrentMediaTime()
                window.setFrame(screen, display: true)
                Timing.note("enter: window takes the screen", since: began)
                motion.set(backdropFrame: screen, radius: 0)
                motion.layout()
                grown = true
                startGrowing()
            }
            proxy.onStart = { started = true; takeScreen() }
            motion.whenBackdropCovers { covered = true; takeScreen() }
            // The window only resizes once the clock has run, after the page's picture is in.
            window.toggleFullScreen(nil)
        }

        let moveIn = {
            guard entries[key] === entry, entry.phase == .entering, webView.superview != nil else { return }
            // The page moves into the clip at its full-screen size, unseen, and lays itself out.
            webView.removeFromSuperview()
            webView.autoresizingMask = []
            webView.alphaValue = 0
            webView.frame = NSRect(origin: .zero, size: full)
            clip.addSubview(webView)
            // The element as it fills the screen; the clip widens to the rest as it grows.
            clip.show(aspectFit(aspect, in: webView.bounds))
            clip.isHidden = false
            window.makeFirstResponder(webView)
            webView.evaluateJavaScript(AlborFullScreenBridge.goScript, in: nil, in: .page) { _ in }
            let began = CACurrentMediaTime()
            whenPainted(webView, frames: 2) {
                Timing.note("enter: page laid out full screen", since: began)
                laidOut = true
                startGrowing()
            }
        }
        let visible = aspectFit(aspect, in: NSRect(origin: .zero, size: full))
        let pageFrame = cover.convert(webView.bounds, from: webView), pageSize = webView.bounds.size
        let asked = CACurrentMediaTime()
        // The page's picture comes in about 0.1 s, before the window resizes
        // (WebKit is slow to take one while it does). Then the page leaves its tab, the picture
        // standing in for it.
        takePicture(of: webView, atMost: 0.2) { image in
            Timing.note("enter: page picture (\(image == nil ? "none" : "taken"))", since: asked)
            guard entries[key] === entry, entry.phase == .entering else { return }
            if let image {
                entry.picture = image
                let b = cover.bounds
                entry.pictureInsets = NSEdgeInsets(top: b.maxY - pageFrame.maxY, left: pageFrame.minX,
                                                   bottom: pageFrame.minY, right: b.maxX - pageFrame.maxX)
                showPicture(entry)
            }
            showPlayer(image)
        }
        func showPlayer(_ pagePicture: NSImage?) {
        if let pagePicture, let player = crop(pagePicture, to: inPage, of: pageSize) {
            // The player keeps its picture from the click in the spot, dimmed a little, until the
            // live page fades in over it as it starts to grow.
            let still = layerView(color: .black)
            still.layer?.contents = player
            still.layer?.contentsGravity = .resizeAspect
            still.frame = visible
            let shade = layerView(color: .black)
            shade.alphaValue = 0
            shade.frame = still.bounds
            shade.autoresizingMask = [.width, .height]
            still.addSubview(shade)
            clip.addSubview(still)
            clip.show(visible)
            clip.isHidden = false
            fade(shade, to: 0.25, duration: dimIn)
            moveIn()
        } else {
            // No picture: the player dims to black in its spot first, so the moment the page
            // leaves reads as intended rather than a flash.
            let dimmer = layerView(color: .black)
            dimmer.alphaValue = 0
            dimmer.frame = cover.convert(window.convertFromScreen(spot), from: nil)
            dimmer.layer?.cornerRadius = spotRadius
            cover.addSubview(dimmer)
            fade(dimmer, to: 1, duration: dimIn) {
                dimmer.removeFromSuperview()
                moveIn()
            }
        }
        }
    }

    /// The player's part of the page's picture (`rect` in the web view's top-left points).
    private static func crop(_ image: NSImage, to rect: NSRect, of size: NSSize) -> CGImage? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil), size.width > 0, size.height > 0 else { return nil }
        let sx = CGFloat(cg.width) / size.width, sy = CGFloat(cg.height) / size.height
        return cg.cropping(to: CGRect(x: rect.minX * sx, y: rect.minY * sy, width: rect.width * sx, height: rect.height * sy).integral)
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
        entry.clip.subviews.forEach { $0.removeFromSuperview() }
        hidePicture(entry)
        window.makeFirstResponder(webView)
        entry.phase = .shown
        Timing.report()
        if entry.exitQueued { exit(webView) } else { showToast(on: entry.cover) }
    }

    // MARK: Leaving

    /// The page left full screen (exitFullscreen, Esc) or the app is ending it: the live page
    /// shrinks into the spot at once. A still of it is taken meanwhile; it stands in at the spot
    /// while the page goes back to its tab unseen.
    static func exit(_ webView: WKWebView) {
        guard let entry = entries.values.first(where: { $0.webView === webView }), let window = entry.window else { return }
        fsLog("exit phase=\(entry.phase)")
        switch entry.phase {
        case .entering: entry.exitQueued = true; return
        case .leaving: return
        case .shown: break
        }
        entry.phase = .leaving
        entry.cover.subviews.filter { $0 is NSHostingView<FullScreenExitToast> }.forEach { $0.removeFromSuperview() }
        // The page's picture from the click stands where the page goes back to, under the player.
        showPicture(entry)
        // The live page goes into the clip, which covers the screen: nothing on screen changes.
        let full = webView.bounds
        webView.removeFromSuperview()
        webView.autoresizingMask = []
        webView.frame = NSRect(origin: .zero, size: full.size)
        entry.clip.subviews.forEach { $0.removeFromSuperview() }
        entry.clip.addSubview(webView)
        entry.clip.alphaValue = 1
        entry.clip.isHidden = false
        let aspect = entry.spot.width / max(entry.spot.height, 1)
        entry.clip.show(aspectFit(aspect, in: webView.bounds))
        window.makeFirstResponder(webView)
        let motion = Motion(entry: entry, style: exitSpring)
        entry.motion?.stop()
        entry.motion = motion
        let screenFrame = window.convertToScreen(entry.cover.convert(entry.cover.bounds, to: nil))
        motion.set(backdropFrame: screenFrame, radius: 0, blur: 1, immediately: true)
        motion.set(clip: screenFrame, radius: 0, immediately: true)
        motion.layout()
        motion.set(clip: entry.spot, radius: entry.spotRadius)
        // The corners round early on the way back.
        motion.corners = .init(fromWidth: screenFrame.width, toWidth: entry.spot.width,
                               fromRadius: 0, toRadius: entry.spotRadius, roundsLate: false)
        motion.start()
        // The live page shrinks at once, and the window goes back with it.
        if entry.tookWindowFullScreen, window.styleMask.contains(.fullScreen) {
            let proxy = FullScreenDelegateProxy(window: window)
            entry.proxy = proxy
            proxy.onStart = { motion.set(backdropFrame: entry.windowFrame, radius: windowCornerRadius) }
            window.toggleFullScreen(nil)
        }
        motion.whenSettled { landBack(entry) }
    }

    /// In the spot: the still stands in for the page, which goes back to its tab unseen; if the
    /// element now sits a little elsewhere the still moves there as the page shows.
    private static func landBack(_ entry: Entry) {
        fsLog("landed leaving")
        guard let window = entry.window, let webView = entry.webView else { finish(entry, tellPage: false); return }
        if entry.tookWindowFullScreen, window.frame != entry.windowFrame {
            window.setFrame(entry.windowFrame, display: false)
        }
        entry.motion?.layout()
        entry.motion?.stop()
        window.contentView?.isHidden = false
        entry.proxy?.restore()
        entry.proxy = nil
        let waited = CACurrentMediaTime()
        let handOver = {
            Timing.note("exit: wait for the still after landing", since: waited)
            guard entries[ObjectIdentifier(window)] === entry else { return }
            let still = layerView(color: .black)
            // The frame fills the player's part of the clip, letterboxed in black as the video is
            // (or black for a moment if none could be copied: never an older frame).
            let aspect = entry.spot.width / max(entry.spot.height, 1)
            still.frame = aspectFit(aspect, in: webView.bounds)
            still.layer?.contents = entry.still
            still.layer?.contentsGravity = .resizeAspect
            entry.clip.addSubview(still)
            webView.alphaValue = 0
            let fullWidth = Double(webView.bounds.width / max(webView.pageZoom * webView.magnification, 0.01))
            handBack(webView)
            webView.evaluateJavaScript(AlborFullScreenBridge.exitScript, in: nil, in: .page) { _ in }
            let settled = CACurrentMediaTime()
            // The page stays hidden until it has really resized to its tab and drawn there: until
            // then WebKit shows its full-screen tiles stretched. The page's picture covers the wait.
            whenResized(webView, from: fullWidth, atMost: 0.6) {
                Timing.note("exit: page laid out in tab", since: settled)
                webView.evaluateJavaScript(AlborFullScreenBridge.spotScript, in: nil, in: .page) { outcome in
                    MainActor.assumeIsolated {
                        guard entries[ObjectIdentifier(window)] === entry else { return }
                        let parts = ((try? outcome.get()) as? String ?? "").split(separator: ",").compactMap { Double($0) }.map { CGFloat($0) }
                        guard parts.count == 5, webView.window === window else { reveal(entry, at: nil, radius: nil); return }
                        let zoom = webView.pageZoom * webView.magnification
                        let inPage = NSRect(x: parts[0] * zoom, y: parts[1] * zoom, width: parts[2] * zoom, height: parts[3] * zoom)
                        let real = window.convertToScreen(webView.convert(inPage, to: nil))
                        fsLog("spot then=\(entry.spot) now=\(real)")
                        guard real.width > 8, real.height > 8 else { reveal(entry, at: nil, radius: nil); return }
                        reveal(entry, at: real, radius: parts[4] * zoom)
                    }
                }
            }
        }
        // The still is the video's own current frame, copied in the page: tens of ms, and the very
        // frame on screen. WebKit's picture of a full-screen video takes about 0.9 s, so the video
        // jumped back when it stood in. The live player waits in the spot meanwhile.
        let asked = CACurrentMediaTime()
        videoFrame(of: webView) { image in
            Timing.note("exit: video frame (\(image == nil ? "none" : "taken"))", since: asked)
            entry.still = image
            entry.stillDone = true
            handOver()
        }
    }

    /// The page shows again in its tab, its picture giving way; the still stays on the player.
    private static func clearBlur(_ entry: Entry) {
        guard !entry.clearing, let window = entry.window else { return }
        entry.clearing = true
        let motion = Motion(entry: entry, style: exitSpring)
        entry.motion = motion
        let screenFrame = window.convertToScreen(entry.cover.convert(entry.cover.bounds, to: nil))
        let clipFrame = window.convertToScreen(entry.cover.convert(entry.clip.frame, to: nil))
        motion.set(backdropFrame: screenFrame, radius: 0, blur: 1, immediately: true)
        motion.set(clip: clipFrame, radius: entry.clip.layer?.cornerRadius ?? 0, immediately: true)
        motion.set(blur: 0)
        motion.start()
        // The live page is back under it: the picture gives way.
        hidePicture(entry, fading: blurOut)
    }

    /// The page has settled in its tab: the still of the player moves to where the element really
    /// is (if it moved) and fades.
    private static func reveal(_ entry: Entry, at real: NSRect?, radius: CGFloat?) {
        guard entry.window != nil, let webView = entry.webView else { finish(entry, tellPage: false); return }
        webView.alphaValue = 1
        clearBlur(entry)
        guard let motion = entry.motion else { finish(entry, tellPage: false); return }
        if let real, let radius { motion.set(clip: real, radius: radius) }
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
    private static func whenPainted(_ webView: WKWebView, frames: Int, atMost: TimeInterval = 0.35, _ then: @escaping @MainActor () -> Void) {
        var done = false
        let go = { if !done { done = true; then() } }
        let wait = String(repeating: "await new Promise(r => requestAnimationFrame(r));", count: frames)
        webView.callAsyncJavaScript(wait, arguments: [:], in: nil, in: .defaultClient) { _ in MainActor.assumeIsolated { go() } }
        // A page in the background may never paint: don't wait on it for long.
        DispatchQueue.main.asyncAfter(deadline: .now() + atMost) { go() }
    }

    /// Once the page's viewport is no longer `from` CSS px wide and it has drawn three frames at
    /// its new size (the page's own resize handlers run in the first). At most `atMost` seconds.
    private static func whenResized(_ webView: WKWebView, from width: Double, atMost: TimeInterval, _ then: @escaping @MainActor () -> Void) {
        var done = false
        let go = { if !done { done = true; then() } }
        let wait = "const frame = () => new Promise(r => requestAnimationFrame(r));"
            + "for (let i = 0; i < 40 && Math.abs(innerWidth - from) < 2; i++) await frame();"
            + "await frame(); await frame(); await frame();"
        webView.callAsyncJavaScript(wait, arguments: ["from": width], in: nil, in: .defaultClient) { _ in MainActor.assumeIsolated { go() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + atMost) { go() }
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
                if last != 0 {
                    gaps.append((now - last) * 1000)
                    if now - last > 0.03 { fsLog(String(format: "late frame %.0f ms (clip w %.0f)", (now - last) * 1000, springs["cw"]?.value ?? 0)) }
                }
                last = now
                var resting = true
                for s in springs.values { s.step(dt); resting = resting && s.resting }
                let began = CACurrentMediaTime()
                layout()
                work.append((CACurrentMediaTime() - began) * 1000)
                var fired = false
                if let covers, (springs["blur"]?.value ?? 1) > 0.97 {
                    self.covers = nil
                    covers()
                    fired = true   // it may have set new targets, so `resting` is stale this frame
                }
                if resting, !fired, covers == nil, (entry.proxy?.waiting ?? false) == false {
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

/// What's behind the player: nothing drawn.
private final class BackdropView: NSView {
    // No blur or dim any more (owner, 5 Dec 2026: "just remove that gray layer"): the page, or
    // its picture while the page is away, stays as it is behind the player. The view stays as the
    // window's shape in the motion, and `blur` as the clock the window waits on before it moves.
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerCurve = .continuous
    }
    convenience init() { self.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }

    var blur: CGFloat = 0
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
