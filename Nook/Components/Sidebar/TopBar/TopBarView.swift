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
// Card 44, inset 4 → controls 36 (radius 16) → buttons 28 (radius 12). Concentric with R 20.
enum TopBarMetrics {
    // Albor: the thin bar (spacing plan §2b): padding stays 4, the controls shrink to 32.
    // Albor (owner, 12 Dec 2026): 40 tall like Dia's (was 44), so its centre line is 26 (6 + 20);
    // the 32 controls sit 4 in from the card's corner on every side, radii concentric.
    static let height: CGFloat = 40
    static let horizontalPadding: CGFloat = 4
    static let verticalPadding: CGFloat = 4
    static let barRadius: CGFloat = 20        // the page card's radius
    static let control: CGFloat = 32          // nav well and address field height
    static let controlRadius: CGFloat = 16    // 20 − 4
    static let groupInset: CGFloat = 2        // nav well padding → buttons 28
    static let buttonWidth: CGFloat = 32
    static let buttonHeight: CGFloat = 28
    static let buttonRadius: CGFloat = 14     // 16 − 2
    static let toolGroupGap: CGFloat = 8      // extra before Notes: 8 + 8 = 16 from the extensions
    static let fieldLeading: CGFloat = 10     // address text inset
    // Albor (owner, 12 Dec 2026): the address field a little tighter than the bar's other controls,
    // 30 tall (5 from the bar's top and bottom), its radius concentric with the bar's corner.
    static let field: CGFloat = 30
    static let fieldRadius: CGFloat = 15      // 20 − 5
    static let fieldTrailing: CGFloat = 1     // buttons inside the field: 28 centred in 30, r14 = 15 − 1
    static let trailingMargin: CGFloat = 2    // a last 28 button sits 6 from the bar's edge, as from its top
}

struct TopBarView: View {
    @Environment(\.alborSpaceTint) private var spaceTint
    @AppStorage(AlborPrefs.Key.showSidebarButton) private var showSidebarButton = true
    @AppStorage(AlborTabLayout.key) private var tabLayout = AlborTabLayout.sidebar.rawValue
    /// Albor (owner, 12 Dec 2026, after Zen): while the sidebar is docked open on the left, its
    /// toggle sits in the sidebar beside the window buttons; in the toolbar only otherwise
    /// (sidebar hidden or auto-hiding, tabs on top, sidebar on the right).
    private var sidebarButtonInToolbar: Bool {
        !(windowState.isSidebarVisible && tabLayout != AlborTabLayout.top.rawValue
          && nookSettings.sidebarPosition == .left)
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

    var body: some View {
        let cornerRadius: CGFloat = nookSettings.hideWebContentBorder ? 0 : TopBarMetrics.barRadius

        ZStack {
          VStack(spacing: 0) {
            // Main content
            ZStack {
                HStack(spacing: 8) {
                    if (showSidebarButton && sidebarButtonInToolbar) || showBackButton || showForwardButton || showReloadButton { navigationControls }

                    urlBar

                    // Albor (owner, 6 Dec 2026): pinned extensions outside the field, so they don't
                    // split its own buttons; 8 from the field like the other tools on the bar.
                    pinnedExtensionButtons

                    // Albor: the update notice, first of the tools on the right.
                    // Albor: the focus timer while a session runs.
                    AlborGlanceChip(height: TopBarMetrics.buttonHeight)
                    AlborFocusChip(height: TopBarMetrics.buttonHeight)
                    AlborControlIndicator()
                    // Albor (owner, 12 Dec 2026): the update notice is at the sidebar's foot again.
                    // With tabs across the top (no sidebar) it stays in the tab bar (AlborTopTabs).
                    // Albor (owner, 12 Dec 2026): downloads, while one runs and a while after.
                    AlborDownloadsButton(color: navButtonColor)
                        .environment(\.colorScheme, toolbarIsDark ? .dark : .light)

                    // Albor: tools on the bar (wireframe): notes, raised while open. Each can be
                    // hidden in Settings › Appearance › Toolbar.
                    if showNotesButton {
                        AlborNotesButton(color: navButtonColor)
                            .environment(\.colorScheme, toolbarIsDark ? .dark : .light)   // its chip follows the bar
                            // Owner, 6 Dec 2026: 16 from what comes before (8 more than the bar's spacing),
                            // so Notes and Albor AI read as the bar's own tools, not one more extension.
                            .padding(.leading, TopBarMetrics.toolGroupGap)
                            .padding(.trailing, showsChat && showChatButton ? 0 : TopBarMetrics.trailingMargin)
                    }

                    if showsChat && showChatButton
                    {
                        // Albor: a 32 control in the bar's corner, 6 from its top and right edges,
                        // its radius concentric with the corner's (20 − 6).
                        // Owner, 12 Dec 2026: a pair with Notes, 2 apart (as the nav well's buttons),
                        // the same 28 button, 6 from the bar's edge so its r14 is concentric (20 − 6).
                        ChatButton(navButtonColor: navButtonColor)
                            .environment(\.colorScheme, toolbarIsDark ? .dark : .light)   // its fill follows the bar, as the nav well's does
                            .padding(.leading, showNotesButton ? 2 - 8 : 0)
                            .padding(.trailing, TopBarMetrics.trailingMargin)
                    }

                }
                // Albor (owner, 12 Dec 2026): the toolbar's icons in a finer line, 1.0 pt at 16 pt.
                .environment(\.alborIconStroke, 1.5)

            }
            .padding(.horizontal, TopBarMetrics.horizontalPadding)
            .padding(.vertical, TopBarMetrics.verticalPadding)
            .frame(maxWidth: .infinity)
            .frame(height: TopBarMetrics.height)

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
            .background(topBarBackgroundColor)
            .animation(
                shouldAnimateColorChange ? NookDesign.Motion.standard : nil,
                value: topBarBackgroundColor
            )
            // Albor: a whole card, no rule along the bottom; in the one card only its top corners round.
            .clipShape(inCard
                ? AnyShape(UnevenRoundedRectangle(topLeadingRadius: NookDesign.Radius.page, bottomLeadingRadius: 0,
                                                  bottomTrailingRadius: 0, topTrailingRadius: NookDesign.Radius.page,
                                                  style: .continuous))
                : AnyShape(NookDesign.Radius.shape(cornerRadius)))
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
            } label: { Label { Text("Toggle Sidebar") } icon: { AlborIcon(windowState.isSidebarVisible ? .sidebar : .sidebarOpen) } }
            .labelStyle(.iconOnly)
            .alborHelp(windowState.isSidebarVisible ? "Hide sidebar" : "Show sidebar", .toggleSidebar)
            .foregroundStyle(navButtonColor)
            }

            // Albor (polish, 12 Dec 2026): back and forward show only when they can be used.
            if showBackButton, session?.canGoBackOrReturn ?? false {
            Button(action: goBack) { Label { Text("Go Back") } icon: { AlborIcon(.back) } }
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
            Button(action: goForward) { Label { Text("Go Forward") } icon: { AlborIcon(.forward) } }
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
                AlborIcon(session?.isLoading == true ? .close : .reload)
                    .id(session?.isLoading == true)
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
        .buttonStyle(NookIconButtonStyle(size: TopBarMetrics.buttonHeight, width: TopBarMetrics.buttonWidth, radius: TopBarMetrics.buttonRadius))
        .padding(TopBarMetrics.groupInset)
        .frame(height: TopBarMetrics.control)
        // Albor (owner, 12 Dec 2026): no well behind the buttons: they sit bare, as in Zen (it read
        // as extra noise). The 2 inset stays, so each button's r14 hover stays concentric (16 − 2).
        // The bar takes the page's colour, so the control follows that, not the system appearance.
        .environment(\.colorScheme, toolbarIsDark ? .dark : .light)
    }

    private var urlBar: some View {
        HStack(spacing: 8) {
            if browserManager.tabs.selectedSession(in: windowState) != nil {
                // URL text area — tappable to open command palette
                // Two texts so a narrow bar cuts the path or title first and then the host's
                // head: `accounts.google.com.x.evil.tld` must keep `evil.tld`.
                HStack(spacing: 0) {
                    if isOnSettings {
                        Text("Settings").foregroundStyle(toolbarIsDark ? Color.white.opacity(0.8) : Color.black.opacity(0.7))
                    } else if isOnNewTab {
                        Text("Search or enter address")   // Albor: wireframe placeholder
                            .foregroundStyle(toolbarIsDark ? Color.white.opacity(0.5) : Color.black.opacity(0.45))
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
                if !isOnSettings && !isOnNewTab {
                    AlborFieldHoverButtons(size: TopBarMetrics.buttonHeight)
                        .opacity(fieldButtonsShown ? 1 : 0)
                        .allowsHitTesting(fieldButtonsShown)
                }

                // Site controls, the field's fourth hover button. Pinned extensions sit outside
                // the field, to its right (owner, 6 Dec 2026).
                if let extensionManager = browserManager.extensionManager(for: windowState) {
                    if showSiteControlsButton {
                    // Albor (owner, 12 Dec 2026): r14, concentric with the field's end, like its neighbours.
                    ExtensionLibraryButton(radius: TopBarMetrics.buttonRadius)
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
            } else {
                // Albor: no tab open (the start page): the field still opens the address panel.
                Text("Search or enter address")
                    .font(NookDesign.Font.body)
                    .foregroundStyle(toolbarIsDark ? Color.white.opacity(0.5) : Color.black.opacity(0.45))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        // Albor: icons inside the field take the bar's colour (a white page made them vanish).
        .environment(\.colorScheme, toolbarIsDark ? .dark : .light)
        .frame(maxWidth: .infinity)
        .padding(.leading, TopBarMetrics.fieldLeading)
        .padding(.trailing, TopBarMetrics.fieldTrailing)
        .frame(height: TopBarMetrics.field)
        .background(urlBarBackgroundColor)
        .animation(
            shouldAnimateColorChange ? NookDesign.Motion.standard : nil,
            value: urlBarBackgroundColor
        )
        .clipShape(NookDesign.Radius.shape(TopBarMetrics.fieldRadius))
        // Albor (owner, 5 Dec 2026): the whole grey shape opens the address panel, not just the
        // text; the buttons inside keep their own clicks.
        .contentShape(NookDesign.Radius.shape(TopBarMetrics.fieldRadius))
        .onTapGesture { openAddressPanel() }
        .pointerStyle(.horizontalText)
        .animation(NookDesign.Motion.hover(fieldButtonsShown), value: fieldButtonsShown)
        // Albor: where the address panel grows from.
        .background(GeometryReader { geo in
            Color.clear
                .onAppear { AlborWindowUI.of(windowState.id).addressFrame = geo.frame(in: .global) }
                .onChange(of: geo.frame(in: .global)) { _, frame in AlborWindowUI.of(windowState.id).addressFrame = frame }
        })
        .onHoverTracking { hovering in
            withAnimation(NookDesign.Motion.hover(hovering)) {
                isHovering = hovering
            }
        }
    }

    @ViewBuilder private var pinnedExtensionButtons: some View {
        if browserManager.tabs.selectedSession(in: windowState) != nil,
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
    /// panels (site controls, the bookmark card) is open.
    private var fieldButtonsShown: Bool {
        isHovering || windowState.isExtensionLibraryVisible || AlborWindowUI.of(windowState.id).bookmarkCardOpen
    }

    /// Albor: the panel grows from the field (Dia-style); a new tab starts empty.
    private func openAddressPanel() {
        let url = browserManager.tabs.selectedSession(in: windowState)?.url
        commandPalette.openFromAddressField(url.map { AlborNewTab.isNewTab($0) ? nil : $0 } ?? nil)
    }

    /// Nil while another window holds the page: its controls stay inert until Move Here.
    private var session: PageSession? {
        browserManager.tabs.controllableSession(in: windowState)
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
        let selectedItemID = browserManager.tabs.selectedSession(in: windowState)?.id
        return selectedItemID == previousTabId
    }

    // Top bar background color - matches top-right pixel of webview
    private var topBarBackgroundColor: Color {
        // Albor: on a new tab the bar matches the new tab page, not the blank page under it.
        if isOnNewTab { return Color(nsColor: NookDesign.Surface.alborSurface) }
        if let currentTab = browserManager.tabs.selectedSession(in: windowState),
            let topBarColor = currentTab.topBarBackgroundColor
        {
            return Color(nsColor: topBarColor)
        }
        // Fallback to page background color if top bar color not available yet
        if let currentTab = browserManager.tabs.selectedSession(in: windowState),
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
        let url = browserManager.tabs.selectedSession(in: windowState)?.url
        return AlborNewTab.isNewTab(url) || AlborSettingsTab.isSettings(url)
    }

    private var isOnSettings: Bool {
        AlborSettingsTab.isSettings(browserManager.tabs.selectedSession(in: windowState)?.url)
    }

    private var showsChat: Bool {
        (browserManager.nookSettings?.showAIAssistant ?? false) && !windowState.isSidebarAIChatVisible
    }

    /// Albor: whether the bar is drawn dark (the page's colour), for the nav well.
    private var toolbarIsDark: Bool {
        if isOnNewTab { return colorScheme == .dark }
        if let tab = browserManager.tabs.selectedSession(in: windowState) {
            if let color = tab.topBarBackgroundColor { return color.isPerceivedDark }
            if let color = tab.pageBackgroundColor { return color.isPerceivedDark }
        }
        return colorScheme == .dark
    }

    // Nav button color - light on dark backgrounds, dark on light backgrounds
    private var navButtonColor: Color {
        if isOnNewTab { return .primary }
        if let currentTab = browserManager.tabs.selectedSession(in: windowState),
            let topBarColor = currentTab.topBarBackgroundColor
        {
            return topBarColor.isPerceivedDark
                ? Color.white.opacity(0.9) : Color.black.opacity(0.8)
        }
        // Fallback to page background color
        if let currentTab = browserManager.tabs.selectedSession(in: windowState),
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
        guard isHovering else { return .clear }
        return toolbarIsDark ? Color.white.opacity(0.08) : Color.black.opacity(0.04)
    }

    // Text color for URL bar - ensures proper contrast with the bar it sits on.
    private var urlBarTextColor: Color {
        toolbarIsDark ? Color.white.opacity(0.85) : Color.black.opacity(0.8)
    }

    // Bottom border color - lighter when dark, darker when light
    private var bottomBorderColor: Color {
        if let currentTab = browserManager.tabs.selectedSession(in: windowState),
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
        if let currentTab = browserManager.tabs.selectedSession(in: windowState),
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
        guard let currentTab = browserManager.tabs.selectedSession(in: windowState)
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

            pathString.foregroundColor = urlBarTextColor.opacity(0.35)

            return (hostString, pathString)
        }

        guard let host = url.host else {
            return (AttributedString(browserManager.lookupRequest(for: url) ?? url.absoluteString), "")
        }

        let cleanHost =
            host.hasPrefix("www.") ? String(host.dropFirst(4)) : host

        if url.path.isEmpty || url.path == "/" {
            return (AttributedString(cleanHost), "")
        } else {
            let displayTitle = title ?? cleanHost
            var titlePart = AttributedString(" / " + displayTitle)
            titlePart.foregroundColor = urlBarTextColor.opacity(0.35)
            return (AttributedString(cleanHost), titlePart)
        }
    }
}

struct ChatButton: View {
    @Environment(\.alborSpaceTint) private var spaceTint
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var isHovered: Bool = false

    var navButtonColor: Color
    /// Albor: concentric with the bar's corner it sits in.
    var radius: CGFloat = TopBarMetrics.controlRadius


    var body: some View {
        Button {
            browserManager.toggleAISidebar(for: windowState)
        } label: {
            // Albor (polish, 12 Dec 2026): an icon like Notes beside it, not a labelled chip;
            // the name is in the hover hint.
            // Owner, 12 Dec 2026: the same 28 r14 hover background as Notes beside it.
            Label { Text("Open Albor AI") } icon: { Image(systemName: "message").fontWeight(.light) }   // matches the bar's finer icons
                .labelStyle(.iconOnly)
                .foregroundStyle(navButtonColor)
        }
        .buttonStyle(NookIconButtonStyleAlbor(radius: TopBarMetrics.buttonRadius))
        .alborHelp("Open Albor AI", .toggleAIAssistant)

    }
    
    private var backgroundColor: Color {
        isHovered ? NookDesign.Surface.control(tint: spaceTint) : Color.clear
    }

}
