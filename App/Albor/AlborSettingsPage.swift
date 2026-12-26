// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSettingsPage.swift
//  Albor
//
//  Settings in the page card of a tab (owner, 22 Dec 2026): ten sections in a list on the left, a search field
//  that shows the real settings, and one column of plain rows beside them. A narrow page has the sections on top.
//  Each section opens with a header that shows how things stand; the rows stay plain on lifted cards.
//

import SwiftUI
import NookDesign
import NookSettings
import NookTabsCore
import NookUI
import NookWeb

struct AlborSettingsPage: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var nookSettings
    @AppStorage(AlborPrefs.Key.pageCardFullScreen) private var cardInFullScreen = true
    @State private var query = ""
    @State private var found = 0
    #if DEBUG
    @AppStorage("albor.debug.settings") private var debugOpen = ""
    #endif
    @FocusState private var searchFocused: Bool

    private var navigation: SettingsNavigation { .shared }
    private var words: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var sections: [SettingsTabs] {
        SettingsTabs.sections.filter { $0 != .extensions || browserManager.extensionManager != nil }
    }

    var body: some View {
        let section = navigation.currentSettingsTab.section
        GeometryReader { geo in
            let narrow = geo.size.width < Self.narrowWidth
            if narrow {
                VStack(spacing: 0) {
                    top(section: section)
                    content(section: section, leading: 20, trailing: 20, top: 14, centred: true)
                }
            } else {
                // The list is a pane of the window's own glass, flush with the page's left, top and bottom in every
                // layout (owner, 23 Dec 2026); the settings stand in the middle of the rest.
                HStack(alignment: .top, spacing: 0) {
                    list(section: section)
                        .frame(width: Self.paneWidth)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .background { AlborSettingsListShade() }
                        .overlay(alignment: .trailing) {
                            NookDesign.Surface.glassEdge.frame(width: NookDesign.Size.hairlineWidth).allowsHitTesting(false)
                        }
                        .overlay(alignment: .leading) {
                            if besideSidebar {
                                NookDesign.Surface.glassEdge.frame(width: NookDesign.Size.hairlineWidth).allowsHitTesting(false)
                            }
                        }
                        .spaceThemeAppearance(windowState.spaceDraftTheme ?? AlborFloatingCard.theme(windowState, browserManager.tabs))
                    content(section: section, leading: Self.margin, trailing: Self.margin, top: Self.topInset, centred: true,
                            room: geo.size.width - Self.paneWidth - 2 * Self.margin)
                }
            }
        }
        .clipped()
        // Plain grey in every space (owner, 22 Dec 2026): a wash of the space's colour turned brown on a warm one.
        // Cut out under the list, where the window's glass shows through (owner, 23 Dec 2026: glass where it makes sense).
        .background {
            GeometryReader { geo in
                AlborSettingsMetrics.page.padding(.leading, geo.size.width < Self.narrowWidth ? 0 : Self.paneWidth)
            }
        }
        .environment(\.alborSpaceTint, nil)   // the search field and other filled controls stay grey too
        .background {
            Button("") { searchFocused = true }.keyboardShortcut("f", modifiers: .command).opacity(0).accessibilityHidden(true)
        }
        // A card asked for a row: show the page it is on, not a search left open.
        .onChange(of: AlborSettingsFocus.shared.token) { query = "" }
        #if DEBUG
        // For snapshots: scripts/albor/cmd "pref:albor.debug.settings=find:dark" (or pane:filters) opens a search or an inner page.
        .onChange(of: debugOpen) { _, word in
            query = word.hasPrefix("find:") ? String(word.dropFirst(5)) : ""
            navigation.panes = AlborSettingsPane.allCases.filter { "pane:\($0)" == word }
        }
        #endif
    }

    /// Edge to edge with the sidebar on the left: the list and the sidebar are one glass, so a line parts them
    /// (owner, 23 Dec 2026). As a card, the card's own edge does.
    private var besideSidebar: Bool {
        _ = cardInFullScreen   // read here so a change redraws the list
        return windowState.sidebarShown && nookSettings.sidebarPosition == .left
            && !AlborLayout.pageIsCard(in: windowState.id, settings: nookSettings)
    }

    /// Below this the sections show as icons, with the open one's name beside it.
    private static let narrowWidth: CGFloat = 760
    /// The rows' 196 and 10 at both sides.
    private static let paneWidth: CGFloat = 216
    private static let margin: CGFloat = 28
    /// The search field and the first card start on one line, this far down.
    private static let topInset: CGFloat = 18

    // MARK: The sections

    private func list(section: SettingsTabs) -> some View {
        ScrollView {
            VStack(spacing: 2) {
                searchField.padding(.bottom, 10)
                ForEach(sections, id: \.self) { item in
                    AlborSettingsSectionRow(section: item, selected: item == section && words.isEmpty) { open(item) }
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, Self.topInset)
            .padding(.bottom, 10)
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
    }

    private func open(_ section: SettingsTabs) {
        query = ""
        navigation.currentSettingsTab = section
    }

    private func top(section: SettingsTabs) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(sections, id: \.self) { item in
                    AlborSettingsSectionButton(section: item, selected: item == section && words.isEmpty) { open(item) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 12)
            searchField
                .frame(maxWidth: AlborSettingsMetrics.width)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            AlborIcon(.search, size: 14, animated: false).foregroundStyle(.secondary).frame(width: 18)
            TextField("Find a setting", text: $query)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onExitCommand { query = ""; searchFocused = false }
            if query.isEmpty {
                Text("\u{2318}F").font(NookDesign.Font.caption).foregroundStyle(.tertiary).accessibilityHidden(true)
            } else {
                Button { query = "" } label: { AlborIcon(.close, size: 12).contentShape(AlborHitArea()) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear the search")
            }
        }
        .font(NookDesign.Font.bodyRegular)
        .padding(.horizontal, 10)
        .frame(height: 34)
        // Quieter than the cards: it helps, it isn't the subject.
        .background(Color.primary.opacity(0.06), in: NookDesign.Radius.shape(NookDesign.Radius.lg))
    }

    // MARK: The column

    @ViewBuilder
    private func content(section: SettingsTabs, leading: CGFloat, trailing: CGFloat, top: CGFloat, centred: Bool, room: CGFloat = 0) -> some View {
        let two = room >= AlborSettingsMetrics.twoFrom && words.isEmpty
        if words.isEmpty, let pane = navigation.panes.last {
            VStack(spacing: 0) {
                back(to: section, from: pane)
                    .frame(maxWidth: AlborSettingsMetrics.width, alignment: .leading)
                    .padding(.leading, leading)
                    .padding(.trailing, trailing)
                    .padding(.top, centred ? 0 : top - 6)
                    .frame(maxWidth: .infinity, alignment: centred ? .center : .leading)
                if pane.scrollsItself {
                    paneView(pane)
                        .scrollContentBackground(.hidden)
                        .frame(maxWidth: AlborSettingsMetrics.width)
                        .padding(.leading, leading)
                        .padding(.trailing, trailing)
                        .padding(.top, 14)
                        .frame(maxWidth: .infinity, alignment: centred ? .center : .leading)
                } else {
                    column(leading: leading, trailing: trailing, top: 14, centred: centred) { paneView(pane) }.id(pane)
                }
            }
            .environment(\.alborOpenSettingsPane) { navigation.panes.append($0) }
        } else {
            column(leading: leading, trailing: trailing, top: top, centred: centred, width: two ? AlborSettingsMetrics.twoWidth : AlborSettingsMetrics.width) {
                if words.isEmpty {
                    sectionForm(section)
                } else {
                    results
                }
            }
            // Each section opens at its top.
            .id(words.isEmpty ? section.rawValue : "search")
            .environment(\.alborSettingsColumns, two ? 2 : 1)
            .environment(\.alborOpenSettingsPane) { pane in
                query = ""
                if let home = pane.home { navigation.currentSettingsTab = home }
                navigation.panes = [pane]
            }
        }
    }

    private func column(leading: CGFloat, trailing: CGFloat, top: CGFloat, centred: Bool, width: CGFloat = AlborSettingsMetrics.width, @ViewBuilder _ page: () -> some View) -> some View {
        let page = page()
        return ScrollViewReader { proxy in
            ScrollView {
                // One column: a section can be more than one view (the orb, the gold mark), which ScrollView alone would overlap.
                VStack(spacing: 0) { page }
                    .frame(maxWidth: width)
                    .padding(.leading, leading)
                    .padding(.trailing, trailing)
                    .padding(.top, top)
                    .padding(.bottom, 56)
                    .frame(maxWidth: .infinity, alignment: centred ? .center : .leading)
            }
            // Rows fade out under the top instead of being cut.
            .overlay(alignment: .top) {
                LinearGradient(colors: [AlborSettingsMetrics.page, AlborSettingsMetrics.page.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 12)
                    .allowsHitTesting(false)
            }
            .task(id: AlborSettingsFocus.shared.token) {
                guard let row = AlborSettingsFocus.shared.rowTitle else { return }
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                withAnimation(NookDesign.Motion.quick) { proxy.scrollTo(AlborSettingsFocus.rowID(row), anchor: .center) }
                AlborSettingsFocus.shared.consume()
            }
        }
    }

    private func back(to section: SettingsTabs, from pane: AlborSettingsPane) -> some View {
        HStack(spacing: 8) {
            Button { navigation.panes.removeLast() } label: {
                HStack(spacing: 4) {
                    AlborIcon(.back, size: 14)
                    Text(navigation.panes.dropLast().last?.title ?? section.name)
                }
                .font(NookDesign.Font.body)
                .foregroundStyle(.secondary)
                .frame(height: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to \(navigation.panes.dropLast().last?.title ?? section.name)")
            Text(pane.title).font(NookDesign.Font.heading).accessibilityAddTraits(.isHeader)
        }
        .padding(.top, 6)
    }

    /// Every section's rows that match, live, each group under where it lives.
    private var results: some View {
        VStack(spacing: 0) {
            ForEach(sections, id: \.self) { sectionForm($0) }
            if found == 0 {
                Text("Nothing found. Try another word.")
                    .font(NookDesign.Font.bodyRegular)
                    .foregroundStyle(.secondary)
                    .padding(.top, 40)
            }
        }
        .environment(\.alborSettingsQuery, words)
        .environment(\.alborSettingsWords, AlborSettingsIndex.wordsByRow)
        .onPreferenceChange(AlborSettingsFoundKey.self) { count in
            Task { @MainActor in found = count }
        }
    }

    private func sectionForm(_ section: SettingsTabs) -> some View {
        AlborSettingsSectionForm(section: section)
            .environment(\.alborSettingsPageName, section.name)
    }

    @ViewBuilder
    private func paneView(_ pane: AlborSettingsPane) -> some View {
        switch pane {
        case .cookies: CookieManagementView(cookieManager: browserManager.cookieManager)
        case .cache: CacheManagementView(cacheManager: browserManager.cacheManager)
        case .siteData: PrivacySettingsView(cookieManager: browserManager.cookieManager, cacheManager: browserManager.cacheManager)
        case .passwords: AlborPasswordsSettingsView()
        case .filters: SettingsAdBlockerTab()
        case .youTube: AlborYouTubePage()
        case .downloadSites: AlborDownloadSitesPage()
        case .linkRules: LinksSettingsView(rulesOnly: true)
        case .shortcuts: ShortcutsSettingsView()
        case .memory: Form { AlborMemorySection() }.alborSettingsForm()
        case .selection: Form { AlborSelectionSettingsSection() }.alborSettingsForm()
        case .aiServices: SettingsAIServicesPage()
        case .translation: AlborTranslationPage()
        }
    }
}

extension AlborSettingsPane {
    var title: String {
        switch self {
        case .cookies: return "Cookies"
        case .cache: return "Cache"
        case .siteData: return "Cookies and site data"
        case .passwords: return "Saved passwords"
        case .filters: return "What gets blocked"
        case .youTube: return "YouTube"
        case .downloadSites: return "Download button"
        case .linkRules: return "Sites and spaces"
        case .shortcuts: return "All shortcuts"
        case .memory: return "Notes it has kept"
        case .selection: return "When you select text"
        case .aiServices: return "Other AI services"
        case .translation: return "Translation"
        }
    }

    /// The section it belongs to, for a pane opened from the search results.
    var home: SettingsTabs? {
        switch self {
        case .cookies, .cache, .siteData, .passwords, .filters: return .privacy
        case .youTube, .downloadSites, .linkRules, .aiServices: return .advanced
        case .shortcuts: return .shortcuts
        case .memory, .selection: return .ai
        case .translation: return .general
        }
    }

    /// These hold a long list with its own scrolling.
    var scrollsItself: Bool { self == .cookies || self == .cache }
}

/// Over the glass under the list, so it stands apart from the sidebar (owner, 23 Dec 2026): a little darker in the
/// dark, a little lighter in the light.
private struct AlborSettingsListShade: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        (scheme == .dark ? Color.black.opacity(0.18) : Color.white.opacity(0.4)).allowsHitTesting(false)
    }
}

/// One of the ten sections in the list, as tall and as round as a row of the window's own sidebar.
private struct AlborSettingsSectionRow: View {
    let section: SettingsTabs
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                AlborIcon(section.alborIcon, size: 16, filled: selected)
                    .environment(\.alborIconHover, hovering)
                    .foregroundStyle(selected ? .primary : .secondary)
                    .frame(width: 18)
                Text(section.name).font(NookDesign.Font.body).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .nookTabSurface(selected: selected, hovered: hovering)   // the glass of the tab you're on
        }
        .buttonStyle(.plain)
        .onHoverTracking { hovering = $0 }
        .animation(NookDesign.Motion.hover(hovering), value: hovering)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// One of the ten sections on top of a narrow page: its icon, and the open one's name.
private struct AlborSettingsSectionButton: View {
    let section: SettingsTabs
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                icon
                if selected { name }
            }
            .padding(.horizontal, selected ? 12 : 0)
            .frame(maxWidth: selected ? nil : 40)
            .frame(height: 36)
            .nookTabSurface(selected: selected, hovered: hovering)
        }
        .buttonStyle(.plain)
        .onHoverTracking { hovering = $0 }
        .animation(NookDesign.Motion.hover(hovering), value: hovering)
        .help(!selected ? section.name : "")
        .accessibilityLabel(section.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var icon: some View {
        AlborIcon(section.alborIcon, size: 18, filled: selected)
            .environment(\.alborIconHover, hovering)
            .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
    }

    private var name: some View {
        Text(section.name)
            .font(selected ? NookDesign.Font.captionStrong : NookDesign.Font.caption)
            .foregroundStyle(selected ? .primary : .secondary)
            .lineLimit(1)
            .fixedSize()
    }
}

/// One section's rows.
private struct AlborSettingsSectionForm: View {
    let section: SettingsTabs
    @Environment(\.alborSettingsQuery) private var query

    var body: some View {
        // Appearance opens with its own large picture.
        if query.isEmpty, section != .appearance { AlborSettingsSectionHeader(section: section) }
        switch section {
        case .spaces: SpacesSettingsView()
        case .extensions: ExtensionSetsSettingsView()
        case .general:
            Form { AlborGeneralSections(tidyNote: TabOrganizationModel.unavailableNote, showAbout: AlborAbout.show) }
                .alborSettingsForm()
            // The brand's own corner: the gold mark at the foot of the first section.
            if query.isEmpty { AlborSettingsSignature().padding(.top, 40) }
        case .appearance: Form { AlborAppearanceSections() }.alborSettingsForm()
        case .tabs: Form { AlborTabsSections() }.alborSettingsForm()
        case .search: Form { AlborSearchSections() }.alborSettingsForm()
        case .privacy: Form { AlborPrivacySections() }.alborSettingsForm()
        case .ai:
            Form { AlborAISections() }.alborSettingsForm()
        case .shortcuts: Form { AlborShortcutsSections() }.alborSettingsForm()
        default: Form { AlborSiteSections(); AlborDeveloperSections() }.alborSettingsForm()
        }
    }
}

/// The gold mark and the name. Opens About Albor.
private struct AlborSettingsSignature: View {
    @State private var hovering = false
    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }

    var body: some View {
        Button(action: AlborAbout.show) {
            VStack(spacing: 4) {
                AlborMark(glyph: 28)
                AlborWordmark(size: 17)
            }
            .opacity(hovering ? 1 : 0.85)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHoverTracking { hovering = $0 }
        .frame(maxWidth: .infinity)
        .accessibilityLabel("About Albor, version \(version)")
    }
}

/// How things stand in each section, in a few words. It says only what the settings below say.
private struct AlborSettingsSectionHeader: View {
    let section: SettingsTabs
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(TabsController.self) private var tabs
    @Environment(\.nookSettings) private var nookSettings
    @Environment(\.alborOpenSettingsPane) private var open
    @AppStorage("albor.tabLayout") private var tabLayout = "sidebar"
    @AppStorage(NookDesign.Tab.roomierKey) private var roomier = false

    private var spaces: [SpaceRecord] { tabs.orderedSpaces.filter { !$0.isAgent } }
    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }

    var body: some View {
        switch section {
        case .general:
            AlborSettingsHeader("Albor", "Version \(version)") {
                Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(width: 60, height: 60).padding(-4)
            } trailing: {
                Button("About Albor", action: AlborAbout.show)
            }
        case .tabs:
            let top = tabLayout == "top", right = nookSettings.sidebarPosition == .right
            AlborSettingsHeader(top ? "Tabs across the top" : right ? "Tabs down the right" : "Tabs down the left",
                                "Where your tabs sit, and what they show") {
                AlborWindowPreview(space: front, top: top, right: right, edge: nookSettings.hideWebContentBorder,
                                   roomier: roomier, width: 92)
            }
        case .search:
            AlborSettingsHeader("Searching with \(engine)", "Type a site, a question or a few words in the address field") {
                AlborSettingsTile(.search)
            }
        case .spaces:
            AlborSettingsHeader(spaces.count == 1 ? "One space" : "\(spaces.count) spaces", "Each keeps its own tabs, colour and sign-ins if you like") {
                AlborSettingsTile(.spaces)
            }
        case .privacy:
            let on = nookSettings.adBlockerEnabled
            AlborSettingsHeader(on ? "You're protected" : "Blocking is off",
                                on ? "Ads and trackers are blocked in every window" : "Ads and trackers can load on every site") {
                AlborSettingsTile(.shield)
            } trailing: {
                Button("See what's blocked") { open(.filters) }
            }
        case .ai:
            // The AI's own metal orb, at rest. The picture is wider than its place, for the mist round it.
            AlborSettingsHeader("Albor AI", "Free, and private on this Mac") {
                Image("AlborOrbStill").resizable().frame(width: 52 * 1.84, height: 52 * 1.84).frame(width: 52, height: 52)
            }
        case .shortcuts:
            AlborSettingsHeader("Keyboard shortcuts", "Change any of them to the keys you like") { AlborSettingsTile(.keyboard) }
        case .extensions:
            let on = browserManager.extensionManager?.installedExtensions.filter(\.isEnabled).count ?? 0
            AlborSettingsHeader(on == 0 ? "No extensions on" : on == 1 ? "One extension on" : "\(on) extensions on",
                                "Small add-ons from the Chrome, Firefox and Safari stores") { AlborSettingsTile(.ext) }
        default:
            AlborSettingsHeader("Advanced", "For single sites, and for people who build them") { AlborSettingsTile(.hammer) }
        }
    }

    private var front: SpaceRecord? {
        let id = tabs.windowRegistry.activeWindow?.spaceID
        return spaces.first { $0.id == id } ?? spaces.first
    }

    private var engine: String {
        SearchProvider(rawValue: nookSettings.searchEngineId)?.displayName
            ?? nookSettings.customSearchEngines.first { $0.id.uuidString == nookSettings.searchEngineId }?.name ?? "Google"
    }
}
