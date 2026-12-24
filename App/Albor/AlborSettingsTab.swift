// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSettingsTab.swift
//  Albor
//
//  Settings as a tab (28 Nov 2026): a tab whose page Albor draws (AlborSettingsPage), at
//  about:blank#albor-settings. Opening Settings goes to that tab when one is open, else opens it.
//

import Foundation
import NookTabsCore
import NookUI
import NookWeb

enum AlborSettingsTab {
    static let url = URL(string: "about:blank#albor-settings")!

    static func isSettings(_ url: URL?) -> Bool {
        url.map { AlborPageMarker.restored($0).absoluteString.hasPrefix("about:blank#albor-settings") } ?? false
    }

    /// Opens Settings at a page, and when `rowTitle` is given scrolls to that row and lights it up
    /// (Albor AI's "Open in Settings"). A `pane` is a page inside the section.
    @MainActor static func open(in window: BrowserWindowState?, tabs: TabsController, page: SettingsTabs, pane: AlborSettingsPane? = nil, rowTitle: String? = nil) {
        show(page, pane: pane)
        open(in: window, tabs: tabs)
        if let rowTitle { AlborSettingsFocus.shared.request(rowTitle: rowTitle) }
    }

    /// Goes to a page of Settings where it is already open.
    @MainActor static func show(_ page: SettingsTabs, pane: AlborSettingsPane? = nil) {
        SettingsNavigation.shared.currentSettingsTab = page
        if let pane { SettingsNavigation.shared.panes = [pane] }
    }

    @MainActor static func open(in window: BrowserWindowState?, tabs: TabsController) {
        guard let window else { return }
        if let space = window.spaceID,
           let existing = tabs.items(inSpace: space).first(where: { isSettings($0.url) || isSettings(tabs.session(for: $0.id)?.url) }) {
            tabs.select(existing.id, in: window)
            return
        }
        if let id = tabs.open(url: url, in: window, placement: .newTab, title: "Settings") {
            tabs.rename(id, "Settings")
        }
    }
}
