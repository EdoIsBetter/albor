// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPanelSurface.swift
//  Albor
//
//  The toolbar panels' container (owner, 6 Dec 2026): Liquid Glass, with the little notch
//  pointing at the button the panel came from, in one shape so the glass flows into the notch.
//  Used by the site menu (ExtensionLibraryOverlay) and the ⌘D bookmark card.
//
//  Regular glass (the frosted kind Apple uses for menus and popovers) keeps dense text readable
//  over any page. The glass is a layer behind the content, not its container, so text keeps
//  plain appearance colours (see AlborToastSurface). Reduce Transparency: the old solid surface.
//

import SwiftUI
import NookDesign

enum AlborPanelMetrics {
    static let radius: CGFloat = NookDesign.Radius.xl   // 16
    static let notchWidth: CGFloat = 18
    static let notchHeight: CGFloat = 8
    /// From the button's lower edge to the panel's top edge (the notch's tip sits 2 below it).
    static let gap: CGFloat = 10
    static let width: CGFloat = 300
}

extension View {
    /// The glass panel, with its notch at `notchX` (from the panel's leading edge) when given.
    func alborPanelSurface(notchX: CGFloat?) -> some View {
        modifier(AlborPanelSurface(notchX: notchX))
    }
}

private struct AlborPanelSurface: ViewModifier {
    let notchX: CGFloat?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let notch = notchX == nil ? 0 : AlborPanelMetrics.notchHeight
        let shape = AlborPanelShape(notchX: notchX)
        content
            .clipShape(NookDesign.Radius.shape(AlborPanelMetrics.radius))
            .background(alignment: .top) {
                Group {
                    if #available(macOS 26.0, *), !reduceTransparency {
                        shape.fill(Color.clear)
                            .glassEffect(.regular, in: shape)
                    } else {
                        shape.fill(NookDesign.Surface.raised)
                            .overlay(shape.stroke(NookDesign.Surface.glassEdge, lineWidth: NookDesign.Size.hairlineWidth))
                            .nookElevation(.floating)
                    }
                }
                .padding(.top, -notch)   // the notch rises above the content's frame
            }
            .contentShape(NookDesign.Radius.shape(AlborPanelMetrics.radius))
    }
}

/// A continuous rounded rectangle with a soft notch on its top edge (Arc's), as one outline.
struct AlborPanelShape: Shape {
    let notchX: CGFloat?

    func path(in rect: CGRect) -> Path {
        let h = notchX == nil ? 0 : AlborPanelMetrics.notchHeight
        let body = CGRect(x: rect.minX, y: rect.minY + h, width: rect.width, height: rect.height - h)
        var path = NookDesign.Radius.shape(AlborPanelMetrics.radius).path(in: body)
        guard let notchX else { return path }
        let w = AlborPanelMetrics.notchWidth
        let x = min(max(notchX, AlborPanelMetrics.radius + w / 2), rect.width - AlborPanelMetrics.radius - w / 2)
        var notch = Path()
        let base = body.minY + 1   // overlaps the body by 1 so the union has no seam
        notch.move(to: CGPoint(x: rect.minX + x - w / 2, y: base))
        notch.addQuadCurve(to: CGPoint(x: rect.minX + x, y: rect.minY),
                           control: CGPoint(x: rect.minX + x - w * 0.18, y: rect.minY))
        notch.addQuadCurve(to: CGPoint(x: rect.minX + x + w / 2, y: base),
                           control: CGPoint(x: rect.minX + x + w * 0.18, y: rect.minY))
        notch.closeSubpath()
        path = path.union(notch)
        return path
    }
}
