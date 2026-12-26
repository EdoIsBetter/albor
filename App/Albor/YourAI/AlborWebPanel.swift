// Licensed under GPL-3.0. See LICENSE.
//
//  AlborWebPanel.swift
//  Albor
//
//  The website fallback for "Your AI": for people without the vendor CLIs or a paid plan, the AI
//  panel shows claude.ai, chatgpt.com, gemini.google.com or a site of their choosing in phone
//  layout. It uses the data store of the window's space, so the logins of normal tabs carry
//  over. Albor never types into the page on its own beyond putting a prompt in the message box,
//  and it never presses Send.
//

import AppKit
import NookWeb
import SwiftUI
import WebKit

// MARK: - Sites

enum AlborWebSite: Equatable {
    case claude, chatgpt, gemini, custom

    static let all: [AlborWebSite] = [.claude, .chatgpt, .gemini, .custom]
    static let customURLKey = "albor.yourAI.webCustomURL"

    var id: String {
        switch self {
        case .claude: "web.claude"
        case .chatgpt: "web.chatgpt"
        case .gemini: "web.gemini"
        case .custom: "web.custom"
        }
    }

    var name: String {
        switch self {
        case .claude: "Claude website"
        case .chatgpt: "ChatGPT website"
        case .gemini: "Gemini website"
        case .custom: "Other website"
        }
    }

    static func of(_ id: String) -> AlborWebSite? { all.first { $0.id == id } }

    var home: URL? {
        switch self {
        case .claude: URL(string: "https://claude.ai/new")
        case .chatgpt: URL(string: "https://chatgpt.com/")
        case .gemini: URL(string: "https://gemini.google.com/app")
        case .custom: Self.customURL
        }
    }

    /// The https address saved for "Other website…", or nil.
    static var customURL: URL? {
        guard var text = UserDefaults.standard.string(forKey: customURLKey)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), url.scheme?.lowercased() == "https", url.host?.contains(".") == true else { return nil }
        return url
    }

    /// An address that opens a new chat with `prompt` already in it, for sites that take one.
    /// ChatGPT (`/?q=`) and Claude (`/new?q=`) do; Gemini has no such address. Both fill the box
    /// and leave Send to the person, to my knowledge as of late 2026.
    func askURL(_ prompt: String) -> URL? {
        let base: String
        switch self {
        case .claude: base = "https://claude.ai/new"
        case .chatgpt: base = "https://chatgpt.com/"
        case .gemini, .custom: return nil
        }
        var parts = URLComponents(string: base)
        parts?.queryItems = [URLQueryItem(name: "q", value: prompt)]
        return parts?.url
    }

    /// Hosts that count as the site itself (a host matches itself and its subdomains).
    fileprivate var ownDomains: [String] {
        switch self {
        case .claude: ["claude.ai", "claude.com", "anthropic.com"]
        case .chatgpt: ["chatgpt.com", "openai.com"]
        case .gemini: ["gemini.google.com", "google.com"]
        case .custom: home?.host.map { [Self.registrable($0)] } ?? []
        }
    }

    fileprivate static func registrable(_ host: String) -> String {
        let parts = host.lowercased().split(separator: ".")
        return parts.count > 2 ? parts.suffix(2).joined(separator: ".") : host.lowercased()
    }

    fileprivate func owns(host: String) -> Bool {
        let host = host.lowercased()
        return ownDomains.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    fileprivate static func isSignInHost(_ host: String) -> Bool {
        let host = host.lowercased()
        let providers = ["accounts.google.com", "appleid.apple.com", "idmsa.apple.com", "login.live.com",
                         "login.microsoftonline.com", "auth.openai.com", "github.com"]
        if providers.contains(host) { return true }
        let first = host.split(separator: ".").first.map(String.init) ?? ""
        return ["login", "auth", "accounts", "sso", "signin", "id"].contains(first)
    }
}

// MARK: - Cache and sending

@MainActor
enum AlborWebPanels {
    private static var entries: [String: Entry] = [:]

    @MainActor
    final class Entry {
        let webView: WKWebView
        let delegate: Delegate
        weak var window: BrowserWindowState?
        weak var tabs: TabsController?
        let site: AlborWebSite
        init(webView: WKWebView, delegate: Delegate, window: BrowserWindowState, tabs: TabsController, site: AlborWebSite) {
            self.webView = webView
            self.delegate = delegate
            self.window = window
            self.tabs = tabs
            self.site = site
        }
    }

    /// Debug: what each panel's page is doing.
    static func describe() -> String {
        entries.map { "\($0.key) url=\($0.value.webView.url?.absoluteString ?? "-") loading=\($0.value.webView.isLoading) title=\($0.value.webView.title ?? "-") frame=\($0.value.webView.frame) window=\($0.value.webView.window != nil)" }.joined(separator: "\n")
    }

    /// Debug: a picture of each panel's page (the window snapshot can't draw web content).
    static func snapshot(to dir: String) {
        for (index, entry) in entries.values.enumerated() {
            entry.webView.takeSnapshot(with: nil) { image, _ in
                guard let tiff = image?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                      let png = rep.representation(using: .png, properties: [:]) else { return }
                try? png.write(to: URL(fileURLWithPath: dir + "/web-\(index).png"))
            }
        }
    }

    private static func key(_ window: UUID, _ panel: Int, _ site: AlborWebSite) -> String { "\(window)|\(panel)|\(site.id)" }

    /// The host view can outlive a closed window. Drop its pages even when
    /// nobody opens another website panel to trigger the fallback sweep.
    static func close(window id: UUID) {
        let closing = entries.filter { $0.value.window?.id == id }
        for (key, entry) in closing {
            entries.removeValue(forKey: key)
            entry.webView.stopLoading()
            entry.webView.removeFromSuperview()
        }
    }

    /// The live web view for this slot, made on first use.
    static func entry(window state: BrowserWindowState, tabs: TabsController, panel: Int, site: AlborWebSite) -> Entry {
        entries = entries.filter { $0.value.window != nil }
        let k = key(state.id, panel, site)
        if let existing = entries[k] { return existing }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore(for: state, tabs: tabs)
        config.preferences.isFraudulentWebsiteWarningEnabled = true
        config.upgradeKnownHostsToHTTPS = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1"
        webView.allowsBackForwardNavigationGestures = true
        webView.setValue(false, forKey: "drawsBackground")
        let delegate = Delegate(site: site)
        webView.navigationDelegate = delegate
        webView.uiDelegate = delegate
        let made = Entry(webView: webView, delegate: delegate, window: state, tabs: tabs, site: site)
        delegate.entry = made
        entries[k] = made
        if let home = site.home { webView.load(URLRequest(url: home)) }
        return made
    }

    /// The window's space data store, so sign-ins from normal tabs carry over; a private window
    /// uses its own throwaway store; `.default()` only if neither exists.
    private static func dataStore(for state: BrowserWindowState, tabs: TabsController) -> WKWebsiteDataStore {
        let profile = state.privateTree != nil ? state.ephemeralProfile : state.spaceID.flatMap { tabs.profile(forSpace: $0) }
        return profile?.dataStore ?? WKWebsiteDataStore.default()
    }

    /// Puts `prompt` in the site's message box (never sends it). Returns a note for the panel:
    /// nil when the prompt was loaded or filled in.
    static func send(_ prompt: String, window: UUID, panel: Int, site: AlborWebSite) async -> String? {
        let k = key(window, panel, site)
        // The panel may be on its way up (the person just picked the site in the menu).
        var waited = 0
        while entries[k] == nil, waited < 20 {
            try? await Task.sleep(for: .milliseconds(250))
            waited += 1
        }
        guard let entry = entries[k] else { return copy(prompt) }
        let web = entry.webView

        if prompt.count <= 1500, let url = site.askURL(prompt) {
            web.load(URLRequest(url: url))
            return nil
        }

        // Wait for the page (up to 15 s), then give the editor time to mount.
        var spins = 0
        while (web.isLoading || web.url == nil) && spins < 60 {
            try? await Task.sleep(for: .milliseconds(250))
            guard entries[k] === entry else { return nil }
            spins += 1
        }
        for _ in 0..<12 {
            guard entries[k] === entry else { return nil }
            let result = await fill(prompt, in: web)
            if result == "ok" { return nil }
            if result == "nochange" { break }
            try? await Task.sleep(for: .milliseconds(700))
        }
        guard entries[k] === entry else { return nil }
        return copy(prompt)
    }

    private static func copy(_ prompt: String) -> String {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(prompt, forType: .string)
        return "Copied — paste it into the message box"
    }

    private static let world = WKContentWorld.world(name: "AlborWebPanel")

    /// "ok", "none" (no prompt box yet) or "nochange" (found it, the insert did nothing).
    private static func fill(_ prompt: String, in web: WKWebView) async -> String {
        let result = try? await web.callAsyncJavaScript(fillScript, arguments: ["text": prompt], in: nil, contentWorld: world)
        return result as? String ?? "none"
    }

    private static let fillScript = """
    // Nook: put text in the page's message box. Never presses Enter or Send.
    const isBox = (el) => {
      if (!el || el.nodeType !== 1) return false;
      const tag = el.tagName;
      const editable = tag === 'TEXTAREA' || el.isContentEditable || el.getAttribute('role') === 'textbox';
      if (!editable) return false;
      if (el.disabled || el.readOnly) return false;
      if ((el.getAttribute('type') || '').toLowerCase() === 'search') return false;
      if ((el.getAttribute('role') || '').toLowerCase() === 'searchbox') return false;
      const label = [el.getAttribute('name'), el.getAttribute('aria-label'), el.getAttribute('placeholder'), el.getAttribute('id')]
        .filter(Boolean).join(' ').toLowerCase();
      if (label.includes('search')) return false;
      return true;
    };
    const visibleArea = (el) => {
      const r = el.getBoundingClientRect();
      const s = getComputedStyle(el);
      if (s.visibility === 'hidden' || s.display === 'none' || r.width < 4 || r.height < 4) return 0;
      return r.width * r.height;
    };
    const textOf = (el) => (el.tagName === 'TEXTAREA' ? el.value : (el.innerText || el.textContent || ''));
    let box = isBox(document.activeElement) ? document.activeElement : null;
    if (!box) {
      let best = 0;
      for (const el of document.querySelectorAll('textarea, [contenteditable=""], [contenteditable="true"], [role="textbox"]')) {
        if (!isBox(el)) continue;
        const area = visibleArea(el);
        if (area > best) { best = area; box = el; }
      }
    }
    if (!box) return 'none';
    const before = textOf(box);
    box.focus();
    document.execCommand('selectAll', false, null);
    document.execCommand('insertText', false, text);
    return textOf(box) !== before ? 'ok' : 'nochange';
    """

    // MARK: Delegate

    @MainActor
    final class Delegate: NSObject, WKNavigationDelegate, WKUIDelegate {
        let site: AlborWebSite
        weak var entry: Entry?
        init(site: AlborWebSite) { self.site = site }

        private func openInTab(_ url: URL) {
            guard let entry, let window = entry.window, let tabs = entry.tabs else { return }
            tabs.open(url: url, in: window, placement: .newTab)
        }

        private func staysInPanel(_ url: URL) -> Bool {
            guard let scheme = url.scheme?.lowercased() else { return false }
            if scheme == "about" || scheme == "blob" || scheme == "data" { return true }
            guard scheme == "https", let host = url.host else { return false }
            return site.owns(host: host) || AlborWebSite.isSignInHost(host)
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url else { return .cancel }
            if url.scheme?.lowercased() == "http" || url.scheme?.lowercased() == "https" {
                // Redirects, form posts and script navigation are part of signing in and
                // loading the site; only a click that leaves the site goes to a tab.
                if action.navigationType == .linkActivated, !staysInPanel(url) {
                    openInTab(url)
                    return .cancel
                }
                return .allow
            }
            return staysInPanel(url) ? .allow : .cancel
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url, url.scheme?.lowercased() == "https" { openInTab(url) }
            return nil
        }

        func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                     initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
            let panel = NSOpenPanel()
            panel.allowsMultipleSelection = parameters.allowsMultipleSelection
            panel.canChooseDirectories = parameters.allowsDirectories
            panel.canChooseFiles = true
            let response: NSApplication.ModalResponse
            if let window = webView.window {
                response = await panel.beginSheetModal(for: window)
            } else {
                response = panel.runModal()
            }
            return response == .OK ? panel.urls : nil
        }
    }
}

// MARK: - View

struct AlborWebPanelView: View {
    let site: AlborWebSite
    let window: UUID
    let panel: Int

    @Environment(BrowserWindowState.self) private var windowState
    @Environment(TabsController.self) private var tabs

    var body: some View {
        WebHost(entry: AlborWebPanels.entry(window: windowState, tabs: tabs, panel: panel, site: site))
            .accessibilityLabel("\(site.name)")
    }

    private struct WebHost: NSViewRepresentable {
        // The panel cache owns this entry only while the window is open.
        weak var entry: AlborWebPanels.Entry?

        func makeNSView(context: Context) -> NSView {
            let container = NSView()
            if let entry { attach(entry.webView, to: container) }
            return container
        }

        func updateNSView(_ container: NSView, context: Context) {
            guard let entry else { return }
            if entry.webView.superview !== container {
                container.subviews.forEach { $0.removeFromSuperview() }
                attach(entry.webView, to: container)
            }
        }

        private func attach(_ web: WKWebView, to container: NSView) {
            web.removeFromSuperview()
            web.frame = container.bounds
            web.autoresizingMask = [.width, .height]
            container.addSubview(web)
        }
    }
}
