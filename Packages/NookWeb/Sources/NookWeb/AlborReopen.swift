// Licensed under GPL-3.0. See LICENSE.
//
//  AlborReopen.swift
//  NookWeb
//
//  Reopen Closed Tab (⇧⌘T) never brings back a blank new tab (owner, 25 Dec 2026), as in Chrome: closing one
//  leaves nothing in the reopen history, so the shortcut goes to the last tab that held a page.
//

import Foundation
import NookTabsCore

extension ClosedEntry {
    /// Nothing but new tabs nobody went anywhere in. A folder is worth reopening whatever is in it.
    var isOnlyNewTabs: Bool {
        if let endedPage { return AlborPageMarker.isNewTab(endedPage.url) }
        return !items.isEmpty && items.allSatisfy { item in
            !item.isFolder && item.url.map(AlborPageMarker.isNewTab) == true
        }
    }
}

extension BrowserWindowState {
    func pushPrivateClosed(_ entry: ClosedEntry) {
        guard !entry.isOnlyNewTabs else { return }
        privateClosed.append(entry)
        if privateClosed.count > DeviceState.closedLimit { privateClosed.removeFirst() }
    }
}
