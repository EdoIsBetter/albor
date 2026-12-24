// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSiteInfo.swift
//  Albor
//
//  The address field's lock and the panel it opens: how the page is connected, what the site may
//  use, and its settings on a second page. The panel is the toolbar panels' surface, as the ⌘D
//  card. In a private window camera and microphone choices are the window's own, in memory, and
//  nothing here writes to disk.
//
//  Spacing: 300 wide, 6 padding, rows 6 inside (text 12 from the edge), 32 tall (40 with a second
//  line), hover r10 (16 − 6). The lock: 24 pt hit area, r8 (field r12 − 4), the icon where it was.
//

import AppKit
import NookBlocker
import NookDesign
import NookSettings
import NookUI
import NookWeb
import SecurityInterface
import SwiftUI
import WebKit

/// How the page reached the Mac. Never a claim that a site is safe.
enum AlborConnection: String {
    case encrypted, mixed, unverified, plain, onThisMac

    var icon: AlborIconName {
        switch self {
        case .encrypted: .lock
        case .mixed, .unverified, .plain: .triangleAlert
        case .onThisMac: .globe
        }
    }

    var warns: Bool { self == .mixed || self == .unverified || self == .plain }

    var title: String {
        switch self {
        case .encrypted: "Connection is encrypted"
        case .mixed: "Parts of this page aren't encrypted"
        case .unverified: "This site's identity isn't confirmed"
        case .plain: "Connection isn't encrypted"
        case .onThisMac: "This page is on your Mac"
        }
    }

    var detail: String? {
        switch self {
        case .encrypted: "Others can't read what you send"
        case .plain: "Don't enter passwords or card details here"
        case .unverified: "You continued past a certificate warning"
        case .mixed, .onThisMac: nil
        }
    }

    @MainActor static func of(_ url: URL, in webView: WKWebView?) -> AlborConnection {
        let host = (url.host ?? "").lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if url.scheme?.lowercased() == "http" {
            let loopback = ["localhost", "127.0.0.1", "::1"].contains(host) || host.hasSuffix(".localhost")
            return loopback ? .onThisMac : .plain
        }
        // Only a committed page on this host has anything to say about its parts.
        if let webView, webView.backForwardList.currentItem != nil,
           webView.url?.scheme?.lowercased() == "https", webView.url?.host == url.host {
            // Only a device on the local network can be opened past a bad certificate (AuthenticationManager).
            if LocalNetworkHost.contains(host), let trust = webView.serverTrust {
                SecTrustSetNetworkFetchAllowed(trust, false)
                if !SecTrustEvaluateWithError(trust, nil) { return .unverified }
            }
            if !webView.hasOnlySecureContent { return .mixed }
        }
        return .encrypted
    }
}

/// Redraws its readers when the web view's connection or capture state changes.
@MainActor @Observable
final class AlborSiteWatch {
    private(set) var changes = 0
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    func watch(_ webView: WKWebView?) {
        observations = []
        changes += 1
        guard let webView else { return }
        let bump: @Sendable () -> Void = { [weak self] in Task { @MainActor in self?.changes += 1 } }
        observations = [
            webView.observe(\.hasOnlySecureContent) { _, _ in bump() },
            webView.observe(\.serverTrust) { _, _ in bump() },
            webView.observe(\.cameraCaptureState) { _, _ in bump() },
            webView.observe(\.microphoneCaptureState) { _, _ in bump() },
        ]
    }
}

// MARK: - What the panel knows and does

@MainActor
struct AlborSiteInfo {
    let browserManager: BrowserManager
    let windowState: BrowserWindowState
    let session: PageSession
    let settings: NookSettingsService
    let host: String

    init?(_ browserManager: BrowserManager, _ windowState: BrowserWindowState) {
        guard let session = Self.page(browserManager, windowState), let host = session.url.host,
              let settings = browserManager.nookSettings else { return nil }
        self.browserManager = browserManager
        self.windowState = windowState
        self.session = session
        self.settings = settings
        self.host = host
    }

    /// The http(s) page on screen. A failed or blocked load has no connection to describe.
    static func page(_ browserManager: BrowserManager, _ windowState: BrowserWindowState) -> PageSession? {
        page(browserManager.tabs.selectedSession(in: windowState))
    }

    static func page(_ session: PageSession?) -> PageSession? {
        guard let session,
              session.loadError == nil, session.blockedURL == nil,
              ["http", "https"].contains(session.url.scheme?.lowercased() ?? ""), session.url.host != nil,
              !AlborNewTab.isNewTab(session.url) else { return nil }
        return session
    }

    static func webView(of session: PageSession, _ browserManager: BrowserManager, _ windowState: BrowserWindowState) -> WKWebView? {
        browserManager.webViewCoordinator?.getWebView(for: session.itemID, in: windowState.id) ?? session.webView
    }

    var webView: WKWebView? { Self.webView(of: session, browserManager, windowState) }
    var isPrivate: Bool { session.isPrivate }
    var title: String { host.hasPrefix("www.") ? String(host.dropFirst(4)) : host }
    var connection: AlborConnection { .of(session.url, in: webView) }

    // Certificate

    /// The committed page's certificate, nil on http and while another host is still loading.
    var certificateTrust: SecTrust? {
        guard let webView, webView.url?.scheme?.lowercased() == "https",
              session.url.scheme?.lowercased() == "https", webView.url?.host == host else { return nil }
        return webView.serverTrust
    }

    /// macOS's own certificate window, as a sheet (from Yab's SiteControls).
    func showCertificate() {
        guard let trust = certificateTrust, let window = windowState.window ?? webView?.window,
              window.attachedSheet == nil else { return }
        SFCertificatePanel.shared().beginSheet(
            for: window, modalDelegate: nil, didEnd: nil, contextInfo: nil, trust: trust, showGroup: true
        )
    }

    // Camera and microphone

    /// A Block saved by a normal window holds in private ones too, and can't be changed there.
    func isLocked(_ permission: SitePermission) -> Bool {
        isPrivate && settings.permission(permission, for: host) == .block
    }

    func policy(_ permission: SitePermission) -> SitePermissionPolicy {
        if !isPrivate { return settings.permission(permission, for: host) }
        return isLocked(permission) ? .block : windowState.privateSiteChoices.permission(permission, for: host)
    }

    func inUse(_ permission: SitePermission) -> Bool {
        guard let webView else { return false }
        return (permission == .camera ? webView.cameraCaptureState : webView.microphoneCaptureState) != .none
    }

    func shows(_ permission: SitePermission) -> Bool { inUse(permission) || policy(permission) != .ask }

    func set(_ permission: SitePermission, to policy: SitePermissionPolicy) {
        if isPrivate {
            windowState.privateSiteChoices.setPermission(permission, to: policy, for: host)
        } else {
            settings.setPermission(permission, to: policy, for: host)
        }
        guard policy == .block else { return }
        var views = browserManager.webViewCoordinator?.getAllWebViews(for: session.itemID) ?? []
        if let primary = session.webView, !views.contains(where: { $0 === primary }) { views.append(primary) }
        for view in views {
            if permission == .camera {
                view.setCameraCaptureState(.none, completionHandler: nil)
            } else {
                view.setMicrophoneCaptureState(.none, completionHandler: nil)
            }
        }
    }

    // Ads and trackers

    private var adException: String? { AllowlistRule.covering(host, in: settings.adBlockerWhitelist) }
    var blocksAds: Bool { adException == nil }
    /// The exception is a parent domain's, so this site's switch can't undo it.
    var parentRule: String? { adException.flatMap { $0 == host.lowercased() ? nil : $0 } }

    /// The blocker keeps exceptions on disk, so a private window only reads them. It reloads the page itself.
    func setBlocksAds(_ on: Bool) {
        guard !isPrivate else { return }
        browserManager.contentBlockerManager.allowDomain(adException ?? host.lowercased(), allowed: !on)
    }

    // Videos

    var autoplay: SiteAutoplay { settings.autoplay(for: host) }
    /// Auto-Play is read when a page loads.
    var needsReload: Bool { !isPrivate && session.appliedAutoplay.map { $0 != autoplay } == true }
    /// Feeds never move to the sidebar on their own, whatever is chosen.
    var sidebarVideoAllowed: Bool {
        URL(string: "https://\(host)").map(SidebarPiPController.allowsAutomatic) ?? true
    }
    var keepsVideo: Bool { sidebarVideoAllowed && settings.autoPictureInPicture(for: host) }

    // Fingerprinting

    /// Nil where the protection doesn't apply.
    var fingerprinting: Bool? {
        session.enhancedFingerprintingProtectionApplies ? session.usesEnhancedFingerprintingProtection : nil
    }

    func toggleFingerprinting() {
        if session.usesEnhancedFingerprintingProtection {
            session.reloadWithoutEnhancedFingerprintingProtection()
        } else {
            session.reloadWithEnhancedFingerprintingProtection()
        }
    }

    // Zoom (private windows' levels stay in memory: ZoomManager)

    var zoomPercent: Int {
        _ = browserManager.zoomManager.currentZoomLevel   // redraws when the zoom changes
        return Int(((webView?.pageZoom ?? 1) * 100).rounded())
    }

    func zoomIn() { if let webView { browserManager.zoomManager.zoomIn(for: webView) } }
    func zoomOut() { if let webView { browserManager.zoomManager.zoomOut(for: webView) } }

    // Reset

    private var hasZoom: Bool { zoomPercent != Int((AlborPrefs.defaultPageZoom * 100).rounded()) }
    private var hasOwnAdException: Bool { settings.adBlockerWhitelist.contains { $0.lowercased() == host.lowercased() } }

    var canReset: Bool {
        policy(.camera) != .ask || policy(.microphone) != .ask || autoplay != .allowAll
            || settings.sitePermissions[SitePermissionRecord.key(for: host)]?.autoPictureInPicture != nil
            || hasOwnAdException || hasZoom
    }

    /// This site back to the defaults. Cookies and site data stay.
    func reset() {
        guard !isPrivate else { return }
        set(.camera, to: .ask)
        set(.microphone, to: .ask)
        settings.setAutoplay(.allowAll, for: host)
        settings.setAutoPictureInPicture(settings.autoPictureInPicture, for: host)   // stored only while it differs
        if hasOwnAdException { browserManager.contentBlockerManager.allowDomain(host, allowed: false) }
        if hasZoom, let webView { browserManager.zoomManager.resetZoom(for: webView) }
    }

    /// Fetches the page afresh, without its saved copies. Cookies and sign-ins stay.
    func clearSavedCopies() {
        guard let webView else { return }
        let store = webView.configuration.websiteDataStore
        Task {
            await CacheManager.clearSavedCopies(host: host, in: store)
            webView.reloadFromOrigin()
        }
    }

    // Opening and closing

    static func open(_ browserManager: BrowserManager, _ windowState: BrowserWindowState, all: Bool = false) {
        guard let info = AlborSiteInfo(browserManager, windowState) else { return }
        let ui = AlborWindowUI.of(windowState.id)
        // One toolbar panel at a time.
        windowState.isExtensionLibraryVisible = false
        ui.bookmarkCardID = nil
        ui.siteInfoAll = all
        ui.siteInfoHost = info.host
    }

    static func close(_ windowState: BrowserWindowState) {
        withAnimation(.interpolatingSpring(Spring(response: 0.25, dampingRatio: 1))) {
            AlborWindowUI.of(windowState.id).siteInfoHost = nil
        }
    }

    static func toggle(_ browserManager: BrowserManager, _ windowState: BrowserWindowState) {
        if AlborWindowUI.of(windowState.id).siteInfoHost != nil {
            close(windowState)
        } else {
            open(browserManager, windowState)
        }
    }

    #if DEBUG
    /// `lock-dump`: what the panel is showing.
    static func dump(_ browserManager: BrowserManager, _ windowState: BrowserWindowState) -> String {
        guard let info = AlborSiteInfo(browserManager, windowState) else { return "no web page\n" }
        let ui = AlborWindowUI.of(windowState.id)
        let page = ui.siteInfoHost == nil ? "closed" : ui.siteInfoAll ? "all" : "first"
        var lines = ["host=\(info.host)", "connection=\(info.connection.rawValue)", "private=\(info.isPrivate)", "panel=\(page)",
                     "capture camera=\(info.webView?.cameraCaptureState.rawValue ?? -1) microphone=\(info.webView?.microphoneCaptureState.rawValue ?? -1)"]
        func permission(_ p: SitePermission) -> String {
            "row \(p.rawValue)=\(info.policy(p).rawValue) using=\(info.inUse(p)) locked=\(info.isLocked(p))"
        }
        let ads = "row ads=\(info.blocksAds) disabled=\(info.isPrivate || info.parentRule != nil) rule=\(info.parentRule ?? "-")"
        if ui.siteInfoHost != nil, ui.siteInfoAll {
            lines += [permission(.camera), permission(.microphone)]
            if !info.isPrivate {
                lines += ["row autoplay=\(info.autoplay.rawValue)",
                          "row sidebarVideo=\(info.keepsVideo) disabled=\(!info.sidebarVideoAllowed)"]
            }
            if let on = info.fingerprinting { lines.append("row fingerprinting=\(on)") }
            lines += ["row zoom=\(info.zoomPercent)%", "row location", "row notifications", "row savedCopies"]
            if !info.isPrivate { lines.append("row reset enabled=\(info.canReset)") }
        } else {
            let leaf = info.certificateTrust.flatMap { (SecTrustCopyCertificateChain($0) as? [SecCertificate])?.first }
            lines.append("row connection certificate=\(leaf.flatMap { SecCertificateCopySubjectSummary($0) as String? } ?? "-")")
            lines += [SitePermission.camera, .microphone].filter(info.shows).map(permission)
            lines += [ads, "row clearData", "row allSettings"]
        }
        if info.needsReload { lines.append("row reloadToApply") }
        return lines.joined(separator: "\n") + "\n"
    }
    #endif
}

// MARK: - The lock

struct AlborSiteLockAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>?
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

/// The address field's lock: a button over the icon, which keeps its place.
struct AlborSiteLockButton: View {
    let session: PageSession

    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var watch = AlborSiteWatch()
    @State private var hovering = false

    var body: some View {
        let webView = AlborSiteInfo.webView(of: session, browserManager, windowState)
        let _ = watch.changes
        let connection = AlborConnection.of(session.url, in: webView)
        let shape = NookDesign.Radius.shape(TopBarMetrics.buttonRadius - 4)
        Button {
            AlborSiteInfo.toggle(browserManager, windowState)
        } label: {
            HStack(spacing: NookDesign.Spacing.xs) {
                AlborIcon(connection.icon, size: 14)
                    .foregroundStyle(connection.warns ? AnyShapeStyle(caution) : AnyShapeStyle(.secondary))
                    .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                if connection == .plain {
                    Text("Not secure").font(NookDesign.Font.body).foregroundStyle(caution).fixedSize()
                }
            }
            // 24 pt to hit, without moving anything.
            .padding(NookDesign.Spacing.xs)
            .background(shape.fill(hovering ? NookDesign.Surface.fill : .clear))
            .contentShape(shape)
            .padding(-NookDesign.Spacing.xs)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .pointerStyle(.default)
        .alborHelp("Site information")
        .accessibilityLabel("Site information. \(connection.title)")
        .anchorPreference(key: AlborSiteLockAnchorKey.self, value: .bounds) { $0 }
        .onChange(of: webView.map(ObjectIdentifier.init), initial: true) { _, _ in watch.watch(webView) }
    }

    private var caution: Color { NookDesign.Surface.readable(NookDesign.Surface.caution) }
}

// MARK: - Panel

/// The lock's panel in the window: as the ⌘D card, glass, notched at the lock, growing from it.
struct AlborSiteInfoOverlay: View {
    let anchor: Anchor<CGRect>?

    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var appeared = false

    private var ui: AlborWindowUI { AlborWindowUI.of(windowState.id) }

    var body: some View {
        GeometryReader { proxy in
            if let open = ui.siteInfoHost, let anchor,
               let info = AlborSiteInfo(browserManager, windowState), info.host == open {
                let lock = proxy[anchor]
                let width = AlborPanelMetrics.width
                let x = min(max(AlborPanelMetrics.gap, lock.midX - width / 2), max(AlborPanelMetrics.gap, proxy.size.width - width - AlborPanelMetrics.gap))
                ZStack(alignment: .topLeading) {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { close() }

                    AlborSiteInfoPanel(info: info, onClose: close)
                        .alborPanelSurface(notchX: lock.midX - x)
                        .fixedSize()
                        .scaleEffect(appeared ? 1 : 0.88, anchor: UnitPoint(x: (lock.midX - x) / width, y: 0))
                        .opacity(appeared ? 1 : 0)
                        .onAppear {
                            withAnimation(NookDesign.Motion.panel) { appeared = true }
                        }
                        .onDisappear { appeared = false }
                        .offset(x: x, y: lock.maxY + AlborPanelMetrics.gap)

                    // Escape, even while the page has the keyboard.
                    Button("Close", action: close)
                        .keyboardShortcut(.cancelAction)
                        .opacity(0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .transition(.opacity)
                .onExitCommand { close() }
            }
        }
        .ignoresSafeArea()
        .onChange(of: windowState.selectedItemID) { _, _ in close() }
        .onChange(of: AlborSiteInfo.page(browserManager, windowState)?.url.host) { _, host in
            if ui.siteInfoHost != nil, ui.siteInfoHost != host { close() }
        }
        // The other toolbar panels close this one, and each other.
        .onChange(of: ui.bookmarkCardID) { _, id in
            guard id != nil else { return }
            ui.siteInfoHost = nil
            windowState.isExtensionLibraryVisible = false
        }
        .onChange(of: windowState.isExtensionLibraryVisible) { _, shown in
            guard shown else { return }
            ui.siteInfoHost = nil
            ui.bookmarkCardID = nil
        }
    }

    private func close() {
        guard ui.siteInfoHost != nil else { return }
        AlborSiteInfo.close(windowState)
    }
}

private struct AlborSiteInfoPanel: View {
    let info: AlborSiteInfo
    let onClose: () -> Void

    @State private var watch = AlborSiteWatch()
    @State private var confirmClear = false
    /// The domain the clear removes, resolved when the panel opens.
    @State private var dataDomain: String?

    private var ui: AlborWindowUI { AlborWindowUI.of(info.windowState.id) }

    var body: some View {
        let _ = watch.changes
        VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
            if ui.siteInfoAll { allSettings } else { firstPage }
        }
        .padding(NookDesign.Spacing.sm)
        .frame(width: AlborPanelMetrics.width)
        .onChange(of: info.webView.map(ObjectIdentifier.init), initial: true) { _, _ in watch.watch(info.webView) }
        .task {
            guard let store = info.webView?.configuration.websiteDataStore else { return }
            dataDomain = await CacheManager.siteDataDomain(host: info.host, in: store)
        }
        .alert("Clear data for \(dataDomain ?? info.host)?", isPresented: $confirmClear) {
            Button("Clear", role: .destructive) { clearData() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You'll be signed out of \(dataDomain ?? info.host) and its subdomains.")
        }
    }

    // MARK: Pages

    @ViewBuilder private var firstPage: some View {
        Text(info.title)
            .font(NookDesign.Font.title)
            .lineLimit(1)
            .truncationMode(.head)
            .padding(.horizontal, NookDesign.Spacing.sm)
            .frame(height: NookDesign.Size.row)

        let connection = info.connection
        let iconColor = connection.warns ? NookDesign.Surface.readable(NookDesign.Surface.caution) : nil
        if info.certificateTrust != nil {
            SiteButtonRow(action: { onClose(); info.showCertificate() }) {
                SiteRow(icon: connection.icon, title: connection.title, subtitle: connection.detail,
                        iconColor: iconColor, padded: false)
            }
            .alborHelp("Show certificate")
            .accessibilityHint("Shows the certificate")
        } else {
            SiteRow(icon: connection.icon, title: connection.title, subtitle: connection.detail, iconColor: iconColor)
        }
        hairline

        if info.shows(.camera) { captureRow(.camera) }
        if info.shows(.microphone) { captureRow(.microphone) }

        Toggle(isOn: Binding(get: { info.blocksAds }, set: info.setBlocksAds)) {
            SiteRow(icon: .shield, title: "Block ads and trackers", subtitle: adNote, padded: false)
        }
        .toggleStyle(AlborSettingsToggleStyle())
        .disabled(info.isPrivate || info.parentRule != nil)
        .padding(.horizontal, NookDesign.Spacing.sm)

        reloadRow
        hairline

        SiteButtonRow(action: { confirmClear = true }) {
            SiteRow(icon: .trash, title: "Clear cookies and site data",
                    iconColor: NookDesign.Surface.readable(NookDesign.Surface.bad), padded: false)
        }
        SiteButtonRow(action: { ui.siteInfoAll = true }) {
            SiteRow(icon: .gear, title: "All settings for this site", padded: false) {
                AlborIcon(.forward, size: 12).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var allSettings: some View {
        SiteButtonRow(action: { ui.siteInfoAll = false }) {
            HStack(spacing: NookDesign.Spacing.md) {
                AlborIcon(.back, size: 14).frame(width: NookDesign.Size.favicon)
                Text("All settings for this site").font(NookDesign.Font.title).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(minHeight: NookDesign.Size.row)
        }
        .accessibilityLabel("Back")

        captureRow(.camera)
        captureRow(.microphone)

        if !info.isPrivate {
            SiteRow(icon: .play, title: "Videos that start by themselves") {
                AlborSettingsPopup("Videos that start by themselves",
                                   [(SiteAutoplay.allowAll, "Allow"), (.stopMediaWithSound, "Stop with sound"), (.never, "Never")],
                                   selection: Binding(get: { info.autoplay },
                                                      set: { info.settings.setAutoplay($0, for: info.host) }))
            }
            Toggle(isOn: Binding(get: { info.keepsVideo },
                                 set: { info.settings.setAutoPictureInPicture($0, for: info.host) })) {
                SiteRow(icon: .pip, title: "Keep videos playing in the sidebar", padded: false)
            }
            .toggleStyle(AlborSettingsToggleStyle())
            .disabled(!info.sidebarVideoAllowed)
            .padding(.horizontal, NookDesign.Spacing.sm)
        }

        if let enhanced = info.fingerprinting {
            Toggle(isOn: Binding(get: { enhanced }, set: { _ in info.toggleFingerprinting() })) {
                SiteRow(icon: .hand, title: "Fingerprinting protection",
                        subtitle: enhanced ? "Enhanced" : "Standard until you leave this site", padded: false)
            }
            .toggleStyle(AlborSettingsToggleStyle())
            .padding(.horizontal, NookDesign.Spacing.sm)
        }

        SiteRow(icon: .zoomIn, title: "Zoom") {
            HStack(spacing: NookDesign.Spacing.xs) {
                zoomButton("Zoom out", .minus, action: info.zoomOut)
                Text("\(info.zoomPercent)%")
                    .font(NookDesign.Font.bodyRegular)
                    .monospacedDigit()
                    .frame(width: 40)
                zoomButton("Zoom in", .plus, action: info.zoomIn)
            }
        }

        reloadRow
        hairline

        systemRow(.globe, "Location", pane: "Privacy_LocationServices")
        systemRow(.bell, "Notifications", pane: "Notifications")

        SiteButtonRow(action: { info.clearSavedCopies(); onClose() }) {
            SiteRow(icon: .reload, title: "Clear saved copies of this site", subtitle: "Reloads the page. You stay signed in.", padded: false)
        }

        if !info.isPrivate {
            SiteButtonRow(action: info.reset) {
                SiteRow(icon: .rotateCcw, title: "Reset this site's settings", padded: false)
            }
            .disabled(!info.canReset)
        }
    }

    // MARK: Rows

    private var hairline: some View {
        Rectangle().fill(NookDesign.Surface.hairline).frame(height: 1)
            .padding(.horizontal, NookDesign.Spacing.sm)
            .padding(.vertical, NookDesign.Spacing.xs)
    }

    private var adNote: String? {
        if info.isPrivate { return "Set in normal windows" }
        return info.parentRule.map { "Allowed by a rule for \($0) in Settings \u{203A} Privacy." }
    }

    private func captureRow(_ permission: SitePermission) -> some View {
        let name = permission == .camera ? "Camera" : "Microphone"
        let locked = info.isLocked(permission)
        let using = info.inUse(permission)
        return SiteRow(icon: permission == .camera ? .camera : .mic, title: name,
                       subtitle: locked ? "Set in normal windows" : using ? "Using now" : nil) {
            AlborSettingsPopup(name, SitePermissionPolicy.allCases.map { ($0, $0.label) },
                               selection: Binding(get: { info.policy(permission) },
                                                  set: { info.set(permission, to: $0) }))
                .disabled(locked)
        }
    }

    @ViewBuilder private var reloadRow: some View {
        if info.needsReload {
            SiteRow(icon: .reload, title: "Reload to apply") {
                Button("Reload") { info.session.refresh() }
                    .buttonStyle(AlborSettingsButtonStyle())
            }
        }
    }

    private func zoomButton(_ name: String, _ icon: AlborIconName, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label { Text(name) } icon: { AlborIcon(icon, size: 14) } }
            .labelStyle(.iconOnly)
            .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.iconButton, radius: TopBarMetrics.fieldButtonRadius))
    }

    /// Location and notifications are set for the whole app, in System Settings.
    private func systemRow(_ icon: AlborIconName, _ title: String, pane: String) -> some View {
        SiteButtonRow(action: {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
                NSWorkspace.shared.open(url)
            }
            onClose()
        }) {
            SiteRow(icon: icon, title: title, subtitle: "Set for all of Albor", padded: false) {
                AlborIcon(.arrowUpRight, size: 12).foregroundStyle(.secondary)
            }
        }
    }

    private func clearData() {
        guard let webView = info.webView else { return }
        let store = webView.configuration.websiteDataStore
        let host = info.host
        Task {
            await CacheManager.clearSiteData(host: host, in: store)
            webView.reload()
        }
    }
}

/// Icon, name, a second line, and a control at the right. `padded` is off inside a button or switch,
/// which pads itself.
private struct SiteRow<Trailing: View>: View {
    let icon: AlborIconName
    let title: String
    var subtitle: String? = nil
    var iconColor: Color? = nil
    var padded = true
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            AlborIcon(icon, size: 14)
                .foregroundStyle(iconColor.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.primary))
                .frame(width: NookDesign.Size.favicon)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(NookDesign.Font.body)
                if let subtitle {
                    Text(subtitle).font(NookDesign.Font.caption).foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.horizontal, padded ? NookDesign.Spacing.sm : 0)
        .padding(.vertical, NookDesign.Spacing.xs)
        .frame(minHeight: subtitle == nil ? NookDesign.Size.row : NookDesign.Size.panelRow)
    }
}

extension SiteRow where Trailing == EmptyView {
    init(icon: AlborIconName, title: String, subtitle: String? = nil, iconColor: Color? = nil, padded: Bool = true) {
        self.init(icon: icon, title: title, subtitle: subtitle, iconColor: iconColor, padded: padded) { EmptyView() }
    }
}

/// A whole row that is a button, with a hover fill concentric in the panel.
private struct SiteButtonRow<Content: View>: View {
    let action: () -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        let shape = NookDesign.Radius.shape(AlborPanelMetrics.radius - NookDesign.Spacing.sm)
        Button(action: action) {
            content()
                .padding(.horizontal, NookDesign.Spacing.sm)
                .background(shape.fill(hovering && isEnabled ? NookDesign.Surface.fill : .clear))
                .contentShape(shape)
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
