// Licensed under GPL-3.0. See LICENSE.
//
//  AlborFolderIcon.swift
//  Albor
//
//  Owner, 12 Dec 2026: a folder looks closed while it's closed and opens when it's expanded.
//  Lucide's closed folder gives way to its open folder, which tips open from its hinge
//  (bottom-left) with a short spring. Hover still plays each shape's own wiggle.
//

import SwiftUI
import NookDesign

public struct AlborFolderIcon: View {
    let open: Bool
    let size: CGFloat

    public init(open: Bool, size: CGFloat = 16) {
        self.open = open
        self.size = size
    }

    public var body: some View {
        ZStack {
            AlborIcon(.folderClosed, size: size)
                .opacity(open ? 0 : 1)
            AlborIcon(.folder, size: size)
                .opacity(open ? 1 : 0)
                .rotationEffect(.degrees(open ? 0 : -12), anchor: .bottomLeading)
        }
        .animation(NookDesign.Motion.isReduced ? nil : .spring(response: 0.32, dampingFraction: 0.62), value: open)
    }
}
