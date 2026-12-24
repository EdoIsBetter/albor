// Licensed under GPL-3.0. See LICENSE.
//
//  ExtensionLibraryButton.swift
//  Nook
//

import SwiftUI
import NookDesign
import NookWeb
import NookUI

struct ExtensionLibraryButton: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    /// Albor: concentric with what it sits in (the toolbar field: 14 − 2 = 12).
    var radius: CGFloat = NookDesign.Radius.sm

    var body: some View {
        // Arc's site controls button; the panel springs out of it.
        Button {
            withAnimation(NookDesign.Motion.panel) {
                windowState.isExtensionLibraryVisible.toggle()
            }
        } label: {
            Label { Text("Site Controls") } icon: { AlborIcon(.wand, size: 14) }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.iconButton, radius: radius))
        .foregroundStyle(Color.primary)
        .alborHelp("Site controls: extensions, tools")   // Albor
        // The overlay in WindowView hangs off this frame.
        .anchorPreference(key: ExtensionLibraryAnchorKey.self, value: .bounds) { $0 }
    }
}
