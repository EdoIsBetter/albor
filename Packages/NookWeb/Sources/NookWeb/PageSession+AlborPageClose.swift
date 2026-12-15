// Licensed under GPL-3.0. See LICENSE.

import WebKit

/// Albor: pages that close themselves with `window.close()`, such as a sign-in page once it is done.
extension PageSession {
    static let pageCloseHandlerName = "alborPageClose"

    /// The page closed itself. Peek and mini windows bring their own `onClose`. A tab goes only if a
    /// page opened it: WebKit also lets a page close any tab whose history is one page long, and a
    /// sign-in that comes back by redirects leaves exactly that in a tab you opened yourself.
    /// The rule is from Search (https://github.com/driceroland/Search, MIT, Copyright (c) 2026
    /// Office Commun; `webViewDidClose` in Browser.swift).
    func closeFromPage() {
        if let onClose { onClose(); return }
        guard !isDetached, mayCloseItself || popupOpenerID != nil else { return }
        controller?.close(itemID, archive: false)
    }

    /// WebKit only lets a page close itself in a view it made for `window.open`. An extension
    /// page's `window.open` can't have one (that view could show only the extension's own pages),
    /// so its tab is an ordinary one and WebKit refuses. In such a tab `window.close()` asks Albor.
    func installPageClose(in webView: WKWebView) {
        let controller = webView.configuration.userContentController
        controller.removeScriptMessageHandler(forName: Self.pageCloseHandlerName)
        controller.add(self, name: Self.pageCloseHandlerName)
        controller.addUserScript(WKUserScript(source: """
            (() => {
              const handler = window.webkit?.messageHandlers?.\(Self.pageCloseHandlerName);
              if (handler) window.close = function close() { handler.postMessage(null); };
            })();
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }
}
