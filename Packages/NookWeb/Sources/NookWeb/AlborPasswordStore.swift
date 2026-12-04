// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPasswordStore.swift
//  Albor
//
//  Saved sign-ins, kept in the macOS login keychain as internet passwords, one per site and
//  account, marked as Albor's (comment "Albor") so the list shows only ours. Listing reads
//  attributes only; a password itself is read when it is filled, copied or shown.
//

import Foundation
import NookSettings
import Security

public struct AlborLogin: Identifiable, Hashable, Sendable {
    public let host: String
    public let account: String
    public let modified: Date?
    public var id: String { host + "\u{1F}" + account }
}

public enum AlborPasswordStore {
    static let marker = "Albor"

    /// The site a login belongs to: the host without "www.", lower-cased.
    public static func site(_ host: String) -> String {
        let h = host.lowercased()
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }

    private static func base(host: String? = nil, account: String? = nil) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassInternetPassword,
                                kSecAttrComment as String: marker]
        if let host { q[kSecAttrServer as String] = site(host) }
        if let account { q[kSecAttrAccount as String] = account }
        return q
    }

    /// Every saved login (no passwords), newest first.
    public static func all() -> [AlborLogin] {
        guard !AlborKeychainGate.isHeld else { return [] }   // Albor: not over the intro
        var q = base()
        q[kSecMatchLimit as String] = kSecMatchLimitAll
        q[kSecReturnAttributes as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &found) == errSecSuccess,
              let items = found as? [[String: Any]] else { return [] }
        return items.compactMap { item in
            guard let host = item[kSecAttrServer as String] as? String,
                  let account = item[kSecAttrAccount as String] as? String else { return nil }
            return AlborLogin(host: host, account: account, modified: item[kSecAttrModificationDate as String] as? Date)
        }
        .sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
    }

    /// The logins for a site.
    public static func logins(for host: String) -> [AlborLogin] {
        let s = site(host)
        return all().filter { $0.host == s }
    }

    public static func password(for login: AlborLogin) -> String? {
        guard !AlborKeychainGate.isHeld else { return nil }   // Albor: not over the intro
        var q = base(host: login.host, account: login.account)
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        q[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public enum SaveResult { case saved, updated, unchanged, failed }

    /// Saves or updates a login.
    @discardableResult
    public static func save(host: String, account: String, password: String) -> SaveResult {
        let login = AlborLogin(host: site(host), account: account, modified: nil)
        let data = Data(password.utf8)
        if let existing = Self.password(for: login) {
            if existing == password { return .unchanged }
            let status = SecItemUpdate(base(host: host, account: account) as CFDictionary,
                                       [kSecValueData as String: data] as CFDictionary)
            return status == errSecSuccess ? .updated : .failed
        }
        var item = base(host: host, account: account)
        item[kSecValueData as String] = data
        item[kSecAttrLabel as String] = site(host)
        item[kSecAttrDescription as String] = "Web form password (Albor)"
        item[kSecAttrProtocol as String] = kSecAttrProtocolHTTPS
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess ? .saved : .failed
    }

    /// Whether this account already has exactly this password.
    public static func isSaved(host: String, account: String, password: String) -> Bool {
        Self.password(for: AlborLogin(host: site(host), account: account, modified: nil)) == password
    }

    public static func hasAccount(host: String, account: String) -> Bool {
        logins(for: host).contains { $0.account == account }
    }

    @discardableResult
    public static func delete(_ login: AlborLogin) -> Bool {
        SecItemDelete(base(host: login.host, account: login.account) as CFDictionary) == errSecSuccess
    }
}
