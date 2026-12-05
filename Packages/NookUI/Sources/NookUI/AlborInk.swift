// Licensed under GPL-3.0. See LICENSE.
//
//  AlborInk.swift
//  NookUI
//
//  The sidebar's main text colour (owner, 5 Dec 2026): space ink in light mode
//  (`SpaceTheme.alborInkColor`), the system label colour in dark mode.
//

import SwiftUI
import NookTabsCore

public enum AlborInk {
    /// The neutral ink: a grey space, a private window, or no space.
    static let neutral = Color.black.opacity(0.68)

    public static func sidebar(space: SpaceRecord?, draft: SpaceTheme?, dark: Bool) -> Color {
        guard !dark else { return .primary }
        guard let point = space?.alborKeyPoint(draft: draft), let rgb = SpaceTheme.alborInkColor(point) else { return neutral }
        return Color(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b)
    }
}
