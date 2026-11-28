// Licensed under GPL-3.0. See LICENSE.
//
//  AlborMaterials.swift
//  Albor
//
//  The brand's materials, from the EBrowse wireframe ("Materials and the well"):
//  well = a fixed home cut into the chrome for a group of 2+ controls (window buttons, the
//  toolbar's nav group); glass = temporary, floats above; flat = content.
//  Values ported from EBrowse's layout.css (.lights-tray / .btngroup).
//

import SwiftUI
import NookDesign

/// A recessed well: darker than its surface, pressed slightly in.
struct AlborWell<S: InsettableShape>: View {
    let shape: S
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            shape.fill(
                Color.black.opacity(dark ? 0.28 : 0.07)
                    .shadow(.inner(color: .black.opacity(dark ? 0.45 : 0.14), radius: 1, y: 1))
            )
            shape.strokeBorder(Color.black.opacity(dark ? 0.30 : 0.08), lineWidth: 0.5)
        }
        // The lit lower lip that makes it read as cut in.
        .background(shape.fill(Color.white.opacity(dark ? 0.07 : 0.8)).offset(y: 0.5))
    }
}
