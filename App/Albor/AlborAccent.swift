// Licensed under GPL-3.0. See LICENSE.
//
//  AlborAccent.swift
//  Albor
//
//  The space colour as Albor's accent (owner, 6 Dec 2026: "the accent colour should be the colour of
//  the space", everywhere, the new tab's logo included). Inside a window it comes from the
//  environment (`.tint`, `.accentColor`, `alborSpaceTint`, set in WindowView). Things outside a
//  window's view tree (the floating timer, the edge glow, the toolbar timer's phase colours) read the
//  front window's space colour from here.
//

import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class AlborAccent {
    static let shared = AlborAccent()
    /// The front window's space colour; nil in a private window or before any window shows.
    var color: Color?

    /// The space colour lifted towards white, for a second, calmer shade of the same colour
    /// (the timer's break, the end of a gradient).
    static func lighter(_ color: Color, by amount: CGFloat = 0.4) -> Color {
        guard let ns = NSColor(color).usingColorSpace(.sRGB),
              let mixed = ns.blended(withFraction: amount, of: .white) else { return color }
        return Color(nsColor: mixed)
    }
}
