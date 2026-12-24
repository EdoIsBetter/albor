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

extension EnvironmentValues {
    /// Albor (owner, 22 Dec 2026): the auto-open sidebar's glass lies over a page of any colour, so its titles
    /// wear a stronger ink (`AlborInk.overPage`).
    @Entry public var alborTitlesOverPage = false
}

public enum AlborInk {
    /// Titles on glass over a page: full white, or a near-black that reads over a black page's grey.
    public static func overPage(dark: Bool) -> Color { dark ? .white : .black.opacity(0.9) }

    /// The neutral ink: a grey space, a private window, or no space.
    static let neutral = Color.black.opacity(0.68)

    public static func sidebar(space: SpaceRecord?, draft: SpaceTheme?, dark: Bool) -> Color {
        guard !dark else { return .primary }
        // A colourway has its own ink, tuned to it.
        if let ink = (draft ?? space?.theme)?.alborColorwayInk { return Color(.sRGB, red: ink.r, green: ink.g, blue: ink.b) }
        guard let point = space?.alborKeyPoint(draft: draft), let rgb = SpaceTheme.alborInkColor(point) else { return neutral }
        return Color(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    /// Albor (owner, 19 Dec 2026, Zen's way; was 12 Dec's selected 100% / others 64%): every sidebar
    /// row title wears one ink, 80% white in dark mode; the selected row stands out by its fill alone.
    public static func title(space: SpaceRecord?, draft: SpaceTheme?, dark: Bool, selected: Bool, overPage: Bool = false) -> Color {
        if overPage { return Self.overPage(dark: dark) }
        guard dark else { return sidebar(space: space, draft: draft, dark: dark) }
        // The deep colourways are brighter than a dark sidebar, so their titles are nearly full white.
        return Color.white.opacity((draft ?? space?.theme)?.alborColorway == nil ? 0.8 : 0.92)
    }
}
