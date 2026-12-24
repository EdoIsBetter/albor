// Licensed under GPL-3.0. See LICENSE.
//
//  SitePermission.swift
//  Nook
//
//  Created by Bain Gurley on 21/09/2026.
//

import Foundation

/// A capability a page can ask for and Nook can answer without prompting.
///
/// Only camera and microphone are here. WebKit routes those through
/// `requestMediaCapturePermissionFor`, so a stored answer can be applied. Geolocation and web
/// notifications have no per-origin delegate on macOS, so there is nothing to store an answer
/// for; those stay app-level and the menu says so rather than implying otherwise.
public enum SitePermission: String, Codable, CaseIterable, Sendable {
    case camera
    case microphone
}

/// What to do when a site asks. `.ask` means prompt, which is WebKit's own behaviour.
public enum SitePermissionPolicy: String, Codable, CaseIterable, Sendable {
    case ask
    case allow
    case block

    public var label: String {
        switch self {
        case .ask: return "Ask"
        case .allow: return "Allow"
        case .block: return "Block"
        }
    }
}

/// Safari's three Auto-Play choices for a site. `.allowAll` is what a site with no choice gets.
public enum SiteAutoplay: String, Codable, CaseIterable, Sendable {
    case allowAll
    case stopMediaWithSound
    case never

    public var label: String {
        switch self {
        case .allowAll: return "Allow All Auto-Play"
        case .stopMediaWithSound: return "Stop Media with Sound"
        case .never: return "Never Auto-Play"
        }
    }
}

/// One site's stored answers, keyed by host. Hosts are stored lowercased with `www.` dropped so
/// `www.example.com` and `example.com` share one decision.
public struct SitePermissionRecord: Codable, Equatable, Sendable {
    public var host: String
    public var policies: [SitePermission: SitePermissionPolicy]
    /// Only a new, exact-host choice can grant capture. Older shared allows require a fresh choice.
    public var captureGrants: [SitePermission: Set<String>]?
    /// Nil is `.allowAll`. An older build ignores this and the next field, and drops them on save.
    public var autoplay: SiteAutoplay?
    /// Whether leaving a tab moves its playing video to the sidebar. Nil follows Settings.
    public var autoPictureInPicture: Bool?

    public init(host: String, policies: [SitePermission: SitePermissionPolicy] = [:]) {
        self.host = host
        self.policies = policies
    }

    public var isEmpty: Bool { policies.isEmpty && (captureGrants?.isEmpty ?? true) && autoplay == nil && autoPictureInPicture == nil }

    /// The canonical key for a host, so one site has one record.
    public static func key(for host: String) -> String {
        let lower = host.lowercased()
        return lower.hasPrefix("www.") ? String(lower.dropFirst(4)) : lower
    }
}

extension Dictionary where Key == String, Value == SitePermissionRecord {
    public func autoplay(for host: String?) -> SiteAutoplay {
        host.flatMap { self[SitePermissionRecord.key(for: $0)]?.autoplay } ?? .allowAll
    }

    /// The site's own choice, else `fallback`, the switch in Settings.
    public func autoPictureInPicture(for host: String?, fallback: Bool) -> Bool {
        host.flatMap { self[SitePermissionRecord.key(for: $0)]?.autoPictureInPicture } ?? fallback
    }

    /// Changes one site's record, and drops it once it holds nothing so the store does not grow forever.
    public mutating func update(_ host: String, _ change: (inout SitePermissionRecord) -> Void) {
        let key = SitePermissionRecord.key(for: host)
        var record = self[key] ?? SitePermissionRecord(host: key)
        change(&record)
        self[key] = record.isEmpty ? nil : record
    }
}

/// Albor: a private window's camera and microphone choices, by exact host. In memory only: it has
/// no encoding, the window owns it, and it goes when the window closes.
public struct PrivateSiteChoices: Sendable {
    private var policies: [String: [SitePermission: SitePermissionPolicy]] = [:]

    public init() {}

    public func permission(_ permission: SitePermission, for host: String) -> SitePermissionPolicy {
        policies[host.lowercased()]?[permission] ?? .ask
    }

    public mutating func setPermission(_ permission: SitePermission, to policy: SitePermissionPolicy, for host: String) {
        policies[host.lowercased(), default: [:]][permission] = policy == .ask ? nil : policy
    }
}

/// What a page asking for the camera or microphone gets.
public enum SiteCaptureAnswer: Sendable {
    case deny, prompt, grant

    /// Only the top frame of an https page, asking for itself, is ever answered from a choice.
    /// `stored` reads the saved choices; `privateChoices` is the private window's own, else nil.
    public static func decide(_ needed: [SitePermission], host: String, scheme: String, port: Int,
                              mainFrame: Bool, page: URL?, isAgentPage: Bool, isPrivate: Bool,
                              stored: (SitePermission) -> SitePermissionPolicy,
                              privateChoices: PrivateSiteChoices?) -> SiteCaptureAnswer {
        guard !isAgentPage, mainFrame, !host.isEmpty, scheme == "https",
              let page, page.scheme?.lowercased() == scheme, page.host?.lowercased() == host.lowercased(),
              (page.port ?? 443) == (port == 0 ? 443 : port) else { return .deny }
        let saved = needed.map(stored)
        if saved.contains(.block) { return .deny }
        let own = isPrivate ? needed.map { privateChoices?.permission($0, for: host) ?? .ask } : []
        if own.contains(.block) { return .deny }
        // The saved key includes no port. Other HTTPS ports ask WebKit.
        guard (page.port ?? 443) == 443 else { return .prompt }
        // A private window goes by its own choices only: a saved Allow never grants there.
        let allows = isPrivate ? own : saved
        return allows.allSatisfy { $0 == .allow } ? .grant : .prompt
    }
}
