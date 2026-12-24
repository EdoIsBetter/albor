// Licensed under GPL-3.0. See LICENSE.
//
//  Shortcuts.swift
//  Nook
//
//  Created by Maciek Bagiński on 03/08/2025.
//

import SwiftUI
import NookDesign
import NookUI

/// Settings › Shortcuts: the ones people change most, and a way to all of them.
struct AlborShortcutsSections: View {
    @Environment(KeyboardShortcutManager.self) private var manager
    @Environment(\.alborSettingsQuery) private var query
    @State private var websitesFirst = WebsiteShortcutProfile.isFeatureEnabled
    @State private var confirmingReset = false

    private static let mostUsed: [ShortcutAction] = [.newTab, .closeTab, .undoCloseTab, .focusAddressBar, .toggleSidebar,
                                                     .bookmarkPage, .findInPage, .toggleAIAssistant]

    var body: some View {
        // Searching looks through all of them.
        let shown = query.isEmpty ? Self.mostUsed.compactMap { manager.shortcut(for: $0) } : manager.shortcuts
        Section(query.isEmpty ? "Most used" : "All shortcuts") {
            ForEach(shown, id: \.action) { ShortcutRowView(shortcut: $0) }
            AlborPrefPaneButton("All shortcuts", find: "keyboard keys", pane: .shortcuts)
        }
        Section {
            AlborPrefToggle("Let sites use their own shortcuts first", isOn: $websitesFirst)
                .onChange(of: websitesFirst) { _, on in WebsiteShortcutProfile.isFeatureEnabled = on }
            AlborPrefButton("Put every shortcut back", "Reset\u{2026}") { confirmingReset = true }
                .confirmationDialog("Put every shortcut back to how Albor came?", isPresented: $confirmingReset) {
                    Button("Reset", role: .destructive) { manager.resetToDefaults() }
                }
        } header: {
            Text("Sites")
        } footer: {
            Text("Opening, closing and switching tabs and windows always stay with Albor.")
        }
    }
}

struct ShortcutsSettingsView: View {
    @State private var searchText = ""
    @Environment(KeyboardShortcutManager.self) var keyboardShortcutManager

    private var shortcutsByCategory: [ShortcutCategory: [KeyboardShortcut]] {
        let matching = keyboardShortcutManager.shortcuts.filter {
            searchText.isEmpty || $0.action.displayName.localizedCaseInsensitiveContains(searchText)
        }
        return Dictionary(grouping: matching, by: { $0.action.category })
    }

    var body: some View {
        Form {
            Section {
                SidebarMenuSearchField(prompt: "Search shortcuts...", text: $searchText)
            }

            ForEach(ShortcutCategory.allCases, id: \.self) { category in
                if let categoryShortcuts = shortcutsByCategory[category], !categoryShortcuts.isEmpty {
                    Section(category.displayName) {
                        ForEach(categoryShortcuts, id: \.action) { shortcut in
                            ShortcutRowView(shortcut: shortcut)
                        }
                    }
                }
            }
        }
        .alborSettingsForm()
    }
}

// MARK: - Shortcut Row

private struct ShortcutRowView: View {
    let shortcut: KeyboardShortcut
    @Environment(KeyboardShortcutManager.self) var keyboardShortcutManager

    private var keys: KeyCombination? {
        shortcut.isEnabled && !shortcut.keyCombination.key.isEmpty ? shortcut.keyCombination : nil
    }

    var body: some View {
        LabeledContent(shortcut.action.displayName) {
            if shortcut.isCustomizable {
                ShortcutRecorderView(
                    keyCombination: keys,
                    action: shortcut.action,
                    shortcutManager: keyboardShortcutManager,
                    onRecord: { keyboardShortcutManager.updateShortcut(action: shortcut.action, keyCombination: $0) }
                )
            } else {
                Text(keys?.displayString ?? "(none)")
                    .foregroundStyle(.secondary)
            }
        }
        .containerValue(\.alborSetting, shortcut.action.displayName)
    }
}
