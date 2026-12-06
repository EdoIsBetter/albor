// Licensed under GPL-3.0. See LICENSE.
//
//  AlborWeatherIcon.swift
//  Albor
//
//  The approved weather icon set (docs/albor/sketches/icon-set.html, owner 6 Dec 2026), ported
//  from its SVG to a SwiftUI Canvas: one 64 × 64 drawing, with the same shapes, gradients, frosted
//  cloud (what is behind shows through, blurred), soft shadow and top rim.
//   - Sun: a flat diagonal #EC7446 → #F4B04B. Moon: #F6D9A0 → #FBEBC8, a crescent.
//   - Rain, storm and snow: the icon blue #7CC4FA → #2F84E6; snow uses six-armed flakes, with V tips
//     only at large sizes. Cloudy night: the crescent raised above the cloud (option C).
//

import SwiftUI

struct AlborWeatherIcon: View {
    let kind: AlborWeatherKind
    var size: CGFloat = 44
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: false) { ctx, _ in
            AlborWeatherDrawing(kind: kind, k: size / 64, small: size <= 24, dark: scheme == .dark).draw(in: &ctx)
        }
        .frame(width: size, height: size)
        .accessibilityLabel(kind.name)
    }
}

private struct AlborWeatherDrawing {
    let kind: AlborWeatherKind
    let k: CGFloat          // points per icon unit
    let small: Bool
    let dark: Bool

    // MARK: Palette

    private static func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> Color {
        Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255, opacity: a)
    }
    private var sunGradient: Gradient { Gradient(stops: [.init(color: Self.rgb(0xEC, 0x74, 0x46), location: 0.1), .init(color: Self.rgb(0xF4, 0xB0, 0x4B), location: 0.9)]) }
    private var moonGradient: Gradient { Gradient(stops: [.init(color: Self.rgb(0xF6, 0xD9, 0xA0), location: 0.1), .init(color: Self.rgb(0xFB, 0xEB, 0xC8), location: 0.9)]) }
    private var blue: GraphicsContext.Shading {
        .linearGradient(Gradient(colors: [Self.rgb(0x7C, 0xC4, 0xFA), Self.rgb(0x2F, 0x84, 0xE6)]), startPoint: p(0, 30), endPoint: p(0, 58))
    }
    private var frost: GraphicsContext.Shading {
        let bottom = dark ? Self.rgb(214, 222, 234, 0.66) : small ? Self.rgb(196, 206, 222, 0.95) : Self.rgb(234, 238, 245, 0.80)
        return .linearGradient(Gradient(stops: [.init(color: .white.opacity(0.8), location: 0.25), .init(color: bottom, location: 1)]),
                               startPoint: p(0, 0), endPoint: p(0, 52))
    }
    private var backFrost: GraphicsContext.Shading {
        .linearGradient(Gradient(colors: dark ? [Self.rgb(0xC9, 0xCE, 0xD6), Self.rgb(0x8F, 0x98, 0xA6)] : [Self.rgb(0xF4, 0xF6, 0xFA), Self.rgb(0xCB, 0xD3, 0xDF)]),
                        startPoint: p(0, 2), endPoint: p(0, 28))
    }
    private var cloudShadow: Color { dark ? .black : Self.rgb(0x4A, 0x5D, 0x7E) }

    // MARK: Geometry (icon units → points)

    private func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
    private func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: (x - r) * k, y: (y - r) * k, width: 2 * r * k, height: 2 * r * k))
    }

    /// The cloud's pieces under an SVG `translate(tx ty) scale(s)`.
    private struct Place { var tx: CGFloat = 0; var ty: CGFloat = 0; var s: CGFloat = 1 }
    private static let full = Place(), high = Place(tx: 3.2, ty: -7.5, s: 0.9), higher = Place(tx: 3.2, ty: -10, s: 0.9), back = Place(tx: 14.5, ty: -9.5, s: 0.72)
    private static let lobes: [(CGFloat, CGFloat, CGFloat)] = [(19, 38.5, 11), (32.5, 29.5, 15), (47, 38.5, 11)]

    private func cloud(_ t: Place, dy: CGFloat = 0) -> [Path] {
        var parts = Self.lobes.map { circle($0.0 * t.s + t.tx, $0.1 * t.s + t.ty + dy, $0.2 * t.s) }
        // M8 38.5 V43.75 A7.75 … H50.25 A7.75 … V38.5 Z: a bar with rounded bottom corners.
        let rect = CGRect(x: (8 * t.s + t.tx) * k, y: (38.5 * t.s + t.ty + dy) * k, width: 50 * t.s * k, height: 13 * t.s * k)
        parts.append(UnevenRoundedRectangle(cornerRadii: .init(bottomLeading: 7.75 * t.s * k, bottomTrailing: 7.75 * t.s * k), style: .circular).path(in: rect))
        return parts
    }

    private func fill(_ parts: [Path], _ ctx: inout GraphicsContext, _ shading: GraphicsContext.Shading) {
        ctx.fill(outline(parts), with: shading)
    }

    /// The pieces merged into one outline, for clipping and cutting.
    private func outline(_ parts: [Path]) -> Path {
        parts.dropFirst().reduce(parts.first ?? Path()) { $0.union($1) }
    }

    // MARK: Pieces

    private func sun(_ ctx: inout GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        ctx.fill(circle(x, y, r), with: .linearGradient(sunGradient, startPoint: p(x - r, y - r), endPoint: p(x + r, y + r)))
    }

    /// A crescent: the disc with a smaller disc cut from its top right.
    private func moon(_ ctx: inout GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, shading: GraphicsContext.Shading? = nil, dy: CGFloat = 0, rr: CGFloat? = nil) {
        let cut = circle(x + r * 0.5, y - r * 0.42, r * 0.82)
        let disc = circle(x, y + dy, rr ?? r)
        ctx.fill(disc.subtracting(cut), with: shading ?? .linearGradient(moonGradient, startPoint: p(x - r, y - r), endPoint: p(x + r, y + r)))
    }

    private func rain(_ ctx: inout GraphicsContext) {
        for (x, y) in [(22.5, 35.0), (32.5, 37.0), (42.5, 35.0)] as [(CGFloat, CGFloat)] {
            var line = Path()
            line.move(to: p(x, y))
            line.addLine(to: p(x - 2.6, y + 10))
            ctx.stroke(line, with: blue, style: StrokeStyle(lineWidth: 3.6 * k, lineCap: .round))
        }
    }

    private func bolt(_ ctx: inout GraphicsContext) {
        var b = Path()
        b.move(to: p(35.5, 29)); b.addLine(to: p(26.5, 43.5)); b.addLine(to: p(32.8, 43.5)); b.addLine(to: p(29.4, 56))
        b.addLine(to: p(41.6, 39.6)); b.addLine(to: p(35, 39.6)); b.addLine(to: p(38.6, 29)); b.closeSubpath()
        ctx.fill(b, with: blue)
        ctx.stroke(b, with: blue, style: StrokeStyle(lineWidth: 1.2 * k, lineJoin: .round))
    }

    private func snow(_ ctx: inout GraphicsContext) {
        let flakes: [(CGFloat, CGFloat, CGFloat)] = small ? [(23, 49, 5.6), (42, 49, 5.6)] : [(20.5, 47.5, 4.8), (44.5, 47.5, 4.8), (32.5, 53, 4.8)]
        for (x, y, r) in flakes {
            var d = Path()
            for a in [0.0, 60.0, 120.0] {
                let c = CGFloat(cos(a * .pi / 180)), s = CGFloat(sin(a * .pi / 180))
                d.move(to: p(x - r * s, y - r * c)); d.addLine(to: p(x + r * s, y + r * c))
                guard !small else { continue }
                for kk in [1.0, -1.0] as [CGFloat] {
                    let tx = x + kk * r * 0.58 * s, ty = y + kk * r * 0.58 * c, b = r * 0.3
                    for j in [-1.0, 1.0] {
                        let ang = (a + j * 50) * .pi / 180
                        d.move(to: p(tx, ty)); d.addLine(to: p(tx + kk * b * CGFloat(sin(ang)), ty + kk * b * CGFloat(cos(ang))))
                    }
                }
            }
            ctx.stroke(d, with: blue, style: StrokeStyle(lineWidth: (small ? 2.3 : 1.7) * k, lineCap: .round, lineJoin: .round))
        }
    }

    private static let fogBars: [(CGFloat, CGFloat, CGFloat)] = [(14, 42.5, 36), (20, 50, 30)]
    private func fogBar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: x * k, y: y * k, width: w * k, height: 4.6 * k), cornerRadius: 2.3 * k)
    }

    /// The white edge along the top of a cloud, fading out towards the bottom.
    private func rim(_ ctx: inout GraphicsContext, _ t: Place, opacity: Double) {
        ctx.drawLayer { layer in
            layer.opacity = opacity
            layer.addFilter(.blur(radius: 0.45 * k))
            // The band between the cloud and the cloud moved down 1: its top edges, inside.
            var band = Path()
            band.addPath(outline(cloud(t)))
            band.addPath(outline(cloud(t, dy: 1.0)))
            layer.clip(to: outline(cloud(t)))
            layer.fill(band, with: .linearGradient(Gradient(stops: [.init(color: .white, location: 0.2), .init(color: .white.opacity(0.25), location: 0.6), .init(color: .white.opacity(0), location: 1)]),
                                                  startPoint: p(0, 0), endPoint: p(0, 52)), style: FillStyle(eoFill: true))
        }
    }

    private func backCloud(_ ctx: inout GraphicsContext) {
        let t = Self.back
        ctx.drawLayer { s in
            s.opacity = dark ? 0.4 : 0.14
            s.addFilter(.blur(radius: (small ? 2.2 : 3.2) * k))
            fill(cloud(t, dy: 2.5), &s, .color(cloudShadow))
        }
        fill(cloud(t), &ctx, backFrost)
        rim(&ctx, t, opacity: 0.5)
    }

    // MARK: Draw

    func draw(in ctx: inout GraphicsContext) {
        switch kind {
        case .sun:
            ctx.drawLayer { s in
                s.opacity = dark ? 0.45 : 0.2
                s.addFilter(.blur(radius: (small ? 2.2 : 3.2) * k))
                s.fill(circle(32, 35, 16), with: .color(dark ? .black : Self.rgb(0x8A, 0x5A, 0x3A)))
            }
            sun(&ctx, 32, 32, 17)
            return
        case .moon:
            ctx.drawLayer { s in
                s.opacity = dark ? 0.45 : 0.2
                s.addFilter(.blur(radius: (small ? 2.2 : 3.2) * k))
                moon(&s, 30, 33, 17, shading: .color(dark ? .black : Self.rgb(0x8A, 0x5A, 0x3A)), dy: 3, rr: 16)
            }
            moon(&ctx, 30, 33, 17)
            return
        default: break
        }

        let t: Place
        switch kind {
        case .rain, .storm, .snow: t = Self.high
        case .fog: t = Self.higher
        default: t = Self.full
        }
        let behind: ((inout GraphicsContext) -> Void)? = {
            switch kind {
            case .partly: return { sun(&$0, 42, 21, 13.5) }
            case .nightcloud: return { moon(&$0, 46.5, 16, 12.5) }
            case .cloudy: return { backCloud(&$0) }
            case .rain: return { rain(&$0) }
            case .storm: return { bolt(&$0) }
            case .snow: return { snow(&$0) }
            default: return nil
            }
        }()

        // Soft shadow under the cloud (and the fog bars).
        ctx.drawLayer { s in
            s.opacity = dark ? 0.5 : small ? 0.38 : 0.22
            s.addFilter(.blur(radius: (small ? 2.2 : 3.2) * k))
            fill(cloud(t, dy: small ? 3 : 4.5), &s, .color(cloudShadow))
            if kind == .fog { for b in Self.fogBars { s.fill(fogBar(b.0, b.1 + 2 + (small ? 3 : 4.5), b.2), with: .color(cloudShadow)) } }
        }
        // What is behind, outside the cloud.
        if let behind {
            ctx.drawLayer { l in
                // Everything but the cloud: the icon's square with the cloud cut out.
                l.clip(to: Path(CGRect(x: -16 * k, y: -16 * k, width: 96 * k, height: 96 * k)).subtracting(outline(cloud(t))))
                behind(&l)
            }
        }
        // Inside the cloud: what is behind, blurred, under the frost.
        ctx.drawLayer { l in
            l.clip(to: outline(cloud(t)))
            if let behind {
                l.drawLayer { b in
                    b.addFilter(.blur(radius: 3 * k))
                    behind(&b)
                }
            }
            l.fill(Path(CGRect(x: 0, y: 0, width: 64 * k, height: 64 * k)), with: frost)
        }
        rim(&ctx, t, opacity: dark ? 0.45 : small ? 0.5 : 0.6)
        if kind == .fog {
            for b in Self.fogBars {
                let bar = fogBar(b.0, b.1, b.2)
                ctx.fill(bar, with: frost)
                ctx.stroke(bar, with: .color(.white.opacity(0.7)), lineWidth: 0.6 * k)
            }
        }
    }
}
