// Licensed under GPL-3.0. See LICENSE.
//
//  AlborLayout.swift
//  Albor
//
//  Albor-only spacing that has no NookDesign token. See docs/albor/spacing-plan.md.
//

import CoreGraphics
import SwiftUI
import NookDesign
import NookSettings

enum AlborLayout {
    /// Window top → toolbar: the window gap (6 since plan §9), the same as the side and bottom
    /// gaps. The window buttons' tray is centred on the bar (AlborTray.top). Toolbar → page: 7 with
    /// tabs across the top; in the one card (tabs down the side) the page follows the bar directly.
    static let toolbarTop: CGFloat = NookDesign.Chrome.pageInset
    static let toolbarGap: CGFloat = 7
    /// The bottom of the toolbar: 6 + 40 = 46.
    static var pageTop: CGFloat { toolbarTop + TopBarMetrics.height }

    /// The space separator is a 15pt band (it holds Clear and Organize) with its hairline 7 down.
    /// Gaps around it are cut by this much so the hairline itself sits a section gap from the rows.
    static let separatorLead: CGFloat =
        (NookDesign.Size.rowGlyph + NookDesign.Spacing.xxs - NookDesign.Size.hairlineWidth) / 2
}

/// Albor features built but not shown yet.
enum AlborFeatures {
    /// Ask Albor: always shown. It runs on the user's own agent; without one, it opens on a
    /// "Connect your agent" note (AlborAskPage).
    static let askAlbor = true
    /// The Library panel over the sidebar (Nook's, from Arc). Owner, 12 Dec 2026: replaced by one
    /// full page (the ⌘Y page: History, Recently closed, Bookmarks, Downloads), a toolbar
    /// downloads button, and Settings › Spaces. Kept in the code, off, so Nook merges stay easy.
    static let libraryPanel = false
}

enum AlborSpaceBar {
    /// 28pt buttons in a 30pt capsule well (spacing plan §5b).
    static let inset: CGFloat = 1
}

/// Albor (plan §9): the page sits under the toolbar in one card, so its top corners are square.
private struct AlborPageUnderToolbarKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var alborPageUnderToolbar: Bool {
        get { self[AlborPageUnderToolbarKey.self] }
        set { self[AlborPageUnderToolbarKey.self] = newValue }
    }
}
