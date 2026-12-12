// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarBottomBar.swift
//  Nook
//
//  Created by Aether on 15/11/2025.
//

import SwiftUI
import NookSettings
import NookDesign
import NookTabsCore
import NookWeb
import NookUI

/// Bottom bar of the sidebar containing menu button, spaces list, and new space button
struct SidebarBottomBar: View {
    @Environment(\.nookSettings) private var nookSettings
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(CommandPalette.self) private var commandPalette
    @Binding var isMenuButtonHovered: Bool
    @Environment(\.alborCompactSidebar) private var compactSidebar
    let onMenuTap: () -> Void
    let onNewSpaceTap: () -> Void
    let onMenuHover: (Bool) -> Void
    // Albor: Settings › Appearance › Buttons under the column.
    @AppStorage(AlborPrefs.Key.showLibraryButton) private var showLibrary = true
    @AppStorage(AlborPrefs.Key.showSpaceIcons) private var showSpaceIcons = true
    @AppStorage(AlborPrefs.Key.showNewSpaceButton) private var showNewSpace = true
    
    var body: some View {
        GeometryReader { geo in
            let reserve = sideReserve
            ZStack {
                // The space dots sit on the bar's center line whatever the side clusters hold.
                if !windowState.isIncognito && !compactSidebar && showSpaceIcons {   // Albor: no room on the icon strip
                    SpacesList()
                        .frame(width: max(geo.size.width - 2 * reserve, 0))
                        .environmentObject(browserManager)
                        .environment(windowState)
                }

                HStack(alignment: .center, spacing: NookDesign.SidebarChrome.gap) {
                    // Above the space dots, so its hint draws over them.
                    if showLibrary && AlborFeatures.libraryPanel {
                        menuButton
                            .zIndex(1)
                    }

                    // Albor: the space bar holds library, dots and new space only (wireframe item 6);
                    // the assistant has the Chat button on the toolbar.

                    Spacer(minLength: 0)

                    // Albor (owner, 12 Dec 2026, after Dia): no + (rarely used); the ⌄ opens the quick
                    // panel: search, open tabs, recently closed, downloads, and the Library's pages.
                    if !windowState.isIncognito {
                        AlborQuickPanelButton()
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(height: NookDesign.SidebarChrome.button)
        // Albor: the space bar is a well (wireframe item 6): a 30pt capsule, buttons 1 in.
        .padding(AlborSpaceBar.inset)
        // Albor (polish, 12 Dec 2026): no well behind the space bar; it sits on the sidebar.
        .padding(.horizontal, NookDesign.Spacing.sidebarInset)
    }

    /// Room kept clear on each side of the dots: the wider cluster plus a gap.
    private var sideReserve: CGFloat {
        let button = NookDesign.SidebarChrome.button, gap = NookDesign.SidebarChrome.gap
        return button + gap
    }

    private var menuButton: some View {
        ZStack {
            Button {
                onMenuTap()
            } label: { Label { Text("Library") } icon: { AlborIcon(.library, filled: windowState.isSidebarMenuVisible) } }   // Albor: brand icon
            // A finished download bounces the button its icon flew into.
            .symbolEffect(.bounce, value: browserManager.downloadManager.completedCount)
            .nookSidebarIconButtons()
            .anchorPreference(key: DownloadsButtonAnchorKey.self, value: .bounds) { $0 }
            .onHoverTracking { isHovered in
                isMenuButtonHovered = isHovered
                onMenuHover(isHovered)
            }
            // Arc's hint beside the button: where it leads.
            .overlay(alignment: .leading) {
                if isMenuButtonHovered {
                    Text("View Library")
                        .font(NookDesign.Font.label)
                        .foregroundStyle(.primary)
                        .padding(.horizontal, NookDesign.Spacing.md)
                        .frame(height: NookDesign.Size.iconButton)
                        // Albor: hints are glass (brand: temporary things float), a capsule.
                        .nookFloatingSurface(in: Capsule(style: .continuous))
                        .fixedSize()
                        .offset(x: NookDesign.SidebarChrome.button + NookDesign.Spacing.xs)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .offset(x: -4)))
                }
            }
            .animation(NookDesign.Motion.quick, value: isMenuButtonHovered)
            .zIndex(1)

            DownloadIndicator()
                .offset(x: NookDesign.Spacing.lg, y: -NookDesign.Spacing.lg)
        }
    }
    
    /// Arc's create menu: space and folder, then page tools, then panes and tabs.
    private var newSpaceButton: some View {
        Menu {
            Button("New Space", systemImage: "plus.square.on.square") {
                onNewSpaceTap()
            }

            Button("New Folder", systemImage: "folder.badge.plus") {
                if let spaceID = windowState.spaceID {
                    tabs.createFolderForRename(in: .tabs(spaceID: spaceID), after: nil)
                }
            }

            Menu {
                ForEach(LiveFolderMenuItem.all, id: \.title) { entry in
                    Button(entry.title, systemImage: entry.symbol) {
                        if let spaceID = windowState.spaceID {
                            tabs.createLiveFolder(entry.source, in: spaceID)
                        }
                    }
                }
                Button("New Feed Folder…", systemImage: "dot.radiowaves.up.forward") {
                    if let spaceID = windowState.spaceID {
                        browserManager.presentFeedFolderPrompt(in: spaceID)
                    }
                }
            } label: {
                Label("New Live Folder", systemImage: "folder.badge.gearshape")
            }

            Divider()

            Button("New Boost", systemImage: "wand.and.stars") {
                browserManager.openBoostPanel(in: windowState)
            }
            .disabled(!selectedPageIsWeb)

            Divider()

            Button("New Split", systemImage: "rectangle.split.2x1") {
                if let itemID = tabs.open(url: TabsController.homeURL, in: windowState, placement: .background) {
                    browserManager.splitManager.enterSplit(with: itemID, in: windowState)
                }
            }
            .disabled(windowState.selectedItemID == nil || windowState.split != nil)

            Button("New Tab", systemImage: "plus.square") {
                commandPalette.open()
            }
        } label: {
            // Albor (owner, 12 Dec 2026): much quieter: smaller and faint, so the space icons lead.
            Label { Text("Actions") } icon: { AlborIcon(.plus, size: 13).foregroundStyle(.tertiary) }
        }
        .menuStyle(.button)
        .nookSidebarIconButtons()
        .alborHelp("New tab, folder, space and more")
    }

    private var selectedPageIsWeb: Bool {
        guard let url = tabs.selectedSession(in: windowState)?.url else { return false }
        return url.scheme == "http" || url.scheme == "https"
    }
}

/// The live folder sources the sidebar's create menus offer, besides feeds.
struct LiveFolderMenuItem {
    let title: String
    let symbol: String
    let source: LiveSource

    static let all = [
        LiveFolderMenuItem(title: "New Pull Requests Folder", symbol: "arrow.triangle.pull", source: .githubPulls),
        LiveFolderMenuItem(title: "New Issues Folder", symbol: "smallcircle.filled.circle", source: .githubIssues),
        LiveFolderMenuItem(title: "New Notifications Folder", symbol: "bell", source: .githubNotifications),
        LiveFolderMenuItem(title: "New Asana Tasks Folder", symbol: "checkmark.circle", source: .asanaTasks),
    ]
}
