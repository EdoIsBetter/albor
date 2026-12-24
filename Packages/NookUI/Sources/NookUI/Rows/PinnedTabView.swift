// Licensed under GPL-3.0. See LICENSE.
//
//  PinnedButtonView.swift
//  Nook
//
//  Created by Maciek Bagiński on 30/07/2025.
//

import SwiftUI
import NookDesign
import NookTabsCore
import NookWeb

public struct PinnedTabView<Icon: View>: View {
    var tabName: String
    var tabURL: String
    var tabIcon: Icon
    var isActive: Bool
    var isUnloaded: Bool = false
    /// The favorite's open page has left its pinned URL; hovering shows a reset button.
    var hasLeftPinnedURL: Bool = false
    var onResetToPinnedURL: () -> Void = {}
    /// The space theme's tile colors, as in Arc. Nil falls back to the neutral fills.
    var colors: SpaceTheme.TileColors?
    /// Host whose blurred favicon glows behind the tile. Nil for neutral tiles.
    var glowURL: URL?   // Albor (19 Dec 2026): the page whose icon glows, was its host
    /// The window is inactive.
    var isDimmed: Bool = false
    var action: () -> Void

    @State private var isHovered: Bool = false
    @State private var glow: CGImage?
    /// Albor: Settings › Appearance › Show counts on pins.
    @AppStorage("albor.pins.counts") private var showCounts = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// A page's unread count from its title, as sites put it: "(3) Inbox", "Inbox (3)".
    static func unreadCount(in title: String) -> Int? {
        let patterns = [#"^\((\d{1,4})\)"#, #"\((\d{1,4})\)\s*$"#, #"^\[(\d{1,4})\]"#]
        for pattern in patterns {
            if let range = title.range(of: pattern, options: .regularExpression) {
                let digits = title[range].filter(\.isNumber)
                if let n = Int(digits), n > 0 { return n }
            }
        }
        return nil
    }

    public init(
        tabName: String,
        tabURL: String,
        tabIcon: Icon,
        isActive: Bool,
        isUnloaded: Bool = false,
        hasLeftPinnedURL: Bool = false,
        onResetToPinnedURL: @escaping () -> Void = {},
        colors: SpaceTheme.TileColors? = nil,
        glowURL: URL? = nil,
        isDimmed: Bool = false,
        action: @escaping () -> Void
    ) {
        self.tabName = tabName
        self.tabURL = tabURL
        self.tabIcon = tabIcon
        self.isActive = isActive
        self.isUnloaded = isUnloaded
        self.hasLeftPinnedURL = hasLeftPinnedURL
        self.onResetToPinnedURL = onResetToPinnedURL
        self.colors = colors
        self.glowURL = glowURL
        self.isDimmed = isDimmed
        self.action = action
    }

    /// Albor: Settings › Appearance › Liquid Glass tab also puts the open pinned tile under glass.
    @AppStorage("albor.tabs.liquid") private var liquid = true
    private var glassy: Bool {
        if #available(macOS 26, iOS 26, *) { return liquid && isActive }
        return false
    }

    public var body: some View {
        Button(action: action) {
            ZStack {
                NookDesign.Radius.shape(NookDesign.Radius.lg)
                    .fill(backgroundColor)
                    .shadow(color: .black.opacity(selectedLift ? NookDesign.Surface.favoriteSelectedShadowOpacity : 0),
                            radius: NookDesign.Surface.favoriteSelectedShadowRadius,
                            y: NookDesign.Surface.favoriteSelectedShadowY)
                    .animation(NookDesign.Motion.hover(isHovered), value: isHovered)
                // Albor (owner, 4 Dec 2026): only the open favourite carries its site's colour; the
                // rest are plain grey tiles, as in Dia.
                if let glow, colors != nil, isActive {
                    glowImage(glow)
                        .opacity(NookDesign.Surface.favoriteGlowOpacity(dark: colorScheme == .dark, hovered: isHovered, dimmed: isDimmed)
                                 * (glassy ? glassColorBoost : 1))
                        .clipShape(NookDesign.Radius.shape(NookDesign.Radius.lg))
                        .allowsHitTesting(false)
                }
                if isActive, !glassy { edgeRing }

                // Albor (polish, 12 Dec 2026): one size and one corner for every site's icon, so
                // square, round and full-bleed favicons read as a set.
                tabIcon
                    .frame(width: NookDesign.Size.essentialsFavicon, height: NookDesign.Size.essentialsFavicon)
                    .clipShape(RoundedRectangle(cornerRadius: NookDesign.Size.essentialsFavicon * 0.24, style: .continuous))
                    .opacity(isUnloaded ? NookDesign.Surface.unloadedOpacity : 1)
            }
            .overlay(alignment: .topTrailing) {
                if hasLeftPinnedURL && isHovered {
                    Button(action: onResetToPinnedURL) {
                        AlborIcon(.undo, size: 12)
                            .foregroundStyle(.primary)
                            .frame(width: NookDesign.Size.cornerButton, height: NookDesign.Size.cornerButton)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Back to Pinned Page")
                    .padding(NookDesign.Spacing.xxs)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: NookDesign.Size.favoriteTile)
            .frame(minWidth: NookDesign.Size.favoriteTile)
            .contentShape(NookDesign.Radius.shape(NookDesign.Radius.lg))
            .modifier(TileSelection(isActive: isActive && !glassy, themed: colors != nil))
            .modifier(AlborTileGlass(on: glassy))
            .overlay(alignment: .topTrailing) {
                if showCounts, let count = Self.unreadCount(in: tabName) {
                    Text(count > 99 ? "99+" : "\(count)")
                        .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4.5)
                        .frame(minWidth: 16, minHeight: 16)
                        .background(Capsule().fill(NookDesign.Surface.unread))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 0.5))
                        // Albor: inside the corner. Above it, the sidebar's paging view cut it off.
                        .padding(4)
                        .transition(.scale.combined(with: .opacity))
                        .accessibilityLabel("\(count) unread")
                }
            }
        }
        // Albor: selects on release (the Button's own action), so a drag onto the page for a
        // split doesn't switch tabs first.
        .buttonStyle(NookPressButtonStyle(onPress: {}))
        .onHoverTracking { hovering in
            self.isHovered = hovering
        }
        .task(id: wantsGlow ? glowURL.flatMap(FaviconCache.pageKey) : nil) {
            glow = nil
            guard wantsGlow, let glowURL else { return }
            glow = await FaviconGlow.shared.image(forPage: glowURL)
        }
    }

    /// The open tile's ring in the site's colour: its favicon blurred into the border, or the
    /// theme's border colour without one.
    @ViewBuilder private var edgeRing: some View {
        if let colors {
            if let glow, !isDimmed {
                glowImage(glow)
                    .mask(NookDesign.Radius.shape(NookDesign.Radius.lg)
                        .strokeBorder(Color.black, lineWidth: NookDesign.Size.favoriteBorder))
                    .allowsHitTesting(false)
            } else {
                NookDesign.Radius.shape(NookDesign.Radius.lg)
                    .strokeBorder(Color(colors.selectedBorder).opacity(isDimmed ? NookDesign.Surface.favoriteDimmedBorderOpacity : 1),
                                  lineWidth: NookDesign.Size.favoriteBorder)
                    .allowsHitTesting(false)
            }
        }
    }

    /// Albor: the site's colour a little stronger under the glass (owner's call, 2026-12-03).
    private let glassColorBoost: Double = 1.4

    private var wantsGlow: Bool { colors != nil && !reduceTransparency }

    private func glowImage(_ image: CGImage) -> some View {
        // Fills the tile's own frame; on its own, scaledToFill grows the tile with the sidebar's width.
        Color.clear
            .overlay {
                Image(decorative: image, scale: NookDesign.Size.favoriteGlowScale)
                    .resizable()
                    .scaledToFill()
            }
            .clipped()
    }

    /// Albor (owner, 19 Dec 2026): the selected tile's faint lift, dark mode, flat themed fill only.
    private var selectedLift: Bool { colorScheme == .dark && colors != nil && isActive && !glassy && !isDimmed }

    //MARK: - Colors
    /// Unthemed and selected: clear, since `nookRowSelection` draws the raised surface.
    private var backgroundColor: Color {
        if glassy { return .clear }   // Albor: the glass is the fill
        if colors != nil, isActive {
            return NookDesign.Surface.favoriteSelectedFill(dark: colorScheme == .dark, dimmed: isDimmed)
        }
        return isActive ? .clear : (isHovered ? NookDesign.Surface.fillPressed : NookDesign.Surface.fill)
    }
}

/// Albor: the same interactive Liquid Glass pane the tab rows use (AlborTabSurface).
public struct AlborTileGlass: ViewModifier {
    let on: Bool

    public init(on: Bool) { self.on = on }

    public func body(content: Content) -> some View {
        let shape = NookDesign.Radius.shape(NookDesign.Radius.lg)
        // Behind, and the tile itself never swapped for another, as AlborTabSurface.
        content.background {
            if on, #available(macOS 26, iOS 26, *) {
                Color.clear.glassEffect(.regular.interactive(), in: shape)
            }
        }
    }
}

/// A themed tile is flat: fill and border only, no blur, no shadow. Without a theme it keeps
/// the raised selection.
private struct TileSelection: ViewModifier {
    let isActive: Bool
    let themed: Bool

    func body(content: Content) -> some View {
        if themed {
            content
        } else {
            content
                .nookRowSelection(isActive, radius: NookDesign.Radius.lg)
                .nookElevation(isActive ? .raised : .flat)
        }
    }
}
