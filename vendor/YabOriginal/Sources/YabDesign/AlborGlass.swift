// Licensed under GPL-3.0. See LICENSE.
//
//  AlborGlass.swift
//  Albor host hook: Albor's Settings › Appearance › Liquid Glass can take the glass away here too. The same two
//  settings as Albor's own (Packages/NookDesign/Sources/NookDesign/AlborGlass.swift), in this design's colours.
//

import SwiftUI

public enum YabGlassRole {
    /// Floats over other things: an edge and a shadow.
    case card
    /// A control that stays put: a fill, never an outline.
    case control
    /// Words scroll under it: a ground of its own, no edge.
    case head
}

extension View {
    /// Liquid Glass; or, with it off, a solid or frosted surface. `ground` is the solid one's colour.
    @available(macOS 26.0, *)
    public func yabGlass<S: Shape>(_ glass: Glass, scrim: Color = .clear, role: YabGlassRole = .card, ground: Color = Palette.ground, in shape: S) -> some View {
        modifier(YabGlassLayer(glass: glass, scrim: scrim, role: role, ground: ground, shape: shape))
    }
}

@available(macOS 26.0, *)
private struct YabGlassLayer<S: Shape>: ViewModifier {
    let glass: Glass
    let scrim: Color
    let role: YabGlassRole
    let ground: Color
    let shape: S
    @AppStorage("albor.glass.surfaces") private var on = true
    @AppStorage("albor.glass.instead") private var instead = "solid"

    func body(content: Content) -> some View {
        let frosted = instead == "frosted"
        if on {
            content.background(scrim, in: shape).glassEffect(glass, in: shape)
        } else {
            content.background {
                switch role {
                case .card:
                    ZStack {
                        shadow
                        if frosted { shape.fill(.regularMaterial) } else { shape.fill(ground) }
                        shape.stroke(Palette.ink.opacity(0.12), lineWidth: 0.5)
                    }
                case .control:
                    if frosted { shape.fill(.ultraThinMaterial) }
                    shape.fill(Palette.ink.opacity(0.07))
                case .head:
                    if frosted { shape.fill(.regularMaterial) } else {
                        shape.fill(ground)
                        shape.fill(Palette.ink.opacity(0.07))
                    }
                }
            }
        }
    }

    /// Outside the shape only, so it never darkens what shows through a frosted card.
    private var shadow: some View {
        shape.fill(Color.black)
            .shadow(color: .black.opacity(Double(Shadow.card.opacity)), radius: Shadow.card.radius, y: Shadow.card.y)
            .mask {
                Rectangle().padding(-80)
                    .overlay(shape.blendMode(.destinationOut))
                    .compositingGroup()
            }
            .allowsHitTesting(false)
    }
}
