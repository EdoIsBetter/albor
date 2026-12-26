// Licensed under GPL-3.0. See LICENSE.
//
//  AlborFirstLook.swift
//  Albor
//
//  The look of the first screens (owner, 26 Dec 2026): a soft dawn on fine paper with one of the
//  website's clouds for the welcome, then only a pale wash of it, so the questions stay calm.
//  The pictures are in App/Albor/Dawn. The screens are light in dark mode too: it is always dawn.
//

import NookDesign
import NookUI
import SwiftUI

enum AlborFirst {
    static let ink = Color(red: 30 / 255, green: 40 / 255, blue: 56 / 255)
    static let soft = Color(red: 43 / 255, green: 54 / 255, blue: 72 / 255)
    static let action = Color(red: 51 / 255, green: 101 / 255, blue: 156 / 255)
}

struct AlborDawnBackdrop: View {
    /// Every screen after the welcome.
    var quiet: Bool
    @Environment(\.scenePhase) private var scenePhase
    /// The Mac's Reduce transparency.
    @Environment(\.accessibilityReduceTransparency) private var solid

    private static func picture(_ name: String, _ type: String) -> NSImage {
        Bundle.main.url(forResource: name, withExtension: type).flatMap(NSImage.init(contentsOf:)) ?? NSImage()
    }
    static let sky = picture("AlborDawnSky", "jpg")
    static let cloud = picture("AlborDawnCloud", "webp")
    static let paper: NSImage = {
        let image = picture("AlborDawnPaper", "png")
        image.size = NSSize(width: 384, height: 384)   // 768 px: one paper pixel to one Retina pixel
        return image
    }()

    var body: some View {
        ZStack {
            // Frosted glass from the first screen on (owner, 26 Dec 2026): Albor's own frost, light, with the
            // dawn as a coat over it. The picture stays whole, so the paper only ever mixes with the sky.
            if !solid { AlborFrost(isDark: false) }
            GeometryReader { geo in
                ZStack {
                    Color(red: 244 / 255, green: 239 / 255, blue: 232 / 255)
                    Image(nsImage: Self.sky).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .opacity(quiet ? 0.3 : 1)
                    clouds(in: geo.size).opacity(quiet ? 0 : 0.8)
                    Image(nsImage: Self.paper).resizable(resizingMode: .tile)
                        .blendMode(.softLight)
                        .opacity(quiet ? 0.45 : 0.8)
                }
                .compositingGroup()
                .clipped()
            }
            .opacity(solid ? 1 : quiet ? 0.5 : 0.7)
        }
        .animation(NookDesign.Motion.isReduced ? nil : .easeInOut(duration: 1.1), value: quiet)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// The website's strip: it repeats, and one lap takes seven minutes.
    private func clouds(in size: CGSize) -> some View {
        let width = max(size.width, size.height * 1.6), scene = width * 0.625
        return TimelineView(.animation(minimumInterval: 1 / 12,
                                       paused: quiet || NookDesign.Motion.isReduced || scenePhase == .background)) { time in
            let lap = NookDesign.Motion.isReduced ? 0
                : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 420) / 420
            HStack(spacing: 0) {
                ForEach(0..<2, id: \.self) { _ in
                    Image(nsImage: Self.cloud).resizable().frame(width: width, height: scene * 0.3)
                }
            }
            .offset(x: (lap - 1) * width + (size.width - width) / 2, y: size.height - scene * 0.96)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
    }
}

/// The first screens' buttons: the main one filled, the other a faint fill. 46 tall, radius 14.
struct AlborFirstButtonStyle: ButtonStyle {
    var main = true
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(main ? .white : AlborFirst.ink)
            .padding(.horizontal, main ? 24 : 20)
            .frame(minHeight: 46)
            .background(main ? AlborFirst.action.opacity(hovering ? 0.92 : 1) : AlborFirst.ink.opacity(hovering ? 0.13 : 0.08),
                        in: NookDesign.Radius.shape(NookDesign.Radius.control))
            .contentShape(NookDesign.Radius.shape(NookDesign.Radius.control))
            .scaleEffect(configuration.isPressed && !NookDesign.Motion.isReduced ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .onHover { hovering = $0 }
    }
}

/// A first screen's heading, line and what follows, centred.
struct AlborFirstPage<Content: View>: View {
    var icon: NSImage?
    let title: String
    var line: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            if let icon {
                Image(nsImage: icon).resizable().frame(width: 88, height: 88).padding(.bottom, 20)
                    .accessibilityHidden(true)
                    .alborArrives(0)
            }
            Text(title)
                .font(.system(size: 40, weight: .semibold)).tracking(-0.8)
                .foregroundStyle(AlborFirst.ink)
                .accessibilityAddTraits(.isHeader)
                .alborArrives(1)
            if let line {
                Text(line)
                    .font(.system(size: 17)).foregroundStyle(AlborFirst.soft)
                    .frame(maxWidth: 560)
                    .padding(.top, 10)
                    .alborArrives(2)
            }
            content.padding(.top, 32).alborArrives(3)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// What setup lets you pick, on clear Liquid Glass (owner, 26 Dec 2026: the milky kind was too thick); buttons stay
/// solid. `light` scatters through its face. Clear glass still whitens what is under it, so `glass` says how much of
/// it there is: a little keeps the rim and lets the dawn through. Without glass
/// (an older macOS, or turned off in Settings) it is the flat fill `plain`.
struct AlborFirstGlass<S: Shape, Light: View>: ViewModifier {
    let glass: Double
    let plain: Double
    let shape: S
    @ViewBuilder var light: Light
    @AppStorage(AlborGlass.onKey) private var on = true

    func body(content: Content) -> some View {
        if #available(macOS 26, *), on {
            content.background {
                ZStack {
                    Color.clear.alborGlass(.clear, role: .control, in: shape).opacity(glass)
                    Color.clear.overlay { light }.clipShape(shape)
                }
                .allowsHitTesting(false).accessibilityHidden(true)
            }
        } else {
            content.background(.white.opacity(plain), in: shape)
        }
    }
}

/// The picked browser's own colours, scattered once and faintly through its tile. The others stay clear: colour on
/// every tile looked gimmicky (owner, 26 Dec 2026).
struct AlborIconLight: View {
    let icon: NSImage?
    let size: CGFloat
    let lit: Bool

    var body: some View {
        if let icon {
            Image(nsImage: icon).resizable().frame(width: size, height: size)
                .scaleEffect(2).blur(radius: size * 0.5)
                .opacity(lit ? 0.26 : 0)
                .offset(y: -size * 0.12)   // the icon sits above the name
        }
    }
}

/// Numbered steps in soft rows.
struct AlborFirstSteps: View {
    let steps: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                HStack(spacing: 12) {
                    Text("\(i + 1)")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 28, height: 28)
                        .background(.white.opacity(0.7), in: Circle())
                    Text(step).font(.system(size: 15)).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(AlborFirst.ink)
                .padding(.vertical, 12).padding(.leading, 12).padding(.trailing, 18)
                .background(.white.opacity(0.5), in: NookDesign.Radius.shape(NookDesign.Radius.xl))
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: 480)
    }
}

/// Things crossing from the old browser to Albor. Core Animation runs it, so it keeps moving while
/// the import holds the main thread.
struct AlborCrossing: View {
    let from: NSImage?

    var body: some View {
        HStack(spacing: 18) {
            if let from {
                Image(nsImage: from).resizable().frame(width: 88, height: 88)
            } else {    // no icon to be had: never a hole
                AlborIcon(.globe, size: 32).foregroundStyle(AlborFirst.ink)
                    .frame(width: 72, height: 72)
                    .background(.white.opacity(0.6), in: NookDesign.Radius.shape(16))
                    .frame(width: 88, height: 88)
            }
            Trail().frame(width: 104, height: 24)
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 88, height: 88)
        }
        .accessibilityHidden(true)
    }

    private struct Trail: NSViewRepresentable {
        func makeNSView(context: Context) -> NSView {
            let view = NSView(frame: CGRect(x: 0, y: 0, width: 104, height: 24))
            view.wantsLayer = true
            let colours = [NSColor(srgbRed: 0.20, green: 0.40, blue: 0.61, alpha: 1), NSColor(srgbRed: 0.85, green: 0.62, blue: 0.28, alpha: 1),
                           NSColor(srgbRed: 0.72, green: 0.48, blue: 0.66, alpha: 1)]
            let still = NookDesign.Motion.isReduced
            for i in 0..<4 {
                let tile = CALayer()
                tile.bounds = CGRect(x: 0, y: 0, width: 12, height: 12)
                tile.cornerRadius = 4
                tile.cornerCurve = .continuous
                tile.backgroundColor = colours[i % 3].cgColor
                tile.position = CGPoint(x: 16 + CGFloat(i) * 24, y: 12)
                view.layer?.addSublayer(tile)
                if still { continue }
                let x = CAKeyframeAnimation(keyPath: "position.x")
                x.values = [0, 104]
                x.timingFunctions = [CAMediaTimingFunction(controlPoints: 0.45, 0.05, 0.4, 1)]
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = [0, 1, 1, 0]
                fade.keyTimes = [0, 0.2, 0.75, 1]
                let size = CAKeyframeAnimation(keyPath: "transform.scale")
                size.values = [0.4, 1, 1, 0.4]
                size.keyTimes = [0, 0.25, 0.75, 1]
                let group = CAAnimationGroup()
                group.animations = [x, fade, size]
                group.duration = 1.8
                group.repeatCount = .infinity
                group.beginTime = CACurrentMediaTime() + Double(i) * 0.45
                group.fillMode = .backwards
                group.isRemovedOnCompletion = false
                tile.add(group, forKey: "cross")
            }
            return view
        }
        func updateNSView(_ view: NSView, context: Context) {}
    }
}
