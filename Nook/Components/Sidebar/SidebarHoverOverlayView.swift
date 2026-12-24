// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarHoverOverlayView.swift
//  Nook
//
//  Created by Jonathan Caudill on 2025-09-13.
//

import SwiftUI
import AppKit
import NookDesign
import NookTabsCore
import NookWeb
import NookUI

struct SidebarHoverOverlayView: View {
    @EnvironmentObject var browserManager: BrowserManager
    @EnvironmentObject var hoverManager: HoverSidebarManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(CommandPalette.self) private var commandPalette
    @Environment(\.nookSettings) var nookSettings

    // Albor: the card sits in the pinned sidebar's column, a window gap from the edges (plan §4).
    private let horizontalInset: CGFloat = NookDesign.Chrome.pageInset
    private let verticalInset: CGFloat = NookDesign.Chrome.pageInset

    var body: some View {
        // Only render overlay plumbing when the real sidebar is collapsed
        if !windowState.isSidebarVisible {
            ZStack(alignment: nookSettings.sidebarPosition == .left ? .leading : .trailing) {
                // Edge hover hotspot
                Color.clear
                    .frame(width: hoverManager.triggerWidth)
                    .contentShape(Rectangle())
                    .onHoverTracking { isIn in
                        if isIn && !windowState.isSidebarVisible {
                            withAnimation(NookDesign.Motion.quick) {
                                hoverManager.isOverlayVisible = true
                            }
                        }
                        NSCursor.arrow.set()
                    }

                if hoverManager.isOverlayVisible {
                    SpacesSideBarView()
                        .spaceThemeAppearance(AlborFloatingCard.theme(windowState, browserManager.tabs))
                        .frame(width: windowState.sidebarWidth)
                        .environmentObject(browserManager)
                        .environment(windowState)
                        .environment(commandPalette)
                        .environmentObject(browserManager.gradientColorManager)
                        .frame(maxHeight: .infinity)
                        .modifier(AlborFloatingCard())   // Albor: shared with the row of tabs
                        .alwaysArrowCursor(except: nookSettings.sidebarPosition == .left ? .trailing : .leading,
                                           width: SidebarResizeView.floatingWidth - SidebarResizeView.floatingOutset)
                        // Albor: the card resizes from its edge, like the pinned sidebar.
                        .overlay(alignment: nookSettings.sidebarPosition == .left ? .trailing : .leading) {
                            SidebarResizeView(floating: true)
                                .frame(maxHeight: .infinity)
                                // Straddles the edge, so reaching a little past the card still catches it.
                                .offset(x: nookSettings.sidebarPosition == .left ? SidebarResizeView.floatingOutset : -SidebarResizeView.floatingOutset)
                                .environmentObject(browserManager)
                                .environment(windowState)
                        }
                        .padding(nookSettings.sidebarPosition == .left ? .leading : .trailing, horizontalInset)
                        .padding(.vertical, verticalInset)
                        .transition(
                            .move(edge: nookSettings.sidebarPosition == .left ? .leading : .trailing)
                                .combined(with: .opacity)
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: nookSettings.sidebarPosition == .left ? .topLeading : .topTrailing)
            // Container remains passive; only overlay/hotspot intercept
        }
    }
}
