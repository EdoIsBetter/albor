// Licensed under GPL-3.0. See LICENSE.
//
//  SettingsNavigation.swift
//  Nook
//
/// Which settings tab the Settings window shows. Window navigation state, not a setting:
/// it never syncs, so it stays in the app rather than in NookSettings.

import Observation
import NookUI

@MainActor @Observable
final class SettingsNavigation {
    static let shared = SettingsNavigation()
    /// Picking a page shows its top, except the ones that are a page inside a section.
    var currentSettingsTab: SettingsTabs = .general {
        didSet { panes = currentSettingsTab == .passwords ? [.passwords] : [] }
    }
    /// Albor: pages open inside the section, the shown one last.
    var panes: [AlborSettingsPane] = []
}
