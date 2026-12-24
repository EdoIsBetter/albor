// Licensed under GPL-3.0. See LICENSE.
//
//  AlborFavoriteGlow.swift
//
//  The site's colour on the open favourite in the top tab row (owner, 22 Dec 2026: as in the
//  sidebar): its favicon blurred over the tab's surface. `PinnedTabView`'s glow and edge, at the
//  same strengths, on a tab's shape.
//

import SwiftUI
import NookDesign
import NookWeb

extension EnvironmentValues {
    /// Set for the favourites across the top: whether the window is inactive, which hides the glow
    /// as on the sidebar's tiles. Nil for every other tab, which has none.
    @Entry public var alborFavoriteDimmed: Bool?
}

struct AlborFavoriteGlow: View {
    /// The page whose icon glows.
    let page: URL
    let hovered: Bool
    let dimmed: Bool

    @State private var glow: CGImage?
    @AppStorage("albor.tabs.liquid") private var liquid = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var glassy: Bool {
        if #available(macOS 26, iOS 26, *) { return liquid }
        return false
    }

    var body: some View {
        let shape = NookDesign.Radius.shape(NookDesign.Tab.radius)
        ZStack {
            if let glow {
                image(glow)
                    .opacity(NookDesign.Surface.favoriteGlowOpacity(dark: colorScheme == .dark, hovered: hovered, dimmed: dimmed)
                             * (glassy ? 1.4 : 1))      // `PinnedTabView.glassColorBoost`
                    .clipShape(shape)
                if !glassy, !dimmed {
                    image(glow)
                        .mask(shape.strokeBorder(Color.black, lineWidth: NookDesign.Size.favoriteBorder))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: reduceTransparency ? nil : FaviconCache.pageKey(for: page)) {
            glow = nil
            guard !reduceTransparency else { return }
            glow = await FaviconGlow.shared.image(forPage: page)
        }
    }

    private func image(_ image: CGImage) -> some View {
        Color.clear
            .overlay {
                Image(decorative: image, scale: NookDesign.Size.favoriteGlowScale)
                    .resizable()
                    .scaledToFill()
            }
            .clipped()
    }
}
