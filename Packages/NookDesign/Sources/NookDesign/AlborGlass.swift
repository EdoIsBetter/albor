// Licensed under GPL-3.0. See LICENSE.
//
//  AlborGlass.swift
//  NookDesign
//
//  Every Liquid Glass surface inside the window goes through here (owner, 25 Dec 2026): Settings › Appearance ›
//  Liquid Glass can take it away, for a solid or a frosted surface. The tab you're on has a switch of its own
//  (`albor.tabs.liquid`), and the window's own glass is each space's choice, so neither asks this one.
//  vendor/*/Sources/YabDesign/AlborGlass.swift is the AI panel's and Notes' copy, on the same two settings.
//

import SwiftUI

public enum AlborGlass {
    public static let onKey = "albor.glass.surfaces"
    public static let insteadKey = "albor.glass.instead"   // "solid" | "frosted"

    /// What the glass is for, which decides what stands in for it.
    public enum Role {
        /// Floats over the page: an edge and a shadow, as it has no glass to set it off.
        case card
        /// A control that stays put: a fill, never an outline (owner, 24 Dec 2026).
        case control
    }
}

public extension View {
    /// Liquid Glass behind this view, over `scrim`; without it, the solid or frosted surface.
    @available(macOS 26, iOS 26, *)
    func alborGlass<S: Shape>(_ glass: Glass, scrim: Color = .clear, role: AlborGlass.Role = .card, in shape: S) -> some View {
        modifier(AlborGlassLayer(glass: glass, scrim: scrim, role: role, shape: shape))
    }
}

@available(macOS 26, iOS 26, *)
private struct AlborGlassLayer<S: Shape>: ViewModifier {
    let glass: Glass
    let scrim: Color
    let role: AlborGlass.Role
    let shape: S
    @AppStorage(AlborGlass.onKey) private var on = true
    @AppStorage(AlborGlass.insteadKey) private var instead = "solid"
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        if on {
            content.background(scrim, in: shape).glassEffect(glass, in: shape)
        } else {
            content.background {
                switch role {
                case .card:
                    ZStack {
                        shadow
                        if instead == "frosted" { shape.fill(.regularMaterial) } else { shape.fill(NookDesign.Surface.raised) }
                        shape.stroke(NookDesign.Surface.glassEdge, lineWidth: NookDesign.Size.hairlineWidth)
                    }
                case .control:
                    if instead == "frosted" { shape.fill(.ultraThinMaterial) }
                    shape.fill(AlborButtonFill())
                }
            }
        }
    }

    /// Outside the shape only, so it never darkens what shows through a frosted card.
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
}
