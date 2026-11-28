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
    /// Albor: the field itself grows into the panel (the new tab page's field): same size, look
    /// and text position, no scrim, the suggestions opening downward out of it.
    var alborInline = false

    // MARK: - Actions

    /// Open the command palette with optional prefill text
    func open(prefill: String = "", navigateCurrentTab: Bool = false) {
        alborAnchored = false
        alborAskMode = false
        alborInline = false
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

    /// Albor: the field it grows from when that isn't the toolbar's (the new tab page's field).
    var alborAnchorFrame: CGRect?

    /// Albor: opens from the address field, growing in place. `frame` names another field to
    /// grow from (window coordinates); `prefill` carries what was already typed there.
    func openFromAddressField(_ url: URL?, frame: CGRect? = nil, prefill: String = "", inline: Bool = false) {
        if let url { openWithCurrentURL(url) } else { open(prefill: prefill, navigateCurrentTab: true) }
        alborAnchored = true
        alborAnchorFrame = frame
        alborInline = inline && frame != nil
    }

    /// Close the command palette
    func close() {
        isVisible = false
        alborAskMode = false
        alborInline = false
        alborAnchorFrame = nil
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
