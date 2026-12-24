// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSidebarShown.swift
//  Albor
//

import NookWeb

extension BrowserWindowState {
    /// Whether there is a sidebar on screen. With tabs across the top there is none, though
    /// `isSidebarVisible` stays true.
    var sidebarShown: Bool { isSidebarVisible && !AlborTabLayout.isTop }
}
