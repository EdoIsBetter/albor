// Licensed under GPL-3.0. See LICENSE.
//
//  AlborNavProbe.swift
//  Albor
//
//  DEBUG only: `scripts/albor/cmd nav-state` writes what the back and forward buttons see beside
//  what WebKit holds for this window's view of the page, to build/snap/nav-state.txt.
//

#if DEBUG
import Foundation
import NookWeb
import WebKit

@MainActor
enum AlborNavProbe {
    /// The toolbar's own actions (TopBarView), so a test presses what the person presses.
    static func run(_ word: String, _ browserManager: BrowserManager, _ windowState: BrowserWindowState) {
        let session = browserManager.tabs.controllableSession(in: windowState)
        let view = session.flatMap { browserManager.getWebView(for: $0.itemID, in: windowState.id) }
        switch word {
        case "nav-back": session?.goBack(in: view)
        case "nav-forward": if let view { view.goForward() } else { session?.goForward() }
        case "nav-reload": session?.refresh()
        case "nav-unload": session?.unload()
        case let w where w.hasPrefix("nav-load:"): if let url = URL(string: String(w.dropFirst(9))) { session?.load(url) }
        case "nav-pin":
            if let id = windowState.selectedItemID, let space = browserManager.tabs.spaceID(of: id) { browserManager.tabs.pin(id, to: .pinned(spaceID: space)) }
        case "nav-click-link": view?.evaluateJavaScript("document.querySelector('a').click()")
        case "nav-popup":
            // The first enabled extension's popup, as a click opens it (checks the popup's shape).
            let set = ExtensionSetRegistry.shared.manager(for: windowState)
            if let ext = set.installedExtensions.first(where: { $0.isEnabled }), let ctx = set.getExtensionContext(for: ext.id) {
                set.performAction(ctx, for: set.actionAdapter(in: windowState))
            }
        default: write(browserManager, windowState)
        }
    }

    static func write(_ browserManager: BrowserManager, _ windowState: BrowserWindowState) {
        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
        let session = browserManager.tabs.controllableSession(in: windowState)
        let view = session.flatMap { browserManager.getWebView(for: $0.itemID, in: windowState.id) }
        let info: [String: Any] = [
            "url": view?.url?.absoluteString ?? "nil",
            "session.canGoBack": session?.canGoBack ?? false,
            "session.canGoForward": session?.canGoForward ?? false,
            "session.canGoBackOrReturn": session?.canGoBackOrReturn ?? false,
            "view.canGoBack": view?.canGoBack ?? false,
            "view.canGoForward": view?.canGoForward ?? false,
            "backCount": view?.backForwardList.backList.count ?? -1,
            "forwardCount": view?.backForwardList.forwardList.count ?? -1,
            "hasView": view != nil,
            "hasSession": session != nil,
            "loadError": session?.loadError.map { "\($0.url.host() ?? "?") | \($0.message) | \($0.kind)" } ?? "none",
            "loading": session?.isLoading ?? false,
            "warningFlag": session?.isShowingWarning ?? false,
            "warningView": view.map { $0.responds(to: NSSelectorFromString("_safeBrowsingWarning")) && $0.perform(NSSelectorFromString("_safeBrowsingWarning"))?.takeUnretainedValue() != nil } ?? false,
        ]
        let data = try? JSONSerialization.data(withJSONObject: info, options: [.sortedKeys])
        try? data?.write(to: URL(fileURLWithPath: dir + "/nav-state.txt"))
    }
}
#endif
