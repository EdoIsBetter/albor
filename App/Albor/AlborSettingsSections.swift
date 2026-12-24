// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSettingsSections.swift
//  Albor
//
//  Settings › Privacy and Settings › AI (owner, 22 Dec 2026). The sections about Albor itself are in
//  NookUI's AlborSettingsPages.swift.
//

import AppKit
import SwiftUI
import NookDesign
import NookSettings
import NookUI
import NookWeb

// MARK: - Privacy

struct AlborPrivacySections: View {
    @Environment(\.alborSettingsQuery) private var query
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(\.nookSettings) private var nookSettings
    @AppStorage(AlborNavigationPolicy.httpsKey) private var httpsOnly = false
    @AppStorage(AlborPrefs.Key.offerToSavePasswords) private var offerSave = true
    @AppStorage(AlborPrefs.Key.fillSignIns) private var fill = true
    @AppStorage(AlborPrefs.Key.touchIDBeforeFilling) private var touchID = true
    @State private var confirmingClear = false

    private static let scopes: [(ProtectionScope, String)] = ProtectionScope.allCases.map { scope in
        switch scope {
        case .off: return (scope, "Off")
        case .privateWindows: return (scope, "Private windows")
        case .allWindows: return (scope, "All windows")
        }
    }

    var body: some View {
        @Bindable var settings = nookSettings
        Section("Tracking and ads") {
            AlborPrefToggle("Block ads and trackers", isOn: $settings.adBlockerEnabled)
                .onChange(of: nookSettings.adBlockerEnabled) { _, on in browserManager.contentBlockerManager.setEnabled(on) }
            // The section's header opens it; a search still finds it here.
            if !query.isEmpty {
                AlborPrefPaneButton("What gets blocked", detail: "The lists Albor blocks from, updated every day", pane: .filters)
            }
            AlborPrefPicker("Stop sites recognising your Mac", detail: "If a site breaks, turn it off for that site", Self.scopes,
                            selection: $settings.enhancedFingerprintingProtection)
            AlborPrefPicker("Remove tracking from links", Self.scopes, selection: $settings.removeTrackingFromLinks)
                .onChange(of: nookSettings.removeTrackingFromLinks) { browserManager.contentBlockerManager.prepareLinkCleaning() }
        }
        Section("Safe connections") {
            AlborPrefToggle("Warn me about sites that aren't secure", isOn: $settings.warnBeforeHTTP)
            AlborPrefToggle("Secure sites only", detail: "Asks before opening any other. Your router and other local addresses still open",
                            isOn: $httpsOnly)
        }
        Section("Passwords") {
            AlborPrefPaneButton("Saved passwords", pane: .passwords)
            AlborPrefToggle("Offer to save passwords", isOn: $offerSave)
            AlborPrefToggle("Fill in sign-ins", isOn: $fill)
            // Turning it off needs Touch ID itself.
            AlborPrefToggle("Ask for Touch ID first", isOn: Binding(
                get: { touchID },
                set: { enabled in
                    if enabled { touchID = true; return }
                    Task { @MainActor in
                        if await AlborFormsState.authenticate(reason: "turn off verification before filling passwords") { touchID = false }
                    }
                }))
        }
        Section("History and site data") {
            AlborPrefToggle("Search the text of pages I've read", detail: "Kept on this Mac, never from private windows",
                            isOn: $settings.searchPageTextInHistory)
                .onChange(of: nookSettings.searchPageTextInHistory) { _, on in
                    if !on { browserManager.historyManager.erasePageText() }
                }
            AlborPrefButton("Browsing history", "Clear\u{2026}") { confirmingClear = true }
                .confirmationDialog("Clear all your browsing history?", isPresented: $confirmingClear) {
                    Button("Clear History", role: .destructive) { browserManager.historyManager.clearHistory() }
                } message: {
                    Text("This can't be undone.")
                }
            AlborPrefPaneButton("Cookies and site data", "Manage\u{2026}", pane: .siteData)
        }
    }
}

// MARK: - AI

extension AlborControlLevel {
    /// As Settings says it.
    var settingsLabel: String {
        switch self {
        case .read: return "Do nothing, only look"
        case .askAll: return "Do nothing until I say yes"
        case .askRisky: return "Do small things"
        case .dontAsk: return "Do everything, with Undo"
        }
    }
}

/// What the person answered with "always" or "never" on a site; there only once there is one.
private struct AlborSiteRulesSection: View {
    private let store = AlborSiteRules.shared

    var body: some View {
        if !store.rules.isEmpty {
            Section {
                ForEach(store.rules.sorted { $0.id < $1.id }) { rule in
                    AlborPrefPicker("\u{201C}\(rule.button)\u{201D} on \(rule.site)", options(rule), selection: choice(rule))
                }
            } header: {
                Text("On these sites")
            } footer: {
                Text("From your answers when it asked. Buttons that pay or delete can only be never.")
            }
        }
    }

    private func options(_ rule: AlborSiteRules.Rule) -> [(String, String)] {
        (AlborSiteRules.mayBeAlways(rule.button) ? [("always", "Always")] : []) + [("never", "Never"), ("ask", "Ask me")]
    }

    private func choice(_ rule: AlborSiteRules.Rule) -> Binding<String> {
        Binding(get: { rule.verdict.rawValue }, set: { new in
            if let verdict = AlborSiteRules.Verdict(rawValue: new) {
                store.set(site: rule.site, button: rule.button, verdict)
            } else {
                store.remove(rule)
            }
        })
    }
}

extension AlborSiteRules {
    nonisolated static var limitOptions: [(Int, String)] { limits.map { ($0, $0 == 0 ? "Off" : written(Double($0))) } }

    func payDetail(limit: Int) -> String {
        guard limit > 0 else { return "Every payment asks" }
        let paid = paidThisMonth > 0 ? ". Paid this month: \(Self.written(paidThisMonth))" : ""
        return "Asks if the total isn't clear, or after \(Self.written(Double(limit * 10))) in a month" + paid
    }
}

struct AlborAISections: View {
    @Environment(\.nookSettings) private var nookSettings
    @Environment(KeyboardShortcutManager.self) private var shortcuts
    @AppStorage(AlborControlLevel.key) private var controlLevel = AlborControlLevel.default.rawValue
    @AppStorage(AlborSiteRules.payLimitKey) private var payLimit = 0
    @AppStorage(AlborAIAccess.sendPageInfoKey) private var sendPageInfo = true
    @AppStorage(AlborEmailSearch.key) private var emailService = "gmail"
    @AppStorage(AlborEmailSearch.customKey) private var emailSearchURL = ""
    @AppStorage(AlborMemory.key) private var memory = true
    @AppStorage(AlborAIAccess.textScaleKey) private var textScale = 1.0
    @AppStorage(AlborAIAccess.boldKey) private var bold = false
    @AppStorage(AlborAIAccess.largeButtonsKey) private var largeButtons = false
    @AppStorage(AlborAIAccess.escClosesKey) private var escCloses = true
    @AppStorage(AlborAIAccess.focusOnOpenKey) private var focusOnOpen = true
    @AppStorage(AlborAIAccess.announceKey) private var announce = true

    var body: some View {
        @Bindable var settings = nookSettings
        // The header above already says Albor AI; a heading keeps the two columns level.
        Section("What it can do") {
            AlborPrefToggle("Show Albor AI", isOn: $settings.showAIAssistant)
            AlborPrefPicker("Without asking, it may", detail: "It still asks before it sends, pays or deletes, unless you've said otherwise below",
                            AlborControlLevel.allCases.map { ($0.rawValue, $0.settingsLabel) }, selection: $controlLevel)
            AlborPrefPicker("Pay without asking, up to", detail: AlborSiteRules.shared.payDetail(limit: payLimit),
                            AlborSiteRules.limitOptions, selection: $payLimit)
                .onAppear { AlborSiteRules.shared.refreshMonth() }
            AlborPrefToggle("Send the page's address with my questions", detail: "And its title. Never from private windows", isOn: $sendPageInfo)
            AlborPrefPicker("Find emails in", AlborEmailSearch.options, selection: $emailService)
            if emailService == "custom" {
                AlborPrefRow("Search address", detail: "Search your mail once, copy the address of the results, and put %s where your words were",
                             trailing: { EmptyView() }) {
                    TextField("Search address", text: $emailSearchURL, prompt: Text("https://mail.example.com/search?q=%s"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Search address, with %s where the words go")
                }
            }
        }
        AlborSiteRulesSection()
        Section {
            if let note = TabOrganizationModel.unavailableNote {
                Text(note).font(NookDesign.Font.bodyRegular).foregroundStyle(.secondary)
            } else {
                AlborPrefToggle("Tidy tabs into groups", detail: "Right-click a space, or press \u{2318}\u{21E7}\u{2325}O", isOn: $settings.tabOrganizerEnabled)
                AlborPrefToggle("Shorten names of pinned tabs", isOn: $settings.autoRenamePinnedTabs)
                AlborPrefToggle("Sum up a link", detail: "Hold Shift while you point at it", isOn: $settings.linkPreviews)
            }
            AlborPrefPaneButton("When you select text", detail: "Improve, translate or sum up from the right-click menu", "Edit\u{2026}", pane: .selection)
        } header: {
            Text("Help around Albor")
        }
        Section {
            AlborPrefToggle("Remember what I tell it", detail: "Kept as notes on this Mac", isOn: $memory)
            AlborPrefPaneButton("Notes it has kept", pane: .memory)
        } header: {
            Text("Memory")
        } footer: {
            Text("Your AI's notes are sent with your messages to the company behind your plan. Albor AI, on this Mac, reads only \u{201C}About you\u{201D}. Private windows never use memory.")
        }
        Section {
            AlborPrefRow("Chat text size") {
                HStack(spacing: 8) {
                    if abs(textScale - 1) > 0.001 { Button("Reset") { textScale = 1 }.buttonStyle(.link) }
                    // No step: a stepped slider draws a tick per step. The value snaps to 5% instead.
                    Slider(value: Binding(get: { textScale }, set: { textScale = ($0 * 20).rounded() / 20 }), in: AlborAIAccess.textScales)
                        .labelsHidden()
                        .frame(width: 150)
                        .accessibilityLabel("Chat text size")
                        .accessibilityValue("\(Int((textScale * 100).rounded())) percent")
                    Text("\(Int((textScale * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                }
            }
            AlborPrefToggle("Bold text", isOn: $bold)
            AlborPrefToggle("Larger buttons", isOn: $largeButtons)
            AlborPrefToggle("Start typing when it opens", isOn: $focusOnOpen)
            AlborPrefToggle("Esc closes it", isOn: $escCloses)
            AlborPrefButton("Shortcut to open it", value: shortcuts.shortcut(for: .toggleAIAssistant)?.keyCombination.displayString, "Change\u{2026}") {
                AlborSettingsTab.show(.shortcuts)
            }
            AlborPrefToggle("Tell VoiceOver when it's working", isOn: $announce)
            AlborPrefButton("Contrast, transparency and motion", detail: "Albor follows your Mac", "Display settings\u{2026}") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?Display") { NSWorkspace.shared.open(url) }
            }
        } header: {
            Text("Reading and typing")
        }
    }
}
