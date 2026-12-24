// Licensed under GPL-3.0. See LICENSE.
//
//  AISidebarResizeView.swift
//  Nook
//
//  Resize handle for the AI assistant sidebar
//

import SwiftUI
import NookDesign
import NookWeb
import NookUI

/// Albor (owner, 23 Dec 2026): the sidebar's width line, in place of Nook's blue bar. It lies on the panel
/// card's page-side edge (owner, 24 Dec 2026), or edge to edge over the column's hairline; the grip is the column's first 12 points.
struct AISidebarResizeView: View {
    @Environment(\.nookSettings) var nookSettings
    @Binding var width: CGFloat
    let widths: ClosedRange<CGFloat>
    /// How far the panel's card stands in from the column's edge.
    var cardInset: CGFloat = 0

    private static let grip: CGFloat = 12
    /// Half the line (1.5): its outer side is the column's edge.
    private static let edge: CGFloat = 0.75

    var body: some View {
        let onRight = nookSettings.sidebarPosition == .left
        AlborWidthLine(grip: Self.grip, lineX: onRight ? cardInset + Self.edge : Self.grip - cardInset - Self.edge,
                       width: $width, widths: widths, growsLeft: onRight)
    }
}
