// Licensed under GPL-3.0. See LICENSE.
//
//  AlborQuickPanel.swift
//  Albor
//
//  Owner, 12 Dec 2026, after Dia: a ⌄ button at the bottom-right of the sidebar opens a small
//  panel: a search box, the space's open tabs, recently closed tabs, recent downloads, and links
//  to the Library page's History, Bookmarks and Downloads. The toolbar downloads button stays.
//

import NookDesign
import NookTabsCore
import NookUI
import NookWeb
import SwiftUI

struct AlborQuickPanelButton: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            Label { Text("Tabs, History and More") } icon: { AlborIcon(.chevronDown) }
        }
        .nookSidebarIconButtons()
        .foregroundStyle(.secondary)
        .alborHelp("Recently closed, history, bookmarks and downloads")
        .popover(isPresented: $open, arrowEdge: .top) {
            AlborQuickPanel(close: { open = false })
                .environmentObject(browserManager)
                .environment(windowState)
        }
    }
}

private struct AlborQuickPanel: View {
    let close: () -> Void
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var query = ""
    @State private var showAllClosed = false
    @FocusState private var searchFocused: Bool

    private var tabs: TabsController { browserManager.tabs }
    private var words: [Substring] { query.split(separator: " ") }

    private func matches(_ title: String, _ host: String?) -> Bool {
        words.allSatisfy { title.localizedCaseInsensitiveContains($0) || (host ?? "").localizedCaseInsensitiveContains($0) }
    }

    /// The space's tabs, most recently used first, the one on screen left out.
    private var openTabs: [Item] {
        guard let space = windowState.spaceID else { return [] }
        let stamps = tabs.device.lastActive ?? [:]
        let all = tabs.items(inSpace: space)
            .filter { $0.id != windowState.selectedItemID && $0.url != nil }
            .filter { matches($0.displayTitle, $0.url?.host()) }
            .sorted { (stamps[$0.id] ?? .distantPast) > (stamps[$1.id] ?? .distantPast) }
        return Array(all.prefix(query.isEmpty ? 4 : 8))
    }

    private var closed: [ArchiveEntry] {
        let all = tabs.archive.entries.reversed().filter { matches($0.title, $0.host) }
        return Array(all.prefix(showAllClosed || !query.isEmpty ? 12 : 5))
    }
    private var closedCount: Int { tabs.archive.entries.count }

    private var downloads: [Download] {
        let recent = browserManager.downloadManager.recentDownloads
        return Array(recent.filter { matches($0.displayName, $0.originalURL.host()) }.prefix(3))
    }

    var body: some View {
        let openTabs = openTabs, closed = closed, downloads = downloads
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: NookDesign.Spacing.sm) {
                AlborIcon(.search).foregroundStyle(.secondary)
                TextField("Search", text: $query)
                    .textFieldStyle(.plain)
                    .font(NookDesign.Font.body)
                    .focused($searchFocused)
            }
            .padding(.horizontal, NookDesign.Spacing.rowPadding)
            .frame(height: 36)

            ScrollView {
                VStack(alignment: .leading, spacing: NookDesign.Spacing.rowGap) {
                    if !openTabs.isEmpty {
                        caption("Open Tabs")
                        ForEach(openTabs, id: \.id) { item in
                            QuickRow(title: item.displayTitle) {
                                if let url = item.url { HistoryFavicon(url: url) }
                            } action: {
                                tabs.select(item.id, in: windowState)
                                close()
                            }
                        }
                    }
                    if !closed.isEmpty {
                        caption("Recently Closed")
                        ForEach(closed) { entry in
                            QuickRow(title: entry.title) {
                                if let url = entry.url { HistoryFavicon(url: url) } else { AlborIcon(.archive) }
                            } action: {
                                tabs.restoreArchived(entry.id, in: windowState)
                                close()
                            }
                        }
                        if query.isEmpty && !showAllClosed && closedCount > closed.count {
                            QuickRow(title: "Show More", chevron: true) { AlborIcon(.more) } action: {
                                library(.archive)
                            }
                        }
                    }
                    if !downloads.isEmpty {
                        caption("Downloads")
                        ForEach(downloads, id: \.id) { download in
                            SidebarMenuHoverDownloadItem(download: download)
                        }
                    }
                    if !query.isEmpty && openTabs.isEmpty && closed.isEmpty && downloads.isEmpty {
                        Text("Nothing found")
                            .font(NookDesign.Font.body)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 60)
                    }
                }
                .padding(.bottom, NookDesign.Spacing.sm)
            }
            .frame(maxHeight: 420)
            .fixedSize(horizontal: false, vertical: true)

            Divider().padding(.vertical, NookDesign.Spacing.xs)
            QuickRow(title: "History", chevron: true) { AlborIcon(.clock) } action: { library(.history) }
            QuickRow(title: "Bookmarks", chevron: true) { AlborIcon(.bookmark) } action: { library(.bookmarks) }
            QuickRow(title: "Downloads", chevron: true) { AlborIcon(.download) } action: { library(.downloads) }
        }
        .padding(NookDesign.Spacing.sm)
        .frame(width: 320)
        .onAppear { searchFocused = true }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(NookDesign.Font.captionStrong)
            .foregroundStyle(.secondary)
            .padding(.horizontal, NookDesign.Spacing.rowPadding)
            .padding(.top, NookDesign.Spacing.md)
            .padding(.bottom, NookDesign.Spacing.xs)
    }

    /// Opens the Library page on a section.
    private func library(_ tab: NookWeb.SidebarMenuTab) {
        close()
        windowState.sidebarMenuSelectedTab = tab
        withAnimation(NookDesign.Motion.standard) { windowState.isHistoryPageVisible = true }
    }
}

/// A row: icon, title, an optional ›; a soft fill on hover, and the icon plays on the whole row.
private struct QuickRow<Icon: View>: View {
    let title: String
    var chevron = false
    @ViewBuilder let icon: () -> Icon
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: NookDesign.Spacing.md) {
                icon()
                    .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                    .foregroundStyle(.secondary)
                Text(title.isEmpty ? "Untitled" : title)
                    .font(NookDesign.Font.body)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if chevron {
                    AlborIcon(.forward, size: 12).foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, NookDesign.Spacing.rowPadding)
            .frame(height: NookDesign.Size.row)
            .background(hovering ? NookDesign.Surface.fill : .clear, in: NookDesign.Radius.shape(NookDesign.Radius.md))
            .contentShape(NookDesign.Radius.shape(NookDesign.Radius.md))
        }
        .buttonStyle(.plain)
        .environment(\.alborIconHover, hovering)
        .onHover { hovering = $0 }
    }
}
