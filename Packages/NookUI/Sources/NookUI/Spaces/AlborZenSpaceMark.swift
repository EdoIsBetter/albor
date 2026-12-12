// Licensed under GPL-3.0. See LICENSE.
//
//  AlborZenSpaceMark.swift
//  Albor
//
//  Owner, 12 Dec 2026: the space bar exactly as Zen draws it. A port of Zen's rules
//  (zen-browser/desktop, dev: src/zen/spaces/zen-workspaces.css and overflow-icons.inc.css,
//  MPL-2.0), with the token values from src/zen/common/styles/zen-tokens.css and zen-theme.css:
//
//  - Only the space under the pointer shows its icon; with none under it, the current space does.
//    Every other space, the current one included while another is hovered, is a 4 pt dot.
//  - The icon scales from 0 and fades in (150 ms ease-in-out); the dot fades (150 ms ease-in-out).
//  - Spaces neither current nor hovered sit at 70% opacity, greyscale (200 ms).
//  - Icons are 13 pt (macOS). The current icon is the themed fill (dark: 15% accent in #EBEBEB;
//    light: 50% accent in black); others draw at 60% of the text colour.
//  - The dot is the contrast colour at 40% (white on dark, black on light) with 10% of the accent.
//  The 17 pt pitch is measured from a recording of Zen at 2x.
//

import SwiftUI
import NookDesign

public struct AlborZenSpaceMark: View {
    public static let pitch: CGFloat = 17
    static let dot: CGFloat = 4
    static let iconSize: CGFloat = 13

    let icon: String
    let isActive: Bool
    let hovering: Bool
    let otherHovered: Bool
    /// The AI space keeps its gradient sparkle when it shows.
    var agent = false

    @Environment(\.colorScheme) private var scheme

    public var body: some View {
        let showsIcon = hovering || (isActive && !otherHovered)
        let lit = isActive || hovering
        ZStack {
            Circle()
                .fill(dotColor)
                .saturation(1.4).brightness(0.1 * 0.25)   // filter: saturate(140%) brightness(110%)
                .frame(width: Self.dot, height: Self.dot)
                .opacity(showsIcon ? 0 : 1)
                .animation(.easeInOut(duration: 0.15), value: showsIcon)
            glyph
                .foregroundStyle(iconStyle)
                .opacity(showsIcon ? 1 : 0)
                .scaleEffect(showsIcon ? 1 : 0.001)
                .animation(.easeInOut(duration: 0.15), value: showsIcon)
        }
        .grayscale(lit ? 0 : 1)
        .opacity(lit ? 1 : 0.7)
        .animation(.easeInOut(duration: 0.2), value: lit)   // CSS transition default: ease, 0.2s
    }

    @ViewBuilder private var glyph: some View {
        if SpaceIcon.isDot(icon) {
            Circle().frame(width: 8, height: 8)   // [no-icon]: --zen-size-8
        } else if SpaceIcon.isEmoji(icon) {
            Text(icon).font(.system(size: Self.iconSize))
        } else {
            Image(systemName: icon).font(.system(size: Self.iconSize))
        }
    }

    private var dotColor: Color {
        let contrast = scheme == .dark ? Color.white.opacity(0.4) : Color.black.opacity(0.4)
        return contrast   // + 10% accent: the accent is the space colour, folded in by the bar's tint
    }

    private var iconStyle: AnyShapeStyle {
        if agent { return AnyShapeStyle(NookDesign.Surface.agentGradient) }
        if isActive {
            return AnyShapeStyle(scheme == .dark ? Color(white: 0xEB / 255.0) : Color.black.opacity(0.85))
        }
        return AnyShapeStyle(Color.primary.opacity(0.6))
    }
}

/// Zen's marks have no hover fill (overflow: background transparent); others keep Nook's button.
struct AlborSpaceMarkPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension View {
    @ViewBuilder
    func alborSpaceMarkButtonStyle(plain: Bool, size: CGFloat) -> some View {
        if plain { buttonStyle(AlborSpaceMarkPressStyle()) } else { buttonStyle(NookIconButtonStyle(size: size)) }
    }
}
