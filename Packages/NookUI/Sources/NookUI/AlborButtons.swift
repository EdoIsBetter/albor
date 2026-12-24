// Licensed under GPL-3.0. See LICENSE.
//
//  AlborButtons.swift
//  Albor
//
//  Brand v2 buttons (docs/albor/brand-v2.md): the main action in the space colour, muted, with
//  white text; everything else a plain fill, never an outline (owner, 24 Dec 2026). 36 tall, 14 pt corners, label 13 semibold.
//

import SwiftUI
import NookDesign

public enum AlborButtonMetrics {
    public static let height: CGFloat = 36
    public static let horizontalPadding: CGFloat = 16
}

/// The one main action on a surface.
public struct AlborPrimaryButtonStyle: ButtonStyle {
    @Environment(\.alborSpaceAccent) private var tint
    @Environment(\.isEnabled) private var isEnabled
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        let shape = NookDesign.Radius.shape(NookDesign.Radius.control)
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(NookDesign.Surface.onAction(accent: tint))
            .padding(.horizontal, AlborButtonMetrics.horizontalPadding)
            .frame(height: AlborButtonMetrics.height)
            .frame(maxWidth: .infinity)
            .background(NookDesign.Surface.action(accent: tint).opacity(configuration.isPressed ? 0.85 : 1), in: shape)
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(NookDesign.Motion.quick, value: configuration.isPressed)
    }
}

/// A secondary action. Its fill alone sets it off: no button ever wears an outline, so where a faint one
/// would not read, the fill is stronger (owner, 24 Dec 2026).
public struct AlborSecondaryButtonStyle: ButtonStyle {
    /// Frosted glass, for a page Albor draws; a window's own buttons keep the plain fill.
    private let frosted: Bool
    @State private var hovering = false
    public init(frosted: Bool = false) { self.frosted = frosted }

    public func makeBody(configuration: Configuration) -> some View {
        let shape = NookDesign.Radius.shape(NookDesign.Radius.control)
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, AlborButtonMetrics.horizontalPadding)
            .frame(height: AlborButtonMetrics.height)
            .frame(maxWidth: .infinity)
            .background {
                if frosted { Color.clear.nookFrostedControl(in: shape) } else { shape.fill(AlborButtonFill()) }
            }
            .overlay(shape.fill(configuration.isPressed ? NookDesign.Surface.fillPressed : hovering ? NookDesign.Surface.fill : .clear))
            .contentShape(shape)
            .onHover { hovering = $0 }
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(NookDesign.Motion.quick, value: configuration.isPressed)
    }
}
