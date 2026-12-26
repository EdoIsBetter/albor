// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPanelSurface.swift
//  Albor
//
//  The toolbar panels' container (owner, 6 Dec 2026): Liquid Glass, with an arrow
//  pointing at the button the panel came from, in one shape so the glass flows into the arrow.
//  Used by the site menu (ExtensionLibraryOverlay), the ⌘D bookmark card, the lock's panel and the application menu.
//
//  Regular glass (the frosted kind Apple uses for menus and popovers) keeps dense text readable
//  over any page. The glass is a layer behind the content, not its container, so text keeps
//  plain appearance colours (see AlborToastSurface). Reduce Transparency: the old solid surface.
//

import SwiftUI
import NookDesign

enum AlborPanelMetrics {
    static let radius: CGFloat = NookDesign.Radius.xl   // 16
    /// The Mac's own popover arrow, measured (owner, 25 Dec 2026: the same arrow on every panel): 32 wide where
    /// it flares into the edge, 10.65 tall.
    static let arrowWidth: CGFloat = 32
    static let arrowHeight: CGFloat = 10.65
    /// From the button's lower edge to the panel's top edge: the arrow's tip sits 2 below the button.
    static let gap: CGFloat = 13
    /// The same without an arrow.
    static let plainGap: CGFloat = 8
    /// Kept this far inside the window.
    static let inset: CGFloat = 10
    static let width: CGFloat = 300

    /// Where a panel goes under its button: centred, or as near as the window lets it.
    struct Place {
        let origin: CGPoint
        /// The arrow's middle from the panel's leading edge. Nil when the button is so close to the window's edge
        /// that the arrow would run into the panel's rounded corner; the panel then hangs plain, as a menu does.
        let arrowX: CGFloat?
        /// It grows out of the button.
        let growth: UnitPoint
    }

    static func place(under button: CGRect, width: CGFloat = width, in container: CGSize) -> Place {
        let x = min(max(inset, button.midX - width / 2), max(inset, container.width - width - inset))
        let middle = button.midX - x
        let clear = radius * 1.53 + arrowWidth / 2   // a continuous corner takes 1.53 radii of the edge
        let arrow = middle >= clear && middle <= width - clear
        return Place(origin: CGPoint(x: x, y: button.maxY + (arrow ? gap : plainGap)),
                     arrowX: arrow ? middle : nil,
                     growth: UnitPoint(x: middle / width, y: 0))
    }
}

extension View {
    /// The glass panel, with its arrow at `arrowX` (from the panel's leading edge) when given.
    func alborPanelSurface(arrowX: CGFloat?) -> some View {
        modifier(AlborPanelSurface(arrowX: arrowX))
    }
}

private struct AlborPanelSurface: ViewModifier {
    let arrowX: CGFloat?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let rise = arrowX == nil ? 0 : AlborPanelMetrics.arrowHeight
        let shape = AlborPanelShape(arrowX: arrowX)
        content
            .clipShape(NookDesign.Radius.shape(AlborPanelMetrics.radius))
            .background(alignment: .top) {
                Group {
                    if #available(macOS 26.0, *), !reduceTransparency {
                        shape.fill(Color.clear)
                            .alborGlass(.regular, in: shape)
                    } else {
                        shape.fill(NookDesign.Surface.raised)
                            .overlay(shape.stroke(NookDesign.Surface.glassEdge, lineWidth: NookDesign.Size.hairlineWidth))
                            .nookElevation(.floating)
                    }
                }
                .padding(.top, -rise)   // the arrow rises above the content's frame
            }
            .contentShape(NookDesign.Radius.shape(AlborPanelMetrics.radius))
    }
}

/// A continuous rounded rectangle with the Mac's popover arrow on its top edge, as one outline.
struct AlborPanelShape: Shape {
    let arrowX: CGFloat?

    func path(in rect: CGRect) -> Path {
        let h = arrowX == nil ? 0 : AlborPanelMetrics.arrowHeight
        let body = CGRect(x: rect.minX, y: rect.minY + h, width: rect.width, height: rect.height - h)
        let path = NookDesign.Radius.shape(AlborPanelMetrics.radius).path(in: body)
        guard let arrowX else { return path }
        func at(_ x: CGFloat, _ up: CGFloat) -> CGPoint { CGPoint(x: rect.minX + arrowX + x, y: body.minY - up) }
        // Flares out of the edge, straight up at about 45°, round at the tip.
        var arrow = Path()
        arrow.move(to: at(-16, -1))   // 1 into the body, so the union has no seam
        arrow.addLine(to: at(-16, 0))
        arrow.addCurve(to: at(-10.42, 2.35), control1: at(-13.89, 0), control2: at(-11.88, 0.85))
        arrow.addLine(to: at(-3.9, 9.01))
        arrow.addCurve(to: at(0, 10.65), control1: at(-2.87, 10.06), control2: at(-1.46, 10.65))
        arrow.addCurve(to: at(3.9, 9.01), control1: at(1.46, 10.65), control2: at(2.87, 10.06))
        arrow.addLine(to: at(10.42, 2.35))
        arrow.addCurve(to: at(16, 0), control1: at(11.88, 0.85), control2: at(13.89, 0))
        arrow.addLine(to: at(16, -1))
        arrow.closeSubpath()
        return path.union(arrow)
    }
}
