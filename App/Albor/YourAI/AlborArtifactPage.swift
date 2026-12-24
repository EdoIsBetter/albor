// Licensed under GPL-3.0. See LICENSE.
//
//  AlborArtifactPage.swift
//  Albor
//
//  Where an artifact's HTML runs, and the only place it does. The HTML is untrusted.
//
//  An artifact tab is an ordinary tab on a blank page marked about:blank#albor-artifact-<chat>_<id>
//  (as Settings is), with the artifact drawn over it by a web view of its own. That view shares
//  nothing with tabs: its own configuration and in-memory store, no extensions, no message
//  handlers, no password filling, no AI page tools. Its document comes from a scheme only this view
//  knows, under `sandbox` (an opaque origin) and default-src 'none'; the store's traffic goes to a
//  dead proxy and a rule list blocks network addresses, so what the policy doesn't cover is shut too.
//  It may not navigate; a link you click opens as an ordinary tab.
//

import AppKit
import Network
import NookDesign
import NookTabsCore
import NookWeb
import SwiftUI
import WebKit

/// The tab: its address, opening it, finding it.
enum AlborArtifactTab {
    static let prefix = "about:blank#albor-artifact-"

    static func url(_ key: AlborArtifactKey) -> URL { URL(string: prefix + key.chat + "_" + key.id)! }

    static func isArtifact(_ url: URL?) -> Bool {
        url.map { AlborPageMarker.restored($0).absoluteString.hasPrefix(prefix) } ?? false
    }

    static func key(_ url: URL?) -> AlborArtifactKey? {
        guard let url, isArtifact(url) else { return nil }
        let parts = AlborPageMarker.restored(url).absoluteString.dropFirst(prefix.count).split(separator: "_").map(String.init)
        return parts.count == 2 ? AlborArtifactKey(chat: parts[0], id: parts[1]) : nil
    }

    @MainActor private static func items(_ key: AlborArtifactKey, in window: BrowserWindowState, _ tabs: TabsController) -> [UUID] {
        tabs.spaces(visibleIn: window).flatMap { tabs.items(inSpace: $0.id) }
            .filter { Self.key(tabs.session(for: $0.id)?.url ?? $0.url) == key }.map(\.id)
    }

    /// The artifact's tab in this window, else a new one.
    @MainActor static func open(_ key: AlborArtifactKey, in window: BrowserWindowState, browserManager: BrowserManager) {
        let tabs = browserManager.tabs
        let title = AlborArtifacts.shared.latest(key)?.title ?? "Artifact"
        if let id = items(key, in: window, tabs).first {
            tabs.rename(id, title)
            tabs.select(id, in: window)
        } else if let id = tabs.open(url: url(key), in: window, placement: .newTab, title: title) {
            tabs.rename(id, title)
        }
    }

    /// A new version's name on the tabs already open on it.
    @MainActor static func retitle(_ key: AlborArtifactKey, _ title: String, _ browserManager: BrowserManager) {
        for window in (browserManager.windowRegistry?.windows.values).map(Array.init) ?? [] {
            for id in items(key, in: window, browserManager.tabs) { browserManager.tabs.rename(id, title) }
        }
    }
}

/// One isolated web view on one artifact. Also the only thing its scheme serves.
@MainActor
final class AlborArtifactPage: NSObject, WKURLSchemeHandler, WKNavigationDelegate, WKUIDelegate {
    static let scheme = "albor-artifact"

    nonisolated static let policy = "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; "
        + "img-src data: blob:; media-src data: blob:; font-src data:; connect-src 'none'; form-action 'none'; "
        + "frame-src 'none'; base-uri 'none'"

    /// Written in front of the model's HTML, never looked for inside it (a "<head>" in a comment would
    /// swallow the policy).
    nonisolated static let preamble = "<!doctype html><meta charset=\"utf-8\"><meta http-equiv=\"Content-Security-Policy\" content=\"\(policy)\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"

    /// Neither WebRTC, which the policy does not govern, nor anything macOS would ask the person about.
    private static let noRTC = "for (const n of ['geolocation','mediaDevices','getUserMedia','webkitGetUserMedia']) { try { Object.defineProperty(Navigator.prototype, n, { value: undefined, configurable: false }); } catch (e) {} } for (const n of ['RTCPeerConnection','webkitRTCPeerConnection','RTCDataChannel','WebTransport']) { try { Object.defineProperty(window, n, { value: undefined, configurable: false, writable: false }); } catch (e) {} }"

    /// Nil when the list can't be made: then nothing is shown.
    private static var rules: WKContentRuleList?
    private static func offlineRules() async -> WKContentRuleList? {
        if let rules { return rules }
        let block = ["^http", "^ws", "^ftp", "^file"].map { #"{"trigger":{"url-filter":"\#($0)"},"action":{"type":"block"}}"# }
        rules = try? await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "albor-artifact-offline", encodedContentRuleList: "[" + block.joined(separator: ",") + "]")
        return rules
    }

    private(set) var webView: WKWebView?
    let key: AlborArtifactKey
    private(set) var version = 0
    private var wanted = 0
    private var document = Data()
    private var scrollBack: Double?
    private var openedAt = Date.distantPast
    /// A link clicked in the page.
    var openLink: ((URL) -> Void)?
    var finished: (() -> Void)?

    init(_ key: AlborArtifactKey) {
        self.key = key
        super.init()
    }

    private var address: URL { URL(string: "\(Self.scheme)://\(key.id)/")! }

    /// WebKit's own switches, so nothing rests on the policy alone: no network process loads, no host
    /// allowed, no name looked up or connection warmed ahead, and none of the APIs that would make macOS
    /// ask for the microphone, the camera or where you are.
    private static func shut(_ config: WKWebViewConfiguration) {
        func set(_ target: NSObject, _ name: String, _ value: Bool) {
            let selector = NSSelectorFromString(name)
            guard target.responds(to: selector) else { return }
            typealias Set = @convention(c) (AnyObject, Selector, Bool) -> Void
            unsafeBitCast(target.method(for: selector), to: Set.self)(target, selector, value)
        }
        let preferences = config.preferences
        set(config, "_setLoadsFromNetwork:", false)
        set(config, "_setMediaCaptureEnabled:", false)
        set(preferences, "_setDNSPrefetchingEnabled:", false)
        set(preferences, "_setMediaDevicesEnabled:", false)
        set(preferences, "_setPeerConnectionEnabled:", false)
        let hosts = NSSelectorFromString("_setAllowedNetworkHosts:")
        if config.responds(to: hosts) { _ = config.perform(hosts, with: NSSet()) }
        let list = NSSelectorFromString("_features"), enable = NSSelectorFromString("_setEnabled:forFeature:")
        guard (WKPreferences.self as AnyObject).responds(to: list), preferences.responds(to: enable),
              let features = (WKPreferences.self as AnyObject).perform(list)?.takeUnretainedValue() as? [NSObject] else { return }
        typealias Enable = @convention(c) (AnyObject, Selector, Bool, AnyObject) -> Void
        let call = unsafeBitCast(preferences.method(for: enable), to: Enable.self)
        let off: Set<String> = ["LinkPreconnect", "LinkPreconnectEarlyHintsEnabled", "LinkPreloadEnabled", "GeolocationAPIEnabled",
                                "NotificationsEnabled", "ServiceWorkersEnabled", "SharedWorkerEnabled", "WebTransportEnabled",
                                "BeaconAPIEnabled", "DeclarativeWebPush"]
        for feature in features where (feature.value(forKey: "key") as? String).map(off.contains) == true {
            call(preferences, enable, false, feature)
        }
    }

    private func makeView(_ rules: WKContentRuleList, frame: NSRect) -> WKWebView {
        let config = WKWebViewConfiguration()
        let store = WKWebsiteDataStore.nonPersistent()
        store.httpCookieStore.setCookiePolicy(.disallow, completionHandler: nil)
        var proxy = ProxyConfiguration(httpCONNECTProxy: .hostPort(host: "127.0.0.1", port: 9))
        proxy.allowFailover = false
        store.proxyConfigurations = [proxy]
        config.websiteDataStore = store
        config.setURLSchemeHandler(self, forURLScheme: Self.scheme)
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.mediaTypesRequiringUserActionForPlayback = .all
        Self.shut(config)
        config.userContentController.addUserScript(WKUserScript(source: Self.noRTC, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        config.userContentController.add(rules)
        let view = WKWebView(frame: frame, configuration: config)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsLinkPreview = false
        view.allowsMagnification = true
        #if DEBUG
        view.isInspectable = true
        #endif
        return view
    }

    /// Shows a version, in the view already there if there is one, scrolled where it was.
    func show(_ version: Int, frame: NSRect = .zero, made: @escaping (WKWebView) -> Void = { _ in }) {
        guard version != wanted else { if let webView { made(webView) }; return }
        wanted = version
        Task { @MainActor in
            guard let rules = await Self.offlineRules(), self.wanted == version,
                  let data = AlborArtifacts.shared.document(self.key, version) else { self.finished?(); return }
            if let webView = self.webView, self.version != 0 {
                self.scrollBack = (try? await webView.evaluateJavaScript("window.scrollY")) as? Double
            }
            self.document = data
            self.version = version
            let view = self.webView ?? self.makeView(rules, frame: frame)
            self.webView = view
            made(view)
            view.load(URLRequest(url: self.address))
        }
    }

    func close() {
        webView?.stopLoading()
        webView?.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        webView?.navigationDelegate = nil
        webView?.uiDelegate = nil
        webView?.removeFromSuperview()
        webView = nil
    }

    // MARK: the scheme: this one document, to this one view

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url, url == address, task.request.mainDocumentURL.map({ $0 == address }) ?? true,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
                  "Content-Type": "text/html; charset=utf-8",
                  "Content-Security-Policy": Self.policy + "; sandbox allow-scripts allow-popups",
                  "Cache-Control": "no-store",
                  "X-Content-Type-Options": "nosniff",
                  "X-DNS-Prefetch-Control": "off",
              ])
        else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        task.didReceive(response)
        task.didReceive(document)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}

    // MARK: going nowhere

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, !action.shouldPerformDownload else { return decisionHandler(.cancel) }
        let own = url.absoluteString.split(separator: "#", maxSplits: 1).first.map(String.init) == address.absoluteString
        if let frame = action.targetFrame {
            if frame.isMainFrame, own { return decisionHandler(.allow) }
            if !frame.isMainFrame, url.scheme == "about" { return decisionHandler(.allow) }
        }
        decisionHandler(.cancel)
        // A link, clicked: never a script's own going (WebKit's user gesture), one tab a click.
        guard action.navigationType == .linkActivated, Self.userInitiated(action),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.user == nil, url.password == nil, Date().timeIntervalSince(openedAt) > 1 else { return }
        openedAt = Date()
        openLink?(url)
    }

    private static func userInitiated(_ action: WKNavigationAction) -> Bool {
        let selector = NSSelectorFromString("_isUserInitiated")
        guard action.responds(to: selector) else { return false }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(action.method(for: selector), to: Getter.self)(action, selector)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(response.canShowMIMEType ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let y = scrollBack { webView.evaluateJavaScript("window.scrollTo(0, \(y))", completionHandler: nil) }
        scrollBack = nil
        finished?()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finished?() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finished?() }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.deny)
    }
}

// MARK: - The tab's page

/// The views of artifact tabs, kept while you are on another tab so a small app keeps its state.
@MainActor
private enum AlborArtifactViews {
    struct Place: Hashable { let window: UUID; let item: UUID; let key: AlborArtifactKey }
    private static var kept: [Place: AlborArtifactPage] = [:]

    static func page(_ place: Place, _ browserManager: BrowserManager, _ window: BrowserWindowState) -> AlborArtifactPage {
        if let page = kept[place] { return page }
        let page = AlborArtifactPage(place.key)
        page.openLink = { [weak browserManager, weak window] url in
            guard let browserManager, let window else { return }
            _ = browserManager.tabs.open(url: url, in: window, placement: .newTab)
        }
        kept[place] = page
        return page
    }

    /// Closed tabs and windows, and tabs gone on to another address, give their view up.
    static func prune(_ browserManager: BrowserManager) {
        for (place, page) in kept {
            let tabs = browserManager.tabs
            let item = tabs.item(place.item)
            let url = tabs.session(for: place.item)?.url ?? item?.url
            guard browserManager.windowRegistry?.windows[place.window] == nil || item == nil
                    || AlborArtifactTab.key(url) != place.key else { continue }
            // Gone on to a website: the name was the artifact's.
            if item != nil, !AlborArtifactTab.isArtifact(url) { tabs.rename(place.item, nil) }
            page.close()
            kept[place] = nil
        }
    }

    static func hidden(_ place: Place, _ browserManager: BrowserManager) {
        kept[place]?.webView?.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        DispatchQueue.main.async { prune(browserManager) }
    }
}

/// An artifact tab's content, over its blank page.
struct AlborArtifactTabPage: View {
    let itemID: UUID
    let url: URL
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    var body: some View {
        let store = AlborArtifacts.shared
        _ = store.changes
        return Group {
            if let key = AlborArtifactTab.key(url), let latest = store.latest(key) {
                let place = AlborArtifactViews.Place(window: windowState.id, item: itemID, key: key)
                AlborArtifactHost(page: AlborArtifactViews.page(place, browserManager, windowState), version: latest.n)
                    .id(place)
                    .onAppear {
                        // A tab brought back after a restart, or by Back: the artifact's name again.
                        browserManager.tabs.rename(itemID, latest.title)
                        AlborArtifactViews.prune(browserManager)
                    }
                    .onDisappear { AlborArtifactViews.hidden(place, browserManager) }
            } else {
                VStack(spacing: 6) {
                    Text("This artifact isn't here any more").font(.system(size: 15, weight: .semibold))
                    Text("Its chat was deleted or rewound.").font(.system(size: 13)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: NookDesign.Surface.alborSurface))
            }
        }
    }
}

private struct AlborArtifactHost: NSViewRepresentable {
    let page: AlborArtifactPage
    let version: Int

    func makeNSView(context: Context) -> NSView {
        let box = NSView()
        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor.white.cgColor
        return box
    }

    func updateNSView(_ box: NSView, context: Context) {
        page.show(version, frame: box.bounds) { [weak box] view in
            guard let box, view.superview !== box else { return }
            view.frame = box.bounds
            view.autoresizingMask = [.width, .height]
            view.setAllMediaPlaybackSuspended(false, completionHandler: nil)
            box.addSubview(view)
            DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        }
    }
}

// MARK: - Pictures

/// The picture on a version's card: the page drawn once, off screen, by a view like the tab's, then
/// let go. One at a time (Yab's ArtifactStills, Apache-2.0).
@MainActor
final class AlborArtifactStills {
    static let shared = AlborArtifactStills()
    private static let size = NSSize(width: 664, height: 400)
    private var queue: [(key: AlborArtifactKey, version: Int)] = []
    private var busy: AlborArtifactPage?
    private var room: NSWindow?

    func take(_ key: AlborArtifactKey, version: Int) {
        queue.append((key, version))
        next()
    }

    private func next() {
        guard busy == nil, !queue.isEmpty else { return }
        let job = queue.removeFirst()
        let page = AlborArtifactPage(job.key)
        busy = page
        let window = room ?? makeRoom()
        var shooting = false
        func shoot() {
            guard busy === page, !shooting else { return }
            shooting = true
            guard let view = page.webView else { return end(page) }
            let config = WKSnapshotConfiguration()
            config.rect = NSRect(origin: .zero, size: Self.size)
            config.afterScreenUpdates = true
            view.takeSnapshot(with: config) { image, _ in
                MainActor.assumeIsolated {
                    let store = AlborArtifacts.shared
                    if self.busy === page, store.meta(job.key) != nil,
                       let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil),
                       let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]),
                       (try? png.write(to: store.picture(job.key, job.version), options: .atomic)) != nil {
                        store.pictured()
                    }
                    self.end(page)
                }
            }
        }
        // A moment after it loads, for its first drawing and motion.
        page.finished = { DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { MainActor.assumeIsolated { shoot() } } }
        page.show(job.version, frame: NSRect(origin: .zero, size: Self.size)) { view in
            // Off every screen it still has to count as seen, or its page never paints.
            let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
            if view.responds(to: occlusion) {
                typealias Set = @convention(c) (AnyObject, Selector, Bool) -> Void
                unsafeBitCast(view.method(for: occlusion), to: Set.self)(view, occlusion, false)
            }
            window.contentView?.addSubview(view)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { MainActor.assumeIsolated { shoot() } }
        // A page that hangs its own process never answers: the next one still gets its turn.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { MainActor.assumeIsolated { self.end(page) } }
    }

    private func end(_ page: AlborArtifactPage) {
        guard busy === page else { return }
        page.finished = nil
        page.close()
        busy = nil
        next()
    }

    private func makeRoom() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -24000, y: -24000), size: Self.size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isExcludedFromWindowsMenu = true
        window.collectionBehavior = [.transient, .ignoresCycle, .stationary]
        window.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.orderBack(nil)
        room = window
        return window
    }
}
