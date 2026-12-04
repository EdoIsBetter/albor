// Licensed under GPL-3.0. See LICENSE.
//
// First light holds its finished landscape, dissolves in place, then the sun
// settles directly onto the measured welcome mark. No arc, trail or overshoot.

import AppKit
import AVFoundation
import SwiftUI
import NookDesign

enum AlborIntroFilmPlayer {
    static let holdAt: TimeInterval = 13.9       // frame 418, before any old exit keys
    static let fadeStart: TimeInterval = 14.0
    static let fadeLength: TimeInterval = 1.3
    static let riseStart: TimeInterval = 15.4
    static let riseLength: TimeInterval = 1.45
    static var end: TimeInterval { riseStart + riseLength + 0.25 }
    static var foldStart: TimeInterval { holdAt }

    // The full SVG texture box in the original 1600 × 1000 camera framing.
    // The camera keeps horizontal field of view in the 1920 × 1080 master.
    static let referenceSize = CGSize(width: 1600, height: 1000)
    static let sunCentre = CGPoint(x: 0.5, y: 0.461)
    static let sunSide: CGFloat = 0.30

    private static var panel: NSPanel?
    private static var player: AVAudioPlayer?
    private static var videoPlayer: AVPlayer?
    private static var boundaryObserver: Any?
    private static var clock: AlborIntroClock?
    private static var timer: Timer?
    private static var skipMonitor: Any?
    private static var previousOptions: NSApplication.PresentationOptions = []
    private static var onDone: () -> Void = {}

    static var isDark: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    static func filmURL() -> URL? {
        if !isDark, let light = Bundle.main.url(forResource: "AlborIntro-light", withExtension: "mov") { return light }
        return Bundle.main.url(forResource: "AlborIntro", withExtension: "mov")
    }

    @MainActor static func present(film: URL, over window: NSWindow, screen: NSScreen, done: @escaping () -> Void) {
        guard panel == nil else { return }
        onDone = done
        AlborIntro.isPlaying = true
        NotificationCenter.default.post(name: .alborIntroWillPlay, object: nil)
        let content = window.contentView.map { window.convertToScreen($0.convert($0.bounds, to: nil)) } ?? window.frame
        let windowRect = CGRect(x: content.minX - screen.frame.minX, y: screen.frame.maxY - content.maxY,
                                width: content.width, height: content.height)
        let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let video = AVPlayer(url: film)
        video.isMuted = true
        video.actionAtItemEnd = .pause
        videoPlayer = video
        let clock = AlborIntroClock(video: video)
        Self.clock = clock
        let host = NSHostingView(rootView: AlborIntroHandoffView(clock: clock, video: video,
                                                                 windowRect: windowRect, screenFrame: screen.frame,
                                                                 dark: isDark))
        panel.contentView = host
        panel.setFrame(screen.frame, display: true)
        panel.orderFrontRegardless()
        Self.panel = panel
        previousOptions = NSApp.presentationOptions
        NSApp.presentationOptions = [.hideDock, .hideMenuBar]
        boundaryObserver = video.addBoundaryTimeObserver(
            forTimes: [NSValue(time: CMTime(seconds: holdAt, preferredTimescale: 600))], queue: .main
        ) {
            MainActor.assumeIsolated { clock.hold() }
        }
        video.play()
        if let url = Bundle.main.url(forResource: "AlborIntro", withExtension: "m4a") {
            player = try? AVAudioPlayer(contentsOf: url)
            player?.volume = 0.6
            player?.play()
        }
        // Albor (owner): the intro can't be skipped. Clicks and keys are held back so they don't
        // land on onboarding behind it.
        skipMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { _ in nil }
        timer = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { _ in
            MainActor.assumeIsolated {
                clock.update()
                if clock.now >= end { finish() }
            }
        }
    }

    @MainActor private static func skip() {
        guard let clock else { return }
        if clock.now < holdAt - 0.05 {
            clock.jump(to: holdAt)
            player?.currentTime = min(holdAt, player?.duration ?? holdAt)
        } else {
            finish()
        }
    }

    @MainActor private static func finish() {
        guard let panel else { return }
        timer?.invalidate()
        timer = nil
        if let skipMonitor { NSEvent.removeMonitor(skipMonitor) }
        skipMonitor = nil
        if let boundaryObserver, let videoPlayer { videoPlayer.removeTimeObserver(boundaryObserver) }
        boundaryObserver = nil
        videoPlayer?.pause()
        videoPlayer = nil
        NSApp.presentationOptions = previousOptions
        // The native welcome mark has exactly the same screen rect and colour.
        AlborIntro.isPlaying = false
        NotificationCenter.default.post(name: .alborIntroHandoff, object: nil)
        DispatchQueue.main.async {
            panel.orderOut(nil)
            Self.panel = nil
            clock = nil
        }
        player?.setVolume(0, fadeDuration: 0.8)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            player?.stop()
            player = nil
        }
        onDone()
    }
}

/// Follow decoded film time, then use a monotonic clock while its last scene holds.
@MainActor final class AlborIntroClock {
    private weak var video: AVPlayer?
    private var heldSince: TimeInterval?
    init(video: AVPlayer) { self.video = video }
    var now: TimeInterval {
        if let heldSince {
            return AlborIntroFilmPlayer.holdAt + ProcessInfo.processInfo.systemUptime - heldSince
        }
        let time = video?.currentTime().seconds ?? 0
        return time.isFinite ? min(time, AlborIntroFilmPlayer.holdAt) : 0
    }
    func update() {
        if heldSince == nil, now >= AlborIntroFilmPlayer.holdAt { hold() }
    }
    func hold() {
        guard heldSince == nil else { return }
        video?.pause()
        video?.seek(to: CMTime(seconds: AlborIntroFilmPlayer.holdAt, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
        heldSince = ProcessInfo.processInfo.systemUptime
    }
    func jump(to time: TimeInterval) {
        hold()
        heldSince = ProcessInfo.processInfo.systemUptime - max(0, time - AlborIntroFilmPlayer.holdAt)
    }
}

extension Notification.Name {
    static let alborIntroWillPlay = Notification.Name("albor.introWillPlay")
    static let alborIntroHandoff = Notification.Name("albor.introHandoff")
}

private struct AlborIntroHandoffView: View {
    let clock: AlborIntroClock
    let video: AVPlayer
    let windowRect: CGRect
    let screenFrame: CGRect
    let dark: Bool
    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { _ in
                let filmSize = video.currentItem?.presentationSize ?? .zero
                AlborIntroHandoffScene(layout: AlborIntroHandoffLayout(t: clock.now, size: geo.size,
                    windowRect: windowRect, screenFrame: screenFrame, filmSize: filmSize, dark: dark), video: video)
            }
        }
        .ignoresSafeArea()
    }
}

/// The same geometry drives playback and the native transition preview/checks.
@MainActor private struct AlborIntroHandoffLayout {
    var size: CGSize
    var dark: Bool
    var fade: Double
    var rise: Double
    var markCentre: CGPoint
    var sourceCentre: CGPoint
    var sourceGlyph: CGFloat
    var glyph: CGFloat
    var markColor: Color
    var markOpacity: Double
    var markShown: Bool { markOpacity > 0 }
    static func ramp(_ t: Double, _ start: Double, _ duration: Double) -> Double {
        min(1, max(0, (t - start) / duration))
    }
    static func ease(_ x: Double) -> Double { x * x * x * (10 + x * (-15 + x * 6)) }

    init(t: Double, size: CGSize, windowRect: CGRect, screenFrame: CGRect,
         filmSize: CGSize, dark: Bool, targetFrame: CGRect? = nil) {
        typealias P = AlborIntroFilmPlayer
        self.size = size
        self.dark = dark
        fade = Self.ease(Self.ramp(t, P.fadeStart, P.fadeLength))
        rise = Self.ease(Self.ramp(t, P.riseStart, P.riseLength))
        let film = filmSize.width > 0 && filmSize.height > 0 ? filmSize : P.referenceSize
        let scale = max(size.width / film.width, size.height / film.height)
        let vw = film.width * scale
        let vh = film.height * scale
        let referenceAspect = P.referenceSize.width / P.referenceSize.height
        let centreY = 0.5 + (P.sunCentre.y - 0.5) * (film.width / film.height) / referenceAspect
        let sun = CGPoint(x: (size.width - vw) / 2 + P.sunCentre.x * vw,
                          y: (size.height - vh) / 2 + centreY * vh)
        let sunBox = P.sunSide / referenceAspect * vw
        sourceCentre = sun
        sourceGlyph = sunBox / AlborNewTab.boxPerGlyph
        let box = 96 * AlborNewTab.boxPerGlyph
        let measured = AlborIntro.helloMarkScreenFrame.map {
            CGRect(x: $0.minX - screenFrame.minX, y: screenFrame.maxY - $0.maxY,
                   width: $0.width, height: $0.height)
        }
        let hello = targetFrame ?? measured ?? CGRect(x: windowRect.midX - box / 2,
            y: windowRect.midY - 137, width: box, height: box)
        let end = CGPoint(x: hello.midX, y: hello.midY)
        markCentre = CGPoint(x: sun.x + (end.x - sun.x) * rise, y: sun.y + (end.y - sun.y) * rise)
        let markBox = sunBox + (hello.width - sunBox) * rise
        glyph = markBox / AlborNewTab.boxPerGlyph
        // The film sun's paper light gently resolves into the exact live brand colour.
        let initial: [Double] = dark ? [0.90, 0.80, 0.61] : [0.94, 0.84, 0.68]
        let brand = NSColor(AlborNewTab.gold).usingColorSpace(.sRGB) ?? .systemOrange
        let final = [Double(brand.redComponent), Double(brand.greenComponent), Double(brand.blueComponent)]
        let colour = Self.ease(Self.ramp(t, P.fadeStart, P.riseStart + P.riseLength - P.fadeStart))
        markColor = rise >= 1 ? AlborNewTab.gold : Color(red: initial[0] + (final[0] - initial[0]) * colour,
            green: initial[1] + (final[1] - initial[1]) * colour,
            blue: initial[2] + (final[2] - initial[2]) * colour)
        markOpacity = fade
    }
}

private struct AlborIntroHandoffScene: View {
    let layout: AlborIntroHandoffLayout
    let video: AVPlayer
    var body: some View {
        let l = layout
        ZStack(alignment: .topLeading) {
            AlborDesktopBlur(opacity: 1 - l.fade)
                .overlay((l.dark ? Color.black.opacity(0.45) : Color.white.opacity(0.32)).opacity(1 - l.fade))
            if l.fade > 0 {
                AlborIntroVideoLayer(player: video, opacity: 1 - l.fade)
                    .frame(width: l.size.width, height: l.size.height)
                    .mask(AlborIntroSunMask(layout: l, inverse: true))
                if l.fade < 1 {
                    // Keep the source sun intact underneath the cross-dissolving native mark.
                    // Fading both layers independently would dim the mark halfway through.
                    AlborIntroVideoLayer(player: video)
                        .frame(width: l.size.width, height: l.size.height)
                        .mask(AlborIntroSunMask(layout: l, inverse: false))
                }
            } else {
                AlborIntroVideoLayer(player: video)
                    .frame(width: l.size.width, height: l.size.height)
            }
            if l.markShown {
                AlborMark(glyph: l.glyph, color: l.markColor)
                    .opacity(l.markOpacity)
                    .position(l.markCentre)
            }
        }
        .frame(width: l.size.width, height: l.size.height, alignment: .topLeading)
    }
}

private struct AlborIntroSunMask: View {
    let layout: AlborIntroHandoffLayout
    let inverse: Bool
    var body: some View {
        ZStack(alignment: .topLeading) {
            if inverse { Color.white } else { Color.clear }
            AlborMark(glyph: layout.sourceGlyph, color: .white)
                .position(layout.sourceCentre)
                .blendMode(inverse ? .destinationOut : .normal)
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .compositingGroup()
    }
}

private struct AlborDesktopBlur: NSViewRepresentable {
    let opacity: Double
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .fullScreenUI
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) { view.alphaValue = opacity }
}

private struct AlborIntroVideoLayer: NSViewRepresentable {
    let player: AVPlayer
    var opacity: Double = 1
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer?.addSublayer(layer)
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.layer?.sublayers?.first?.frame = view.bounds
        view.layer?.sublayers?.first?.opacity = Float(opacity)
        CATransaction.commit()
    }
}
