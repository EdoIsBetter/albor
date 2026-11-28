// Licensed under GPL-3.0. See LICENSE.
//
//  Appearance.swift
//  Nook
//
//  Created by Maciek Bagiński on 07/12/2025.
//

import NookSettings
import NookDesign
import SwiftUI

public struct SettingsAppearanceTab: View {
    @Environment(NookSettingsService.self) var nookSettings


    public init() {}

    public var body: some View {
        @Bindable var settings = nookSettings
        Form {
            Section("Theme") {
                Picker("Appearance", selection: $settings.appearanceMode) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
            }

            // Every row here is about the Mac window: a sidebar side, the
            // floating URL bar, and a hover preview. None has a touch meaning.
            #if os(macOS)
            Section("Layout") {
                Picker("Sidebar Position", selection: $settings.sidebarPosition) {
                    ForEach(SidebarPosition.allCases) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                Toggle("Show URL bar in the web view", isOn: $settings.topBarAddressView)
                Toggle("Preview link URL on hover", isOn: $settings.showLinkStatusBar)
                Toggle("Show previews when hovering favorites", isOn: $settings.favoritePreviews)
                // Albor: every space, not just themed ones; solid in full screen.
                Toggle("Glass window background", isOn: $settings.themeTranslucency)
                Toggle("Hide border", isOn: $settings.hideWebContentBorder)
            }
            // Albor: the Search benchmark's quick wins.
            AlborAppearanceSettings()
            #endif
        }
        .formStyle(.grouped)
    }
}

#if os(macOS)
/// Albor: darken light pages, tab title contrast, the loading line.
struct AlborAppearanceSettings: View {
    @AppStorage(AlborPrefs.Key.darkenLightPages) private var darken = false
    @AppStorage(AlborPrefs.Key.highContrastTabTitles) private var contrast = false
    @AppStorage(AlborPrefs.Key.showLoadingLine) private var loadingLine = true
    @AppStorage(AlborPrefs.Key.addressOnCurrentTab) private var addressOnTab = false
    @AppStorage(AlborPrefs.Key.tabNumbers) private var tabNumbers = true
    @AppStorage(AlborPrefs.Key.showNotesButton) private var notesButton = true
    @AppStorage(AlborPrefs.Key.showChatButton) private var chatButton = true
    @AppStorage(AlborPrefs.Key.showSiteControlsButton) private var siteControls = true
    @AppStorage("albor.tabLayout") private var tabLayout = "sidebar"
    @AppStorage("albor.favoritesBar") private var favoritesBar = true
    @AppStorage(NookDesign.Tab.roomierKey) private var roomier = false

    var body: some View {
        Section {
            Toggle("Darken pages that stay light", isOn: $darken)
            Toggle("High contrast tab titles", isOn: $contrast)
            Toggle("Loading line along the top", isOn: $loadingLine)
            Toggle("Show the address on the current tab", isOn: $addressOnTab)
            Toggle("Show tab numbers while ⌘ is held", isOn: $tabNumbers)
        } header: {
            Text("Pages and tabs")
        } footer: {
            Text("In dark mode, pages with no dark look of their own are darkened too (pages opened after a change). High contrast draws tab titles in pure black or white. The current tab can show its site instead of its title; the title comes back under the pointer.")
        }
        Section {
            Picker("Tabs", selection: $tabLayout) {
                Text("Down the side").tag("sidebar")
                Text("Across the top").tag("top")
            }
            if tabLayout == "top" {
                Toggle("Favorites bar under the tabs", isOn: $favoritesBar)
            } else {
                Toggle("Roomier tabs", isOn: $roomier)
            }
        } header: {
            Text("Tab layout")
        } footer: {
            Text(tabLayout == "top"
                 ? "One bar across the top: pinned tabs as icons, then this space's tabs. Click the chosen tab to type an address."
                 : "Drag the sidebar narrow for a strip of site icons; drag it wider for titles. Roomier tabs are taller with larger titles.")
        }
        Section("Toolbar") {
            Toggle("Notes button", isOn: $notesButton)
            Toggle("Chat button", isOn: $chatButton)
            Toggle("Site Controls button", isOn: $siteControls)
        }
    }
}
#endif
