// Licensed under GPL-3.0. See LICENSE.
//
//  SettingsUtils.swift
//  Nook
//
//  Created by Maciek Bagiński on 03/08/2025.
//
import Foundation
import SwiftUI
import NookUI

/// A place in Settings. Albor (owner, 22 Dec 2026): Settings has ten sections. The older pages stay as names
/// for links into Settings and for what the AI may not change (AlborMoreTools), and open in the section
/// that holds their rows now.
enum SettingsTabs: String, Hashable, CaseIterable {
    case general
    case appearance
    case tabs
    case search
    case spaces
    case privacy
    case ai
    case shortcuts
    case extensions
    case advanced
    // Pages from before, inside another section now.
    case passwords
    case adBlocker
    case tweaks
    case links
    case developer

    /// The ten, in the order they stand at the top of the page.
    static let sections: [SettingsTabs] = [.general, .appearance, .tabs, .search, .spaces, .privacy, .ai, .shortcuts, .extensions, .advanced]

    /// The section that shows this page's rows.
    var section: SettingsTabs {
        switch self {
        case .passwords, .adBlocker: return .privacy
        case .tweaks, .links, .developer: return .advanced
        default: return self
        }
    }

    /// The name of its section, as in "Settings \u{203A} Privacy".
    var name: String {
        switch section {
        case .general: return "General"
        case .appearance: return "Appearance"
        case .tabs: return "Tabs"
        case .search: return "Search"
        case .spaces: return "Spaces"
        case .privacy: return "Privacy"
        case .ai: return "AI"
        case .shortcuts: return "Shortcuts"
        case .extensions: return "Extensions"
        default: return "Advanced"
        }
    }

    /// The brand's line icon (Lucide), filled when its section is open.
    var alborIcon: AlborIconName {
        switch section {
        case .general: return .gear
        case .appearance: return .palette
        case .tabs: return .sidebar
        case .search: return .search
        case .spaces: return .spaces
        case .privacy: return .shield
        case .ai: return .sparkle
        case .shortcuts: return .keyboard
        case .extensions: return .ext
        default: return .hammer
        }
    }
}
