// Licensed under GPL-3.0. See LICENSE.
//
//  AlborColorway.swift
//  NookTabsCore
//
//  Albor's 21 colourways (owner, 22 Dec 2026), in four families. Each is designed twice, once for light and
//  once for dark, as two depths of one hue, in place of one formula for all. The light end leans warm and the
//  shade leans cool; warm colours turn to wine in the dark, never olive or brown.
//  Ember is the exception, a brown the owner mixed for a space and kept (23 Dec 2026).
//  A theme names its colourway (`SpaceTheme.colorway`); themes without one draw exactly as before.
//

import Foundation

public struct AlborColorway: Sendable {
    public enum Family: String, Sendable, CaseIterable { case everyday, pastel, rich, textured }

    /// The gradient's two ends, in OKLCH.
    struct Pair: Sendable { let top: OKLCH; let bottom: OKLCH }

    public let id: String
    public let name: String
    public let family: Family
    let light: Pair
    let dark: Pair
    /// Deep in light mode too, so its text is white whatever the Mac is.
    public let whiteText: Bool
    /// Mid-depth in light mode: its dark text is deeper than the others'.
    let deepInk: Bool
    public let overlay: SpaceTheme.Overlay
    public let grain: Double

    /// The matte colours sit on frosted glass; the clear and vivid ones on Liquid (owner, 22 Dec 2026).
    /// Picking a colour sets its glass, and the space's Glass setting can still change it afterwards.
    private static let onFrost: Set<String> = ["smoke", "silver", "paper", "linen", "denim", "heather", "shell", "ember"]
    public var liquidGlass: Bool { !Self.onFrost.contains(id) }

    /// The gradient's direction: almost straight down.
    let angle: Double
    /// How much of it lies on frosted glass.
    let frostedIntensity: Double

    public static func named(_ id: String?) -> AlborColorway? {
        guard let id else { return nil }
        return all.first { $0.id == id }
    }

    /// Nine steps around the short side of the hue circle, so the middle keeps its colour.
    func stops(dark isDark: Bool, dimmed: Bool, shade: Int = 0) -> [ThemeRGB] {
        let pair = self.pair(dark: isDark, shade: shade), a = pair.top, b = pair.bottom
        let turn = (b.h - a.h + 540).truncatingRemainder(dividingBy: 360) - 180
        return (0...8).map { step in
            let t = Double(step) / 8
            let hue = (a.h + turn * t + 360).truncatingRemainder(dividingBy: 360)
            // An inactive window keeps its depth, so its text stays readable, and loses some colour.
            return OKLCH(l: a.l + (b.l - a.l) * t, c: (a.c + (b.c - a.c) * t) * (dimmed ? 0.7 : 1), h: hue).rgb
        }
    }

    /// The shades a colour comes in, lightest first; 0 is the colour as designed.
    public static let shades = [-2, -1, 0, 1, 2]

    /// The gradient's ends in a shade. Each step goes half the way to the lightest or deepest the colour can be
    /// with its titles still readable, so every colour has five and none is near-black.
    private func pair(dark isDark: Bool, shade: Int) -> Pair {
        let pair = isDark ? dark : light
        guard shade != 0 else { return pair }
        let whiteTitles = isDark || whiteText, deeper = shade > 0, t = Double(min(2, abs(shade))) / 2
        func end(_ c: OKLCH, top: Bool) -> OKLCH {
            let l: Double = switch (whiteTitles, deeper) {
            case (true, false): max(c.l, min(c.l + 0.16, top ? 0.527 : 0.500))
            case (true, true): min(c.l, max(c.l - 0.13, top ? 0.195 : 0.170))
            case (false, false): max(c.l, min(c.l + 0.10, top ? 0.993 : 0.978))
            case (false, true): min(c.l, max(c.l - 0.15, top ? 0.660 : 0.600))
            }
            // Paler as it nears white, a little fuller in the middle, quieter as it nears black.
            let chroma = whiteTitles ? (deeper ? 0.85 : 1.1) : (deeper ? 1.25 : 0.6)
            return OKLCH(l: c.l + (l - c.l) * t, c: c.c * (1 + (chroma - 1) * t), h: c.h)
        }
        return Pair(top: end(pair.top, top: true), bottom: end(pair.bottom, top: false))
    }

    /// Titles on the light version, deeper on its deeper shades.
    var ink: ThemeRGB { ink(shade: 0) }
    func ink(shade: Int) -> ThemeRGB {
        OKLCH(l: (deepInk ? 0.20 : 0.30) - 0.05 * Double(max(0, shade)), c: min(0.06, light.bottom.c * 1.1), h: light.bottom.h).rgb
    }

    /// The colour of a shade, for its swatch.
    public func swatch(shade: Int, dark: Bool) -> ThemeRGB { stops(dark: dark, dimmed: false, shade: shade)[4] }

    /// The least of the colour that stays on glass. On Liquid, so titles read and the wallpaper never takes over
    /// (measured over six wallpapers). On frosted glass a veil does that (`AlborFrost`), and this keeps the hue.
    static func tintFloor(liquid: Bool, dark: Bool) -> Double {
        liquid ? (dark ? 0.82 : 0.8) : 0.3
    }

    /// A colourway's intensity on each glass: on frosted, about a third of its colour lies on the frost
    /// (owner, 22 Dec 2026: Yab's recipe with a bit more colour).
    static let frosted = 0.28
    func intensity(liquid: Bool) -> Double { liquid ? 0.75 : frostedIntensity }

    /// The theme a swatch gives a space. Its points sit near the colour, for the wheel, the accent, and
    /// versions of Albor that don't know colourways.
    public var theme: SpaceTheme {
        let pair = whiteText ? dark : light
        let neutral = pair.bottom.c < 0.02
        let amount = neutral ? 0 : min(1, light.bottom.c / (whiteText || deepInk ? 0.13 : 0.085))
        func point(_ c: OKLCH) -> SpaceTheme.Point { neutral ? .center : .init(hue: c.h, saturation: amount) }
        return SpaceTheme(
            points: [point(pair.bottom)], mode: .auto, intensity: intensity(liquid: liquidGlass), grain: grain, overlay: overlay, colorCount: 1,
            tone: whiteText ? 0.15 : 0.75, second: point(pair.top), angle: angle, liquidGlass: liquidGlass, glassEnabled: true,
            colorway: id)
    }

    private typealias LCH = (Double, Double, Double)

    private init(_ name: String, _ family: Family, light: (LCH, LCH)?, dark: (LCH, LCH), whiteText: Bool = false,
                 deepInk: Bool = false, _ overlay: SpaceTheme.Overlay = .grain, _ grain: Double = 0,
                 angle: Double = 78, frosted: Double = AlborColorway.frosted) {
        func pair(_ p: (LCH, LCH)) -> Pair {
            Pair(top: OKLCH(l: p.0.0, c: p.0.1, h: p.0.2), bottom: OKLCH(l: p.1.0, c: p.1.1, h: p.1.2))
        }
        self.id = name.lowercased()
        self.name = name
        self.family = family
        self.light = pair(light ?? dark)
        self.dark = pair(dark)
        self.whiteText = whiteText
        self.deepInk = deepInk
        self.overlay = overlay
        self.grain = grain
        self.angle = angle
        self.frostedIntensity = frosted
    }

    public static let all: [AlborColorway] = [
        // Everyday: easy to live with.
        .init("Smoke", .everyday, light: nil, dark: ((0.350, 0.005, 262), (0.205, 0.006, 270)), whiteText: true, .grain, 0.34),
        .init("Silver", .everyday, light: ((0.925, 0.003, 250), (0.850, 0.007, 256)), dark: ((0.430, 0.005, 256), (0.315, 0.007, 264)), .grain, 0.30),
        .init("Paper", .everyday, light: ((0.978, 0.004, 85), (0.945, 0.007, 80)), dark: ((0.250, 0.004, 80), (0.195, 0.005, 70))),
        .init("Blue", .everyday, light: ((0.830, 0.052, 240), (0.735, 0.078, 254)), dark: ((0.420, 0.062, 246), (0.290, 0.062, 260)), .grain, 0.30),
        .init("Navy", .everyday, light: nil, dark: ((0.350, 0.058, 256), (0.215, 0.056, 268)), whiteText: true, .grain, 0.30),
        // Pastel: soft and clear, no texture.
        .init("Blush", .pastel, light: ((0.945, 0.032, 28), (0.878, 0.066, 8)), dark: ((0.375, 0.082, 10), (0.250, 0.070, 352))),
        .init("Peach", .pastel, light: ((0.955, 0.040, 70), (0.885, 0.078, 42)), dark: ((0.395, 0.088, 28), (0.265, 0.078, 12))),
        .init("Mint", .pastel, light: ((0.960, 0.036, 160), (0.888, 0.058, 182)), dark: ((0.355, 0.050, 182), (0.240, 0.044, 206))),
        .init("Sky", .pastel, light: ((0.950, 0.034, 220), (0.868, 0.072, 246)), dark: ((0.365, 0.076, 246), (0.240, 0.078, 266))),
        .init("Lilac", .pastel, light: ((0.945, 0.032, 322), (0.862, 0.072, 298)), dark: ((0.370, 0.088, 302), (0.245, 0.090, 284))),
        // Rich: deep in light and dark, with a fine grain.
        .init("Coral", .rich, light: ((0.755, 0.150, 34), (0.672, 0.186, 24)), dark: ((0.500, 0.165, 26), (0.330, 0.120, 10)), deepInk: true, .grain, 0.30),
        .init("Ocean", .rich, light: ((0.500, 0.120, 242), (0.400, 0.150, 263)), dark: ((0.430, 0.110, 244), (0.260, 0.110, 268)), whiteText: true, .grain, 0.30),
        .init("Iris", .rich, light: ((0.515, 0.180, 293), (0.420, 0.190, 278)), dark: ((0.430, 0.150, 292), (0.265, 0.130, 280)), whiteText: true, .grain, 0.30),
        .init("Pine", .rich, light: ((0.480, 0.082, 162), (0.345, 0.066, 186)), dark: ((0.380, 0.064, 166), (0.230, 0.046, 194)), whiteText: true, .grain, 0.30),
        .init("Berry", .rich, light: ((0.510, 0.170, 4), (0.375, 0.135, 342)), dark: ((0.420, 0.135, 2), (0.255, 0.100, 336)), whiteText: true, .grain, 0.30),
        // The owner's own mix, as their space wore it: charcoal into a dark ember brown, with more of itself on the frost.
        .init("Ember", .rich, light: nil, dark: ((0.208, 0.002, 43), (0.208, 0.056, 43)), whiteText: true, .grain, 0.60, angle: 69, frosted: 0.606),
        // Textured: the material is part of the look.
        .init("Linen", .textured, light: ((0.955, 0.016, 85), (0.905, 0.026, 72)), dark: ((0.325, 0.007, 60), (0.240, 0.007, 40)), .weave, 0.48),
        .init("Denim", .textured, light: ((0.472, 0.085, 252), (0.370, 0.090, 264)), dark: ((0.380, 0.070, 256), (0.260, 0.066, 268)), whiteText: true, .twill, 0.65),
        .init("Heather", .textured, light: ((0.905, 0.022, 300), (0.835, 0.038, 286)), dark: ((0.365, 0.036, 298), (0.260, 0.040, 282)), .wool, 0.43),
        .init("Shell", .textured, light: ((0.945, 0.030, 45), (0.880, 0.050, 22)), dark: ((0.370, 0.060, 16), (0.255, 0.055, 358)), .paper, 0.38),
        .init("Dawn", .textured, light: ((0.930, 0.062, 62), (0.840, 0.092, 350)), dark: ((0.470, 0.125, 22), (0.235, 0.105, 288)), .grain, 0.38),
    ]
}

extension SpaceTheme {
    public var alborColorway: AlborColorway? { AlborColorway.named(colorway) }

    /// Titles on a colourway's light version; nil without a colourway, which keeps the usual space ink.
    public var alborColorwayInk: ThemeRGB? { alborColorway?.ink(shade: shade ?? 0) }

    /// The glass amount a space goes to when its colour stops being a frosted colourway and the slider wasn't
    /// moved: a third of a hand-picked colour would hardly show.
    private static let ownColourIntensity = 0.6

    /// A colour of the person's own at `point`, in place of the colourway or the first of two colours.
    public mutating func pickOwn(_ point: Point) {
        if let look = alborColorway {
            if abs(intensity - look.intensity(liquid: false)) < 0.001 { intensity = Self.ownColourIntensity }
            // The depth it was picked at stays: white titles start deep.
            tone = look.whiteText ? 0.15 : 0.75
            second = nil
            angle = nil
        }
        points[0] = point
        colorCount = 1
        colorway = nil
    }

    /// The five shades of a colour of one's own, lightest first.
    public static let ownShades = [0.95, 0.75, 0.55, 0.35, 0.15]

    /// Puts the space on Liquid or frosted glass. A colourway brings the colour that glass is made for, unless
    /// the Transparency slider was moved.
    public mutating func wearGlass(liquid: Bool) {
        let was = liquidGlass ?? liquid
        liquidGlass = liquid
        glassEnabled = true
        guard let look = alborColorway, was != liquid, abs(intensity - look.intensity(liquid: was)) < 0.001 else { return }
        intensity = look.intensity(liquid: liquid)
    }

    /// How much of the colour lies on the glass, from `opacity` as the Transparency slider asks for it.
    /// A colourway keeps a least amount; other themes take the slider's word.
    public func alborTint(_ opacity: Double, liquid: Bool, systemDark: Bool) -> Double {
        guard colorway != nil, alborColorway != nil else { return opacity }
        // A lighter or deeper shade lays a little more of itself on the frost, or it would hardly show there.
        let shaded = liquid ? 0 : 0.1 * Double(abs(shade ?? 0))
        return min(1, max(opacity, AlborColorway.tintFloor(liquid: liquid, dark: isDark(systemDark: systemDark))) + shaded)
    }
}
