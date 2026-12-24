// Licensed under GPL-3.0. See LICENSE.
//
//  General.swift
//  Nook
//
//  Created by Maciek Bagiński on 07/12/2025.
//

import SwiftUI
#if os(macOS)
import AppKit

#endif
import NookDesign
import NookSettings
import NookWeb

public struct SettingsGeneralTab: View {
    @AppStorage("SUAutomaticallyUpdate") private var autoUpdate = true
    // Ramble (16 Dec 2026): talk instead of typing. The keys are AlborRamble.Keys, in the app.
    @AppStorage("albor.ramble.enabled") private var rambleOn = true
    @AppStorage("albor.ramble.holdKey") private var rambleKey = "rightOption"
    @AppStorage("albor.ramble.ai") private var rambleAI = true
    @Environment(TabsController.self) private var tabs
    @Environment(NookSettingsService.self) var nookSettings
    @State private var showingAddSite = false
    @State private var showingAddEngine = false

    public init() {}

    /// The provider list, shared by both platforms' spellings of the row.
    @ViewBuilder
    private func searchEnginePicker(_ settings: NookSettingsService) -> some View {
        @Bindable var settings = settings
        Picker("Default search engine", selection: $settings.searchEngineId) {
            ForEach(SearchProvider.allCases) { provider in
                Text(provider.displayName).tag(provider.rawValue)
            }
            ForEach(nookSettings.customSearchEngines) { engine in
                Text(engine.name).tag(engine.id.uuidString)
            }
        }
    }

    public var body: some View {
        @Bindable var settings = nookSettings
        Form {
            #if os(macOS)
            // Ramble: talk and it is typed, cleaned up and, in the notes, organised.
            Section {
                Toggle("Ramble", isOn: $rambleOn)
                if rambleOn {
                    Picker("Hold to talk", selection: $rambleKey) {
                        Text("Right Option ⌥").tag("rightOption")
                        Text("Right Command ⌘").tag("rightCommand")
                        Text("Fn").tag("function")
                        Text("Off").tag("off")
                    }
                    Toggle("Tidy with your AI", isOn: $rambleAI)
                }
            } header: {
                Text("Voice")
            } footer: {
                Text("Press the mic in the search bar or the notes, or hold the key and talk; let go and it's typed where the cursor is. Speech is recognised on this Mac where your language allows it. With Tidy on and an AI provider set up, it's cleaned up, and in the notes set out as lists; without one, Albor does a plain clean.")
            }

            // Quitting and Sparkle updates are both macOS-only concepts.
            Section {
                Toggle("Warn before quitting Albor", isOn: $settings.askBeforeQuit)
                // Albor: Sparkle reads this key: download and install updates on their own.
                Toggle("Automatically update Albor", isOn: $autoUpdate)
            }

            // Albor: the Search benchmark's quick wins.
            AlborBrowsingSettings()
            AlborDownloadSettings()
            AlborAnywhereSettings()
            AlborSyncSettings()

            Section {
                Toggle("Keep videos playing in the sidebar", isOn: $settings.autoPictureInPicture)
            } footer: {
                Text("Leaving a tab with a playing video moves it into a small window above the sidebar media controls.")
            }
            #endif

            Section {
                Toggle("Nest tabs opened from links", isOn: $settings.nestTabsFromLinks)
            } footer: {
                Text("A tab opened from a link sits under the page that opened it, and Back returns to that page.")
            }

            Section {
                Picker("Tab Management", selection: Binding(
                    get: { nookSettings.tabManagementMode },
                    set: { nookSettings.tabManagementMode = $0 }
                )) {
                    ForEach(TabManagementMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                Picker("On Startup", selection: Binding(
                    get: { nookSettings.startupLoadMode },
                    set: { nookSettings.startupLoadMode = $0 }
                )) {
                    ForEach(StartupLoadMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                Button("Put All Inactive Tabs to Sleep") {
                    tabs.unloadAllHidden()
                }
            } header: {
                Text("Performance")
            } footer: {
                VStack(alignment: .leading, spacing: NookDesign.Spacing.xs) {
                    Label(
                        nookSettings.tabManagementMode.description,
                        systemImage: nookSettings.tabManagementMode.icon
                    )
                    Label(nookSettings.startupLoadMode.description, systemImage: "power")
                }
            }

            Section {
                Picker("Archive tabs after", selection: $settings.archiveAfter) {
                    Text("12 hours").tag(12)
                    Text("24 hours").tag(24)
                    Text("7 days").tag(168)
                    Text("30 days").tag(720)
                    Text("Never").tag(0)
                }
            } footer: {
                Text("Tabs you haven't opened in that long move to the Archive. Pinned tabs and favourites stay put.")
            }

            Section {
                #if os(macOS)
                LabeledContent("Default search engine") {
                    HStack(spacing: NookDesign.Spacing.md) {
                        searchEnginePicker(settings)
                            .labelsHidden()

                        Button {
                            showingAddEngine = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                #else
                // A picker inside a LabeledContent's trailing slot gets squeezed
                // to "G...gle" at phone width. The Form's own picker row does not,
                // so the add button takes a row of its own.
                searchEnginePicker(settings)
                Button("Add Search Engine…") { showingAddEngine = true }
                #endif

                if let selected = nookSettings.customSearchEngines.first(where: { $0.id.uuidString == nookSettings.searchEngineId }) {
                    LabeledContent {
                        Button("Remove") {
                            nookSettings.customSearchEngines.removeAll { $0.id == selected.id }
                            nookSettings.searchEngineId = SearchProvider.google.rawValue
                        }
                        .foregroundStyle(.red)
                        .buttonStyle(.plain)
                    } label: {
                        Text(selected.name)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Search")
            }

            Section {
                ForEach(nookSettings.siteSearchEntries) { entry in
                    LabeledContent {
                        HStack(spacing: NookDesign.Spacing.md) {
                            Text(entry.domain)
                                .foregroundStyle(.secondary)
                            Button {
                                nookSettings.siteSearchEntries.removeAll { $0.id == entry.id }
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                        }
                    } label: {
                        Label {
                            Text(entry.name)
                        } icon: {
                            Circle()
                                .fill(entry.color)
                                .frame(
                                    width: NookDesign.Size.statusDot,
                                    height: NookDesign.Size.statusDot
                                )
                        }
                    }
                }

                Button {
                    showingAddSite = true
                } label: {
                    Label("Add Site", systemImage: "plus")
                }

                Button("Reset to Defaults") {
                    nookSettings.siteSearchEntries = SiteSearchEntry.defaultSites
                }
            } header: {
                Text("Site Search")
            } footer: {
                Text("Type a prefix in the command palette and press Tab to search a site directly.")
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showingAddSite) {
            SiteSearchEntryEditor(entry: nil) { newEntry in
                nookSettings.siteSearchEntries.append(newEntry)
            }
        }
        .sheet(isPresented: $showingAddEngine) {
            CustomSearchEngineEditor { newEngine in
                nookSettings.customSearchEngines.append(newEngine)
            }
        }
    }
}

// MARK: - Custom Search Engine Editor

struct CustomSearchEngineEditor: View {
    let onSave: (CustomSearchEngine) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var urlTemplate: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.xl) {
            Text("Add Custom Search Engine")
                .font(NookDesign.Font.heading)

            Form {
                Section {
                    TextField("Name (e.g. Startpage)", text: $name)
                    TextField("URL Template (use %@ for query)", text: $urlTemplate)
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.bordered)
                Button("Save") {
                    let engine = CustomSearchEngine(
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        urlTemplate: urlTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                    onSave(engine)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.isEmpty || urlTemplate.isEmpty)
            }
        }
        .padding(NookDesign.Spacing.xxl)
        .frame(width: NookDesign.Size.sheetSmallWidth)
    }
}

#if os(macOS)
/// Albor: Browsing (videos, Backspace, page zoom).
struct AlborBrowsingSettings: View {
    @AppStorage(AlborPrefs.Key.videosWaitForClick) private var videosWait = false
    @AppStorage(AlborPrefs.Key.backspaceGoesBack) private var backspace = false
    @AppStorage(AlborPrefs.Key.defaultPageZoom) private var zoom = 1.0
    @AppStorage(AlborPrefs.Key.videoKeys) private var videoKeys = true
    @AppStorage(AlborBookmarkStore.mergedKey) private var mergedBookmarks = false

    var body: some View {
        Section {
            Toggle("Videos wait for a click", isOn: $videosWait)
            Toggle("Backspace goes back", isOn: $backspace)
            Toggle("Space and arrow keys control videos", isOn: $videoKeys)
            Toggle("Show every space's bookmarks together", isOn: $mergedBookmarks)
            Picker("Page zoom", selection: $zoom) {
                ForEach(AlborPrefs.zoomSteps, id: \.self) { step in
                    Text(step.formatted(.percent.precision(.fractionLength(0)))).tag(step)
                }
            }
        } header: {
            Text("Browsing")
        } footer: {
            Text("Videos don't start by themselves, even muted, unless a site's Auto-Play is set in Site Controls. ⌫ goes back a page and ⇧⌫ forward when you aren't typing. After a click on a video, Space plays or pauses it and ← → skip five seconds. Page zoom is where every site starts; ⌘+ and ⌘− are still kept per site. Backspace applies to pages opened after a change. Bookmarks belong to their space; together, each space's are a folder of their own.")
        }
    }
}

/// Albor: Downloads (folder, ask each time).
struct AlborDownloadSettings: View {
    @AppStorage(AlborPrefs.Key.downloadsFolder) private var folder = ""
    @AppStorage(AlborPrefs.Key.askWhereToSave) private var ask = false

    var body: some View {
        Section("Downloads") {
            LabeledContent("Save to") {
                HStack(spacing: NookDesign.Spacing.md) {
                    Text(AlborPrefs.downloadsFolder?.lastPathComponent ?? "Downloads")
                        .foregroundStyle(.secondary)
                        .id(folder)
                    Button("Change…", action: choose)
                }
            }
            Toggle("Ask where to save each file", isOn: $ask)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = AlborPrefs.downloadsFolder
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        folder = url.path
    }
}
#endif

#if os(macOS)
/// Albor: a key from any app, email links, exporting spaces.
struct AlborAnywhereSettings: View {
    @AppStorage(AlborPrefs.Key.globalShortcut) private var shortcut = ""
    @AppStorage(AlborPrefs.Key.webmail) private var webmail = ""

    var body: some View {
        Section {
            Picker("Open the address field from any app", selection: $shortcut) {
                Text("Off").tag("")
                Text("⌥ Space").tag("optionSpace")
                Text("⌃ Space").tag("controlSpace")
                Text("⌥⌘ Space").tag("optionCommandSpace")
            }
            Picker("Email links open in", selection: $webmail) {
                Text("Your Mac's mail app").tag("")
                ForEach(AlborWebmail.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
            }
            LabeledContent("Export spaces") {
                Button("Export…") { NotificationCenter.default.post(name: .alborExportSpaces, object: nil) }
            }
        } header: {
            Text("Everywhere")
        } footer: {
            Text("The key brings Albor forward with the address field open, as Spotlight does. Email links open your webmail's new message in a tab, with the address and subject filled in. Export writes every space, its pins, folders and open tabs to a bookmarks file any browser imports.")
        }
    }
}

public extension Notification.Name {
    /// Albor: Settings asks the app to export spaces.
    static let alborExportSpaces = Notification.Name("AlborExportSpaces")
}
#endif

#if os(macOS)
/// Albor: sync Macs through a folder (spaces, favorites, pinned tabs, settings).
struct AlborSyncSettings: View {
    @AppStorage(AlborFolderSync.Key.enabled) private var enabled = false
    @AppStorage(AlborFolderSync.Key.folder) private var folder = ""
    @State private var joining = false
    @State private var code = ""
    private var sync: AlborFolderSync { .shared }

    var body: some View {
        Section {
            AlborPrefToggle("Sync through a folder", detail: "Keeps spaces, favourites and bookmarks the same on your Macs", isOn: $enabled)
                .onChange(of: enabled) { _, on in
                    joining = false
                    code = ""
                    sync.resetSession(choosing: on && folder.isEmpty)
                    if on && folder.isEmpty { choose() }
                    sync.syncNow()
                }
            if enabled {
                LabeledContent("Folder") {
                    HStack(spacing: NookDesign.Spacing.md) {
                        Text(folder.isEmpty ? "None" : URL(fileURLWithPath: folder).lastPathComponent)
                            .foregroundStyle(.secondary)
                        Button("Choose…", action: choose)
                    }
                }
                if sync.ready {
                    if let displayed = sync.displayedCode {
                        VStack(alignment: .leading, spacing: NookDesign.Spacing.sm) {
                            Text("Save this code in your password manager")
                            Text(displayed).monospaced().textSelection(.enabled).privacySensitive()
                            Button("Hide sync code") { sync.hideCode() }
                        }
                    } else {
                        Button("Show sync code") { sync.showCode() }
                    }
                } else if joining || sync.needsCode {
                    VStack(alignment: .leading, spacing: NookDesign.Spacing.md) {
                        if sync.needsCode {
                            Text("Enter your sync code to keep syncing. You'll find it on your other Mac in Settings › General.")
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        HStack(spacing: NookDesign.Spacing.md) {
                            SecureField("Sync code", text: $code)
                            Button("Join with a sync code") {
                                sync.connect(code: code)
                                code = ""
                                joining = !sync.ready
                            }
                            .disabled(code.isEmpty)
                        }
                    }
                } else {
                    HStack(spacing: NookDesign.Spacing.md) {
                        Button("Start syncing") { sync.connect() }
                        Button("Join with a sync code") { joining = true }
                    }
                }
                if sync.oldFiles { Text("Update Albor on your other Mac to continue syncing") }
                LabeledContent("Status") {
                    if let problem = sync.problem {
                        Text(problem).foregroundStyle(.red)
                    } else if let last = sync.lastSync {
                        Text("Synced \(last.formatted(.relative(presentation: .named))) · \(sync.otherMacs == 1 ? "1 other Mac" : "\(sync.otherMacs) other Macs")")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Not yet").foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Your other Macs")
        } footer: {
            Text("Choose the same folder on each Mac, in iCloud Drive, Dropbox or a shared drive. Spaces, favourites, pinned tabs, bookmarks and selected appearance settings sync. Passwords, permissions and security settings stay on each Mac. The newest change wins.")
        }
        .onDisappear {
            code = ""
            sync.hideCode()
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Use This Folder"
        panel.message = "Choose a folder every Mac can reach, such as one in iCloud Drive."
        if panel.runModal() == .OK, let url = panel.url {
            if folder != url.path {
                joining = false
                code = ""
                sync.resetSession(choosing: true)
                folder = url.path
            }
            sync.syncNow()
        } else if folder.isEmpty {
            enabled = false
        }
    }
}
#endif
