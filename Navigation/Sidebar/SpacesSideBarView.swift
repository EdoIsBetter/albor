// Licensed under GPL-3.0. See LICENSE.
//
//  SpacesSideBarView.swift
//  Nook
//
//  Created by Maciek Bagiński on 30/07/2025.
//  Refactored by Aether on 15/11/2025.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers
import Sparkle
import NookDesign
import NookSettings
import NookTabsCore
import NookWeb
import NookUI

struct SpacesSideBarView: View {
    @AppStorage(AlborPrefs.Key.showSidebarButton) private var showSidebarButton = true   // Albor
    @AppStorage(AlborPrefs.Key.showLibraryButton) private var showLibraryButton = true
    @AppStorage(AlborPrefs.Key.showSpaceIcons) private var showSpaceIcons = true
    @AppStorage(AlborPrefs.Key.showNewSpaceButton) private var showNewSpaceButton = true
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookBaseColorScheme) private var baseColorScheme
    @Environment(WindowRegistry.self) private var windowRegistry
    @Environment(\.nookSettings) var nookSettings
    @Environment(CommandPalette.self) var commandPalette
    @Environment(TabOrganizerManager.self) var tabOrganizerManager

    // Hover states
    @State private var isSidebarHovered: Bool = false
    @State private var isMenuButtonHovered = false
    @State private var isDownloadsHovered = false
    @State private var showDownloadsMenu = false
    @State private var animateDownloadsMenu: Bool = false
    @State private var showThemeEditor = false
    /// Albor: row metrics are read once per layout, so the sidebar is rebuilt when they change.
    @AppStorage(NookDesign.Tab.roomierKey) private var roomierTabs = false

    var body: some View {
        sidebarContent
            .id(roomierTabs)
            .contentShape(Rectangle())
            .onHoverTracking { state in
                guard state != isSidebarHovered else { return }
                isSidebarHovered = state
                windowState.sidebarHoverCount += state ? 1 : -1
            }
            .onDisappear {
                guard isSidebarHovered else { return }
                isSidebarHovered = false
                windowState.sidebarHoverCount -= 1
            }
            .contextMenu {
                sidebarContextMenu
            }
            // Beside the sidebar, low down, so the panel covers the page rather than the tabs.
            .popover(
                isPresented: $showThemeEditor,
                attachmentAnchor: .point(UnitPoint(x: nookSettings.sidebarPosition == .left ? 1 : 0, y: 0.7)),
                arrowEdge: nookSettings.sidebarPosition == .left ? .trailing : .leading
            ) {
                if let space = themeableSpace {
                    SpaceThemeEditor(space: space)
                        .environment(tabs)
                }
            }
    }

    /// The window's space when it can take a theme: not a private window, not the Agent space.
    private var themeableSpace: SpaceRecord? {
        guard !windowState.isIncognito, let spaceID = windowState.spaceID,
              let space = tabs.space(spaceID), !space.isAgent else { return nil }
        return space
    }

    // MARK: - Main Content

    /// Albor: true inside the auto-hide card.
    @Environment(\.alborFloatingSidebar) private var alborFloating
    private var lineLift: CGFloat { alborFloating ? 0 : AlborLayout.lineLift(in: windowState.id, settings: nookSettings) }
    private var alborTop: CGFloat {
        // In the card: tray 8 in, 30 tall, then the window gap → card y 50 (window y 62).
        alborFloating ? AlborTray.clearance + AlborTray.height + NookDesign.Chrome.pageInset : NookDesign.Spacing.sidebarTop
    }

    private var sidebarContent: some View {
        ZStack {
            // The library floats over the window (`LibraryOverlay`), so the sidebar keeps its content.
            if windowState.spaceDraftTheme != nil {
                SpaceCreationSidebar()
                    .padding(.top, nookSettings.sidebarPosition == .left ? alborTop : NookDesign.Spacing.sidebarInset)
                    .transition(.opacity)
            } else {
                mainSidebarContent
                    .transition(.opacity)
            }
        }
    }

    @ObservedObject private var dragSession = NookDragSessionManager.shared

    private var mainSidebarContent: some View {
        return VStack(spacing: NookDesign.Spacing.sectionGap) {
            // History buttons: share the traffic-light row on the left, their own row on the right.
            // Albor: without the button it would be an empty row.
            if nookSettings.sidebarPosition != .left, showSidebarButton || !nookSettings.topBarAddressView {
                titleRow
                    .padding(.horizontal, NookDesign.Spacing.sidebarInset)
                    // Its centre on the toolbar's line, 26 from the window's top (23 edge to edge).
                    .padding(.top, AlborLayout.toolbarTop + TopBarMetrics.height / 2 - NookDesign.SidebarChrome.button / 2 - NookDesign.Spacing.sidebarInset - lineLift)
                    .padding(.bottom, lineLift)
            }

            // Header (URL bar and its anchored suggestions)
            SidebarHeader(isSidebarHovered: isSidebarHovered)
                .environmentObject(browserManager)
                .environment(windowState)
                .zIndex(10)

            // Spaces page view with draggable spacer
            ZStack {
                spacesPageView
                    .zIndex(1)

                // Bottom spacer for window dragging
                Color.clear
                    .contentShape(Rectangle())
                    .conditionalWindowDrag()
                    .frame(minHeight: NookDesign.Size.bottomBar)
                    .zIndex(0)
            }

            // Downloads menu hover overlay
            if showDownloadsMenu, !browserManager.downloadManager.recentDownloads.isEmpty {
                downloadsMenuOverlay
            }

            // Albor (owner, 12 Dec 2026): the update notice back at the sidebar's foot, as Nook had it.
            if !windowState.isIncognito {
                SidebarUpdateNotification(downloadsMenuVisible: false)
                    .environmentObject(browserManager)
                    .environment(windowState)
                    .padding(.horizontal, NookDesign.Spacing.sidebarInset)
                    .padding(.bottom, NookDesign.Spacing.sidebarInset)
            }

            SidebarWhatsNewCard()
                .environmentObject(browserManager)
                .environment(windowState)
                .padding(.horizontal, NookDesign.Spacing.sidebarInset)
                .padding(.bottom, NookDesign.Spacing.sidebarInset)

            // Video left playing in another tab, directly above the media controls
            SidebarPiPView()
                .environmentObject(browserManager)
                .environment(windowState)

            if !windowState.isIncognito, let agent = tabs.agentSpaceID, windowState.spaceID != agent,
               !tabs.displayOrder(inSpace: agent).isEmpty {
                AgentSpaceRow(tabCount: tabs.displayOrder(inSpace: agent).count, busy: tabs.agentCallsInFlight > 0) {
                    withAnimation(NookDesign.Motion.standard) { tabs.setSpace(agent, in: windowState) }
                }
                .padding(.horizontal, NookDesign.Spacing.sidebarInset)
            }

            // Media controls. Hides itself while the video is showing above it.
            MediaControlsView()
                .environmentObject(browserManager)
                .environment(windowState)

            // Bottom bar (menu, spaces indicators, new space); gone when all three are switched off.
            if showSpaceIcons || !windowState.isIncognito {   // Albor: the bar always holds the ⌄ panel button
            SidebarBottomBar(
                isMenuButtonHovered: $isMenuButtonHovered,
                onMenuTap: handleMenuTap,
                onNewSpaceTap: showSpaceCreationDialog,
                onMenuHover: handleMenuHover
            )
            .environmentObject(browserManager)
            .environment(windowState)
            }
        }
        // Extra top padding when sidebar is on the left to avoid overlapping native traffic light buttons.
        // Albor: in the floating card the first tiles sit 12 below the tray (card y 50).
        .padding(.top, nookSettings.sidebarPosition == .left ? alborTop : NookDesign.Spacing.sidebarInset)
        // Albor: the window buttons' tray is drawn at window level (WindowView); the sidebar
        // toggle lives in the toolbar. Footer 12 from the window edge, 8 inside the floating card.
        .padding(.bottom, alborFloating ? NookDesign.Spacing.sidebarInset : NookDesign.Chrome.pageInset)
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        updateSidebarScreenFrame(geo)
                    }
                    .onChange(of: geo.frame(in: .global)) { _, _ in
                        updateSidebarScreenFrame(geo)
                    }
            }
        )
    }

    private func updateSidebarScreenFrame(_ geo: GeometryProxy) {
        let frame = geo.frame(in: .global)
        guard let window = windowState.window ?? NSApp.windows.first(where: { $0.isVisible }),
              let contentView = window.contentView else { return }
        let appKitY = contentView.bounds.height - frame.maxY
        let bottomLeft = NSPoint(x: frame.origin.x, y: appKitY)
        let screenBottomLeft = window.convertPoint(toScreen: bottomLeft)
        dragSession.sidebarScreenFrame = CGRect(
            x: screenBottomLeft.x,
            y: screenBottomLeft.y,
            width: frame.width,
            height: frame.height
        )
    }

    // MARK: - Spaces Page View

    private var spacesPageView: some View {
        let spaces = tabs.switchableSpaces(for: windowState)

        return Group {
            if spaces.isEmpty {
                emptyStateView
            } else {
                spacesContent(spaces: spaces)
            }
        }
    }

    private func spacesContent(spaces: [SpaceRecord]) -> some View {
        // A deleted (or private-window) space falls back to the first one still here.
        let selection = Binding<UUID> {
            spaces.first { $0.id == windowState.spaceID }?.id ?? spaces[0].id
        } set: { newID in
            tabs.setSpace(newID, in: windowState)
        }

        return PageView(selection: selection) {
            ForEach(spaces) { space in
                makeSpaceView(for: space)
            }
        }
        .pageViewStyle(.scroll)
        // While the library is out the swipe is its own; the spaces under it stay put.
        .pageSwipeEnabled(!windowState.isSidebarMenuVisible)
        // Pulling past the first space draws the library out on its Spaces page, as in Arc.
        .onPageOverscrollLeading { pull in
            guard !windowState.isIncognito, AlborFeatures.libraryPanel else { return }   // Albor: no panel
            switch pull {
            case .changed(let distance):
                if windowState.libraryDrag == nil, distance > 0 { windowState.sidebarMenuSelectedTab = .spaces }
                // Nil, not zero, once the pull is back home: a held zero would pin the library shut.
                windowState.libraryDrag = distance > 0 ? distance : nil
            case .ended(let distance, let velocity):
                LibraryMotion.release(windowState, distance: distance, velocity: velocity, width: LibraryMotion.width(
                    for: .spaces,
                    windowWidth: windowState.window?.contentView?.bounds.width ?? .greatestFiniteMagnitude
                ))
            }
        }
        // The space dots follow the swipe, as Arc's do.
        .onPageSwipe { position in
            guard let position, let from = position.from.base as? UUID, let to = position.to.base as? UUID else {
                AlborSwipeCenter.update(window: windowState.id, swipe: nil)   // Albor: live colour blend
                withAnimation(NookDesign.Motion.pageSettle) { windowState.spaceSwipe = nil }
                return
            }
            let swipe = SpaceSwipe(from: from, to: to, progress: position.progress)
            AlborSwipeCenter.update(window: windowState.id, swipe: swipe)   // Albor: live colour blend
            windowState.spaceSwipe = swipe
        }
        .contentShape(Rectangle())
        // Pages are cached hosting views; a different set of spaces needs new pages.
        .id(spaces.map(\.id))
        .onAppear {
            if !spaces.contains(where: { $0.id == windowState.spaceID }) {
                tabs.setSpace(spaces[0].id, in: windowState)
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: NookDesign.Spacing.xl) {
            Image(systemName: "square.grid.2x2")
                .font(NookDesign.Font.hero)
                .foregroundColor(.secondary)
            VStack(spacing: NookDesign.Spacing.md) {
                Text("No Spaces")
                    .font(.title2)
                    .fontWeight(.semibold)
                Text("Create a space to start browsing")
                    .font(.body)
                    .foregroundColor(.secondary)
            }
            Button(action: showSpaceCreationDialog) {
                Label("Create Space", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }

    // MARK: - Downloads Menu

    private var downloadsMenuOverlay: some View {
        SidebarMenuHoverDownloads(isVisible: animateDownloadsMenu)
            .onHoverTracking { isHovered in
                isDownloadsHovered = isHovered
                if isHovered {
                    showDownloadsMenu = true
                    animateDownloadsMenu = true
                } else {
                    hideMenuAfterDelay()
                }
            }
    }

    // MARK: - Context Menu

    private var sidebarContextMenu: some View {
        Group {
            Button {
                commandPalette.open()
            } label: {
                Label("New Tab", systemImage: "plus")
            }

            Button {
                if let spaceID = windowState.spaceID {
                    tabs.createFolderForRename(in: .tabs(spaceID: spaceID), after: nil)
                }
            } label: {
                Label("New Folder", systemImage: "folder.badge.plus")
            }

            if !windowState.isIncognito {
                ForEach(LiveFolderMenuItem.all, id: \.title) { entry in
                    Button {
                        if let spaceID = windowState.spaceID {
                            tabs.createLiveFolder(entry.source, in: spaceID)
                        }
                    } label: {
                        Label(entry.title, systemImage: entry.symbol)
                    }
                }
                Button {
                    if let spaceID = windowState.spaceID {
                        browserManager.presentFeedFolderPrompt(in: spaceID)
                    }
                } label: {
                    Label("New Feed Folder…", systemImage: "dot.radiowaves.up.forward")
                }
            }

            if themeableSpace != nil {
                Divider()

                Button {
                    showThemeEditor = true
                } label: {
                    Label("Edit Theme Colour…", systemImage: "paintpalette")
                }
            }

            Divider()

            Menu {
                ForEach(SidebarPosition.allCases) { position in
                    Toggle(isOn: Binding(
                        get: { nookSettings.sidebarPosition == position },
                        set: { _ in nookSettings.sidebarPosition = position }
                    )) {
                        Label(position.displayName, systemImage: position.icon)
                    }
                }
            } label: {
                Label("Position", systemImage: nookSettings.sidebarPosition.icon)
            }
        }
    }

    // MARK: - Helper Functions

    private func handleMenuTap() {
        // Albor (owner, 15 Dec 2026): with the Library panel off, the footer button is the
        // downloads button, and a click brings the list up (or puts it away).
        guard !AlborFeatures.libraryPanel else { LibraryMotion.present(windowState); return }
        if animateDownloadsMenu {
            animateDownloadsMenu = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { showDownloadsMenu = false }
        } else {
            showDownloadsMenu = true
            animateDownloadsMenu = true
        }
    }

    private func handleMenuHover(_ isHovered: Bool) {
        if isHovered {
            // Click opens the list now; hovering the button no longer does.
            guard AlborFeatures.libraryPanel else { return }
            showDownloadsMenu = true
            animateDownloadsMenu = true
        } else {
            hideMenuAfterDelay()
        }
    }

    private func hideMenuAfterDelay() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if !isMenuButtonHovered, !isDownloadsHovered {
                animateDownloadsMenu = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    showDownloadsMenu = false
                }
            }
        }
    }

    @ViewBuilder
    private func makeSpaceView(for space: SpaceRecord) -> some View {
        VStack(spacing: 0) {
            if !windowState.isIncognito {
                ResizableSpaceFavorites(spaceID: space.id)
                .environmentObject(browserManager)
                .environment(tabs)
                .environment(windowState)
                .environment(windowRegistry)
                .environment(\.nookSettings, nookSettings)
                .padding(.horizontal, NookDesign.Spacing.sidebarInset)
                // Albor (owner, 12 Dec 2026): 6 below the tiles, as Dia (was the section gap, 12).
                .padding(.bottom, NookDesign.Spacing.sm)
            }

            // Between favorites and pinned tabs, as in Arc.
            SpaceSwitcherTitle(spaceID: space.id, onNewSpace: showSpaceCreationDialog)
                .environment(tabs)
                .environment(windowState)
                .padding(.horizontal, NookDesign.Spacing.sidebarInset)
                // Albor: the separator's hairline (or the first pinned row) lands a section gap below.
                .padding(.bottom, NookDesign.Spacing.sectionGap - AlborLayout.separatorLead)

            SpaceView(
                spaceID: space.id,
                isActive: windowState.spaceID == space.id,
                isSidebarHovered: $isSidebarHovered
            )
            // Pages are separate hosting views and inherit nothing; a split row needs `tabs`.
            .environmentObject(browserManager)
            .environment(tabs)
            .environment(\.tabActions, browserManager)
            .environment(windowState)
            .environment(windowRegistry)
            .environment(commandPalette)
            .environment(tabOrganizerManager)
            .environment(\.nookSettings, nookSettings)
            .environmentObject(browserManager.gradientColorManager)
            .environmentObject(browserManager.splitManager)
            .id(space.id)
            Spacer()
        }
        .modifier(SpaceThemeScope(spaceID: space.id, isIncognito: windowState.isIncognito, base: baseColorScheme))
        .environment(tabs)
    }

    /// The sidebar toggle beside the traffic lights, then back, forward and reload at the
    /// trailing edge unless the URL bar mode has them.
    private var titleRow: some View {
        // The history buttons drop out of a sidebar dragged too narrow for them.
        ViewThatFits(in: .horizontal) {
            titleRow(showsHistory: true)
            titleRow(showsHistory: false)
        }
    }

    private func titleRow(showsHistory: Bool) -> some View {
        HStack(spacing: NookDesign.SidebarChrome.gap) {
            if showSidebarButton {
                Button("Toggle Sidebar", systemImage: nookSettings.sidebarPosition == .left ? "sidebar.left" : "sidebar.right") {
                    browserManager.toggleSidebar(for: windowState)
                }
                .nookSidebarIconButtons()
                .alborHelp("Hide sidebar", .toggleSidebar)   // Albor
            }
            Spacer(minLength: 0)
            if showsHistory, !nookSettings.topBarAddressView {
                SidebarHistoryButtons()
                    .environmentObject(browserManager)
                    .environment(windowState)
            }
        }
    }

    // MARK: - Dialogs

    /// Opens Create a Space in the sidebar, with a random preset previewing in the window.
    private func showSpaceCreationDialog() {
        withAnimation(NookDesign.Motion.standard) {
            windowState.isSidebarMenuVisible = false
            windowState.spaceDraftTheme = .randomPreset()
        }
    }


    // MARK: - Computed Properties

    private var menuTransition: AnyTransition {
        .move(edge: nookSettings.sidebarPosition == .left ? .leading : .trailing)
            .combined(with: .opacity)
    }
}

/// The Agent space while the window shows another: a click opens it, and the icon pulses while a
/// tool call runs.
private struct AgentSpaceRow: View {
    let tabCount: Int
    let busy: Bool
    let toggle: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: NookDesign.Spacing.md) {
                Image(systemName: "sparkles")
                    .font(.system(size: NookDesign.Size.rowGlyph, weight: .medium))
                    .foregroundStyle(NookDesign.Surface.agentGradient)
                    .frame(width: NookDesign.Size.favicon)
                    .nookPulse(while: busy)
                Text("Agent · \(tabCount) \(tabCount == 1 ? "tab" : "tabs")")
                    .font(NookDesign.Font.body)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isHovering ? .secondary : .tertiary)
            .padding(.horizontal, NookDesign.Spacing.rowPadding)
            .frame(height: NookDesign.Size.row)
            .background(isHovering ? NookDesign.Surface.fill : Color.clear)
            .clipShape(NookDesign.Radius.shape(NookDesign.Radius.md))
            .contentShape(NookDesign.Radius.shape(NookDesign.Radius.md))
        }
        .buttonStyle(.plain)
        .onHoverTracking { hovering in
            withAnimation(NookDesign.Motion.hover(hovering)) { isHovering = hovering }
        }
    }
}

/// Observe width inside the cached page rather than rebuilding the paging controller.
private struct ResizableSpaceFavorites: View {
    @Environment(BrowserWindowState.self) private var windowState
    let spaceID: UUID

    var body: some View {
        PinnedGrid(width: windowState.sidebarContentWidth, spaceID: spaceID)
    }
}

/// The color scheme the window had before the current space's theme forced one on its chrome.
private struct BaseColorSchemeKey: EnvironmentKey { static let defaultValue: ColorScheme? = nil }

extension EnvironmentValues {
    var nookBaseColorScheme: ColorScheme? {
        get { self[BaseColorSchemeKey.self] }
        set { self[BaseColorSchemeKey.self] = newValue }
    }
}

/// The paging host caches its content; observe theme edits inside each cached page. Each page
/// takes its own space's forced scheme, so a neighbour mid-swipe is not drawn in the current one's.
private struct SpaceThemeScope: ViewModifier {
    @Environment(TabsController.self) private var tabs
    let spaceID: UUID
    let isIncognito: Bool
    let base: ColorScheme?
    @Environment(\.colorScheme) private var inherited

    /// Albor: what this page's site icons sit on.
    private func faviconBackdrop(_ theme: SpaceTheme?) -> Color {
        let systemDark = (base ?? inherited) == .dark
        return Color(nsColor: SpaceChromeBackground.flat(
            theme: theme, accent: AlborSpaceBackground.accent(of: spaceID, tabs: tabs, incognito: isIncognito),
            isActive: true, dark: theme?.isDark(systemDark: systemDark) ?? systemDark, systemDark: systemDark, glass: true))
    }

    func body(content: Content) -> some View {
        let space = tabs.space(spaceID)
        let theme = isIncognito || space?.isAgent == true ? nil : space?.theme
        content
            .environment(\.nookUsesDefaultSpaceTheme, space?.theme == nil)
            .environment(\.alborFaviconBackdrop, faviconBackdrop(theme))
            .transformEnvironment(\.colorScheme) { scheme in
                // As `spaceThemeAppearance`: a colourway that stays dark takes light text in light mode too.
                if theme?.alborColorway?.whiteText == true { scheme = .dark; return }
                switch theme?.mode {
                case .light?: scheme = .light
                case .dark?: scheme = .dark
                case .auto?, nil: if let base { scheme = base }
                }
            }
    }
}
