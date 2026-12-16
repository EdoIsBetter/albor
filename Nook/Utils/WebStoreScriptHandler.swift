// Licensed under GPL-3.0. See LICENSE.
//
//  WebStoreScriptHandler.swift
//  Nook
//
//  Message handler for Chrome Web Store integration
//

import Foundation
import WebKit
import AppKit

@MainActor
final class WebStoreScriptHandler: NSObject, WKScriptMessageHandler {
    static let handlerName = "nookWebStore"

    /// The injector script and this handler live in their own content world, so scripts
    /// on a web page cannot reach `webkit.messageHandlers.nookWebStore`.
    static let contentWorld = WKContentWorld.world(name: "NookWebStore")

    private static let storeHosts: [String: ExtensionStore] = [
        "chromewebstore.google.com": .chrome,
        "chrome.google.com": .chrome,
        "microsoftedge.microsoft.com": .edge,
        "addons.mozilla.org": .firefox,
    ]

    /// The store for a URL whose host is exactly a known store host, or nil.
    static func store(for url: URL) -> ExtensionStore? {
        guard url.scheme == "https", let host = url.host?.lowercased() else { return nil }
        return storeHosts[host]
    }

    /// AMO slugs are short and never contain a path separator; the API call escapes the rest.
    private static func isValidAMOSlug(_ slug: String) -> Bool {
        (1...200).contains(slug.count) && !slug.contains("/") && slug != "." && slug != ".."
    }

    private weak var browserManager: BrowserManager?

    init(browserManager: BrowserManager) {
        self.browserManager = browserManager
        super.init()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        // Trust boundary: only the main frame of a real store page, in our isolated world.
        let origin = message.frameInfo.securityOrigin
        guard message.name == Self.handlerName,
              message.world == Self.contentWorld,
              message.frameInfo.isMainFrame,
              origin.protocol == "https",
              let store = Self.storeHosts[origin.host.lowercased()],
              let body = message.body as? [String: Any],
              let action = body["action"] as? String,
              ["status", "installExtension", "removeExtension"].contains(action),
              let extensionId = body["extensionId"] as? String,
              let request = body["request"] as? String,
              store == .firefox ? Self.isValidAMOSlug(extensionId) : ExtensionStore.isValidExtensionID(extensionId)
        else { return }

        guard let webView = message.webView, let page = webView.url else { return }
        let session = (webView as? FocusableWKWebView)?.owningSession
        let manager = session.flatMap { ExtensionSetRegistry.shared.manager(for: $0) }
            ?? (session == nil ? browserManager?.extensionManager(for: nil) : nil)
        guard let manager else { return }

        Task { @MainActor in
            let id: String
            do {
                id = store == .firefox ? try await WebStoreDownloader.firefoxStoreID(for: extensionId) : extensionId
            } catch {
                await sendState(to: webView, page: page, extensionId: extensionId, request: request, installed: nil)
                return
            }
            guard webView.url == page else { return }
            @MainActor func installed() -> InstalledExtension? {
                manager.installedExtensions.first { $0.id == id && $0.source.store == store }
            }

            if action == "removeExtension", let ext = installed(), let window = webView.window {
                let alert = NSAlert()
                alert.messageText = "Remove \(ext.name) from Albor?"
                alert.informativeText = "Its data in Albor, such as sign-ins and settings, is deleted."
                alert.addButton(withTitle: "Remove")
                alert.addButton(withTitle: "Cancel")
                if await alert.beginSheetModal(for: window) == .alertFirstButtonReturn {
                    manager.uninstallExtension(ext.id)
                }
            } else if action == "installExtension", installed() == nil {
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    manager.installFromWebStore(extensionId: id, store: store) { result in
                        if case .failure(let error) = result, !error.isCancelled {
                            self.showErrorNotification(error: error)
                        }
                        continuation.resume()
                    }
                }
            }
            await sendState(to: webView, page: page, extensionId: extensionId, request: request, installed: installed() != nil)
        }
    }

    private func sendState(to webView: WKWebView, page: URL, extensionId: String, request: String, installed: Bool?) async {
        guard webView.url == page else { return }
        _ = try? await webView.callAsyncJavaScript(
            "window.dispatchEvent(new CustomEvent('nookStoreState', { detail: { installed, extensionId, request } }));",
            arguments: ["installed": installed.map { $0 as Any } ?? NSNull(), "extensionId": extensionId, "request": request],
            in: nil,
            contentWorld: Self.contentWorld
        )
    }

    private func showErrorNotification(error: Error) {
        let alert = NSAlert()
        alert.messageText = "Installation Failed"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        if let window = NSApp.keyWindow {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }
}
