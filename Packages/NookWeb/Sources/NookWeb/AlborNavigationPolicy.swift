// Licensed under GPL-3.0. See LICENSE.
import Foundation
import WebKit

@MainActor
public enum AlborNavigationPolicy {
    public static let httpsKey = "albor.httpsOnly"
    static var httpsOnly: Bool { UserDefaults.standard.bool(forKey: httpsKey) }
    // A site exception stays in this process only. No wildcard or subdomain matching.
    private static var allowed = Set<String>()
    /// Local loopback ports belonging to Albor's own listeners (e.g. DevMCPServer), which web
    /// pages must never reach silently.
    private static var reservedLocalPorts: Set<Int> = [47823]

    public static func registerReservedLocalPort(_ port: Int) {
        guard (1...65535).contains(port) else { return }
        reservedLocalPorts.insert(port)
    }

    public static func isReservedLocalPort(_ url: URL) -> Bool {
        guard let host = url.host, LocalNetworkHost.isLoopback(host),
              let port = url.port else { return false }
        return reservedLocalPorts.contains(port)
    }

    public static func strict(_ space: UUID) -> Bool {
        UserDefaults.standard.bool(forKey: "albor.strict." + space.uuidString)
    }

    public static func setStrict(_ value: Bool, for space: UUID) {
        guard strict(space) != value else { return }
        UserDefaults.standard.set(value, forKey: "albor.strict." + space.uuidString)
        AlborStrictReload.shared.changed(space: space)
    }

    static func needsHTTPS(_ url: URL) -> Bool { httpsOnly && asksBeforeHTTP(url) }

    /// A site out on the internet that nobody has said Continue to: Albor asks before it opens over HTTP.
    static func asksBeforeHTTP(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), !host.isEmpty else { return false }
        return !LocalNetworkHost.contains(host) && !allowed.contains(host)
    }

    static func isAllowed(_ url: URL) -> Bool { url.host.map { allowed.contains($0.lowercased()) } ?? false }

    static func allow(_ host: String) {
        allowed.insert(host.lowercased())
    }
}

extension PageSession {
    var protectionSpace: UUID? {
        controller?.spaceID(of: itemID) ?? inheritedProtectionSpace ?? detachedWindow?.spaceID
    }

    public var strictProtection: Bool {
        guard let id = protectionSpace else { return false }
        return AlborNavigationPolicy.strict(id)
    }

    /// Whether Albor's own page asks before this address opens over HTTP: "Secure sites only", or the
    /// usual warning. It stands in for WebKit's page (owner, 24 Dec 2026), which wears WebKit's looks.
    func asksBeforeHTTP(_ url: URL) -> Bool {
        (AlborNavigationPolicy.httpsOnly || controller?.settings.warnBeforeHTTP != false)
            && AlborNavigationPolicy.asksBeforeHTTP(url)
    }

    // Only keep the original safe-to-repeat GET. Never resend a form or credentials.
    func rememberUpgrade(_ request: URLRequest, direct: Bool = false) {
        pendingHTTP = nil
        requestedHTTP = false
        guard let url = request.url, request.httpMethod == "GET",
              url.user == nil, url.password == nil, request.httpBody == nil, request.httpBodyStream == nil,
              !isAgentPage, asksBeforeHTTP(url) else { return }
        if url.scheme == "http" {
            requestedHTTP = true
            pendingHTTP = url
        } else if direct, url.scheme == "https", url.query == nil, url.fragment == nil,
                  url.port == nil, url.path.isEmpty || url.path == "/" {
            // Bare addresses normalize to HTTPS before WebKit sees the request.
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            components?.scheme = "http"
            pendingHTTP = components?.url
        }
    }

    public var httpWarningHost: String? {
        guard !isAgentPage, let error = loadError, let original = pendingHTTP,
              let host = original.host, error.url.host?.lowercased() == host.lowercased(),
              error.kind != .offline, error.kind != .hostNotFound,
              // Never suggest a downgrade for a certificate failure on an HTTPS address.
              error.kind != .certificate || requestedHTTP,
              asksBeforeHTTP(original) else { return nil }
        return host
    }

    public func continueOverHTTP() {
        guard let host = httpWarningHost, let original = pendingHTTP else { return }
        AlborNavigationPolicy.allow(host)
        pendingHTTP = nil
        load(original)
    }
}
