// Licensed under GPL-3.0. See LICENSE.
//
//  AlborOpenerPopupWindow.swift
//  Albor
//
//  A real window for `window.open` from an extension's own page (its popup or its hidden offscreen
//  document). Firebase's and most OAuth `signInWithPopup` flows need the web view WebKit asks for,
//  so `window.opener` and `window.closed` work: answering nil reads as "popup blocked".
//

import AppKit
import NookWeb
import os
import WebKit

@MainActor
final class AlborOpenerPopupWindow: NSObject, WKUIDelegate, WKNavigationDelegate, NSWindowDelegate, WKWebExtensionWindow {
    let webView: WKWebView
    let window: NSWindow
    private(set) lazy var tab = AlborOpenerPopupTab(popup: self)
    /// The extension whose page opened it. Chrome tells it (`windows.onCreated` with type "popup"),
    /// and Firebase-based extensions such as Duey wait for that before they treat sign-in as started.
    private weak var context: WKWebExtensionContext?
    static let logger = Logger(subsystem: "org.alborbrowser.albor", category: "OpenerPopup")

    /// Open windows keep themselves alive until they close.
    private static var open: [AlborOpenerPopupWindow] = []
    private static let defaultSize = CGSize(width: 500, height: 600)

    /// Only web addresses (or the blank page a script fills in later) open this way.
    static func mayOpen(_ url: URL?) -> Bool {
        guard let url else { return true }
        let scheme = url.scheme?.lowercased() ?? ""
        return scheme == "https" || scheme == "http" || url.absoluteString == "about:blank" || url.absoluteString.isEmpty
    }

    /// A popup the page sized itself, as a sign-in window is. Plain `target=_blank` links are not.
    static func isSizedPopup(_ features: WKWindowFeatures) -> Bool {
        features.width != nil || features.height != nil
    }

    /// Makes the window and returns the web view to give WebKit; WebKit then loads the request into it.
    static func make(configuration: WKWebViewConfiguration, windowFeatures: WKWindowFeatures,
                     context: WKWebExtensionContext?, url: URL?) -> WKWebView {
        // The opener's handlers are keyed by name and must not be rerouted to this window.
        configuration.userContentController = WKUserContentController()
        // The copy of an extension page's configuration keeps WebKit's pin to that extension's own
        // pages, so a sign-in page would never load. WebKit SPI, checked before use.
        let unpin = NSSelectorFromString("_setRequiredWebExtensionBaseURL:")
        if configuration.responds(to: unpin) { configuration.perform(unpin, with: nil) }
        // It also keeps the extension's own content security policy, which blocks a site's scripts:
        // Google's sign-in page drew but no field or button worked. 0 is WebKit's mode for web pages.
        let getPolicy = NSSelectorFromString("_contentSecurityPolicyModeForExtension")
        let setPolicy = NSSelectorFromString("_setContentSecurityPolicyModeForExtension:")
        if configuration.responds(to: getPolicy), configuration.responds(to: setPolicy),
           let getter = configuration.method(for: getPolicy), let setter = configuration.method(for: setPolicy) {
            typealias Get = @convention(c) (AnyObject, Selector) -> Int
            typealias Set = @convention(c) (AnyObject, Selector, Int) -> Void
            let was = unsafeBitCast(getter, to: Get.self)(configuration, getPolicy)
            unsafeBitCast(setter, to: Set.self)(configuration, setPolicy, 0)
            logger.notice("Sign-in popup: extension script policy mode was \(was), now none")
        }
        let popup = AlborOpenerPopupWindow(configuration: configuration, features: windowFeatures)
        popup.context = context
        open.append(popup)
        popup.window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if let context {
            // The context's own calls: the window and its tab belong to this extension only.
            context.didOpenWindow(popup)
            context.didOpenTab(popup.tab)
        }
        // A view made from an extension's configuration may be handed back without WebKit loading the
        // request into it (seen with Duey's offscreen page). Load it then; the opener link stays.
        if let url, url.scheme?.lowercased().hasPrefix("http") == true {
            DispatchQueue.main.async { [weak view = popup.webView] in
                guard let view, view.url == nil, !view.isLoading else { return }
                logger.notice("Sign-in popup was not loaded by WebKit; loading it")
                view.load(URLRequest(url: url))
            }
        }
        logger.notice("Opened sign-in popup for \(context?.webExtension.displayName ?? "a page", privacy: .public): \(url?.host() ?? "blank", privacy: .public)")
        return popup.webView
    }

    private init(configuration: WKWebViewConfiguration, features: WKWindowFeatures) {
        let width = features.width.map { CGFloat($0.doubleValue) } ?? Self.defaultSize.width
        let height = features.height.map { CGFloat($0.doubleValue) } ?? Self.defaultSize.height
        let screen = NSScreen.main?.visibleFrame ?? CGRect(origin: .zero, size: Self.defaultSize)
        let rect = CGRect(x: screen.midX - width / 2, y: screen.midY - height / 2, width: width, height: height)
        webView = WKWebView(frame: CGRect(origin: .zero, size: rect.size), configuration: configuration)
        window = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .resizable, .miniaturizable],
                          backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.title = "Sign in"
        window.setUpAsPageWindow()
        window.contentView = webView
        window.delegate = self
        webView.uiDelegate = self
        webView.navigationDelegate = self
        AlborInspection.register(webView)
    }

    // MARK: - WKUIDelegate

    /// The sign-in page may open one of its own (an account chooser, say).
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard Self.mayOpen(navigationAction.request.url) else { return nil }
        return Self.make(configuration: configuration, windowFeatures: windowFeatures, context: context,
                         url: navigationAction.request.url)
    }

    /// `window.close()` once the provider is done, as Firebase's handler does.
    func webViewDidClose(_ webView: WKWebView) { window.performClose(nil) }

    // MARK: - WKNavigationDelegate (logged, since a sign-in page that fails shows only white)

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        Self.logger.notice("Sign-in popup loading \(webView.url?.host() ?? "nil", privacy: .public)")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Self.logger.notice("Sign-in popup loaded \(webView.url?.host() ?? "nil", privacy: .public)")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Self.logger.error("Sign-in popup failed: \(error.localizedDescription, privacy: .public)")
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Self.logger.error("Sign-in popup failed: \(error.localizedDescription, privacy: .public)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        Self.logger.error("Sign-in popup's page process ended")
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        window.delegate = nil
        webView.uiDelegate = nil
        webView.stopLoading()
        if let context {
            context.didCloseTab(tab, windowIsClosing: true)
            context.didCloseWindow(self)
        }
        Self.open.removeAll { $0 === self }
    }

    // MARK: - WKWebExtensionWindow (as ExtensionPopupWindow answers)

    func tabs(for extensionContext: WKWebExtensionContext) -> [any WKWebExtensionTab] { [tab] }
    func activeTab(for extensionContext: WKWebExtensionContext) -> (any WKWebExtensionTab)? { tab }
    func windowType(for extensionContext: WKWebExtensionContext) -> WKWebExtension.WindowType { .popup }
    func windowState(for extensionContext: WKWebExtensionContext) -> WKWebExtension.WindowState {
        window.isMiniaturized ? .minimized : .normal
    }
    func isPrivate(for extensionContext: WKWebExtensionContext) -> Bool { false }
    func frame(for extensionContext: WKWebExtensionContext) -> CGRect { window.frame }
    func screenFrame(for extensionContext: WKWebExtensionContext) -> CGRect {
        (window.screen ?? NSScreen.main)?.frame ?? .zero
    }
    func focus(for extensionContext: WKWebExtensionContext, completionHandler: @escaping (Error?) -> Void) {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        completionHandler(nil)
    }
    func close(for extensionContext: WKWebExtensionContext, completionHandler: @escaping (Error?) -> Void) {
        window.performClose(nil)
        completionHandler(nil)
    }
}

/// The single tab of an `AlborOpenerPopupWindow`, so `tabs.onUpdated` and `windows.get` see it.
@MainActor
final class AlborOpenerPopupTab: NSObject, WKWebExtensionTab {
    private unowned let popup: AlborOpenerPopupWindow
    init(popup: AlborOpenerPopupWindow) { self.popup = popup }
    func webView(for extensionContext: WKWebExtensionContext) -> WKWebView? { popup.webView }
    func window(for extensionContext: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { popup }
    func url(for extensionContext: WKWebExtensionContext) -> URL? { popup.webView.url }
    func title(for extensionContext: WKWebExtensionContext) -> String? { popup.webView.title }
    func isPrivate(for extensionContext: WKWebExtensionContext) -> Bool { false }
    func isSelected(for extensionContext: WKWebExtensionContext) -> Bool { true }
    func close(for extensionContext: WKWebExtensionContext, completionHandler: @escaping (Error?) -> Void) {
        popup.window.performClose(nil)
        completionHandler(nil)
    }
}
