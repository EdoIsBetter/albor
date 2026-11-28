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

    func matches(_ query: String) -> Bool {
        let term = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !term.isEmpty else { return true }
        return name.lowercased().contains(term)
            || searchKeywords.contains { $0.contains(term) }
    }

    var iconColor: Color {
        switch self {
        case .general: return .gray
        case .appearance: return .pink
        case .ai: return .purple
        case .privacy: return .blue
        case .passwords: return .yellow
        case .adBlocker: return .green
        case .tweaks: return .orange
        case .links: return .mint
        case .spaces: return .cyan
        case .shortcuts: return .indigo
        case .extensions: return .teal
        case .developer: return .gray
        }
    }

    /// Sidebar groups, separated by visual spacing. A titled group gets a section header.
    static var sidebarGroups: [(title: String?, tabs: [SettingsTabs])] {
        [
            (nil, [.general, .appearance]),
            (nil, [.ai]),
            (nil, [.privacy, .passwords, .adBlocker, .links]),
            (nil, [.spaces, .shortcuts, .extensions, .developer]),
            (nil, [.tweaks]),
        ]
    }
}
