#if os(macOS)
// The editor's preset looks. The first three (White, Smoke, Stone) are Zigzag's own
// (https://github.com/ZigaoWang/zigzag, Copyright 2026 Zigao Wang, Apache License 2.0, docs/albor/licenses/
// Zigzag-LICENSE: `SpaceColor.paletteLook`, Zigzag/Design/SpaceColor.swift); the rest are Albor's colorways,
// each a gradient between two hues of Zigzag's wheel (a hue is its 0...1 wheel position: red 0, orange 0.08,
// yellow 0.15, green 0.33, teal 0.5, blue 0.6, indigo 0.7, violet 0.8, pink 0.9), so a swatch reads as a
// pair of colors, not one color and its pale twin. Zigzag's palette is single hues on near-white glass, which
// on Albor's chrome all came out as the same pale tint.

import Foundation
import NookTabsCore

struct ZigzagPreset {
    let name: String
    let theme: SpaceTheme

    private struct Look {
        let name: String
        var hue = 0.0
        var hue2: Double?
        /// How much of each hue (0...1).
        var saturation = 0.9
        /// 0 darkest, 1 lightest (the theme's tone); the deep looks also force dark.
        var tone = 0.8
        /// How much of the color covers the desktop behind (1 solid).
        var cover = 0.7
        var angle = 135.0
        var grain = 0.0
        var linen = false
        var dark = false
    }

    private static let looks: [Look] = [
        // Zigzag's neutrals.
        Look(name: "White", saturation: 0, tone: 1, cover: 1),
        Look(name: "Smoke", hue: 0.58, saturation: 0.12, tone: 0.05, cover: 0.7, grain: 0.5, dark: true),
        Look(name: "Stone", hue: 0.126, saturation: 0.17, tone: 0.93, cover: 0.65, grain: 0.5, linen: true),
        // Albor's colorways: light.
        Look(name: "Aurora", hue: 0.5, hue2: 0.8, saturation: 1, tone: 0.72, cover: 0.72),
        Look(name: "Sunset", hue: 0.07, hue2: 0.92, saturation: 1, tone: 0.72, cover: 0.72),
        Look(name: "Lagoon", hue: 0.6, hue2: 0.42, saturation: 1, tone: 0.72, cover: 0.72),
        Look(name: "Peach", hue: 0.06, hue2: 0.15, saturation: 0.95, tone: 0.78, cover: 0.7),
        Look(name: "Meadow", hue: 0.33, hue2: 0.16, saturation: 1, tone: 0.74, cover: 0.72),
        Look(name: "Orchid", hue: 0.8, hue2: 0.93, saturation: 1, tone: 0.74, cover: 0.72),
        Look(name: "Glacier", hue: 0.55, hue2: 0.72, saturation: 0.9, tone: 0.8, cover: 0.68),
        Look(name: "Citrus", hue: 0.15, hue2: 0.06, saturation: 1, tone: 0.76, cover: 0.72),
        Look(name: "Mint", hue: 0.42, hue2: 0.55, saturation: 0.95, tone: 0.78, cover: 0.7),
        Look(name: "Ember", hue: 0.0, hue2: 0.09, saturation: 1, tone: 0.62, cover: 0.78, grain: 0.35),
        Look(name: "Rose", hue: 0.93, hue2: 0.99, saturation: 0.95, tone: 0.72, cover: 0.74),
        // Deep ones, dark whatever the Mac is.
        Look(name: "Dusk", hue: 0.7, hue2: 0.92, saturation: 1, tone: 0.2, cover: 0.8, dark: true),
        Look(name: "Ocean", hue: 0.62, hue2: 0.48, saturation: 1, tone: 0.2, cover: 0.8, dark: true),
        Look(name: "Midnight", hue: 0.66, hue2: 0.8, saturation: 1, tone: 0.1, cover: 0.82, dark: true),
        Look(name: "Berry", hue: 0.82, hue2: 0.97, saturation: 1, tone: 0.18, cover: 0.8, dark: true),
    ]

    static let all: [ZigzagPreset] = looks.map { look in
        func point(_ hue: Double) -> SpaceTheme.Point {
            SpaceTheme.Point(hue: SpaceColor.okDegrees(wheelHue: hue), saturation: look.saturation)
        }
        // Albor's tint opacity is 0.1 + 0.88 x intensity.
        let intensity = min(1, max(0, (look.cover - 0.1) / 0.88))
        var theme = SpaceTheme(
            points: [look.saturation < 0.005 ? .center : point(look.hue)],
            mode: look.dark ? .dark : (look.saturation < 0.005 ? .light : .auto),
            intensity: intensity,
            grain: look.grain,
            overlay: look.linen ? .linen : .grain,
            tone: look.tone,
            second: look.hue2.map(point),
            angle: look.hue2 == nil ? nil : look.angle,
            liquidGlass: look.cover < 1 ? true : nil)
        theme.colorCount = 1
        return ZigzagPreset(name: look.name, theme: theme)
    }

    /// Whether `theme` is this look, for ringing the swatch in use.
    func matches(_ other: SpaceTheme) -> Bool {
        func near(_ a: SpaceTheme.Point, _ b: SpaceTheme.Point) -> Bool { abs(a.x - b.x) < 0.004 && abs(a.y - b.y) < 0.004 }
        guard near(theme.points[0], other.points[0]),
              abs((theme.tone ?? -1) - (other.tone ?? -1)) < 0.005,
              abs(theme.intensity - other.intensity) < 0.01,
              abs(theme.grain - other.grain) < 0.01 else { return false }
        switch (theme.second, other.second) {
        case (nil, nil): return true
        case let (a?, b?): return near(a, b)
        default: return false
        }
    }
}
#endif
