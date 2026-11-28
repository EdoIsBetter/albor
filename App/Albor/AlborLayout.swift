// Licensed under GPL-3.0. See LICENSE.
//
//  AlborLayout.swift
//  Albor
//
//  Albor-only spacing that has no NookDesign token. See docs/albor/spacing-plan.md.
//

import CoreGraphics
import NookDesign
import NookSettings

enum AlborLayout {
    /// Window top → toolbar: 12, the same as the side and bottom gaps (28 Nov 2026). The window
    /// buttons' tray is centred on the bar (AlborTray.top). Toolbar → page card: 7.
    static let toolbarTop: CGFloat = NookDesign.Chrome.pageInset
    static let toolbarGap: CGFloat = 7
    /// The page card's top edge: 12 + 40 + 7 = 59.
    static var pageTop: CGFloat { toolbarTop + TopBarMetrics.height + toolbarGap }

    /// The space separator is a 15pt band (it holds Clear and Organize) with its hairline 7 down.
    /// Gaps around it are cut by this much so the hairline itself sits a section gap from the rows.
    static let separatorLead: CGFloat =
        (NookDesign.Size.rowGlyph + NookDesign.Spacing.xxs - NookDesign.Size.hairlineWidth) / 2
}

/// Albor features built but not shown yet.
enum AlborFeatures {
    /// Ask Albor: shown once the user's own agent is connected (it can search the web and do
    /// bigger tasks); hidden while only Apple's on-device model is there.
    static var askAlbor: Bool { AlborAgent.isConnected }
}

enum AlborSpaceBar {
    /// 28pt buttons in a 30pt capsule well (spacing plan §5b).
    static let inset: CGFloat = 1
}
