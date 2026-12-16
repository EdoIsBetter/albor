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

enum SettingsTabs: String, Hashable, CaseIterable {
    case general
    case appearance
    case ai
    case privacy
    case passwords   // Albor: saved sign-ins (Search benchmark)
    case adBlocker
    case tweaks
    case links
    case spaces
    case shortcuts
    case extensions
    case developer

    var name: String {
        switch self {
        case .general: return "General"
        case .appearance: return "Appearance"
        case .ai: return "AI"
        case .privacy: return "Privacy"
        case .passwords: return "Passwords"
        case .adBlocker: return "Ad Blocker"
        case .tweaks: return "Tweaks"
        case .links: return "Links"
        case .spaces: return "Spaces"
        case .shortcuts: return "Shortcuts"
        case .extensions: return "Extensions"
        case .developer: return "Developer"
        }
    }

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .appearance: return "paintbrush"
        case .ai: return "sparkles"
        case .privacy: return "lock.shield"
        case .passwords: return "key"
        case .adBlocker: return "shield.lefthalf.filled"
        case .tweaks: return "wand.and.stars"
        case .links: return "link"
        case .spaces: return "square.on.square"
        case .shortcuts: return "keyboard"
        case .extensions: return "puzzlepiece.extension"
        case .developer: return "hammer"
        }
    }

    /// Albor: the brand's line icon (AlborIcons, 16 grid, 1.5 stroke), drawn plain: no tiles.
    var alborIcon: AlborIconName {
        switch self {
        case .general: return .gear
        case .appearance: return .eye
        case .ai: return .sparkle
        case .privacy: return .shield
        case .passwords: return .lock
        case .adBlocker: return .adblock
        case .tweaks: return .wand
        case .links: return .link
        case .spaces: return .spaces
        case .shortcuts: return .key
        case .extensions: return .ext
        case .developer: return .code
        }
    }

    /// Extra search terms, so a pane is findable by what it holds rather than only its name.
    var searchKeywords: [String] {
        switch self {
        case .general: return ["startup", "search engine", "tabs", "quit", "update"]
        case .appearance: return ["theme", "dark", "light", "sidebar"]
        case .ai: return ["gemini", "openrouter", "ollama", "mcp"]
        case .privacy: return ["cookies", "cache", "tracking", "website data"]
        case .passwords: return ["password", "sign in", "login", "keychain", "autofill", "touch id"]
        case .adBlocker: return ["ads", "filters", "blocking", "allowlist", "whitelist"]
        case .tweaks: return ["youtube", "shorts", "thumbnails", "sponsorblock", "facebook", "instagram", "reels", "download", "social media"]
        case .links: return ["air traffic control", "routing", "rules", "domains", "external", "mini window"]
        case .spaces: return ["accent", "colour", "color", "rename"]
        case .shortcuts: return ["keyboard", "keys", "hotkeys"]
        case .extensions: return ["web extensions", "chrome", "add-ons"]
        case .developer: return ["devtools", "inspector", "console", "network", "mcp", "browser control"]
        }
    }

    /// Albor: the sidebar shows six tabs; the rest are segments inside one of them.
    var host: SettingsTabs {
        switch self {
        case .links: return .general
        case .tweaks: return .appearance
        case .shortcuts: return .spaces
        case .passwords, .adBlocker: return .privacy
        case .developer: return .extensions
        default: return self
        }
    }

    /// The pages a sidebar tab holds, first the main one, rare options last under "Advanced".
    static func members(of host: SettingsTabs) -> [SettingsTabs] {
        switch host {
        case .general: return [.general, .links]
        case .appearance: return [.appearance, .tweaks]
        case .spaces: return [.spaces, .shortcuts]
        case .privacy: return [.privacy, .passwords, .adBlocker]
        case .extensions: return [.extensions, .developer]
        default: return [host]
        }
    }

    /// The label in the segmented control inside a tab.
    var segmentTitle: String {
        switch self {
        case .tweaks, .developer: return "Advanced"
        default: return name
        }
    }

    func matches(_ query: String) -> Bool {
        let term = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !term.isEmpty else { return true }
        return SettingsTabs.members(of: self).contains { member in
            member.name.lowercased().contains(term)
                || member.searchKeywords.contains { $0.contains(term) }
        }
    }

    /// Albor: six tabs. Everything a person looks for stays visible; only the developer-level
    /// and niche options sit behind each tab's "Advanced" segment.
    static var sidebarGroups: [(title: String?, tabs: [SettingsTabs])] {
        [
            (nil, [.general, .appearance, .spaces]),
            (nil, [.privacy, .ai]),
            (nil, [.extensions]),
        ]
    }

    /// Where a page's cards start, so the title and the segmented control line up with them.
    /// A grouped Form insets its cards 62 inside the 36 margin (measured); Appearance's own rows
    /// are padded to match, so every page starts at the same edge.
    static let pageInset: CGFloat = 36 + 62
    static func pageInset(for tab: SettingsTabs) -> CGFloat {
        pageInset
    }
}
