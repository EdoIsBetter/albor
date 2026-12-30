// Licensed under GPL-3.0. See LICENSE.
//
//  AlborCoachEnding.swift
//  Albor
//
//  How a tutorial ends (owner, 28 Dec 2026): the card blurs and draws in to a tick, the tick beats once, and from
//  that beat the dawn goes round the window's edges and is gone.
//

import SwiftUI
import NookDesign

enum AlborCoachEnding {
    /// The circle the card becomes.
    static let circle: CGFloat = 76
    static let morph = Animation.timingCurve(0.5, 0, 0.12, 1, duration: 0.46)
    /// Seconds from the press: the tick's beat, when it leaves, and when all is gone.
    static let beat = 0.5, leaves = 1.35, whole = 1.9
}

/// The tick, sharpening out of the blur the card's words went into, and drawn as it does.
struct AlborCoachTick: View {
    let leaves: Bool
    @State private var here = false
    @State private var drawn = 0.0

    private var still: Bool { NookDesign.Motion.isReduced }

    var body: some View {
        AlborTickShape()
            .trim(from: 0, to: drawn)
            .stroke(.primary, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
            .frame(width: 34, height: 34)
            .blur(radius: still ? 0 : leaves ? 6 : here ? 0 : 10)
            .scaleEffect(still || here ? 1 : 0.5)
            .opacity(here && !leaves ? 1 : 0)
            .onAppear {
                guard !still else { drawn = 1; withAnimation(.easeOut(duration: 0.2)) { here = true }; return }
                withAnimation(.easeOut(duration: 0.3).delay(0.11)) { here = true }
                withAnimation(.easeOut(duration: 0.34).delay(0.17)) { drawn = 1 }
            }
            .accessibilityHidden(true)   // "All done" is announced
    }
}

private struct AlborTickShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX + rect.width * 5 / 24, y: rect.minY + rect.height * 12.5 / 24))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * 9.5 / 24, y: rect.minY + rect.height * 17 / 24))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * 19 / 24, y: rect.minY + rect.height * 7.5 / 24))
        }
    }
}

/// The dawn along the window's edges: nearest the tick first, then on round the window.
struct AlborEdgeDawn: View {
    let size: CGSize
    let start: CGPoint
    @State private var way = 0.0

    var body: some View {
        AlborEdgeDawnFrame(size: size, start: start, still: NookDesign.Motion.isReduced, way: way)
            .onAppear {
                withAnimation(.linear(duration: AlborCoachEnding.whole - AlborCoachEnding.beat).delay(AlborCoachEnding.beat)) { way = 1 }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct AlborEdgeDawnFrame: View, Animatable {
    let size: CGSize
    let start: CGPoint
    let still: Bool
    var way: Double
    @Environment(\.colorScheme) private var scheme

    var animatableData: Double { get { way } set { way = newValue } }

    /// How far the light reaches in.
    private static let deep: CGFloat = 96

    var body: some View {
        let dawn = AlborAILight.dawn.glow(scheme), way = min(max(way, 0), 1)
        // Up quickly, down slowly.
        let strength = way <= 0 || way >= 1 ? 0 : (scheme == .dark ? 0.46 : 0.5) * (way < 0.3 ? smooth(way / 0.3) : 1 - smooth((way - 0.3) / 0.7))
        // One turn of the dawn, gold to violet and back: more than one is a rainbow.
        return Rectangle()
            .fill(.angularGradient(Gradient(colors: [dawn[0], dawn[1], dawn[2], dawn[1], dawn[0]]).colorSpace(.perceptual), center: .center,
                                   startAngle: .degrees(-70 + (still ? 20 : 40 * way)), endAngle: .degrees(290 + (still ? 20 : 40 * way))))
            .overlay { Image(nsImage: AlborDawnBackdrop.paper).resizable(resizingMode: .tile).opacity(0.09) }   // no step ever shows
            .mask { edges }
            .mask { reveal }
            .opacity(strength)
            .frame(width: size.width, height: size.height)
    }

    private var edges: some View {
        ZStack {
            HStack(spacing: 0) { fade(.leading, .trailing).frame(width: Self.deep); Spacer(minLength: 0); fade(.trailing, .leading).frame(width: Self.deep) }
            VStack(spacing: 0) { fade(.top, .bottom).frame(height: Self.deep); Spacer(minLength: 0); fade(.bottom, .top).frame(height: Self.deep) }
        }
    }

    /// Falls off as light does, all the way to nothing.
    private func fade(_ from: UnitPoint, _ to: UnitPoint) -> LinearGradient {
        LinearGradient(stops: (0...12).map { i in
            let x = Double(i) / 12
            return Gradient.Stop(color: .black.opacity((exp(-4.2 * x) - exp(-4.2)) / (1 - exp(-4.2))), location: x)
        }, startPoint: from, endPoint: to)
    }

    @ViewBuilder private var reveal: some View {
        if still {
            Rectangle()
        } else {
            // From the tick to the corner furthest from it, with a wide soft front.
            let far = hypot(max(start.x, size.width - start.x), max(start.y, size.height - start.y)), front = far * 0.4
            let reach = smooth(min(way / 0.62, 1)) * (far + front)
            RadialGradient(stops: [.init(color: .black, location: 0), .init(color: .clear, location: 1)],
                           center: UnitPoint(x: start.x / size.width, y: start.y / size.height),
                           startRadius: max(reach - front, 0), endRadius: max(reach, 1))
        }
    }

    private func smooth(_ t: Double) -> Double { t * t * (3 - 2 * t) }
}
