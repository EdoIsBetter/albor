// Licensed under GPL-3.0. See LICENSE.
//
//  AlborWebCryptoKey.swift
//  Albor
//
//  The master key WebKit wraps websites' stored WebCrypto keys with. WebKit's default keeps it in
//  the login Keychain ("Albor WebCrypto Master Key"), tied to the app's signature; Albor builds are
//  ad-hoc signed afresh each release, so macOS asked for the Mac's password after every update, even
//  over the first-run intro. The owner chose (2026-12-04) to keep it in Albor's own data folder
//  instead, readable only by this user (where the sites' stored data already lives).
//
//  First use copies WebKit's existing Keychain key (one last prompt, held back while the intro
//  plays), so keys sites stored before still open. With no Keychain key, a new one is made. If the
//  Keychain read is refused, nothing is saved, so the old key isn't replaced by mistake.
//

import Foundation
import NookSettings
import Security

public enum AlborWebCryptoKey {
    /// WebKit's own size for this key.
    static let length = 16
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cached: Data?

    static var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "Nook", isDirectory: true)
            .appendingPathComponent("WebCryptoMasterKey")
    }

    /// The key for WebKit, or nil for now (Keychain held back or refused): that page's
    /// key wrapping fails this once rather than a wrong key being made.
    public static func masterKey() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        if let cached { return cached }
        if let url = fileURL, let data = try? Data(contentsOf: url), data.count == length {
            cached = data
            return data
        }
        guard !AlborKeychainGate.isHeld else { return nil }
        switch keychainKey() {
        case .found(let key):
            save(key)
            return key
        case .none:
            var bytes = [UInt8](repeating: 0, count: length)
            guard SecRandomCopyBytes(kSecRandomDefault, length, &bytes) == errSecSuccess else { return nil }
            let key = Data(bytes)
            save(key)
            return key
        case .refused:
            return nil
        }
    }

    private enum Lookup { case found(Data), none, refused }

    /// WebKit's Keychain item: a base64 string under account "com.apple.WebKit.WebCrypto.master+<bundle id>".
    private static func keychainKey() -> Lookup {
        let account = "com.apple.WebKit.WebCrypto.master+" + (Bundle.main.bundleIdentifier ?? "")
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status == errSecItemNotFound { return .none }
        guard status == errSecSuccess, let data = found as? Data else { return .refused }
        if let text = String(data: data, encoding: .utf8), let decoded = Data(base64Encoded: text), decoded.count == length {
            return .found(decoded)
        }
        return data.count == length ? .found(data) : .refused
    }

    private static func save(_ key: Data) {
        cached = key
        guard let url = fileURL else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? key.write(to: url, options: [.atomic])) != nil {
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }
}
