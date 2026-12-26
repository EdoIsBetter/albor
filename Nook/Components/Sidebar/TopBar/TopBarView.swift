// Licensed under GPL-3.0. See LICENSE.
//
//  TopBarView.swift
//  Nook
//
//  Created by Reynold on 23/09/2025.
//

import NookSettings
import AppKit
import SwiftUI
import WebKit
import NookDesign
import NookWeb
import NookUI

// Albor: the toolbar is its own first-level card (docs/albor/spacing-plan.md §2).
// Sizes: see TopBarMetrics.
enum TopBarMetrics {
    // Albor: the thin bar (spacing plan §2b): padding stays 4, the controls shrink to 32.
    // Albor (owner, 12 Dec 2026): 40 tall like Dia's (was 44), so its centre line is 26 (6 + 20);
    // the 32 controls sit 4 in from the card's corner on every side, radii concentric.
    static let height: CGFloat = 40
    static let horizontalPadding: CGFloat = 4
    static let verticalPadding: CGFloat = 4
    static let barRadius: CGFloat = NookDesign.Radius.card   // the page card's radius (owner, 19 Dec 2026: 11, concentric; was 20)
    // Albor (owner, 22 Dec 2026, "uncohesive"): every control has the tabs' shape. 32 tall, r12
    // (`NookDesign.Tab.radius`), 4 from the bar's edges and 4 apart; the field's soft fill
    // shows under the pointer. Before: a 30 pt capsule, r14 buttons, gaps of 8 and 2.
    static let control: CGFloat = 32          // buttons and address field
    static let gap: CGFloat = 4
    static let buttonRadius: CGFloat = NookDesign.Tab.radius       // 12
    static let buttonHeight: CGFloat = 28     // buttons inside the field, and the chips
    static let fieldButtonRadius: CGFloat = 10                     // 12 − 2
    static let fieldLeading: CGFloat = NookDesign.Spacing.rowPadding   // 8, as a tab's icon
    static let fieldTrailing: CGFloat = 2     // buttons inside the field: 28 centred in 32
}

/// Albor: views in a row, each after a `gap`; one with nothing to show (no width) takes no gap.
struct AlborToolsRow: Layout {
    let gap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }.filter { $0.width > 0 }
        return CGSize(width: sizes.reduce(0) { $0 + $1.width + gap }, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if size.width > 0 { x += gap }
            view.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(size))
            x += size.width
        }
    }
}

struct TopBarView: View {
    @Environment(\.alborSpaceTint) private var spaceTint
    @AppStorage(AlborPrefs.Key.showSidebarButton) private var showSidebarButton = true
    @AppStorage(AlborTabLayout.key) private var tabLayout = AlborTabLayout.sidebar.rawValue
    /// Albor (owner, 12 Dec 2026, after Zen): while the sidebar is docked open, its toggle
    /// sits in the sidebar (on the left, beside the window buttons); in the toolbar only otherwise.
    private var sidebarButtonInToolbar: Bool {
        pane == nil && tabLayout != AlborTabLayout.top.rawValue   // Albor (top-tabs plan): no sidebar to show with tabs on top
        && !windowState.isSidebarVisible
    }
    @AppStorage(AlborPrefs.Key.showBackButton) private var showBackButton = true
    @AppStorage(AlborPrefs.Key.showForwardButton) private var showForwardButton = true
    @AppStorage(AlborPrefs.Key.showReloadButton) private var showReloadButton = true
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(CommandPalette.self) private var commandPalette
    @Environment(\.nookSettings) var nookSettings
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering: Bool = false
    @AppStorage(AlborPrefs.Key.showNotesButton) private var showNotesButton = true
    @AppStorage(AlborPrefs.Key.showChatButton) private var showChatButton = true
    @AppStorage(AlborPrefs.Key.showSiteControlsButton) private var showSiteControlsButton = true
    @State private var previousTabId: UUID? = nil
    /// Albor (spacing plan §9): the top of the one card (toolbar, bookmarks bar, page). Only the
    /// card's top corners are round, and the bookmarks bar sits under the bar on the same colour.
    var inCard: Bool = false
    var showsBookmarks: Bool = false
    /// The row of tabs is out over the toolbar: on glass, the controls would show through its tabs.
    var covered: Bool = false
    /// The top corners: the card's, or none edge to edge.
    var radius: CGFloat = TopBarMetrics.barRadius
    /// Edge to edge the bar runs up to the window's top, over the gap a card would leave, with its controls in
    /// the middle of the whole height (owner, 23 Dec 2026). The window buttons follow (`AlborLayout.lineLift`).
    var topInset: CGFloat = 0
    /// In split view, the tab this toolbar belongs to: each pane has its own (AlborSplitView).
    var pane: UUID? = nil
    var paneWidth: CGFloat = .infinity
    /// The top right corner, when it differs from the left one.
    var trailingRadius: CGFloat? = nil

    /// The page it is about: the pane's, or the one the window shows.
    private var shownSession: PageSession? {
        if let pane { return browserManager.tabs.session(for: pane) }
        return browserManager.tabs.selectedSession(in: windowState)
    }

    /// False in a pane you're not using: its toolbar is quieter and leaves out the tools.
    private var isActive: Bool { pane == nil || windowState.selectedItemID == pane }

    var body: some View {

        ZStack {
          VStack(spacing: 0) {
            // Main content
            ZStack {
                HStack(spacing: 0) {
                    HStack(spacing: TopBarMetrics.gap) {
                        if let pane { AlborSplitGrip(itemID: pane).foregroundStyle(navButtonColor) }
                        if paneWidth >= AlborSplitMetrics.widthForNavigation, (showSidebarButton && sidebarButtonInToolbar) || showBackButton || showForwardButton || showReloadButton { navigationControls }

                        urlBar.alborSpot("address")
                    }

                    // Albor: tools that come and go. An empty one must not leave its gap behind.
                    AlborToolsRow(gap: TopBarMetrics.gap) {
                        // Albor (owner, 6 Dec 2026): pinned extensions outside the field, so they don't
                        // split its own buttons.
                        if isActive, paneWidth >= AlborSplitMetrics.widthForExtensions { pinnedExtensionButtons }

                        // Albor: the update notice, first of the tools on the right.
                        // Albor: the focus timer while a session runs.
                        // In split view what belongs to the window is in the row above (AlborSplitHeader).
                        if pane == nil {
                            AlborLectureChip(height: TopBarMetrics.buttonHeight, barScheme: toolbarIsDark ? .dark : .light)
                            AlborGlanceChip(height: TopBarMetrics.buttonHeight, barScheme: toolbarIsDark ? .dark : .light)
                            AlborFocusChip(height: TopBarMetrics.buttonHeight, barScheme: toolbarIsDark ? .dark : .light)
                            AlborControlIndicator()
                        }
                        // Albor (owner, 12 Dec 2026): the update notice is at the sidebar's foot again.
                        // Albor (owner, 15 Dec 2026): downloads moved to the sidebar footer.
                        // With tabs across the top there is no sidebar: both are here, while they have
                        // something to show (owner, 22 Dec 2026, top-tabs plan).
                        if pane == nil, tabLayout == AlborTabLayout.top.rawValue {
                            AlborUpdateChip(height: TopBarMetrics.buttonHeight)
                            AlborMediaButton(color: navButtonColor)
                            AlborDownloadsButton(color: navButtonColor)
                        }
                    }

                    // Albor (owner, 15 Dec 2026): Notes and Ask Albor moved to the page's right-edge chip
                    // (AlborEdgeChip); the bar ends in the application menu, 4 from its edge.
                    if let pane {
                        AlborSplitPaneButtons(itemID: pane, color: navButtonColor, minimises: paneWidth >= AlborSplitMetrics.widthForMinimise)
                            .environment(\.colorScheme, toolbarIsDark ? .dark : .light)
                            .padding(.leading, TopBarMetrics.gap)
                    } else {
                        AlborAppMenuButton(color: navButtonColor, buttonScheme: toolbarIsDark ? .dark : .light)
                            .padding(.leading, TopBarMetrics.gap)
                    }

                }
                // Albor (owner, 12 Dec 2026): the toolbar's icons in a finer line, 1.0 pt at 16 pt.
                .environment(\.alborIconStroke, 1.5)

            }
            .opacity(covered ? 0 : isActive ? 1 : 0.7)   // 0.7 keeps the address over 4.5:1
            .padding(.leading, lightsRoom)
            .padding(.horizontal, TopBarMetrics.horizontalPadding)
            .padding(.vertical, TopBarMetrics.verticalPadding)
            .frame(maxWidth: .infinity)
            .frame(height: TopBarMetrics.height + topInset)

            if inCard && showsBookmarks {
                AlborBookmarksBarView()
                    // Albor: a 0.5 line between toolbar and bookmarks, 6 in from the card's edges
                    // like the controls, so the two rows read as separate levels.
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(Color.primary.opacity(0.12))
                            .frame(height: 0.5)
                            .padding(.horizontal, TopBarMetrics.horizontalPadding)
                            .allowsHitTesting(false)
                    }
                    .environment(\.colorScheme, toolbarIsDark ? .dark : .light)   // its text follows the bar
            }
          }
            // Not into the title band above: in split view that is the row with Add, and this took its clicks.
            .background(topBarBackgroundColor, ignoresSafeAreaEdges: [])
            .animation(
                shouldAnimateColorChange ? NookDesign.Motion.standard : nil,
                value: topBarBackgroundColor
            )
            // Albor: a whole card, no rule along the bottom; in the one card only its top corners round.
            .clipShape(inCard
                ? AnyShape(UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: 0,
                                                  bottomTrailingRadius: 0, topTrailingRadius: trailingRadius ?? radius,
                                                  style: .continuous))
                : AnyShape(NookDesign.Radius.shape(radius)))
        }
        .background(
            GeometryReader { geometry in
                Color.clear
                    .preference(
                        key: URLBarFramePreferenceKey.self,
                        value: geometry.frame(in: .named("WindowSpace"))
                    )
            }
        )
        // One lock in the window: its panel hangs off the one in use.
        .transformPreference(AlborSiteLockAnchorKey.self) { if !isActive { $0 = nil } }
        .onChange(of: toolbarIsDark, initial: true) { _, dark in
            if pane == nil { AlborWindowUI.of(windowState.id).toolbarDark = dark }
        }
        .onChange(of: topBarBackgroundColor, initial: true) { _, color in
            guard pane == nil else { return }
            withAnimation(shouldAnimateColorChange ? NookDesign.Motion.standard : nil) {
                AlborWindowUI.of(windowState.id).toolbarColor = color
            }
        }
        .onAppear {
            // Initialize previousTabId to the selection so the first color change doesn't animate
            previousTabId = windowState.selectedItemID
        }
        .onChange(of: windowState.selectedItemID) { oldId, newId in
            previousTabId = oldId
            // Update previousTabId after a brief delay so the next color change within this page animates
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                previousTabId = newId
            }
        }
    }

    private var navigationControls: some View {
        HStack(spacing: 0) {
            // Albor: the brand's line icons (brand system "Icons"). Each button can be switched
            // off in Settings › Appearance › Buttons.
            if showSidebarButton && sidebarButtonInToolbar {
            Button {
                browserManager.toggleSidebar(for: windowState)
            } label: { Label { Text("Toggle Sidebar") } icon: { AlborIcon(windowState.isSidebarVisible ? .sidebar : .sidebarOpen).alborSpot("sidebar-button") } }
            .labelStyle(.iconOnly)
            .alborHelp(windowState.isSidebarVisible ? "Hide sidebar" : "Show sidebar", .toggleSidebar)
            .foregroundStyle(navButtonColor)
            }

            // Albor (polish, 12 Dec 2026): back and forward show only when they can be used.
            if showBackButton, session?.canGoBackOrReturn ?? false {
            Button(action: goBack) { Label { Text("Go Back") } icon: { AlborIcon(.back, hoverCue: true) } }
                .alborHelp("Go back", .goBack)
                .labelStyle(.iconOnly)
                .foregroundStyle(navButtonColor)
                .animation(
                    shouldAnimateColorChange ? NookDesign.Motion.standard : nil,
                    value: navButtonColor
                )
                .disabled(!(session?.canGoBackOrReturn ?? false))
                .opacity((session?.canGoBackOrReturn ?? false) ? 1.0 : 0.4)
                .contextMenu {
                    NavigationHistoryContextMenu(
                        historyType: .back,
                        windowState: windowState
                    )
                }
            }

            if showForwardButton, session?.canGoForward ?? false {
            Button(action: goForward) { Label { Text("Go Forward") } icon: { AlborIcon(.forward, hoverCue: true) } }
                .alborHelp("Go forward", .goForward)
            .labelStyle(.iconOnly)
            .foregroundStyle(navButtonColor)
            .animation(
                shouldAnimateColorChange ? NookDesign.Motion.standard : nil,
                value: navButtonColor
            )
            .disabled(!(session?.canGoForward ?? false))
            .opacity((session?.canGoForward ?? false) ? 1.0 : 0.4)
            .contextMenu {
                NavigationHistoryContextMenu(
                    historyType: .forward,
                    windowState: windowState
                )
            }
            }

            if showReloadButton {
            Button {
                if session?.isLoading == true {
                    session?.stop()
                } else {
                    refreshCurrentTab()
                }
            } label: {
                // No `.symbolEffect(.replace)` here: it held the main thread about 130 ms at each end of a load.
                AlborReloadIcon(isLoading: session?.isLoading == true)   // Albor: turns once, then stop
            }
            .labelStyle(.iconOnly)
            .alborHelp(session?.isLoading == true ? "Stop loading" : "Reload this page", session?.isLoading == true ? .stopLoading : .refresh)
            .foregroundStyle(navButtonColor)
            .animation(
                shouldAnimateColorChange ? NookDesign.Motion.standard : nil,
                value: navButtonColor
            )
            }
        }
        .buttonStyle(NookIconButtonStyle(size: TopBarMetrics.control, radius: TopBarMetrics.buttonRadius))
        // Albor (owner, 12 Dec 2026): no well behind the buttons: they sit bare, as in Zen (it read
        // as extra noise).
        // The bar takes the page's colour, so the control follows that, not the system appearance.
        .environment(\.colorScheme, toolbarIsDark ? .dark : .light)
    }

    private var urlBar: some View {
        HStack(spacing: 8) {
            // Albor: on a web page the icon is the lock button (AlborSiteInfo); else only a picture.
            if let page = sitePage {
                AlborSiteLockButton(session: page)
            } else {
                AlborIcon(fieldIcon, size: 14)
                    .foregroundStyle(.secondary)
                    .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                    .accessibilityHidden(true)
            }
            if shownSession != nil {
                // URL text area — tappable to open command palette
                // Two texts so a narrow bar cuts the path or title first and then the host's
                // head: `accounts.google.com.x.evil.tld` must keep `evil.tld`.
                HStack(spacing: 0) {
                    if AlborArtifactTab.isArtifact(shownSession?.url) {
                        // Albor: never the page's own title here, so it can't pass for a site.
                        Text("Artifact").foregroundStyle(toolbarIsDark ? Color.white.opacity(0.8) : Color.black.opacity(0.7))
                    } else if isOnSettings {
                        Text("Settings").foregroundStyle(toolbarIsDark ? Color.white.opacity(0.8) : Color.black.opacity(0.7))
                    } else if isOnNewTab {
                        Text("Search or enter address")   // Albor: wireframe placeholder
                            .foregroundStyle(toolbarIsDark ? Color.white.opacity(0.5) : Color.black.opacity(0.6))
                    } else {
                        Text(displayURL.host)
                            .truncationMode(.head)
                            .layoutPriority(1)
                        Text(displayURL.rest)
                            .truncationMode(.tail)
                    }
                }
                    .font(NookDesign.Font.body)
                    .foregroundStyle(urlBarTextColor)
                    .tracking(-0.1)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Albor: the field's own tap (below) covers the whole grey shape.

                // Albor (owner, 5 Dec 2026): copy link, split, bookmark and site controls fade in
                // while the pointer is over the field, as in Dia. They keep their place at rest so
                // nothing shifts; pinned extensions stay shown.
                if !isOnSettings && !isOnNewTab && showsFieldButtons {
                    AlborFieldHoverButtons(size: TopBarMetrics.buttonHeight, windowScheme: colorScheme)
                        .opacity(fieldButtonsShown ? 1 : 0)
                        .allowsHitTesting(fieldButtonsShown)
                }

                // Site controls, the field's fourth hover button. Pinned extensions sit outside
                // the field, to its right (owner, 6 Dec 2026).
                if let extensionManager = browserManager.extensionManager(for: windowState) {
                    if showSiteControlsButton && showsFieldButtons {
                    // Albor: concentric with the field's corner, like its neighbours.
                    ExtensionLibraryButton(radius: TopBarMetrics.fieldButtonRadius)
                        .environmentObject(browserManager)
                        .opacity(fieldButtonsShown ? 1 : 0)   // Albor: hover
                        .allowsHitTesting(fieldButtonsShown)
                        .onAppear {
                            let installedIDs = extensionManager.installedExtensions
                                .filter { $0.isEnabled }
                                .map { $0.id }
                            browserManager.nookSettings?.migrateExtensionPinStateIfNeeded(installedExtensionIDs: installedIDs)
                        }
                    }
                }

                // Albor (owner, 25 Dec 2026): translate, while the page is in a foreign language. Last, so
                // the hover buttons' empty places are not between it and the field's edge.
                if isActive { AlborTranslateButton(showsWords: showsFieldButtons) }
            } else {
                // Albor: no tab open (the start page): the field still opens the address panel.
                Text("Search or enter address")
                    .font(NookDesign.Font.body)
                    .foregroundStyle(toolbarIsDark ? Color.white.opacity(0.5) : Color.black.opacity(0.6))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        // Albor: icons inside the field take the bar's colour (a white page made them vanish).
        .environment(\.colorScheme, toolbarIsDark ? .dark : .light)
        .frame(maxWidth: .infinity)
        .padding(.leading, TopBarMetrics.fieldLeading)
        .padding(.trailing, TopBarMetrics.fieldTrailing)
        .frame(height: TopBarMetrics.control)
        .background(urlBarBackgroundColor)
        .animation(
            shouldAnimateColorChange ? NookDesign.Motion.standard : nil,
            value: urlBarBackgroundColor
        )
        .clipShape(NookDesign.Radius.shape(TopBarMetrics.buttonRadius))
        // Albor (owner, 5 Dec 2026): the whole grey shape opens the address panel, not just the
        // text; the buttons inside keep their own clicks.
        .contentShape(NookDesign.Radius.shape(TopBarMetrics.buttonRadius))
        .onTapGesture { openAddressPanel() }
        .pointerStyle(.horizontalText)
        .animation(NookDesign.Motion.hover(fieldButtonsShown), value: fieldButtonsShown)
        // Albor: where the address panel grows from.
        .background(GeometryReader { geo in
            Color.clear
                .onChange(of: AddressPlace(frame: geo.frame(in: .global), active: isActive), initial: true) { _, place in
                    if place.active { AlborWindowUI.of(windowState.id).addressFrame = place.frame }
                }
        })
        .onHoverTracking { hovering in
            withAnimation(NookDesign.Motion.hover(hovering)) {
                isHovering = hovering
            }
        }
    }

    @ViewBuilder private var pinnedExtensionButtons: some View {
        if shownSession != nil,
           let extensionManager = browserManager.extensionManager(for: windowState) {
            let pinnedIDs = browserManager.nookSettings?.pinnedExtensionIDs ?? []
            let pinnedExtensions = extensionManager.installedExtensions.filter { pinnedIDs.contains($0.id) && $0.isEnabled }
            if !pinnedExtensions.isEmpty {
                ExtensionActionView(extensions: pinnedExtensions)
                    .environmentObject(browserManager)
                    .environment(\.colorScheme, toolbarIsDark ? .dark : .light)
            }
        }
    }

    /// Albor: the field's hover buttons show while the pointer is over it, or while one of their
    /// panels (site controls, the bookmark card, the split list) is open.
    private var fieldButtonsShown: Bool {
        isHovering || windowState.isExtensionLibraryVisible || AlborWindowUI.of(windowState.id).bookmarkCardOpen
            || AlborWindowUI.of(windowState.id).siteInfoHost != nil || AlborWindowUI.of(windowState.id).splitListOpen
    }

    /// Albor: the http(s) page the lock speaks for. A page that failed to load or was blocked has
    /// no connection to describe.
    private var sitePage: PageSession? { AlborSiteInfo.page(shownSession) }

    /// A narrow pane keeps its field for the address.
    private var showsFieldButtons: Bool { isActive && paneWidth >= AlborSplitMetrics.widthForFieldButtons }

    private struct AddressPlace: Equatable { let frame: CGRect; let active: Bool }

    /// Albor: the panel grows from the field (Dia-style); a new tab starts empty.
    private func openAddressPanel() {
        let url = shownSession?.url
        commandPalette.openFromAddressField(url.map { AlborNewTab.isNewTab($0) || AlborArtifactTab.isArtifact($0) ? nil : $0 } ?? nil)
    }

    /// Nil while another window holds the page: its controls stay inert until Move Here.
    private var session: PageSession? {
        guard let pane else { return browserManager.tabs.controllableSession(in: windowState) }
        return browserManager.tabs.isPageShownElsewhere(pane, from: windowState) ? nil : shownSession
    }

    /// This window's own view of the page, so a clone navigates in its window.
    private var windowWebView: WKWebView? {
        session.flatMap { browserManager.webViewCoordinator?.getWebView(for: $0.itemID, in: windowState.id) }
    }

    private func goBack() {
        session?.goBack(in: windowWebView)
    }

    private func goForward() {
        if let webView = windowWebView { webView.goForward() } else { session?.goForward() }
    }

    private func refreshCurrentTab() {
        session?.refresh()
    }

    // Determine if we should animate color changes (within same tab) or snap (tab switch)
    private var shouldAnimateColorChange: Bool {
        if pane != nil { return true }
        let selectedItemID = shownSession?.id
        return selectedItemID == previousTabId
    }

    // Top bar background color - matches top-right pixel of webview
    private var topBarBackgroundColor: Color {
        // Albor: on a page Albor draws, the bar matches that page, not the blank one under it.
        if isOnAlborPage { return Color(nsColor: NookDesign.Surface.alborSurface) }
        if let currentTab = shownSession,
            let topBarColor = currentTab.topBarBackgroundColor
        {
            return Color(nsColor: topBarColor)
        }
        // Fallback to page background color if top bar color not available yet
        if let currentTab = shownSession,
            let pageColor = currentTab.pageBackgroundColor
        {
            return Color(nsColor: pageColor)
        }
        // Fallback to system theme colors when no tab or color available
        // This ensures the top bar has a proper background even before page loads
        return Color(nsColor: NookDesign.Surface.alborWin)
    }


    /// A page Albor draws itself: the new tab page or Settings (they share the bar's colours).
    private var isOnNewTab: Bool {
        let url = shownSession?.url
        return AlborNewTab.isNewTab(url) || AlborSettingsTab.isSettings(url) || AlborArtifactTab.isArtifact(url)
    }

    /// The above, or the page for a load that failed: all on the same paper, so the same bar.
    private var isOnAlborPage: Bool { isOnNewTab || shownSession?.loadError != nil }

    private var isOnSettings: Bool {
        AlborSettingsTab.isSettings(shownSession?.url)
    }

    private var showsChat: Bool {
        (browserManager.nookSettings?.showAIAssistant ?? false) && !windowState.isSidebarAIChatVisible
    }

    /// Albor: whether the bar is drawn dark (the page's colour), for the nav well.
    /// Room for the window buttons when they sit on the bar. Its edge is the window's, or 6 in as a card.
    private var lightsRoom: CGFloat {
        guard AlborLayout.lightsOnToolbar(in: windowState, settings: nookSettings) else { return 0 }
        return AlborLayout.afterLights - TopBarMetrics.horizontalPadding - (radius > 0 ? NookDesign.Chrome.pageInset : 0)
    }

    private var toolbarIsDark: Bool {
        if isOnAlborPage { return colorScheme == .dark }
        if let tab = shownSession {
            if let color = tab.topBarBackgroundColor { return color.isPerceivedDark }
            if let color = tab.pageBackgroundColor { return color.isPerceivedDark }
        }
        return colorScheme == .dark
    }

    // Nav button color - light on dark backgrounds, dark on light backgrounds
    private var navButtonColor: Color {
        if isOnAlborPage { return .primary }
        if let currentTab = shownSession,
            let topBarColor = currentTab.topBarBackgroundColor
        {
            return topBarColor.isPerceivedDark
                ? Color.white.opacity(0.9) : Color.black.opacity(0.8)
        }
        // Fallback to page background color
        if let currentTab = shownSession,
            let pageColor = currentTab.pageBackgroundColor
        {
            return pageColor.isPerceivedDark
                ? Color.white.opacity(0.9) : Color.black.opacity(0.8)
        }

        // Fallback
        return .primary
    }

    // Albor: the field is the bar itself at rest; hovering lifts it a little lighter (a tint over
    // the bar, never a new colour: the blank page under a new tab used to turn it white).
    private var urlBarBackgroundColor: Color {
        // Only under the pointer (owner, 22 Dec 2026): at rest the address sits bare on the bar.
        guard isHovering else { return .clear }
        return toolbarIsDark ? Color.white.opacity(0.07) : Color.black.opacity(0.045)
    }

    /// Before the address, where there is no lock button (see `sitePage`).
    private var fieldIcon: AlborIconName {
        if isOnSettings { return .gear }
        guard shownSession != nil, !isOnNewTab else { return .search }
        return .globe
    }

    // Text color for URL bar - ensures proper contrast with the bar it sits on.
    private var urlBarTextColor: Color {
        toolbarIsDark ? Color.white.opacity(0.85) : Color.black.opacity(0.8)
    }

    // Bottom border color - lighter when dark, darker when light
    private var bottomBorderColor: Color {
        if let currentTab = shownSession,
            let topBarColor = currentTab.topBarBackgroundColor
        {
            let baseColor = Color(nsColor: topBarColor)
            // Make lighter if dark, darker if light
            return adjustColorBrightness(
                baseColor,
                factor: topBarColor.isPerceivedDark ? 1.2 : 0.85
            )
        }
        // Fallback to page background color
        if let currentTab = shownSession,
            let pageColor = currentTab.pageBackgroundColor
        {
            let baseColor = Color(nsColor: pageColor)
            return adjustColorBrightness(
                baseColor,
                factor: pageColor.isPerceivedDark ? 1.2 : 0.85
            )
        }
        // Fallback to system separator color
        return Color(nsColor: .separatorColor)
    }

    // Helper to adjust color brightness
    private func adjustColorBrightness(_ color: Color, factor: CGFloat) -> Color
    {
        #if canImport(AppKit)
            guard let nsColor = NSColor(color).usingColorSpace(.sRGB) else {
                return color
            }
            var r: CGFloat = 0
            var g: CGFloat = 0
            var b: CGFloat = 0
            var a: CGFloat = 0
            nsColor.getRed(&r, green: &g, blue: &b, alpha: &a)

            // Clamp values between 0 and 1
            r = min(1.0, max(0.0, r * factor))
            g = min(1.0, max(0.0, g * factor))
            b = min(1.0, max(0.0, b * factor))

            return Color(
                nsColor: NSColor(srgbRed: r, green: g, blue: b, alpha: a)
            )
        #else
            return color
        #endif
    }

    private var displayURL: (host: AttributedString, rest: AttributedString) {
        guard let currentTab = shownSession
        else {
            return ("", "")
        }

        return formatURL(
            currentTab.url,
            title: currentTab.title,
            isHovering: isHovering
        )
    }

    /// The host apart from what follows it, so each can truncate its own way.
    private func formatURL(_ url: URL, title: String?, isHovering: Bool)
        -> (host: AttributedString, rest: AttributedString)
    {
        if isHovering {
            guard let host = url.host else {
                return (AttributedString(browserManager.lookupRequest(for: url) ?? url.absoluteString), "")
            }

            let cleanHost =
                host.hasPrefix("www.") ? String(host.dropFirst(4)) : host

            let hostString = AttributedString(cleanHost)

            var pathString = AttributedString()

            if !url.path.isEmpty {
                pathString += AttributedString(url.path)
            }

            if let query = url.query {
                pathString += AttributedString("?" + query)
            }

            pathString.foregroundColor = urlBarTextColor.opacity(0.75)

            return (hostString, pathString)
        }

        guard let host = url.host else {
            return (AttributedString(browserManager.lookupRequest(for: url) ?? url.absoluteString), "")
        }

        let cleanHost =
            host.hasPrefix("www.") ? String(host.dropFirst(4)) : host

        // Albor (owner, 19 Dec 2026): at rest the site alone, as Safari shows it; the path on
        // hover, the full address in the field.
        return (AttributedString(cleanHost), "")
    }
}

struct ChatButton: View {
    @Environment(\.alborSpaceTint) private var spaceTint
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var isHovered: Bool = false

    var navButtonColor: Color
    /// Albor: concentric with the bar's corner it sits in.
    var radius: CGFloat = TopBarMetrics.buttonRadius
    /// The hover highlight's corner: concentric with whatever the button sits in.
    var buttonRadius: CGFloat = TopBarMetrics.buttonRadius

    /// Albor (owner, 21 Dec 2026): the AI panel is open (not the column on a developer tab).
    private var isOpen: Bool {
        windowState.isSidebarAIChatVisible
            && (browserManager.nookSettings?.developerModeEnabled != true || windowState.devPanelTab == .agent)
    }

    var body: some View {
        Button {
            if windowState.isSidebarAIChatVisible, !isOpen {
                withAnimation(NookDesign.Motion.standard) { windowState.devPanelTab = .agent }
            } else {
                browserManager.toggleAISidebar(for: windowState)
            }
        } label: {
            // Albor (polish, 12 Dec 2026): an icon like Notes beside it, not a labelled chip;
            // the name is in the hover hint.
            // Owner, 12 Dec 2026: the same 28 r14 hover background as Notes beside it.
            // Owner, 15 Dec 2026: the brand's chat icon, drawn and highlighted like Notes beside it.
            // Owner, 21 Dec 2026: filled and raised while the panel is open, as Notes is.
            Label { Text(isOpen ? "Close Albor AI" : "Open Albor AI") } icon: { AlborIcon(.chat, filled: isOpen, animated: false) }
                .labelStyle(.iconOnly)
                .foregroundStyle(navButtonColor)
        }
        .buttonStyle(NookIconButtonStyleAlbor(on: isOpen, radius: buttonRadius))
        .alborHelp(isOpen ? "Close Albor AI" : "Open Albor AI", .toggleAIAssistant)

    }
    
    private var backgroundColor: Color {
        isHovered ? NookDesign.Surface.control(tint: spaceTint) : Color.clear
    }

}

