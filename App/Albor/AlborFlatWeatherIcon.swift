// Licensed under GPL-3.0. See LICENSE.
//
//  AlborFlatWeatherIcon.swift
//  Albor
//
//  The flat weather set (owner, 24 Dec 2026: "Glow", docs/albor/sketches/weather-flat-options.png):
//  every kind is drawn around the layout sketch's own cloud (newtab-layout.html), in soft gradients,
//  with the sun or moon shining through it. The colours are the weather's own, never the space's.
//  A pale cloud is dry; a grey one means rain. What falls sits close under the cloud (about 1 unit
//  of the 24). The new tab page's weather and the top bar's rain chip both use it.
//

import SwiftUI

struct AlborFlatWeatherIcon: View {
    let kind: AlborWeatherKind
    var size: CGFloat = 34
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { ctx, _ in
            ctx.scaleBy(x: size / 24, y: size / 24)
            AlborFlatWeatherDrawing(kind: kind, dark: scheme == .dark).draw(in: &ctx)
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel(kind.name)
    }
}

/// One icon in a 24 box.
private struct AlborFlatWeatherDrawing {
    let kind: AlborWeatherKind
    let dark: Bool

    // MARK: Colours

    private func shade(_ top: UInt32, _ bottom: UInt32, from y0: CGFloat, to y1: CGFloat) -> GraphicsContext.Shading {
        func color(_ hex: UInt32) -> Color {
            Color(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
        }
        return .linearGradient(Gradient(colors: [color(top), color(bottom)]), startPoint: CGPoint(x: 0, y: y0), endPoint: CGPoint(x: 0, y: y1))
    }

    private var cloudShade: GraphicsContext.Shading {
        if kind == .rain || kind == .storm {
            return dark ? shade(0xA9B3C1, 0x6B7686, from: 2, to: 20) : shade(0x9AA6B6, 0x66717F, from: 2, to: 20)
        }
        return dark ? shade(0xFFFFFF, 0xC4D0DF, from: 3, to: 20) : shade(0xE6EEF7, 0xAFC0D4, from: 3, to: 20)
    }
    private var moonShade: GraphicsContext.Shading {
        dark ? shade(0xFFF0CB, 0xEFC67C, from: 2, to: 20) : shade(0xF7CF80, 0xDB9F45, from: 2, to: 20)
    }

    // MARK: Draw

    func draw(in ctx: inout GraphicsContext) {
        switch kind {
        case .sun:
            ctx.fill(Self.disc(12, 12, 6.1), with: shade(0xFFD15C, 0xF2873F, from: 5.9, to: 18.1))
            let rays = (0..<8).reduce(Path()) { path, i in
                let a = CGFloat(i) * .pi / 4
                return path.union(Self.line(12 + 8.1 * cos(a), 12 + 8.1 * sin(a), 12 + 9.2 * cos(a), 12 + 9.2 * sin(a), width: 1.9))
            }
            ctx.fill(rays, with: shade(0xFFD15C, 0xF2873F, from: 2, to: 22))
        case .moon:
            ctx.fill(Self.moon(11.4, 12.6, 9), with: moonShade)
        case .cloudy:
            ctx.fill(Self.cloud(), with: cloudShade)
        case .partly:
            shining(Self.disc(15.4, 8.8, 6), shade(0xFFD15C, 0xF2873F, from: 2, to: 20), in: &ctx)
        case .nightcloud:
            shining(Self.moon(16, 8, 6.4), moonShade, in: &ctx)
        case .rain:
            ctx.fill(Self.raised, with: cloudShade)
            let drops = [8.9, 12.6, 16.3].reduce(Path()) { $0.union(Self.line($1, 17.6, $1 - 0.95, 20.3, width: 1.9)) }
            ctx.fill(drops, with: shade(0x7CC4FA, 0x2F84E6, from: 16, to: 22))
        case .snow:
            ctx.fill(Self.raised, with: cloudShade)
            let flakes = Self.disc(8.3, 18.1, 1.4).union(Self.disc(12, 20, 1.4)).union(Self.disc(15.7, 18.1, 1.4))
            ctx.fill(flakes, with: dark ? shade(0xFFFFFF, 0xA9DBFF, from: 16.5, to: 21.5) : shade(0xA9DBFF, 0x5FB2F2, from: 16.5, to: 21.5))
        case .storm:
            ctx.fill(Self.raised, with: cloudShade)
            ctx.fill(Self.bolt, with: shade(0xFFD968, 0xF59A35, from: 10, to: 22))
        case .fog:
            ctx.fill(Self.raised, with: cloudShade)
            ctx.fill(Self.line(5.6, 17.5, 16.6, 17.5, width: 1.8).union(Self.line(8.2, 20.3, 19, 20.3, width: 1.8)), with: cloudShade)
        }
    }

    /// The sun or moon behind the cloud, and its light coming softly through.
    private func shining(_ light: Path, _ shading: GraphicsContext.Shading, in ctx: inout GraphicsContext) {
        let cloud = Self.cloud(scale: 0.88, x: -0.5, y: 4.1)
        ctx.fill(light, with: shading)
        ctx.fill(cloud, with: cloudShade)
        ctx.drawLayer { layer in
            layer.clip(to: cloud)
            layer.addFilter(.blur(radius: 1.6))
            layer.opacity = 0.45
            layer.fill(light, with: shading)
        }
    }

    // MARK: Pieces

    /// The cloud moved up, with room below for what falls: its flat bottom is at 15.64.
    private static let raised = cloud(scale: 0.96, x: 0.48, y: -2.6)

    /// The sketch's cloud: M17.5 19H9a7 7 0 1 1 6.71-9h1.79a4.5 4.5 0 1 1 0 9Z in a 24 box.
    private static func cloud(scale: CGFloat = 1, x: CGFloat = 0, y: CGFloat = 0) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 17.5, y: 19))
        p.addLine(to: CGPoint(x: 9, y: 19))
        // The big lobe: radius 7, centre (9, 12), from the bottom round to (15.71, 10).
        p.addArc(center: CGPoint(x: 9, y: 12), radius: 7, startAngle: .degrees(90),
                 endAngle: .degrees(-atan2(2, 6.71) * 180 / .pi), clockwise: false)
        p.addLine(to: CGPoint(x: 17.5, y: 10))
        // The small lobe: radius 4.5, centre (17.5, 14.5), from the top round to the bottom.
        p.addArc(center: CGPoint(x: 17.5, y: 14.5), radius: 4.5, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        p.closeSubpath()
        return p.applying(CGAffineTransform(translationX: x, y: y).scaledBy(x: scale, y: scale))
    }

    private static func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }

    private static func line(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, width: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: x0, y: y0))
        p.addLine(to: CGPoint(x: x1, y: y1))
        return p.strokedPath(StrokeStyle(lineWidth: width, lineCap: .round))
    }

    /// A crescent open to the top right, as in the coloured set.
    private static func moon(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
        disc(x, y, r).subtracting(disc(x + r * 0.5, y - r * 0.42, r * 0.82))
    }

    private static let bolt: Path = {
        var p = Path()
        p.addLines([CGPoint(x: 13.6, y: 10.6), CGPoint(x: 9, y: 17.2), CGPoint(x: 12, y: 17.2), CGPoint(x: 10.8, y: 22.2),
                    CGPoint(x: 15.6, y: 15.4), CGPoint(x: 12.6, y: 15.4)])
        p.closeSubpath()
        return p.union(p.strokedPath(StrokeStyle(lineWidth: 0.8, lineJoin: .round)))
    }()
}
