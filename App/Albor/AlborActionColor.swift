// Licensed under GPL-3.0. See LICENSE.
//
//  AlborActionColor.swift
//  Albor
//
//  A space's main-action colour as a SwiftUI colour that follows light and dark
//  (`SpaceTheme.alborActionColor`). Fill buttons with `NookDesign.Surface.action(accent:)`.
//

import AppKit
import SwiftUI
import NookTabsCore

extension Color {
    static func alborAction(_ point: SpaceTheme.Point) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let rgb = SpaceTheme.alborActionColor(point, dark: dark)
            return NSColor(srgbRed: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1)
        })
    }
}
