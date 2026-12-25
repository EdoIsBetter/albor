// Licensed under GPL-3.0. See LICENSE.
//
//  AlborLayout.swift
//  Albor
//
//  Albor-only spacing that has no NookDesign token. See docs/albor/spacing-plan.md.
//

import AlborYabPanel
import AppKit
import CoreGraphics
import SwiftUI
import NookDesign
import NookSettings
import NookWeb
import NookUI
import NookTabsCore

enum AlborLayout {
    /// Window top → toolbar: the window gap (6 since plan §9), the same as the side and bottom
    /// gaps. The window buttons' tray is centred on the bar (AlborTray.top). The page follows the
    /// bar directly.
    static let toolbarTop: CGFloat = NookDesign.Chrome.pageInset
    /// The bottom of the toolbar: 6 + 40 = 46, and 44 lower under a row of tabs.
    @MainActor static func pageTop(in windowID: UUID) -> CGFloat {
        let row = AlborTabLayout.isTop && !AlborWindowUI.of(windowID).rowHidden
        return toolbarTop + TopBarMetrics.height + (row ? AlborTopTabsMetrics.rowHeight : 0)
    }

    /// Edge to edge with no row of tabs above, the toolbar takes the 6 pt gap a card would leave and is 46 tall.
    /// Everything on its line (window buttons, sidebar button, the panels' headers) moves up half of that, so the
    /// controls sit in its middle: centre 23, not 26 (owner, 23 Dec 2026).
    @MainActor static func lineLift(in windowID: UUID, settings: NookSettingsService?) -> CGFloat {
        let row = AlborTabLayout.isTop && !AlborWindowUI.of(windowID).rowHidden
        return row || pageIsCard(in: windowID, settings: settings) ? 0 : toolbarTop / 2
    }

    /// Full screen on a display without a camera housing: the menu bar slides over the window's top, so the
    /// row's card comes out below it (owner, 23 Dec 2026: the tabs and the menu together, clear of each
    /// other). With a housing the menu bar has the black strip above the window, and this is 0.
    @MainActor static func menuBarDrop(in window: NSWindow?) -> CGFloat {
        guard let window, window.styleMask.contains(.fullScreen), let screen = window.screen,
              window.frame.maxY >= screen.frame.maxY - 1 else { return 0 }
        return NSApp.mainMenu?.menuBarHeight ?? 24
    }

    /// With the sidebar on the right the window buttons stay at the window's top left, as on any Mac
    /// window (owner, 23 Dec 2026): on the toolbar, or over the AI column while that is open there.
    @MainActor static func lightsOnToolbar(in state: BrowserWindowState, settings: NookSettingsService) -> Bool {
        !AlborTabLayout.isTop && settings.sidebarPosition == .right && !state.isSidebarAIChatVisible
    }
    /// Where the toolbar's first control starts then, from the window's edge: its glyph (8 in) begins
    /// 20 after the last button, as the sidebar button does beside them.
    static let afterLights: CGFloat = AlborTray.sidebarLightsLeading + 23 * 2 + AlborTray.light + 20 - TopBarMetrics.fieldLeading
    /// What the AI column leaves free above itself for them.
    static let lightsBand: CGFloat = 44

    /// Whether the page is a card in this window: Settings › Appearance › Page edges, and whether the
    /// card stays in full screen. Every corner of the page follows this, never the setting alone.
    @MainActor static func pageIsCard(in windowID: UUID, settings: NookSettingsService?) -> Bool {
        let ui = AlborWindowUI.of(windowID)
        return !ui.pageFullScreen && settings?.hideWebContentBorder != true
            && (!ui.fullScreen || UserDefaults.standard.bool(forKey: AlborPrefs.Key.pageCardFullScreen))
    }

    /// The space separator is a 15pt band (it holds Clear and Organize) with its hairline 7 down.
    /// Gaps around it are cut by this much so the hairline itself sits a section gap from the rows.
    static let separatorLead: CGFloat =
        (NookDesign.Size.rowGlyph + NookDesign.Spacing.xxs - NookDesign.Size.hairlineWidth) / 2
}

/// Albor features built but not shown yet.
enum AlborFeatures {
    /// The Library panel over the sidebar (Nook's, from Arc). Owner, 12 Dec 2026: replaced by one
    /// full page (the ⌘Y page: History, Recently closed, Bookmarks, Downloads), a toolbar
    /// downloads button, and Settings › Spaces. Kept in the code, off, so Nook merges stay easy.
    static let libraryPanel = false
}

enum AlborSpaceBar {
    /// 28pt buttons in a 30pt capsule well (spacing plan §5b).
    static let inset: CGFloat = 1
}

/// Albor (plan §9): the page sits under the toolbar in one card, so its top corners are square.
private struct AlborPageRadiusKey: EnvironmentKey { static let defaultValue = NookDesign.Radius.card }
private struct AlborFlushPanelsKey: EnvironmentKey { static let defaultValue = false }
private struct AlborPanelLineInsetKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
private struct AlborPageUnderToolbarKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// How far the line between two AI panels stops short of their column's ends, which reach 6 past the card.
    var alborPanelLineInset: CGFloat {
        get { self[AlborPanelLineInsetKey.self] }
        set { self[AlborPanelLineInsetKey.self] = newValue }
    }
    /// Edge to edge: the panels beside the page have no card.
    var alborFlushPanels: Bool {
        get { self[AlborFlushPanelsKey.self] }
        set { self[AlborFlushPanelsKey.self] = newValue }
    }
    /// The page's own corners: the card's, or none edge to edge.
    var alborPageRadius: CGFloat {
        get { self[AlborPageRadiusKey.self] }
        set { self[AlborPageRadiusKey.self] = newValue }
    }
    var alborPageUnderToolbar: Bool {
        get { self[AlborPageUnderToolbarKey.self] }
        set { self[AlborPageUnderToolbarKey.self] = newValue }
    }
}

/// A panel beside the page (Notes, the library's, the AI column). Edge to edge (owner, 23 Dec 2026) it is
/// flush: the toolbar's colour, and one hairline towards the page. As a card (owner, 24 Dec 2026) every panel
/// open on that side shares one card with no outline, the page's own corners and gap, and a line between two.
/// Each column draws its own part of the card, so a panel comes and goes with its ground.
struct AlborSidePanelGround: ViewModifier {
    let flush: Bool
    /// Edge to edge, the strip under a row of tabs, which the loading line runs in: the ground starts below it.
    let top: CGFloat
    /// The side the page is on.
    let pageEdge: Alignment
    let windowID: UUID
    let theme: SpaceTheme?
    /// The sides where another open panel follows and the card runs on; the line stands on one of them.
    var joined: Edge.Set = []
    var line: Edge?
    /// Where the column starts below the page's top, and what it leaves free at its own sides.
    var cardTop: CGFloat = 0
    var sides: CGFloat = 0

    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.alborSystemScheme) private var systemScheme
    @Environment(\.nookSettings) private var settings
    @Environment(\.accessibilityReduceTransparency) private var solid
    @AppStorage(AlborGlass.onKey) private var glass = true
    @AppStorage(AlborGlass.insteadKey) private var insteadOfGlass = "solid"

    /// The ground's colour, flat: what a note or a chat stands on while it flies over its list, and the forms over a panel.
    private func flat(_ ui: AlborWindowUI) -> NSColor {
        let bar = NSColor(ui.toolbarColor).usingColorSpace(.sRGB)
        if flush, let bar, bar.alphaComponent > 0.99 { return bar }
        let systemDark = (systemScheme ?? scheme) == .dark
        let dark = theme?.isDark(systemDark: systemDark) ?? (scheme == .dark)
        let chrome = SpaceChromeBackground.flat(
            theme: theme, accent: AlborSpaceBackground.accent(of: windowState.spaceID, tabs: browserManager.tabs, incognito: windowState.isIncognito),
            isActive: true, dark: dark, systemDark: systemDark,
            glass: !ui.fullScreen && SpaceChromeBackground.isGlass(theme, translucency: settings.themeTranslucency, reduceTransparency: solid))
        return flush ? chrome : chrome.blended(withFraction: dark ? 0.055 : 0.5, of: .white) ?? chrome
    }

    func body(content: Content) -> some View {
        let ui = AlborWindowUI.of(windowID)
        content
            .environment(\.yabGround, flat(ui))
            .environment(\.alborFlushPanels, flush)
            .environment(\.alborPanelLineInset, flush ? 0 : AlborPanelLine.inset + NookDesign.Chrome.pageInset)
            .overlay(alignment: pageEdge) {
                if flush {
                    Rectangle().fill(NookDesign.Surface.hairline)
                        .frame(width: NookDesign.Size.hairlineWidth)
                        .padding(.top, top)
                        .allowsHitTesting(false)
                } else if line == .leading {
                    AlborPanelLine(inset: AlborPanelLine.inset)
                        .padding(.top, cardTop + NookDesign.Chrome.pageInset)
                        .padding(.bottom, NookDesign.Chrome.pageInset)
                }
            }
            .overlay(alignment: .top) {
                if line == .top { AlborPanelLine(axis: .horizontal, inset: flush ? 0 : AlborPanelLine.inset + sides) }
            }
            .background {
                if flush { ui.toolbarColor.padding(.top, top) } else { AlborPanelCard(joined: joined, ground: glass || insteadOfGlass == "frosted" ? nil : flat(ui))
                    .padding(.top, joined.contains(.top) ? 0 : cardTop + NookDesign.Chrome.pageInset)
                    .padding(.bottom, joined.contains(.bottom) ? 0 : NookDesign.Chrome.pageInset)
                    .padding(.leading, joined.contains(.leading) ? 0 : sides)
                    .padding(.trailing, joined.contains(.trailing) ? 0 : sides)
                }
            }
            // On the space's chrome it takes the theme's forced light or dark, on the toolbar's colour the bar's.
            .spaceThemeAppearance(flush ? nil : theme)
            .transformEnvironment(\.colorScheme) { if flush { $0 = ui.toolbarDark ? .dark : .light } }
    }
}

/// One column's part of the panels' card: a quiet lift off the space's own colour, never an outline.
private struct AlborPanelCard: View {
    /// The sides where it runs on into the next panel, square; the others are the card's own ends.
    let joined: Edge.Set
    /// Settings › Appearance › Liquid Glass off, and Solid: this colour, nothing showing through (owner, 25 Dec 2026).
    let ground: NSColor?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var solid

    /// How much of the frost shows (owner, 24 Dec 2026: frosted glass, not too heavy).
    private static let frost = 0.45

    var body: some View {
        shape
            .fill(ground.map { Color(nsColor: $0) } ?? Color.white.opacity(scheme == .dark ? 0.055 : 0.5))
            .background { if !solid, ground == nil { shape.fill(.ultraThinMaterial).opacity(Self.frost) } }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: radius(.top, .leading), bottomLeadingRadius: radius(.bottom, .leading),
                               bottomTrailingRadius: radius(.bottom, .trailing), topTrailingRadius: radius(.top, .trailing),
                               style: .continuous)
    }

    private func radius(_ a: Edge.Set, _ b: Edge.Set) -> CGFloat {
        joined.isDisjoint(with: a.union(b)) ? NookDesign.Radius.card : 0
    }
}

/// The line between two open panels (owner, 24 Dec 2026): Notes and the AI panel, or two AI panels.
struct AlborPanelLine: View {
    /// Stops short of the top and bottom, so it parts the panels without closing them in.
    static let inset: CGFloat = 12
    var axis: Axis = .vertical
    let inset: CGFloat

    var body: some View {
        // Twice a hairline's ink: it is all that parts two panels that look alike.
        Rectangle().fill(Color.primary.opacity(0.16))
            .frame(width: axis == .vertical ? NookDesign.Size.hairlineWidth : nil,
                   height: axis == .horizontal ? NookDesign.Size.hairlineWidth : nil)
            .padding(axis == .vertical ? .vertical : .horizontal, inset)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
