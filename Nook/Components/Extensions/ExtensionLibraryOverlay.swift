// Licensed under GPL-3.0. See LICENSE.
//
//  ExtensionLibraryOverlay.swift
//  Nook
//
//  Created by Bain Gurley on 21/09/2026.
//

import SwiftUI
import NookDesign
import NookWeb
import NookUI

/// Where the URL bar's overflow button sits, reported so the overlay can hang off it.
struct ExtensionLibraryAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>?
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

/// The site controls panel, drawn inside the window rather than in an
/// `NSPanel`: a key panel gets a heavier window shadow that squares off at its own edge, and
/// in-window needs no event monitors to dismiss.
struct ExtensionLibraryOverlay: View {
    let anchor: Anchor<CGRect>?

    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var appeared = false

    private let menuWidth: CGFloat = 300

    var body: some View {
        GeometryReader { proxy in
            if windowState.isExtensionLibraryVisible,
               let settings = browserManager.nookSettings,
               let anchor {
                let place = AlborPanelMetrics.place(under: proxy[anchor], width: menuWidth, in: proxy.size)

                ZStack(alignment: .topLeading) {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { close() }

                    ExtensionLibraryView(
                        browserManager: browserManager,
                        windowState: windowState,
                        settings: settings,
                        onDismiss: { close() }
                    )
                    .frame(width: menuWidth)
                    // Albor (owner, 6 Dec 2026): Liquid Glass, the arrow (pointing at the
                    // button) part of the same shape.
                    .alborPanelSurface(arrowX: place.arrowX)
                    // Grows out of the button rather than appearing whole.
                    .scaleEffect(appeared ? 1 : 0.88, anchor: place.growth)
                    .opacity(appeared ? 1 : 0)
                    .onAppear {
                        withAnimation(NookDesign.Motion.panel) { appeared = true }
                    }
                    .onDisappear { appeared = false }
                    .fixedSize()
                    .offset(x: place.origin.x, y: place.origin.y)
                }
                .transition(.opacity)
                .onExitCommand { close() }
                .onChange(of: windowState.selectedItemID) { _, _ in close() }
            }
        }
        .ignoresSafeArea()
    }

    private func close() {
        withAnimation(NookDesign.Motion.panelOut) {
            windowState.isExtensionLibraryVisible = false
        }
    }
}
