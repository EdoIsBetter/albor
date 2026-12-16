// Licensed under GPL-3.0. See LICENSE.
//
//  SettingsWindow.swift
//  Nook
//
//  Created by Bain Gurley on 26/03/2026.
//

import SwiftUI
import NookDesign
import NookUI

struct SettingsWindow: View {
    @EnvironmentObject var browserManager: BrowserManager
    @EnvironmentObject var gradientColorManager: GradientColorManager
    @Environment(\.nookSettings) var nookSettings

    private let windowSize = CGSize(width: 780, height: 540)
    @State private var query = ""

    // Back/forward walk every place visited, sidebar picks and sub-pane pushes alike.
    @State private var paths: [SettingsTabs: [SettingsSubPane]] = [:]
    @State private var back: [SettingsLocation] = []
    @State private var forward: [SettingsLocation] = []
    @State private var restoring = false

    private var location: SettingsLocation {
        let tab = SettingsNavigation.shared.currentSettingsTab
        return SettingsLocation(tab: tab, path: paths[tab] ?? [])
    }

    var body: some View {
        let navigation = SettingsNavigation.shared
        let tab = navigation.currentSettingsTab
        // A sidebar pick lands on the tab's root, like System Settings.
        let selection = Binding(
            get: { navigation.currentSettingsTab },
            set: { paths[$0] = []; navigation.currentSettingsTab = $0 }
        )
        // A fixed sidebar beside the page, not a NavigationSplitView, whose sidebar is glass.
        HStack(spacing: 0) {
            SettingsSidebar(selection: selection, query: $query)
            Rectangle().fill(NookDesign.Surface.hairline).frame(width: NookDesign.Size.hairlineWidth)
            SettingsDetailPane(
                tab: tab,
                path: Binding(get: { paths[tab] ?? [] }, set: { paths[tab] = $0 }),
                history: HistoryToolbar(
                    canGoBack: !back.isEmpty,
                    canGoForward: !forward.isEmpty,
                    goBack: { go(from: &back, to: &forward) },
                    goForward: { go(from: &forward, to: &back) }
                )
            )
            .environmentObject(browserManager)
            .environmentObject(gradientColorManager)
            // Rebuilds the pane per tab so each opens scrolled to the top.
            .id(tab)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Albor: pages on the brand's warm surface instead of the system grey.
            .scrollContentBackground(.hidden)
            .background(NookDesign.Surface.raised)
        }
        .onChange(of: location) { old, _ in
            if restoring { restoring = false; return }
            // A fresh move abandons the forward history, like a browser.
            back.append(old)
            forward.removeAll()
        }
        // System Settings is resizable and remembers its size; a fixed frame is not.
        .frame(minWidth: windowSize.width, minHeight: windowSize.height)
        .toggleStyle(SettingsSwitch())
        .background(UnifiedToolbarWindow())
    }

    private func go(from stack: inout [SettingsLocation], to other: inout [SettingsLocation]) {
        guard let target = stack.popLast() else { return }
        other.append(location)
        restoring = true
        paths[target.tab] = target.path
        SettingsNavigation.shared.currentSettingsTab = target.tab
    }
}

/// System Settings' switches measure 44x20, which is `.small`; a grouped Form's default
/// renders them at the mini size. Scoped to switches so buttons and pickers stay regular.
private struct SettingsSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
            .toggleStyle(.switch)
            .controlSize(.small)
    }
}

/// One place the window can show: a sidebar tab and whatever is pushed on top of it.
private struct SettingsLocation: Hashable {
    let tab: SettingsTabs
    let path: [SettingsSubPane]
}

/// Both buttons always show, disabled when there is nowhere to go, as standalone icon buttons
/// with the toolbar's glass backing hidden.
private struct HistoryToolbar: ViewModifier {
    let canGoBack: Bool
    let canGoForward: Bool
    let goBack: () -> Void
    let goForward: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        // Branch at the View level: ToolbarContentBuilder's availability erasure fails
        // to link in optimized builds with the Xcode 26.3 SDK.
        if #available(macOS 26, *) {
            content.toolbar { buttons.sharedBackgroundVisibility(.hidden) }
        } else {
            content.toolbar { buttons }
        }
    }

    private var buttons: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            HStack(spacing: NookDesign.Spacing.xxs) {
                Button("Back", systemImage: "chevron.backward", action: goBack)
                    .disabled(!canGoBack)
                Button("Forward", systemImage: "chevron.forward", action: goForward)
                    .disabled(!canGoForward)
            }
            .nookIconButtons()
        }
    }
}

/// The Settings scene ignores `.windowToolbarStyle` and lays its toolbar out in the old two-row
/// preference style. System Settings' single row (back button, then the title inline, traffic
/// lights 26pt in from the corner) needs the style set on the window itself.
private struct UnifiedToolbarWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // SwiftUI installs the toolbar after the view lands, so wait one turn.
            guard let window else { return }
            DispatchQueue.main.async {
                window.toolbarStyle = .unified
                // Albor: the title bar over the page takes the page's warm surface (no seam).
                window.backgroundColor = NookDesign.Surface.alborSurface
            }
        }
    }
}

// MARK: - Sidebar

private struct SettingsSidebar: View {
    @Binding var selection: SettingsTabs
    @Binding var query: String
    @EnvironmentObject var browserManager: BrowserManager

    private let sidebarWidth: CGFloat = 230

    var body: some View {
        VStack(spacing: NookDesign.Spacing.md) {
            SidebarMenuSearchField(prompt: "Search", text: $query)
            ScrollView {
                VStack(alignment: .leading, spacing: NookDesign.Spacing.rowGap) {
                    ForEach(Array(SettingsTabs.sidebarGroups.enumerated()), id: \.offset) { _, group in
                        let tabs = group.tabs.filter { tab in
                            tab.matches(query)
                        }
                        if !tabs.isEmpty {
                            // A group header reads as a filter label while searching, so it goes.
                            if let title = group.title, query.isEmpty {
                                Text(title)
                                    .font(NookDesign.Font.captionStrong)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, NookDesign.Spacing.rowPadding)
                                    .padding(.top, NookDesign.Spacing.sectionGap)
                            }
                            ForEach(tabs, id: \.self) { tab in
                                SettingsSidebarRow(tab: tab, isSelected: selection.host == tab) {
                                    selection = tab
                                }
                            }
                        }
                    }
                }
            }
            .scrollIndicators(.never)
            // Albor: About at the foot of the list (wireframe "Settings pop-up"), the one gold here.
            AlborSettingsAboutRow()
        }
        .padding(8)   // Albor: its own value; the browser sidebar's inset changed to 6 (12 Dec 2026)
        .frame(width: sidebarWidth)
        .frame(maxHeight: .infinity)
        .background(Color(nsColor: NookDesign.Surface.alborWin))
    }
}

/// A settings tab in the sidebar, drawn like a sidebar tab row.
private struct SettingsSidebarRow: View {
    let tab: SettingsTabs
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: NookDesign.Spacing.md) {
                // Albor: the brand's line icon, plain (no coloured tiles); ink when chosen.
                AlborIcon(tab.alborIcon, filled: isSelected)
                    .environment(\.alborIconHover, isHovering)
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .frame(width: NookDesign.Size.settingsChip, height: NookDesign.Size.settingsChip)
                Text(tab.name)
                    .font(NookDesign.Font.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, NookDesign.Spacing.rowPadding)
            .frame(height: NookDesign.Size.row)
            .contentShape(NookDesign.Radius.shape(NookDesign.Radius.md))
            .background(!isSelected && isHovering ? NookDesign.Surface.fill : .clear, in: NookDesign.Radius.shape(NookDesign.Radius.md))
            .nookRowSelection(isSelected)
            .nookElevation(isSelected ? .raised : .flat)
        }
        .buttonStyle(.plain)
        .animation(NookDesign.Motion.hover(isHovering), value: isHovering)
        .onHoverTracking { isHovering = $0 }
    }
}

// MARK: - Sub-Panes

/// Pages shown in place of a tab's own page. Typed so back/forward can replay them.
enum SettingsSubPane: Hashable {
    case cookies
    case cache

    @MainActor @ViewBuilder
    func view(_ browserManager: BrowserManager) -> some View {
        switch self {
        case .cookies: CookieManagementView(cookieManager: browserManager.cookieManager)
        case .cache: CacheManagementView(cacheManager: browserManager.cacheManager)
        }
    }
}

extension EnvironmentValues {
    @Entry var showSettingsSubPane: (SettingsSubPane) -> Void = { _ in }
}

// MARK: - Detail Pane

private struct SettingsDetailPane: View {
    let tab: SettingsTabs
    @Binding var path: [SettingsSubPane]
    let history: HistoryToolbar
    @EnvironmentObject var browserManager: BrowserManager

    var body: some View {
        NavigationStack {
            Group {
                if let pane = path.last {
                    pane.view(browserManager)
                } else {
                    tabPage
                        .navigationTitle(tab.name)
                }
            }
            .environment(\.showSettingsSubPane) { path.append($0) }
            .modifier(history)
            // Albor: the title bar over the page on the same warm surface as the page.
            .toolbarBackground(NookDesign.Surface.raised, for: .windowToolbar)
            .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        }
    }

    private var tabPage: some View {
        SettingsTabPage(tab: tab)
            .navigationTitle(tab.host.name)
    }
}

/// Albor: "About Albor", with the gold mark, at the bottom of the settings list.
private struct AlborSettingsAboutRow: View {
    @State private var isHovering = false

    var body: some View {
        Button { AlborAbout.show() } label: {
            HStack(spacing: NookDesign.Spacing.md) {
                Image("AlborMark")
                    .resizable()
                    .renderingMode(.template)
                    .foregroundStyle(AlborAccent.shared.color ?? NookDesign.Surface.dawn)   // Albor: the space colour
                    // The SVG box is 120/92 of the glyph: a 16 glyph, like the line icons.
                    .frame(width: 16 * 120 / 92, height: 16 * 120 / 92)
                    .frame(width: NookDesign.Size.settingsChip, height: NookDesign.Size.settingsChip)
                Text("About Albor")
                    .font(NookDesign.Font.body)
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, NookDesign.Spacing.rowPadding)
            .frame(height: NookDesign.Size.row)
            .contentShape(NookDesign.Radius.shape(NookDesign.Radius.md))
            .background(isHovering ? NookDesign.Surface.fill : .clear, in: NookDesign.Radius.shape(NookDesign.Radius.md))
        }
        .buttonStyle(.plain)
        .onHoverTracking { isHovering = $0 }
    }
}

// MARK: - Albor: Settings as a page in a tab (28 Nov 2026)

/// Settings in the page card of a tab, as in the Search browser: a column of sections with a
/// "Find a setting" field, and the section on the right under its icon and title.
struct AlborSettingsPage: View {
    @EnvironmentObject var browserManager: BrowserManager
    @EnvironmentObject var gradientColorManager: GradientColorManager
    @State private var query = ""
    @State private var path: [SettingsSubPane] = []
    @FocusState private var searchFocused: Bool

    var body: some View {
        let navigation = SettingsNavigation.shared
        let tab = navigation.currentSettingsTab
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Settings").font(.system(size: 15, weight: .semibold)).padding(.leading, 8)
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Find a setting", text: $query).textFieldStyle(.plain).focused($searchFocused)
                    Text("⌘F").font(.system(size: 11, weight: .medium)).foregroundStyle(.tertiary)
                }
                .font(.system(size: 13))
                .padding(.horizontal, 12)
                .frame(height: 34)
                .nookControlSurface(in: NookDesign.Radius.shape(NookDesign.Radius.control))
                ScrollView {
                    AlborSettingsSectionList(query: query, selected: tab) { item in
                        path = []
                        navigation.currentSettingsTab = item
                    }
                }
                .scrollIndicators(.never)
                AlborSettingsAboutRow()
            }
            .padding(16)
            .frame(width: 270)
            .frame(maxHeight: .infinity)
            .background(Color(nsColor: NookDesign.Surface.alborWin).opacity(0.6))

            Rectangle().fill(NookDesign.Surface.hairline).frame(width: NookDesign.Size.hairlineWidth)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    if !path.isEmpty {
                        Button { path.removeLast() } label: { Image(systemName: "chevron.left") }
                            .buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                    AlborIcon(tab.host.alborIcon, size: 20)
                    Text(tab.host.name).font(.system(size: 22, weight: .semibold))
                }
                .padding(.horizontal, SettingsTabs.pageInset(for: tab))
                .padding(.top, 28)
                .padding(.bottom, 16)
                .frame(maxWidth: 900, alignment: .leading)
                .frame(maxWidth: .infinity)

                Group {
                    if let pane = path.last {
                        pane.view(browserManager)
                    } else if tab == .appearance {
                        // The new rows: a page that scrolls, centred and no wider than 900.
                        VStack(spacing: 0) {
                            SettingsSegmentBar(tab: tab)
                            ScrollView {
                                AlborAppearancePage()
                                    .frame(maxWidth: 860)
                                    .padding(.horizontal, SettingsTabs.pageInset)
                                    .padding(.bottom, 40)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .frame(maxWidth: 900)
                        .frame(maxWidth: .infinity)
                    } else {
                        SettingsTabPage(tab: tab)
                            .frame(maxWidth: 900)
                            .frame(maxWidth: .infinity)
                    }
                }
                .environment(\.showSettingsSubPane) { path.append($0) }
                .environmentObject(browserManager)
                .environmentObject(gradientColorManager)
                .scrollContentBackground(.hidden)
                .id(tab)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .toggleStyle(SettingsSwitch())
        .background(NookDesign.Surface.raised)
        .background {
            Button("") { searchFocused = true }.keyboardShortcut("f", modifiers: .command).opacity(0)
        }
    }
}

/// The segmented control that switches between a sidebar tab's pages, left on the page's edge.
private struct SettingsSegmentBar: View {
    let tab: SettingsTabs
    @EnvironmentObject var browserManager: BrowserManager

    var body: some View {
        let shown = SettingsTabs.members(of: tab.host).filter { $0 != .extensions || browserManager.extensionManager != nil }
        if shown.count > 1 {
                Picker("", selection: Binding(
                    get: { tab },
                    set: { SettingsNavigation.shared.currentSettingsTab = $0 }
                )) {
                    ForEach(shown, id: \.self) { Text($0.segmentTitle).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, SettingsTabs.pageInset(for: tab))
                .padding(.top, 4)
                .padding(.bottom, 8)
            }
    }
}

/// A sidebar tab's page: a segmented control (when the tab holds more than one page) over the
/// current page. The segment is the current settings tab, so deep links still land right.
private struct SettingsTabPage: View {
    let tab: SettingsTabs
    @EnvironmentObject var browserManager: BrowserManager

    var body: some View {
        VStack(spacing: 0) {
            SettingsSegmentBar(tab: tab)
            page
        }
    }

    @ViewBuilder
    private var page: some View {
        switch tab {
        case .general: SettingsGeneralTab()
        case .appearance: SettingsAppearanceTab()
        case .ai: SettingsAITab()
        case .privacy:
            PrivacySettingsView(cookieManager: browserManager.cookieManager, cacheManager: browserManager.cacheManager)
        case .passwords: AlborPasswordsSettingsView()
        case .adBlocker: SettingsAdBlockerTab()
        case .tweaks: SettingsTweaksTab()
        case .links: LinksSettingsView()
        case .spaces: SpacesSettingsView()
        case .shortcuts: ShortcutsSettingsView()
        case .extensions:
            if browserManager.extensionManager != nil { ExtensionSetsSettingsView() } else { SettingsDeveloperTab() }
        case .developer: SettingsDeveloperTab()
        }
    }
}

private struct AlborSettingsSectionList: View {
    let query: String
    let selected: SettingsTabs
    let pick: (SettingsTabs) -> Void
    @EnvironmentObject var browserManager: BrowserManager

    private func visible(_ group: [SettingsTabs]) -> [SettingsTabs] {
        group.filter { $0.matches(query) }
    }

    var body: some View {
        let groups: [[SettingsTabs]] = SettingsTabs.sidebarGroups.map { visible($0.tabs) }.filter { !$0.isEmpty }
        VStack(alignment: .leading, spacing: 2) {
            ForEach(groups.indices, id: \.self) { index in
                if index > 0 && query.isEmpty {
                    Rectangle().fill(NookDesign.Surface.hairline).frame(height: NookDesign.Size.hairlineWidth)
                        .padding(.vertical, 8).padding(.horizontal, 8)
                }
                ForEach(groups[index], id: \.self) { item in
                    SettingsSidebarRow(tab: item, isSelected: selected.host == item) { pick(item) }
                }
            }
        }
    }
}
