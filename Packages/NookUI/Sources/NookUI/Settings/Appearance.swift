// Licensed under GPL-3.0. See LICENSE.
//
//  Appearance.swift
//  Nook
//
//  Created by Maciek Bagiński on 07/12/2025.
//
//  Albor (28 Nov 2026): rebuilt as the Settings page's rows, with the whole of the Search
//  browser's appearance list: the window, glass, the space's style, tabs, pins and bookmarks,
//  the buttons, and motion. Pictures show a choice wherever a picture says it better.
//

import NookSettings
import NookDesign
import SwiftUI
import NookTabsCore
import NookWeb

public struct SettingsAppearanceTab: View {
    @Environment(\.nookSettings) var nookSettings

    public init() {}

    public var body: some View {
        @Bindable var settings = nookSettings
        Form {
            Picker("Appearance", selection: $settings.appearanceMode) {
                ForEach(AppearanceMode.allCases) { Text($0.displayName).tag($0) }
            }
        }
    }
}
