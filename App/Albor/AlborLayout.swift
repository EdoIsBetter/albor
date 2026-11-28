// Licensed under GPL-3.0. See LICENSE.
//
//  AlborLayout.swift
//  Albor
//
//  Albor-only spacing that has no NookDesign token. See docs/albor/spacing-plan.md.
//

import CoreGraphics
import NookDesign

enum AlborLayout {
    /// Window top → toolbar, and toolbar → page card (spacing plan §2b). 7 puts the 40pt bar's
    /// centre on y 27, the window buttons' centre.
    static let toolbarTop: CGFloat = 7
    static let toolbarGap: CGFloat = 7
    /// The page card's top edge: 7 + 40 + 7 = 54.
    static var pageTop: CGFloat { toolbarTop + TopBarMetrics.height + toolbarGap }

    /// The space separator is a 15pt band (it holds Clear and Organize) with its hairline 7 down.
    /// Gaps around it are cut by this much so the hairline itself sits a section gap from the rows.
    static let separatorLead: CGFloat =
        (NookDesign.Size.rowGlyph + NookDesign.Spacing.xxs - NookDesign.Size.hairlineWidth) / 2
}

enum AlborSpaceBar {
    /// 28pt buttons in a 30pt capsule well (spacing plan §5b).
    static let inset: CGFloat = 1
}
