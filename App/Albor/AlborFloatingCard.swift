// Licensed under GPL-3.0. See LICENSE.
//
//  AlborFloatingCard.swift
//  Albor
//
//  The card that comes out over the page while the sidebar, or the row of tabs, is hidden: the same
//  frosted, liquid or solid look for both. Moved here from SidebarHoverOverlayView.
//

import SwiftUI
import NookDesign
import NookTabsCore
import NookUI
import NookWeb

struct AlborFloatingCard: ViewModifier {
    /// The row of tabs' card: it lies over the toolbar, not the page.
    var overBar = false

    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var nookSettings
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content
            // Clip the floating surface, not descendants: the expanded address
            // panel is anchored here but deliberately extends over the page.
            .environment(\.alborFloatingSidebar, true)
            .environment(\.alborTitlesOverPage, isGlass)
            .background {
                if isGlass {
                    // Albor: the page shows through, so no solid material under the glass; the shadow
                    // is cast by a shape cut out where the card lies.
                    background
                        .clipShape(shape)
                        .overlay(shape.strokeBorder(NookDesign.Surface.glassEdge, lineWidth: NookDesign.Size.hairlineWidth))
                        .background { shadow }
                } else {
                    background
                        .nookFloatingSurface(in: shape, thick: true)   // solid: no Liquid Glass under it
                }
            }
    }

    /// Albor: a first-level card (radius R); the window buttons' tray sits inside it.
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: NookDesign.Radius.card, style: .continuous)
    }

    /// Albor: whether the space's chrome is glass (frosted or liquid), as the docked sidebar decides it.
    private var isGlass: Bool {
        SpaceChromeBackground.isGlass(windowState.spaceDraftTheme ?? Self.theme(windowState, browserManager.tabs),
                                      translucency: nookSettings.themeTranslucency, reduceTransparency: reduceTransparency)
    }

    /// The card's floating shadow, outside the card only, so it doesn't darken the glass.
    private var shadow: some View {
        shape.fill(Color.black)
            .nookElevation(.floating)
            .mask {
                Rectangle().padding(-80)
                    .overlay(shape.blendMode(.destinationOut))
                    .compositingGroup()
            }
            .allowsHitTesting(false)
    }

    static func theme(_ windowState: BrowserWindowState, _ tabs: TabsController) -> SpaceTheme? {
        guard !windowState.isIncognito, let spaceID = windowState.spaceID, spaceID != tabs.agentSpaceID else { return nil }
        return tabs.space(spaceID)?.theme
    }

    /// The docked sidebar's own background, so the overlay reads as the same sidebar.
    private var background: some View {
        let isAgent = windowState.spaceID != nil && windowState.spaceID == browserManager.tabs.agentSpaceID
        // Albor: follows a space swipe like the window does.
        return AlborSpaceBackground(tabs: browserManager.tabs, isActive: true, overPage: true, overBar: overBar)
            .overlay(windowState.isIncognito ? NookDesign.Surface.privateTint : Color.clear)
            .overlay(Rectangle().fill(NookDesign.Surface.agentGradient).opacity(isAgent ? NookDesign.Surface.agentChromeOpacity : 0))
    }
}
