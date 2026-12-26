// Licensed under GPL-3.0. See LICENSE.
//
//  FirstSpaceDraft.swift
//  Albor
//
//  The colour the intro film plays over.
//

import SwiftUI
import NookSettings
import NookTabsCore
import NookUI

/// The first space as it's being made; written to the space when onboarding moves on.
struct FirstSpaceDraft {
    var name = "Personal"
    var icon = "house.fill"
    var theme = SpaceTheme(points: [SpaceTheme.Point(hue: 55, saturation: 0.55)])

    struct Preset: Identifiable {
        let name: String
        let icon: String
        let hue: Double
        var id: String { name }
    }

    static let presets: [Preset] = [
        Preset(name: "Personal", icon: "house.fill", hue: 55),
        Preset(name: "Work", icon: "briefcase.fill", hue: 250),
        Preset(name: "School", icon: "graduationcap.fill", hue: 150),
        Preset(name: "Creative", icon: "paintpalette.fill", hue: 330),
    ]

    mutating func apply(_ preset: Preset) {
        name = preset.name
        icon = preset.icon
        var next = SpaceTheme(points: [SpaceTheme.Point(hue: preset.hue, saturation: 0.55)])
        next.grain = theme.grain
        next.overlay = theme.overlay
        next.intensity = theme.intensity
        theme = next
    }


}
