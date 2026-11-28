// Licensed under GPL-3.0. See LICENSE.
//
//  CommandPalette.swift
//  Nook
//
//  Per-window command palette state and actions
//

import Foundation
import SwiftUI

@MainActor
@Observable
class CommandPalette {
    /// Whether the command palette is visible
    var isVisible: Bool = false

    /// Text to prefill in the command palette
    var prefilledText: String = ""

    /// Whether pressing Return should navigate the current tab (vs creating new tab)
    var shouldNavigateCurrentTab: Bool = false

    /// Albor: opened from the toolbar's address field, so it grows from the field (Dia-style).
    var alborAnchored = false
    /// Albor: Ask mode: Return asks Albor AI instead of searching.
    var alborAskMode = false

    // MARK: - Actions

    /// Open the command palette with optional prefill text
    func open(prefill: String = "", navigateCurrentTab: Bool = false) {
        alborAnchored = false
        alborAskMode = false
        prefilledText = prefill
        self.shouldNavigateCurrentTab = navigateCurrentTab
        DispatchQueue.main.async {
            self.isVisible = true
        }
    }

    /// Open the command palette with the current tab's URL
    func openWithCurrentURL(_ url: URL) {
        open(prefill: url.absoluteString, navigateCurrentTab: true)
    }

    /// Albor: opens from the address field, growing in place.
    func openFromAddressField(_ url: URL?) {
        if let url { openWithCurrentURL(url) } else { open(navigateCurrentTab: true) }
        alborAnchored = true
    }

    /// Close the command palette
    func close() {
        isVisible = false
        alborAskMode = false
        shouldNavigateCurrentTab = false
        prefilledText = ""
    }

    /// Toggle the command palette visibility
    func toggle() {
        if isVisible {
            close()
        } else {
            open()
        }
    }
}
