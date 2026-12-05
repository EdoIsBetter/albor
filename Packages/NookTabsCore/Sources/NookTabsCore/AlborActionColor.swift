// Licensed under GPL-3.0. See LICENSE.
//
//  AlborActionColor.swift
//  NookTabsCore
//
//  The main action's colour for a space (owner, 5 Dec 2026): the space accent, deepened in light
//  mode so its white label reads. The muted accent there gave 2.3:1; at OKLCH lightness 0.55
//  white text is 4.6–5.2:1 for typical space colours and no hue falls below 4.1:1 (owner chose
//  0.55 over the deeper 0.50).
//

extension SpaceTheme {
    /// The main action's OKLCH lightness in light mode.
    public static let alborActionLightness = 0.55

    /// The main action's colour for a space colour point: deepened in light mode, the accent's
    /// own strength (0.64) in dark, where the button is muted toward the window as before.
    public static func alborActionColor(_ point: Point, dark: Bool) -> ThemeRGB {
        OKLCH(l: dark ? 0.64 : alborActionLightness, c: accentChroma * point.saturation, h: point.hue).rgb
    }
}
