// Licensed under GPL-3.0. See LICENSE.
//
//  PeekOverlayView.swift
//  Nook
//
//  Created by Jonathan Caudill on 24/09/2025.
//

import NookTabsCore
import SwiftUI
import NookDesign
import NookWeb
import AppKit
import NookUI

struct PeekOverlayView: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) var windowState
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.nookSettings) var nookSettings

    private var peek: PeekManager { browserManager.peekManager }

    /// Peek belongs to the window that opened it; the others show nothing.
    private var page: PageSession? {
        // Albor: a tab closed under its preview takes it along.
        if let tab = peek.tabID, tabs.item(tab) == nil { return nil }
        return peek.windowId == windowState.id ? peek.page : nil
    }

    private var currentSpaceColor: Color {
        windowState.spaceID.flatMap { tabs.space($0)?.accentColor } ?? Color.accentColor
    }

    var body: some View {
        ZStack {
            if let page {
                backgroundOverlay
                    .opacity(peek.handsOver ? 0 : 1)
                    .transition(.opacity)
                peekContent(page: page)
                    // Albor: a tab's preview comes up in place, and hands over to its card in the split at once.
                    .transition(peek.tabID == nil ? .scale(scale: 0.001).combined(with: .opacity)
                        : .asymmetric(insertion: (AlborSplitFlight.travels ? AnyTransition.scale(scale: 0.94).combined(with: .opacity) : .opacity), removal: .opacity.animation(.easeOut(duration: 0.12))))
                    .zIndex(1000)
            }
        }
        .zIndex(9999) // Put it at the very top
        .animation(NookDesign.Motion.spring, value: page?.itemID)
        .animation(.easeOut(duration: 0.15), value: peek.handsOver)
        .onChange(of: windowState.selectedItemID) { if peek.tabID != nil, peek.windowId == windowState.id { peek.dismissPeek() } }
    }

    static let dim = 0.3

    private var backgroundOverlay: some View {
        GeometryReader { proxy in
            // Albor: under a tab's preview the split dims itself (AlborSplitFlights).
            let origin = proxy.frame(in: .global).origin
            let split = peek.tabID == nil ? CGRect.zero : AlborSplitFlight.of(windowState.id).frame.offsetBy(dx: -origin.x, dy: -origin.y)
            Path { path in
                path.addRect(CGRect(origin: .zero, size: proxy.size))
                path.addRect(split)
            }
            .fill(Color.black.opacity(Self.dim), style: FillStyle(eoFill: true))
        }
            .contentShape(Rectangle()) // Ensure proper hit testing
            .onTapGesture { peek.dismissPeek() }
    }

    private func peekContent(page: PageSession) -> some View {
        GeometryReader { geometry in
            let (frame, cornerRadius) = calculateLayout(geometry: geometry)

            ZStack {
                // The card's surface and shadow sit behind the page, never on it: see DetachedPageHost.
                NookDesign.Radius.shape(cornerRadius)
                    .fill(colorScheme == .dark ? Color.black : Color.white)
                    .nookElevation(.floating)

                DetachedPageHost(page: page, cornerRadius: cornerRadius)
                    .id(page.itemID)

                LoadErrorView(session: page)
                    .clipShape(NookDesign.Radius.shape(cornerRadius))
                BlockedPageView(session: page)
                TranslationTaskHost(session: page)

                if let webView = page.webView {
                    PageLoadBar(webView: webView, tint: currentSpaceColor)
                        .padding(.horizontal, cornerRadius)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .id(page.itemID)
                }
            }
            .frame(width: frame.width, height: frame.height)
            .alborSpot("peek")
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { peek.cardFrame = $0 }
            // The buttons sit in the margin left of the card, level with its top.
            .overlay(alignment: .topLeading) {
                actionButtons
                    .opacity(peek.handsOver ? 0 : 1)
                    .alignmentGuide(.leading) { $0[.trailing] + NookDesign.Spacing.lg }
            }
            // The site sits in the margin above, where the page cannot draw over it.
            .overlay(alignment: .topLeading) {
                siteLabel(page: page)
                    .opacity(peek.handsOver ? 0 : 1)
                    .frame(maxWidth: frame.width, alignment: .leading)
                    .alignmentGuide(.top) { $0[.bottom] + NookDesign.Spacing.sm }
            }
            .position(
                x: frame.minX + (frame.width / 2),
                y: geometry.size.height / 2
            )
        }
    }

    /// The card's site, drawn as the address bar draws it: the URL bar still names the tab under Peek.
    private func siteLabel(page: PageSession) -> some View {
        HStack(spacing: NookDesign.Spacing.xs) {
            if page.url.scheme == "http" {
                AlborIcon(.lockOpen, size: NookDesign.Size.rowGlyph)
                    .foregroundStyle(NookDesign.Surface.glassSecondaryText)
            }
            // Head truncation keeps the registrable domain: `accounts.google.com.x.evil.tld`.
            Text(page.url.nookDisplayHost ?? page.url.absoluteString)
                .font(NookDesign.Font.secondary)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.head)
        }
        .padding(.horizontal, NookDesign.Spacing.sm)
        .padding(.vertical, NookDesign.Spacing.xs)
        .nookFloatingSurface(in: NookDesign.Radius.shape(NookDesign.Radius.md))
    }

    /// Close, split and new tab: standalone icon buttons on one floating card, readable over any page.
    private var actionButtons: some View {
        VStack(spacing: NookDesign.Spacing.xxs) {
            Button(action: { peek.dismissPeek() }) {
                AlborIcon(.close, size: 14).alborSpot("peek-close")
            }
            .help("Close")
            Button(action: { peek.moveToSplitView() }) {
                AlborIcon(.split, size: 14)
            }
            .help(peek.tabID == nil ? "Open in split view" : "Add to the split")
            .disabled(!peek.canEnterSplitView)
            if peek.tabID == nil {
                Button(action: { peek.moveToNewTab() }) {
                    AlborIcon(.copyPlus, size: 14).alborSpot("peek-tab")
                }
                .help("Open in a new tab")
            }
        }
        .nookIconButtons()
        .padding(NookDesign.Spacing.xxs)
        .nookFloatingSurface(in: NookDesign.Radius.shape(NookDesign.Radius.md))
    }


    // MARK: - Layout Calculation

    private func calculateLayout(geometry: GeometryProxy) -> (frame: CGRect, cornerRadius: CGFloat) {
        let windowSize = geometry.size
        let sidebarPosition = nookSettings.sidebarPosition

        // Compute the visible web content area by excluding the sidebar width
        let sidebarWidth: CGFloat = windowState.sidebarShown ? windowState.sidebarWidth : 0
        let webAreaWidth = max(0, windowSize.width - sidebarWidth)

        // 80% of the web area wide and 90% of the window tall, so the page behind stays in view.
        let webViewHeight = windowSize.height * 0.9
        let cornerRadius: CGFloat = NookDesign.Radius.xl

        // Center within the web area (excluding sidebar)
        let peekWidth = webAreaWidth * 0.8
        let peekXWithinWebArea = (webAreaWidth - peekWidth) / 2

        // Calculate peek X position based on sidebar position
        let peekX: CGFloat
        if sidebarPosition == .left {
            // Sidebar on left: peek window starts after sidebar
            peekX = sidebarWidth + peekXWithinWebArea
        } else {
            // Sidebar on right: peek window starts from left edge
            peekX = peekXWithinWebArea
        }


        return (
            frame: CGRect(
                x: peekX,
                y: 0,
                width: peekWidth,
                height: webViewHeight
            ),
            cornerRadius: cornerRadius
        )
    }
}
