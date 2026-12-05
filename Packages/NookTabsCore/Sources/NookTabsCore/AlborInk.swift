// Licensed under GPL-3.0. See LICENSE.
//
//  AlborInk.swift
//  NookTabsCore
//
//  Sidebar text in light mode (owner, 5 Dec 2026): pure black was too hard, so the space name and
//  tab titles take "space ink", a deep, slightly soft shade of the space colour. It is worked out
//  in OKLCH like the space's other colours, so every hue sits at the same lightness.
//

extension SpaceTheme {
    /// Space ink's OKLCH lightness: the owner's pick, softened a touch from near-black.
    public static let alborInkLightness = 0.37

    /// Space ink for a space colour point; nil for a grey point, which takes the neutral ink.
    public static func alborInkColor(_ point: Point) -> ThemeRGB? {
        guard point.saturation > 0.05 else { return nil }
        return OKLCH(l: alborInkLightness, c: 0.07 * point.saturation, h: point.hue).rgb
    }
}

extension SpaceRecord {
    /// The space's key colour point: its theme's first colour, else its accent.
    public func alborKeyPoint(draft: SpaceTheme? = nil) -> SpaceTheme.Point? {
        if let point = (draft ?? theme)?.points.first { return point }
        return ThemeRGB(hex: accentHex).map { SpaceTheme.Point(rgb: $0) }
    }
}
