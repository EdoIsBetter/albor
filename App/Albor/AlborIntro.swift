// Licensed under GPL-3.0. See LICENSE.
//
//  AlborIntro.swift
//  Albor
//
//  First light (28 Nov 2026): the full-screen intro before onboarding. Albor means dawn: the
//  screen starts as a night sky, a horizon draws itself, the Dawn mark rises as the sun, light
//  floods the screen and the wordmark settles. Then the whole screen of light folds into the
//  onboarding window: the sun lands where the welcome screen's mark is, the sky turns into the
//  space colour onboarding opens on, and the intro dissolves into the real thing underneath.
//  Plays once ever, before onboarding, and can't be skipped; Reduce Motion gets a short fade.
//

import AppKit
import AVFoundation
import SwiftUI
import NookDesign
import NookUI

enum AlborIntro {
    static let length: TimeInterval = 15.2
    static let foldStart: TimeInterval = 13.6
    static let foldLength: TimeInterval = 1.15
    /// Once per launch.
    static var played = false
    /// Albor (owner): once ever, before onboarding. Set as it starts, so quitting halfway doesn't
    /// bring it back either.
    static let seenKey = "albor.intro.seen"
    static var seen: Bool {
        get { UserDefaults.standard.bool(forKey: seenKey) }
        set { UserDefaults.standard.set(newValue, forKey: seenKey) }
    }
    /// Whether onboarding should open with the intro: not seen yet, and onboarding not finished.
    static var shouldPlay: Bool {
        !played && !seen && !UserDefaults.standard.bool(forKey: "settings.didFinishOnboarding")
    }
    /// True from the moment onboarding opens until the intro hands over to it, so the welcome
    /// screen keeps its mark and words back for the hand-off.
    static var isPlaying = false
    /// Whether the intro is about to play as onboarding opens: startup work that can bring up a
    /// system prompt (extensions reading the keychain) waits for the hand-off.
    static var willPlay: Bool {
        shouldPlay && AlborIntroFilmPlayer.filmURL() != nil
    }
    /// The welcome mark's actual AppKit screen rectangle (bottom-left origin).
    static var helloMarkScreenFrame: CGRect?
    private static var panel: NSPanel?
    private static var player: AVAudioPlayer?
    private static var finished = false
    private static var skipMonitor: Any?

    /// Plays over `window` (the onboarding window), then calls `done`.
    @MainActor static func present(over window: NSWindow, done: @escaping () -> Void = {}) {
        guard panel == nil, let screen = window.screen ?? NSScreen.main else {
            isPlaying = false
            NotificationCenter.default.post(name: .alborIntroHandoff, object: nil)
            done()
            return
        }
        finished = false
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !reduce, let film = AlborIntroFilmPlayer.filmURL() {
            AlborIntroFilmPlayer.present(film: film, over: window, screen: screen, done: done)
            return
        }

        let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let start = Date()
        // A rendered film (AlborIntro.mp4) when bundled; otherwise the drawn one.
        // The paper scene (rendered paper layers, moved here) when its layers are bundled; then a
        // rendered film; then the drawn one.
        let film = AlborIntroFilmPlayer.filmURL()
        let root: AnyView
        if let film, reduce {
            root = AnyView(AlborIntroFilm(url: film, start: start, reduceMotion: reduce))
        } else if AlborPaperLayers.available {
            root = AnyView(AlborIntroPaper(start: start, reduceMotion: reduce))
        } else {
            root = AnyView(AlborIntroView(start: start, reduceMotion: reduce))
        }
        let host = NSHostingView(rootView: root)
        host.wantsLayer = true
        host.layer?.masksToBounds = true
        panel.contentView = host
        panel.setFrame(screen.frame, display: true)
        panel.orderFrontRegardless()
        Self.panel = panel

        let previous = NSApp.presentationOptions
        NSApp.presentationOptions = [.hideDock, .hideMenuBar]

        if !reduce, let url = Bundle.main.url(forResource: "AlborIntro", withExtension: "m4a") {
            player = try? AVAudioPlayer(contentsOf: url)
            player?.volume = 0.55
            player?.play()
        }

        let finish = {
            guard !finished else { return }
            finished = true
            if let skipMonitor { NSEvent.removeMonitor(skipMonitor) }
            skipMonitor = nil
            NSApp.presentationOptions = previous
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.45
                panel.animator().alphaValue = 0
                player?.setVolume(0, fadeDuration: 0.45)
            }, completionHandler: {
                panel.orderOut(nil)
                Self.panel = nil
                player?.stop()
                player = nil
                window.makeKeyAndOrderFront(nil)
                AlborIntro.isPlaying = false
                NotificationCenter.default.post(name: .alborIntroHandoff, object: nil)
                done()
            })
        }

        // Albor (owner): no skipping. Clicks and keys are held back while it plays.
        skipMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { _ in nil }

        if reduce {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: finish)
            return
        }

        // The fold: the screen of light shrinks into the onboarding window, corners rounding.
        DispatchQueue.main.asyncAfter(deadline: .now() + foldStart) {
            guard !finished else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = foldLength
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.65, 0, 0.25, 1)
                context.allowsImplicitAnimation = true
                panel.animator().setFrame(window.frame, display: true)
                host.layer?.cornerRadius = 16
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + length - 0.6, execute: finish)
    }
}

#if DEBUG
extension AlborIntro {
    /// Stills of the film at the given seconds, 1280 × 800, into the snapshot folder.
    @MainActor static func renderStills(_ times: [Double]) {
        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
        for t in times {
            let view = AlborIntroPaper(start: Date().addingTimeInterval(-t), reduceMotion: false).frame(width: 1280, height: 800)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            if let cg = renderer.cgImage,
               let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: dir + String(format: "/intro-%.1f.png", t)))
            }
        }
    }
}
#endif

// MARK: - The film

private struct AlborIntroView: View {
    let start: Date
    let reduceMotion: Bool

    var body: some View {
        TimelineView(.animation) { context in
            let t = reduceMotion ? AlborIntro.length : context.date.timeIntervalSince(start)
            GeometryReader { geo in
                scene(t: t, size: geo.size)
            }
        }
        .ignoresSafeArea()
    }

    // Easing helpers.
    private func ramp(_ t: Double, _ a: Double, _ b: Double) -> Double { min(1, max(0, (t - a) / (b - a))) }
    private func ease(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
    private func smooth(_ t: Double, _ a: Double, _ b: Double) -> Double { ease(ramp(t, a, b)) }

    @ViewBuilder
    private func scene(t: Double, size: CGSize) -> some View {
        let w = size.width, h = size.height
        let center = CGPoint(x: w / 2, y: h / 2)
        // The welcome screen's stack sits a little above the window's middle (footer below it).
        let helloY = center.y - 17
        let horizonY = h * 0.62
        let rise = smooth(t, 2.3, 4.8)          // the sun coming up
        let dawn = smooth(t, 2.4, 5.2)          // night to dawn colour
        let settle = smooth(t, 4.9, 6.2)        // horizon and rays fade, light becomes the space colour
        let fold = smooth(t, AlborIntro.foldStart, AlborIntro.foldStart + AlborIntro.foldLength)
        let markGlyph: CGFloat = 96
        let markBox = markGlyph * AlborNewTab.boxPerGlyph
        // Where the mark sits in the welcome screen's stack: the stack's top half.
        let stackHeight = markBox + 8 + 46 + 12 + 18
        let markRestY = helloY - stackHeight / 2 + markBox / 2
        let markStartY = horizonY + markBox * 0.9
        let markY = markStartY + (markRestY - markStartY) * rise
        let condense = smooth(t, 4.7, 5.6)      // the sun becoming the mark

        ZStack {
            // Night.
            LinearGradient(colors: [Color(red: 0.02, green: 0.03, blue: 0.07), Color(red: 0.05, green: 0.07, blue: 0.16)],
                           startPoint: .top, endPoint: .bottom)
            // Dawn: violet above, amber at the horizon.
            LinearGradient(stops: [
                .init(color: Color(red: 0.14, green: 0.09, blue: 0.24), location: 0),
                .init(color: Color(red: 0.45, green: 0.2, blue: 0.32), location: 0.42),
                .init(color: Color(red: 0.96, green: 0.6, blue: 0.32), location: 0.64),
                .init(color: Color(red: 0.36, green: 0.16, blue: 0.12), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            .opacity(dawn * (1 - settle * 0.85))
            // The space colour onboarding opens on (its default first space), warm and dark.
            SpaceChromeBackground(theme: FirstSpaceDraft().theme, accent: .orange, isActive: true, blursBehind: false)
                .environment(\.colorScheme, .dark)
                .overlay(Color.black.opacity(0.28))
                .opacity(settle)

            AlborStars(time: t)
                .opacity((1 - smooth(t, 2.6, 4.4)) * smooth(t, 0, 0.9))

            // Light rays from the sun.
            AngularGradient(gradient: Gradient(colors: [.clear, Color(red: 1, green: 0.85, blue: 0.6).opacity(0.22), .clear,
                                                        .clear, Color(red: 1, green: 0.8, blue: 0.55).opacity(0.16), .clear,
                                                        .clear, Color(red: 1, green: 0.85, blue: 0.6).opacity(0.2), .clear, .clear]),
                            center: .center, angle: .degrees(t * 6))
                .frame(width: max(w, h) * 2.2, height: max(w, h) * 2.2)
                .position(x: center.x, y: markY)
                .blendMode(.screen)
                .opacity(smooth(t, 3.0, 4.6) * (1 - settle) * 0.9)
                .mask(Rectangle().frame(height: horizonY).position(x: center.x, y: horizonY / 2).opacity(1 - settle))

            // The sun: a bright disc with a bloom and haze, hidden below the horizon until it rises.
            AlborSun(diameter: 150, flare: w * 0.9)
                .scaleEffect(1 - 0.45 * condense)
                .opacity(smooth(t, 2.0, 2.6) * (1 - condense))
                .position(x: center.x, y: markY)
                .mask(alignment: .top) {
                    Rectangle().frame(height: settle > 0 ? h : horizonY).frame(maxWidth: .infinity, alignment: .top)
                }

            // The horizon: a line of light drawing outward from the middle.
            Capsule()
                .fill(LinearGradient(colors: [.clear, Color(red: 1, green: 0.8, blue: 0.5), .clear], startPoint: .leading, endPoint: .trailing))
                .frame(width: w * smooth(t, 0.9, 2.3), height: 1.5)
                .shadow(color: Color(red: 1, green: 0.7, blue: 0.4).opacity(0.9), radius: 10)
                .position(x: center.x, y: horizonY)
                .opacity(1 - settle)

            // Once up, the sun condenses into the Dawn mark, with a brief flash of its light.
            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.9), Color(red: 1, green: 0.85, blue: 0.55).opacity(0.4), .clear],
                                     center: .center, startRadius: 0, endRadius: 140))
                .frame(width: 280, height: 280)
                .position(x: center.x, y: markRestY)
                .blendMode(.screen)
                .opacity(sin(.pi * condense) * 0.9)
            AlborMark(glyph: markGlyph)
                .scaleEffect(1.25 - 0.25 * condense)
                .opacity(condense)
                .position(x: center.x, y: markRestY)

            // The wordmark and the line, exactly as the welcome screen shows them.
            VStack(spacing: 0) {
                AlborWordmark(size: 40)
                    .foregroundStyle(.white)
                    .tracking(8 * (1 - smooth(t, 4.7, 5.9)))
                    .opacity(smooth(t, 4.7, 5.7))
                Text("A calm, open-source browser.")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.top, 12)
                    .opacity(smooth(t, 5.3, 6.1))
            }
            .position(x: center.x, y: markRestY + markBox / 2 + 8 + (46 + 12 + 18) / 2)

            FilmGrain(opacity: 0.18 * (1 - fold), overlay: .grain, blend: .normal)
        }
        .frame(width: w, height: h)
    }
}

/// The rising sun: a white-gold core, an orange bloom, a wide haze and a faint lens streak.
private struct AlborSun: View {
    let diameter: CGFloat
    let flare: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Color(red: 1, green: 0.62, blue: 0.3).opacity(0.35), .clear],
                                     center: .center, startRadius: 0, endRadius: diameter * 3))
                .frame(width: diameter * 6, height: diameter * 6)
                .blendMode(.screen)
            Circle()
                .fill(Color(red: 1, green: 0.66, blue: 0.32))
                .frame(width: diameter * 1.5, height: diameter * 1.5)
                .blur(radius: diameter * 0.35)
                .opacity(0.7)
                .blendMode(.screen)
            Capsule()
                .fill(LinearGradient(colors: [.clear, Color(red: 1, green: 0.9, blue: 0.75).opacity(0.5), .clear],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: flare, height: 2)
                .blur(radius: 1.5)
            Circle()
                .fill(RadialGradient(colors: [.white, Color(red: 1, green: 0.95, blue: 0.8), Color(red: 1, green: 0.78, blue: 0.45)],
                                     center: .center, startRadius: 0, endRadius: diameter / 2))
                .frame(width: diameter, height: diameter)
                .shadow(color: Color(red: 1, green: 0.75, blue: 0.4), radius: 18)
        }
    }
}

/// A night sky that twinkles, drawn once per frame in a Canvas.
private struct AlborStars: View {
    let time: Double
    private static let stars: [(CGFloat, CGFloat, CGFloat, Double)] = {
        var generator = SeededRandom(seed: 7)
        return (0..<260).map { _ in
            (CGFloat(generator.next()), CGFloat(generator.next()) * 0.7, CGFloat(0.4 + generator.next() * 1.4), generator.next() * 6.28)
        }
    }()

    var body: some View {
        Canvas { context, size in
            for (x, y, r, phase) in Self.stars {
                let twinkle = 0.45 + 0.55 * (0.5 + 0.5 * sin(time * 2.2 + phase))
                let rect = CGRect(x: x * size.width, y: y * size.height, width: r, height: r)
                context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(twinkle * 0.85)))
            }
        }
    }
}

private struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}


// MARK: - The rendered film

/// The paper film, filling the screen; the real Dawn mark and wordmark fade in over its calm
/// centre at the end, where the welcome screen shows them, and the light turns into the space
/// colour as it folds into the window.
private struct AlborIntroFilm: View {
    let url: URL
    let start: Date
    let reduceMotion: Bool
    @State private var player: AVPlayer?

    private func ramp(_ t: Double, _ a: Double, _ b: Double) -> Double { min(1, max(0, (t - a) / (b - a))) }
    private func ease(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { context in
                let t = reduceMotion ? AlborIntro.length : context.date.timeIntervalSince(start)
                let marks = ease(ramp(t, 5.2, 6.0))
                let words = ease(ramp(t, 5.6, 6.3))
                let settle = ease(ramp(t, AlborIntro.foldStart - 0.2, AlborIntro.foldStart + 0.9))
                let markGlyph: CGFloat = 96
                let markBox = markGlyph * AlborNewTab.boxPerGlyph
                let helloY = geo.size.height / 2 - 17
                let stackHeight = markBox + 8 + 46 + 12 + 18
                let markRestY = helloY - stackHeight / 2 + markBox / 2
                ZStack {
                    AlborFilmLayer(player: player)
                        .opacity(1 - settle)
                    SpaceChromeBackground(theme: FirstSpaceDraft().theme, accent: .orange, isActive: true, blursBehind: false)
                        .environment(\.colorScheme, .dark)
                        .overlay(Color.black.opacity(0.28))
                        .opacity(settle)
                    // A soft shade under the mark so it reads on light paper.
                    RadialGradient(colors: [Color.black.opacity(0.35), .clear], center: .center, startRadius: 0, endRadius: 320)
                        .frame(width: 640, height: 640)
                        .position(x: geo.size.width / 2, y: helloY)
                        .opacity(marks * (1 - settle))
                    AlborMark(glyph: markGlyph)
                        .scaleEffect(1.15 - 0.15 * marks)
                        .opacity(marks)
                        .position(x: geo.size.width / 2, y: markRestY)
                    VStack(spacing: 0) {
                        AlborWordmark(size: 40)
                            .foregroundStyle(.white)
                            .tracking(8 * (1 - words))
                            .opacity(words)
                        Text("A calm, open-source browser.")
                            .font(.system(size: 15))
                            .foregroundStyle(.white.opacity(0.7))
                            .padding(.top, 12)
                            .opacity(ease(ramp(t, 6.0, 6.6)))
                    }
                    .position(x: geo.size.width / 2, y: markRestY + markBox / 2 + 8 + (46 + 12 + 18) / 2)
                }
            }
        }
        .ignoresSafeArea()
        .onAppear {
            let item = AVPlayerItem(url: url)
            let p = AVPlayer(playerItem: item)
            p.isMuted = true          // the soundscape plays separately
            p.play()
            player = p
        }
    }
}

/// An AVPlayerLayer that fills its frame (cropping as needed).
private struct AlborFilmLayer: NSViewRepresentable {
    let player: AVPlayer?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let layer = AVPlayerLayer()
        layer.videoGravity = .resizeAspectFill
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer?.addSublayer(layer)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let layer = view.layer?.sublayers?.first as? AVPlayerLayer else { return }
        layer.frame = view.bounds
        if layer.player !== player { layer.player = player }
    }
}


// MARK: - The paper scene

/// The paper layers: cut-outs of handmade paper, each a transparent image.
enum AlborPaperLayers {
    static let names = ["back", "sky", "clouds-left", "clouds-right", "sun-mark", "hill1", "hill2", "hill3"]
    static let images: [String: NSImage] = {
        var out: [String: NSImage] = [:]
        for name in names {
            if let url = Bundle.main.url(forResource: "intro-\(name)", withExtension: "heic"),
               let image = NSImage(contentsOf: url) { out[name] = image }
        }
        return out
    }()
    static var available: Bool { images.count == names.count }
}

/// The scene comes together, slowly: the dark lifts off the back sheet, the torn sky strips
/// descend, clouds drift in, the hills rise back to front and keep moving like slow waves. Then a
/// large gold paper sun rises from behind them; at its height two pieces fall out of it and what
/// is left is the Dawn mark, which settles to the welcome screen's size and turns into the gold
/// mark as the paper lifts away (hills down, sky up) onto the space colour.
///
/// Colour: the paper is the brand's warm neutrals (light: #F3EFE8 to #FFFDF9; dark: #141210 to
/// #2C2925), stepping lighter toward the viewer so depth reads as tone. The only colour is the
/// brand's gold (#EEB048 / #F2B95A dark), kept for the sun, and its light warms the paper as it
/// rises: far layers first, a gold rim on each torn edge, shadows deepening.
private struct AlborIntroPaper: View {
    let start: Date
    let reduceMotion: Bool
    private let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

    private func ramp(_ t: Double, _ a: Double, _ b: Double) -> Double { min(1, max(0, (t - a) / (b - a))) }
    /// Slow in, slow out: the cinematic default.
    private func glide(_ x: Double) -> Double { x < 0.5 ? 16 * pow(x, 5) : 1 - pow(-2 * x + 2, 5) / 2 }
    private func easeOut(_ x: Double) -> Double { 1 - pow(1 - x, 4) }
    private func easeIn(_ x: Double) -> Double { pow(x, 3) }

    // The palette, per appearance.
    private func hex(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    private var gold: NSColor { dark ? hex(0xF2B95A) : hex(0xEEB048) }
    private struct Tones { let back, sky, cloud, hill1, hill2, hill3, ground: UInt32 }
    private var tones: Tones {
        dark ? Tones(back: 0x141210, sky: 0x221F1C, cloud: 0x3A352F, hill1: 0x24211D, hill2: 0x2C2925, hill3: 0x37332E, ground: 0x0C0B0A)
             : Tones(back: 0xE6DED2, sky: 0xEDE6DB, cloud: 0xFFFDF9, hill1: 0xE9E1D5, hill2: 0xF1EBE2, hill3: 0xFFFDF9, ground: 0xD9D0C3)
    }
    /// A neutral warmed by the sun's light, by `warmth` (0 to 1).
    private func lit(_ v: UInt32, _ warmth: Double) -> Color {
        let base = hex(v)
        let warm = base.blended(withFraction: dark ? 0.55 : 0.32, of: gold) ?? base
        return Color(nsColor: base.blended(withFraction: CGFloat(min(1, max(0, warmth))), of: warm) ?? base)
    }

    /// Backlit paper: as the sun rises behind it, a layer falls toward a warm silhouette, the
    /// nearer the darker (`depth` 0 far to 1 near); far layers keep some of the sun's haze.
    private func backlit(_ v: UInt32, _ light: Double, depth: Double) -> Color {
        let base = hex(v)
        let umber = dark ? hex(0x120C09) : hex(0x2E2119)
        let haze = base.blended(withFraction: 0.45, of: gold) ?? base
        let hazed = base.blended(withFraction: CGFloat(light * (1 - depth) * 0.8), of: haze) ?? base
        return Color(nsColor: hazed.blended(withFraction: CGFloat(light * (0.35 + 0.6 * depth)), of: umber) ?? hazed)
    }

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { context in
                let t = reduceMotion ? AlborIntro.length : context.date.timeIntervalSince(start)
                scene(t: t, size: geo.size)
            }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func scene(t: Double, size: CGSize) -> some View {
        let w = size.width, h = size.height
        let scale = max(w / 2560, h / 1440)
        let cw = 2560 * scale, ch = 1440 * scale
        let imgs = AlborPaperLayers.images
        let tn = tones

        // Where the welcome screen's mark sits.
        let markGlyph: CGFloat = 96
        let markBox = markGlyph * AlborNewTab.boxPerGlyph
        let helloY = h / 2 - 17
        let stackHeight = markBox + 8 + 46 + 12 + 18
        let markRestY = helloY - stackHeight / 2 + markBox / 2

        // The story, in seconds.
        // Each layer flies in from behind the camera and lands on the stack (fast, then settling).
        let dawnLight = glide(ramp(t, 0.0, 2.4))           // the dark lifts off the back sheet
        let backIn = easeOut(ramp(t, 0.0, 2.2))
        let sky = easeOut(ramp(t, 0.6, 3.0))
        let cloudL = easeOut(ramp(t, 1.6, 3.8))
        let cloudR = easeOut(ramp(t, 2.1, 4.3))
        let hill1 = easeOut(ramp(t, 2.6, 4.8))
        let hill2 = easeOut(ramp(t, 3.3, 5.5))
        let hill3 = easeOut(ramp(t, 4.0, 6.2))
        // The sun is the Dawn mark from the start: it rises from behind the hills very slowly.
        let rise = glide(ramp(t, 5.0, 12.0))                // seven seconds up
        let settle = glide(ramp(t, 11.8, 13.0))             // it settles to the welcome screen's size
        let goldIn = glide(ramp(t, 12.4, 13.0))             // paper to the crisp gold mark
        let lift = glide(ramp(t, 12.2, 13.6))               // the paper lifts away
        let words = easeOut(ramp(t, 12.7, 13.5))
        let sunLight = glide(ramp(t, 5.2, 12.2))            // its light grows as it rises
        // The camera tracks backward through the diorama: it starts close and pulls back, each
        // layer moving by its depth; it arrives before the paper sun hands over to the gold mark.
        // The camera tracks back a long way, steadily: it starts deep in the scene (the hills
        // still behind it) and comes to rest exactly as the mark lands. `track` is how far it still
        // has to go, in scene units; it eases out so it slows to a stop.
        let track = 4.2 * pow(1 - ramp(t, 0, 12.4), 2.2)
        let dolly = 0.0
        let drift = CGSize.zero
        let roll = 0.0
        let camera = 1.0
        let pan = 0.0

        // The sun: large while it rises, then the size of the welcome screen's mark.
        let sunBig = markBox * 2.3
        let sunSize = sunBig + (markBox - sunBig) * settle
        // Rises straight up the middle to where the mark rests, then only settles in size.
        let sunY = (h * 0.86) + (markRestY - h * 0.86) * rise
        let waveTime = Float(t)
        // The scene's box is the filled 16:9 canvas, larger than the window: window points inside
        // it are shifted by half the difference.
        let ox = (max(cw, w) - w) / 2, oy = (max(ch, h) - h) / 2

        ZStack {
            Color(nsColor: hex(tn.ground))

            ZStack {
                layer(imgs["back"], cw, ch).colorMultiply(lit(tn.back, sunLight * 0.9))
                    .modifier(PaperDepth(z: 9, track: track, vanish: CGPoint(x: (w + 2 * ox) / 2, y: (h + 2 * oy) * 0.56), size: CGSize(width: cw, height: ch)))
                // The sun's light on the back sheet.
                RadialGradient(colors: [Color(nsColor: gold).opacity(dark ? 0.55 : 0.4), .clear],
                               center: .center, startRadius: 0, endRadius: max(w, h) * (0.35 + 0.25 * sunLight))
                    .frame(width: max(w, h) * 1.4, height: max(w, h) * 1.4)
                    .position(x: w / 2 + ox, y: sunY + oy)
                    .blendMode(.screen)
                    .opacity(sunLight * (1 - lift))

                paper(imgs["sky"], cw, ch, tone: tn.sky, warmth: sunLight * 0.8, rim: 0)
                    .offset(y: -ch * 0.18 - ch * 0.7 * lift)
                    .modifier(PaperDepth(z: 7, track: track, vanish: CGPoint(x: (w + 2 * ox) / 2, y: (h + 2 * oy) * 0.56), size: CGSize(width: cw, height: ch)))

                paper(imgs["clouds-left"], cw / 2, ch, tone: tn.cloud, warmth: sunLight, rim: sunLight * 0.85,
                      color: backlit(tn.cloud, sunLight * 0.7, depth: 0.3))
                    .offset(x: -cw / 4 - cw * 0.4 * lift + sin(t * 0.25) * 10, y: -ch * 0.02 - ch * 0.3 * lift)
                    .modifier(PaperDepth(z: 5.5, track: track, vanish: CGPoint(x: (w + 2 * ox) / 2, y: (h + 2 * oy) * 0.56), size: CGSize(width: cw, height: ch)))
                paper(imgs["clouds-right"], cw / 2, ch, tone: tn.cloud, warmth: sunLight, rim: sunLight * 0.85,
                      color: backlit(tn.cloud, sunLight * 0.7, depth: 0.3))
                    .offset(x: cw / 4 + cw * 0.4 * lift + sin(t * 0.22 + 1) * 10, y: -ch * 0.04 - ch * 0.3 * lift)
                    .modifier(PaperDepth(z: 5.5, track: track, vanish: CGPoint(x: (w + 2 * ox) / 2, y: (h + 2 * oy) * 0.56), size: CGSize(width: cw, height: ch)))

                // Hidden until the hills are in front of it; then it rises from behind them.
                sun(imgs, size: sunSize, w: w + 2 * ox, y: sunY + oy, light: sunLight)
                    .opacity((1 - goldIn) * ramp(t, 4.6, 5.2))
                    .modifier(PaperDepth(z: 6.5, track: track, vanish: CGPoint(x: (w + 2 * ox) / 2, y: (h + 2 * oy) * 0.56), size: CGSize(width: cw, height: ch)))

                paper(imgs["hill1"], cw, ch, tone: tn.hill1, warmth: sunLight * 0.9, rim: sunLight,
                      color: backlit(tn.hill1, sunLight, depth: 0.25))
                    .distortionEffect(ShaderLibrary.alborPaperWave(.float(waveTime), .float(7), .float(Float(cw * 0.55)), .float(0.55), .float(0.3)),
                                      maxSampleOffset: CGSize(width: 0, height: 10))
                    .offset(y: ch * 0.14 + ch * 0.8 * lift)
                    .modifier(PaperDepth(z: 3.6, track: track, vanish: CGPoint(x: (w + 2 * ox) / 2, y: (h + 2 * oy) * 0.56), size: CGSize(width: cw, height: ch)))
                paper(imgs["hill2"], cw, ch, tone: tn.hill2, warmth: sunLight * 0.75, rim: sunLight * 0.85,
                      color: backlit(tn.hill2, sunLight, depth: 0.6))
                    .distortionEffect(ShaderLibrary.alborPaperWave(.float(waveTime), .float(9), .float(Float(cw * 0.48)), .float(0.48), .float(1.9)),
                                      maxSampleOffset: CGSize(width: 0, height: 13))
                    .offset(y: ch * 0.165 + ch * 0.8 * lift)
                    .modifier(PaperDepth(z: 2.6, track: track, vanish: CGPoint(x: (w + 2 * ox) / 2, y: (h + 2 * oy) * 0.56), size: CGSize(width: cw, height: ch)))
                paper(imgs["hill3"], cw, ch, tone: tn.hill3, warmth: sunLight * 0.6, rim: sunLight * 0.7,
                      color: backlit(tn.hill3, sunLight, depth: 1))
                    .distortionEffect(ShaderLibrary.alborPaperWave(.float(waveTime), .float(11), .float(Float(cw * 0.62)), .float(0.4), .float(3.7)),
                                      maxSampleOffset: CGSize(width: 0, height: 16))
                    .offset(y: ch * 0.19 + ch * 0.8 * lift)
                    .modifier(PaperDepth(z: 1.8, track: track, vanish: CGPoint(x: (w + 2 * ox) / 2, y: (h + 2 * oy) * 0.56), size: CGSize(width: cw, height: ch)))

                // Night: a dark veil that lifts with the dawn, and a vignette that stays.
                Color.black.opacity((dark ? 0.75 : 0.35) * (1 - dawnLight) + (dark ? 0.25 : 0.06) * (1 - sunLight))
                RadialGradient(colors: [.clear, .black.opacity(dark ? 0.55 : 0.18)], center: .center,
                               startRadius: min(w, h) * 0.35, endRadius: max(w, h) * 0.8)
            }
            .scaleEffect(camera)
            .rotationEffect(.degrees(roll))
            .offset(drift)
            .overlay {
                AlborLensOptics(sun: CGPoint(x: w / 2 + ox, y: sunY + oy), size: CGSize(width: w + 2 * ox, height: h + 2 * oy),
                                light: sunLight * (1 - lift),
                                gold: Color(nsColor: gold), time: t)
                    .allowsHitTesting(false)
            }
            .offset(x: pan)
            .frame(width: w, height: h)
            .clipped()

            // What the paper lifts off: the space colour onboarding opens on.
            SpaceChromeBackground(theme: FirstSpaceDraft().theme, accent: .orange, isActive: true, blursBehind: false)
                .environment(\.colorScheme, .dark)
                .overlay(Color.black.opacity(0.28))
                .opacity(lift)
                .mask {
                    // Revealed from the middle outward as the layers part.
                    Rectangle().frame(height: h * lift * 1.2)
                }

            // The paper Dawn mark becomes the gold mark, with a soft bloom of light.
            Circle()
                .fill(RadialGradient(colors: [Color(nsColor: gold).opacity(0.75), .clear],
                                     center: .center, startRadius: 0, endRadius: markBox * 1.4))
                .frame(width: markBox * 2.8, height: markBox * 2.8)
                .position(x: w / 2, y: markRestY)
                .blendMode(.screen)
                .opacity(sin(.pi * goldIn) * 0.85)
            AlborMark(glyph: markGlyph)
                .position(x: w / 2, y: markRestY)
                .opacity(goldIn)
            VStack(spacing: 0) {
                AlborWordmark(size: 40)
                    .foregroundStyle(.white)
                    .tracking(10 * (1 - words))
                    .opacity(words)
                Text("A calm, open-source browser.")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.top, 12)
                    .opacity(easeOut(ramp(t, 10.3, 11.0)))
            }
            .position(x: w / 2, y: markRestY + markBox / 2 + 8 + (46 + 12 + 18) / 2)
        }
        .frame(width: w, height: h)
    }

    /// A paper layer: tinted, warmed by the sun, a gold rim of light along its top edge, and a
    /// soft shadow on what's behind it.
    private func paper(_ image: NSImage?, _ width: CGFloat, _ height: CGFloat, tone: UInt32, warmth: Double, rim: Double,
                       color: Color? = nil) -> some View {
        ZStack {
            // The backlight halo: the same paper in bright gold, a little higher, glowing over the edge.
            layer(image, width, height)
                .colorMultiply(Color(nsColor: gold.blended(withFraction: 0.35, of: .white) ?? gold))
                .offset(y: -3)
                .blur(radius: 2.5)
                .opacity(rim)
            layer(image, width, height)
                .colorMultiply(Color(nsColor: gold.blended(withFraction: 0.2, of: .white) ?? gold))
                .offset(y: -1.2)
                .opacity(rim * 0.9)
            layer(image, width, height)
                .colorMultiply(color ?? lit(tone, warmth))
        }
        .compositingGroup()
        .shadow(color: .black.opacity(dark ? 0.6 : 0.2), radius: 22, y: 10)
    }

    /// The sun: the Dawn mark cut from gold paper, glowing more as it rises.
    private func sun(_ imgs: [String: NSImage], size: CGFloat, w: CGFloat, y: CGFloat, light: Double) -> some View {
        let goldTint = Color(nsColor: gold)
        return Group {
            if let mark = imgs["sun-mark"] {
                // An overexposed light source: a white-hot core over the gold paper.
                ZStack {
                    Image(nsImage: mark).resizable().interpolation(.high).colorMultiply(goldTint)
                    Image(nsImage: mark).resizable().interpolation(.high)
                        .colorMultiply(Color(nsColor: gold.blended(withFraction: 0.75, of: .white) ?? gold))
                        .blur(radius: 3)
                        .opacity(0.25 + 0.6 * light)
                        .blendMode(.screen)
                }
            }
        }
        .frame(width: size, height: size)
        .shadow(color: goldTint.opacity(0.25 + 0.55 * light), radius: 30 + 40 * light)
        .shadow(color: .black.opacity(dark ? 0.5 : 0.2), radius: 14, y: 8)
        .position(x: w / 2, y: y)
    }

    private func layer(_ image: NSImage?, _ width: CGFloat, _ height: CGFloat) -> some View {
        Group {
            if let image { Image(nsImage: image).resizable().interpolation(.high) } else { Color.clear }
        }
        .frame(width: width, height: height)
    }
}


/// The camera's response to the sun: soft light rays, an anamorphic streak through the sun, and
/// coloured lens ghosts along the line from the sun through the middle of the frame. All screen-
/// blended, so they only ever add light, as real flares do.
private struct AlborLensOptics: View {
    let sun: CGPoint
    let size: CGSize
    let light: Double
    let gold: Color
    let time: Double

    var body: some View {
        let w = size.width, h = size.height
        let center = CGPoint(x: w / 2, y: h / 2)
        let axis = CGPoint(x: center.x - sun.x, y: center.y - sun.y)
        let ghosts: [(Double, CGFloat, Color, Double)] = [
            (0.55, 46, Color(red: 0.55, green: 0.85, blue: 0.8), 0.10),
            (0.9, 18, gold, 0.16),
            (1.25, 90, Color(red: 0.95, green: 0.6, blue: 0.45), 0.07),
            (1.6, 30, Color(red: 0.6, green: 0.7, blue: 1.0), 0.09),
            (1.95, 140, Color(red: 0.98, green: 0.82, blue: 0.5), 0.05),
        ]
        ZStack {
            // Light rays, slowly turning.
            AngularGradient(gradient: Gradient(colors: [.clear, gold.opacity(0.18), .clear, .clear, gold.opacity(0.12), .clear,
                                                        .clear, gold.opacity(0.15), .clear, .clear, gold.opacity(0.1), .clear]),
                            center: .center, angle: .degrees(time * 2.5))
                .frame(width: max(w, h) * 2.4, height: max(w, h) * 2.4)
                .position(sun)
                .blur(radius: 18)
                .opacity(light * 0.9)
            // Bloom around the sun.
            RadialGradient(colors: [Color.white.opacity(0.55), gold.opacity(0.35), .clear], center: .center,
                           startRadius: 0, endRadius: 260)
                .frame(width: 520, height: 520)
                .position(sun)
                .opacity(light)
            // The anamorphic streak.
            Capsule()
                .fill(LinearGradient(colors: [.clear, Color(red: 0.75, green: 0.85, blue: 1).opacity(0.35), gold.opacity(0.6),
                                              Color(red: 0.75, green: 0.85, blue: 1).opacity(0.35), .clear],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: w * 1.1, height: 3)
                .blur(radius: 2)
                .position(sun)
                .opacity(light * 0.8)
            // Ghosts.
            ForEach(ghosts.indices, id: \.self) { i in
                let g = ghosts[i]
                Circle()
                    .fill(RadialGradient(colors: [g.2.opacity(0.0), g.2.opacity(1), g.2.opacity(0.0)], center: .center,
                                         startRadius: 0, endRadius: g.1))
                    .overlay(Circle().strokeBorder(g.2.opacity(0.6), lineWidth: 1.2).blur(radius: 1))
                    .frame(width: g.1 * 2, height: g.1 * 2)
                    .position(x: sun.x + axis.x * g.0, y: sun.y + axis.y * g.0)
                    .opacity(light * g.3 * 2.2)
            }
            FilmGrain(opacity: 0.14, overlay: .grain, blend: .normal)
        }
        .blendMode(.screen)
        .frame(width: w, height: h)
    }
}


/// A paper layer's place in depth, under a camera tracking backward. The layer sits `z` from the
/// camera's final place; the camera is still `track` in front of that. Its scale is the true
/// perspective ratio, about the horizon's vanishing point, so near layers sweep past large and far
/// ones barely move. A layer still behind the camera isn't drawn; one just in front of the lens is
/// out of focus.
private struct PaperDepth: ViewModifier {
    let z: Double
    let track: Double
    let vanish: CGPoint
    let size: CGSize

    func body(content: Content) -> some View {
        let distance = z - track
        let visible = distance > 0.2
        let scale = visible ? z / distance : 1
        let anchor = UnitPoint(x: vanish.x / max(size.width, 1), y: vanish.y / max(size.height, 1))
        content
            .blur(radius: max(0, 1.1 - distance) * 26)
            .opacity(visible ? min(1, max(0, (distance - 0.2) / 0.35)) : 0)
            .scaleEffect(min(scale, 12), anchor: anchor)
    }
}
