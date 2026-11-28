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
import NookWeb

enum AlborSettingsTab {
    static let url = URL(string: "about:blank#albor-settings")!

    static func isSettings(_ url: URL?) -> Bool { url?.absoluteString.hasPrefix("about:blank#albor-settings") ?? false }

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
