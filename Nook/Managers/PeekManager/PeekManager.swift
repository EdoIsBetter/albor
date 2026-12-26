// Licensed under GPL-3.0. See LICENSE.
//
//  PeekManager.swift
//  Nook
//
//  Created by Jonathan Caudill on 24/09/2025.
//

import Foundation
import SwiftUI
import NookWeb

/// Peek: a link shown in a card over one window, as a detached page that runs like a tab and
/// becomes one when moved to a tab or split.
@MainActor
@Observable
final class PeekManager {
    /// The page Peek shows, outside the tab tree until it moves to a tab.
    private(set) var page: PageSession?
    /// The window Peek opened in; the others show nothing.
    private(set) var windowId: UUID?
    /// The tab Peek was opened from; moving the page to a tab nests it there.
    @ObservationIgnored private var openerID: UUID?

    /// Albor: a tab of its own, shown before it joins the split. It stays a tab whatever happens here.
    private(set) var tabID: UUID?
    /// On its way into the split: the card gives way to the page's picture at once.
    private(set) var handsOver = false
    func dims(_ window: BrowserWindowState) -> Bool { tabID != nil && windowId == window.id && !handsOver }
    /// The card in the window, for the page to grow from.
    @ObservationIgnored var cardFrame: CGRect?

    @ObservationIgnored weak var browserManager: BrowserManager?

    func attach(browserManager: BrowserManager) {
        self.browserManager = browserManager
    }

    func presentExternalURL(_ url: URL, from source: PageSession?) {
        guard let browserManager else { return }

        // The same link again closes Peek.
        if page?.url == url {
            dismissPeek()
            return
        }

        // A private page never falls back to the default persistent store.
        guard let source, let profile = source.profile else { return }
        let window = browserManager.tabs.window(for: source)

        dismissPeek()
        let page = browserManager.tabs.openDetached(url: url, profile: profile, in: window)
        page.onClose = { [weak self] in self?.dismissPeek() }
        self.page = page
        windowId = window?.id
        openerID = source.itemID
        if let window { AlborCoach.shared.used(.peek, in: window) }   // Albor: first Peek
    }

    /// Albor: false for a page there is nothing to preview of, or that another window shows.
    func present(tab itemID: UUID, in window: BrowserWindowState) -> Bool {
        guard let browserManager, let session = browserManager.tabs.ensureSession(for: itemID),
              !AlborNewTab.isNewTab(session.url), !AlborSettingsTab.isSettings(session.url),
              !browserManager.tabs.isPageShownElsewhere(itemID, from: window) else { return false }
        dismissPeek()
        browserManager.compositorManager.load(session)
        page = session
        tabID = itemID
        handsOver = false
        windowId = window.id
        return true
    }

    func dismissPeek() {
        guard let page else { return }
        self.page = nil
        windowId = nil
        guard tabID == nil else { return tabID = nil }
        browserManager?.tabs.endDetached(page)
    }

    func moveToSplitView() {
        if let tabID, let browserManager, let window = windowId.flatMap({ browserManager.windowRegistry?.windows[$0] }), let page {
            guard !handsOver else { return }
            handsOver = true
            let split = browserManager.splitManager, card = cardFrame, motion = AlborSplitFlight.of(window.id)
            // The card stays until the page's picture lies under it.
            motion.leavePreview = { [weak self, weak motion] in
                motion?.leavePreview = nil
                // In one step: fading, it would lie over its own picture.
                var atOnce = Transaction()
                atOnce.disablesAnimations = true
                if self?.tabID == tabID { withTransaction(atOnce) { self?.dismissPeek() } }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak motion] in motion?.leavePreview?() }
            // As it looks now, for the way there.
            motion.picture(of: page) {
                if window.split?.contains(tabID) == true { split.restore(tabID, preview: card, in: window) }
                else { split.enterSplit(with: tabID, preview: card, in: window) }
            }
            return
        }
        guard let page, let browserManager, let window = page.detachedWindow else { return }
        let previous = window.selectedItemID
        self.page = nil
        windowId = nil
        guard let itemID = browserManager.tabs.adopt(page, in: window, from: openerID) else { return }
        // The adopted page is selected; pair it with the page the window showed before.
        if let previous, previous != itemID {
            browserManager.tabs.select(previous, in: window)
            browserManager.splitManager.enterSplit(with: itemID, placeOn: .right, in: window)
        }
    }

    func moveToNewTab() {
        guard let page, let browserManager, let window = page.detachedWindow else { return }
        self.page = nil
        windowId = nil
        browserManager.tabs.adopt(page, in: window, from: openerID)
    }

    var canEnterSplitView: Bool {
        // In a split it becomes one more pane.
        browserManager != nil && windowId != nil
    }
}
