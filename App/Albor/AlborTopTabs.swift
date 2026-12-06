// Licensed under GPL-3.0. See LICENSE.
//
//  AlborTopTabs.swift
//  Albor
//
//  Tabs across the top (Settings › Appearance › Tabs; sketch B in docs/albor/sketches/
//  tab-layouts.html, the Search benchmark's tab layouts). One bar in the toolbar's place, the
//  window buttons' tray at its left end: back, forward and reload in a soft control, pinned tabs
//  as icons, then the space's open tabs; the chosen tab opens the address panel when clicked.
//  The space's favorites can sit under it as a bar of chips (the bookmarks bar).
//
//  Geometry (pt): the bar is the toolbar's 40, at top 7, radius 18; its content starts right of
//  the tray (12 + 76 + 8 = 96 from the window, so 84 inside a bar that starts at 12). Tabs are
//  28 tall, radius 12 (the bar's 18 less its 6 inset), 4 apart.
//

import AppKit
import SwiftUI
import NookDesign
import NookSettings
import NookTabsCore
import NookUI
import NookWeb

enum AlborTabLayout: String, CaseIterable {
    case sidebar, top
    static let key = "albor.tabLayout"
    static let favoritesBarKey = "albor.favoritesBar"

    var title: String {
        switch self {
        case .sidebar: "Down the side"
        case .top: "Across the top"
        }
    }
}

enum AlborTopTabsMetrics {
    static let barHeight: CGFloat = 40
    static let barRadius: CGFloat = 18
    static let leadingClearance: CGFloat = AlborTray.barInset + AlborTray.width + 8   // inside the bar, past the tray
    static let tabHeight: CGFloat = 28
    static let tabRadius: CGFloat = 12
    static let tabGap: CGFloat = 4
    static let tabMinWidth: CGFloat = 72
    static let tabMaxWidth: CGFloat = 200
    // Albor (28 Nov 2026): the chips' own 24, with the toolbar's 7 gap above and below, so bar,
    // favorites and page are evenly spaced. The row is left out while there are no favorites.
    static let favoritesHeight: CGFloat = 24
    static let favoritesGap: CGFloat = AlborLayout.toolbarGap
}

struct AlborTopTabsBar: View {
    @EnvironmentObject private var browserManager: BrowserManager
    // Albor: Settings › Appearance (Search's list).
    @AppStorage(AlborPrefs.Key.shortTabBar) private var shortBar = false
    @AppStorage(AlborPrefs.Key.showBackButton) private var showBack = true
    @AppStorage(AlborPrefs.Key.showForwardButton) private var showForward = true
    @AppStorage(AlborPrefs.Key.showReloadButton) private var showReload = true
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(CommandPalette.self) private var commandPalette

    private var tabs: TabsController { browserManager.tabs }

    var body: some View {
        let spaceID = windowState.spaceID
        let pinned = spaceID.map { tabs.children(of: .pinned(spaceID: $0)) } ?? []
        let open = spaceID.map { flatten(tabs.children(of: .tabs(spaceID: $0))) } ?? []
        HStack(spacing: 6) {
            if showBack || showForward || showReload { navigation }
            AlborTopAddressField()
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: AlborTopTabsMetrics.tabGap) {
                        ForEach(pinned.filter { !$0.isFolder }) { item in AlborTopPinnedTab(item: item).alborTabCardSource(item.id, placement: .below).id(item.id) }
                        if !pinned.isEmpty && !open.isEmpty {
                            Rectangle().fill(NookDesign.Surface.hairline).frame(width: 1, height: 16)
                        }
                        ForEach(open) { item in AlborTopTab(item: item).alborTabCardSource(item.id, placement: .below).id(item.id) }
                    }
                    .padding(.vertical, shortBar ? 2 : 6)
                }
                // The chosen tab is always in sight.
                .onChange(of: windowState.selectedItemID, initial: true) { _, id in
                    guard let id else { return }
                    withAnimation(NookDesign.Motion.standard) { reader.scrollTo(id, anchor: .center) }
                }
            }
            // Albor: the update notice, before the bar's tools.
            AlborGlanceChip(height: AlborTopTabsMetrics.tabHeight)
            AlborFocusChip(height: AlborTopTabsMetrics.tabHeight)
            AlborUpdateChip(height: AlborTopTabsMetrics.tabHeight)
            Button { AlborNewTab.open(in: windowState, tabs: tabs) } label: {
                Label { Text("New Tab") } icon: { AlborIcon(.plus) }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(NookIconButtonStyleAlbor())
            .help("New Tab (⌘T)")
            Button { LibraryMotion.present(windowState) } label: {
                Label { Text("Library") } icon: { AlborIcon(.library, filled: windowState.isSidebarMenuVisible) }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(NookIconButtonStyleAlbor())
            .help("Library")
            AlborNotesButton(color: .primary)
            // Ask Albor: the address panel in Ask mode (answers open as a full page). Hidden for now.
            if AlborFeatures.askAlbor {
            Button {
                if AlborAgent.isConnected {
                    commandPalette.openFromAddressField(nil)
                    commandPalette.alborAskMode = true
                } else {
                    withAnimation(NookDesign.Motion.standard) { AlborWindowUI.of(windowState.id).askOpen = true }
                }
            } label: {
                Label { Text("Ask Albor") } icon: { AlborIcon(.sparkle) }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(NookIconButtonStyleAlbor())
            .help("Ask Albor")
            }
            spaceMenu
        }
        // Room for the window buttons, which sit at the bar's left end, except while the library
        // is out: then they are over the library and the bar starts at its own edge.
        .padding(.leading, windowState.isSidebarMenuVisible ? 6 : AlborTopTabsMetrics.leadingClearance)
        .animation(NookDesign.Motion.standard, value: windowState.isSidebarMenuVisible)
        .padding(.trailing, 6)
        // Shorter tab bar: a few points above and below the tabs, for more of the page.
        .frame(height: shortBar ? AlborTopTabsMetrics.tabHeight + 6 : AlborTopTabsMetrics.barHeight)
        .background {
            let shape = NookDesign.Radius.shape(AlborTopTabsMetrics.barRadius)
            shape.fill(NookDesign.Surface.raised)
                .overlay(shape.strokeBorder(NookDesign.Surface.hairline, lineWidth: NookDesign.Size.hairlineWidth))
                .shadow(color: .black.opacity(0.06), radius: 1, y: 0.5)
        }
    }

    /// Tabs inside folders join the row in order; folders themselves have no tab of their own.
    private func flatten(_ items: [Item]) -> [Item] {
        items.flatMap { $0.isFolder ? flatten(tabs.children(of: .folder(itemID: $0.id))) : [$0] }
    }

    private var navigation: some View {
        let session = tabs.controllableSession(in: windowState)
        let web = session.flatMap { browserManager.webViewCoordinator?.getWebView(for: $0.itemID, in: windowState.id) }
        return HStack(spacing: 0) {
            if showBack {
                Button { session?.goBack(in: web) } label: { Label { Text("Go Back") } icon: { AlborIcon(.back) } }
                    .disabled(!(session?.canGoBack ?? false))
            }
            if showForward {
                Button { if let web { web.goForward() } else { session?.goForward() } } label: {
                    Label { Text("Go Forward") } icon: { AlborIcon(.forward) }
                }
                .disabled(!(session?.canGoForward ?? false))
            }
            if showReload {
                Button { session?.isLoading == true ? session?.stop() : session?.refresh() } label: {
                    Label { Text("Reload") } icon: { AlborIcon(session?.isLoading == true ? .close : .reload).id(session?.isLoading == true) }
                }
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(NookIconButtonStyle(size: 28, width: 32, radius: 12))
        .padding(2)
        .frame(height: shortBar ? 28 : 32)
        .nookControlSurface(in: NookDesign.Radius.shape(14))
    }

    private var spaceMenu: some View {
        let current = windowState.spaceID.flatMap { tabs.space($0) }
        return Menu {
            ForEach(tabs.orderedSpaces.filter { !$0.isAgent }) { space in
                Button { tabs.setSpace(space.id, in: windowState) } label: {
                    if space.id == current?.id { Label(space.name, systemImage: "checkmark") } else { Text(space.name) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                if let current { SpaceIcon(current.icon).font(.system(size: 11, weight: .semibold)) }
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
            }
            .frame(height: 28)
            .padding(.horizontal, 8)
            .nookControlSurface(in: Capsule(style: .continuous))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(current.map { "Space: \($0.name)" } ?? "Spaces")
    }
}

/// One open tab: favicon and title; the chosen one is a soft control, and clicking it opens the
/// address panel from the tab, as the toolbar's field does.
private struct AlborTopTab: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(CommandPalette.self) private var commandPalette
    let item: Item
    @State private var hovering = false

    var body: some View {
        let tabs = browserManager.tabs
        let selected = tabs.selectedItemID(in: windowState) == item.id
        let shape = NookDesign.Radius.shape(AlborTopTabsMetrics.tabRadius)
        Button {
            if selected {
                let url = tabs.selectedSession(in: windowState)?.url
                commandPalette.openFromAddressField(AlborNewTab.isNewTab(url) ? nil : url)
            } else {
                tabs.select(item.id, in: windowState)
            }
        } label: {
            HStack(spacing: 6) {
                ItemFavicon(item: item, session: tabs.session(for: item.id))
                    .frame(width: 16, height: 16)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
                Text(tabs.title(for: item))
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .foregroundStyle(selected ? .primary : .secondary)
                Spacer(minLength: 0)
                if hovering {
                    Button { tabs.remove(item.id) } label: { AlborIcon(.close, size: 12) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Close Tab")
                }
            }
            .padding(.horizontal, 8)
            .frame(minWidth: AlborTopTabsMetrics.tabMinWidth, maxWidth: AlborTopTabsMetrics.tabMaxWidth,
                   minHeight: AlborTopTabsMetrics.tabHeight, maxHeight: AlborTopTabsMetrics.tabHeight)
            .background {
                if selected { Color.clear.nookControlSurface(in: shape) }
                else if hovering { shape.fill(NookDesign.Surface.fill) }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu {
            TabContextMenu(itemID: item.id, context: .sidebar)
                .environment(windowState)
                .environment(tabs)
        }
        .help(tabs.title(for: item))
    }
}

/// A pinned tab: its icon alone, 28 square.
private struct AlborTopPinnedTab: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    let item: Item
    @State private var hovering = false

    var body: some View {
        let tabs = browserManager.tabs
        let selected = tabs.selectedItemID(in: windowState) == item.id
        let shape = NookDesign.Radius.shape(AlborTopTabsMetrics.tabRadius)
        Button { tabs.select(item.id, in: windowState) } label: {
            ItemFavicon(item: item, session: tabs.session(for: item.id))
                .frame(width: 16, height: 16)
                .frame(width: AlborTopTabsMetrics.tabHeight, height: AlborTopTabsMetrics.tabHeight)
                .background {
                    if selected { Color.clear.nookControlSurface(in: shape) }
                    else if hovering { shape.fill(NookDesign.Surface.fill) }
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu {
            TabContextMenu(itemID: item.id, context: .sidebar)
                .environment(windowState)
                .environment(tabs)
        }
        .help(tabs.title(for: item))
    }
}

/// The space's favorites as chips under the bar (the bookmarks bar).
struct AlborFavoritesBar: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    var body: some View {
        let items = windowState.spaceID.map { browserManager.tabs.favorites(of: $0) } ?? []
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                if items.isEmpty {
                    Text("Your favorites appear here. Right-click a tab and choose Add to Favorites.")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 8)
                }
                ForEach(items) { item in AlborFavoriteChip(item: item) }
            }
        }
        .frame(height: AlborTopTabsMetrics.favoritesHeight)
    }
}

private struct AlborFavoriteChip: View {
    @EnvironmentObject private var browserManager: BrowserManager
    /// Settings › Appearance › Show icons only on the bookmarks bar (the name on hover).
    @AppStorage(AlborPrefs.Key.bookmarksIconsOnly) private var iconsOnly = false
    @Environment(BrowserWindowState.self) private var windowState
    let item: Item
    @State private var hovering = false

    var body: some View {
        let tabs = browserManager.tabs
        Button { tabs.select(item.id, in: windowState) } label: {
            HStack(spacing: 5) {
                ItemFavicon(item: item, session: tabs.session(for: item.id))
                    .frame(width: 14, height: 14)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
                if !iconsOnly {
                    Text(tabs.title(for: item)).font(.system(size: 11)).lineLimit(1).frame(maxWidth: 140, alignment: .leading)
                }
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(hovering ? NookDesign.Surface.fill : .clear, in: Capsule(style: .continuous))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(browserManager.tabs.title(for: item))
        .contextMenu {
            TabContextMenu(itemID: item.id, context: .favorite)
                .environment(windowState)
                .environment(tabs)
        }
    }
}

/// The address, always in the bar (the Search benchmark's "Always show the address bar"): the
/// current site, or the prompt on a new tab; a click opens the address panel from it.
private struct AlborTopAddressField: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(CommandPalette.self) private var commandPalette
    @State private var hovering = false
    /// Settings › Appearance › Address width.
    @AppStorage(AlborPrefs.Key.addressWidth) private var width = 260.0

    static let minWidth: CGFloat = 140

    var body: some View {
        let url = browserManager.tabs.selectedSession(in: windowState)?.url
        let blank = url == nil || AlborNewTab.isNewTab(url)
        let host = url?.host().map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }
        let shape = NookDesign.Radius.shape(AlborTopTabsMetrics.tabRadius)
        Button { commandPalette.openFromAddressField(blank ? nil : url) } label: {
            HStack(spacing: 6) {
                AlborIcon(blank ? .search : .lock, size: 13).foregroundStyle(.secondary)
                Text(blank ? "Search or enter address" : (host ?? url?.absoluteString ?? ""))
                    .font(.system(size: 12))
                    .foregroundStyle(blank ? .tertiary : .primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, 10)
            .padding(.trailing, blank ? 10 : 28)   // Albor: room for the bookmark star
            .frame(minWidth: min(Self.minWidth, width), idealWidth: width, maxWidth: width,
                   minHeight: AlborTopTabsMetrics.tabHeight, maxHeight: AlborTopTabsMetrics.tabHeight)
            .nookControlSurface(in: shape)
            .overlay(shape.fill(hovering ? NookDesign.Surface.fill : .clear))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Search or enter address (⌘L)")
        // Albor: the bookmark star (⌘D), 2 in from the field's end.
        .overlay(alignment: .trailing) {
            if !blank { AlborBookmarkStar(size: AlborTopTabsMetrics.tabHeight - 4).padding(.trailing, 2) }
        }
        // The address panel grows from here.
        .background(GeometryReader { geo in
            Color.clear.onChange(of: geo.frame(in: .global), initial: true) { _, frame in
                AlborWindowUI.of(windowState.id).addressFrame = frame
            }
        })
    }
}
