// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSignIns.swift
//  Albor
//
//  The passwords and sign-ins (cookies) of Chrome and the browsers built like it, once the person asks for them
//  (owner, 26 Dec 2026). They are locked with a key the other browser keeps in the Mac's keychain, so macOS asks
//  the person first. Everything is read from copies, and nothing leaves the Mac or is written to a log.
//
//  From Yab (Sources/Fast/Import.swift), Apache License 2.0, Copyright 2026 Serafim Korablev, changed for Albor.
//

import CommonCrypto
import CryptoKit
import Foundation
import Security

enum AlborSignIns {
    struct Login { let origin: String; let user: String; let password: String; let used: Int64 }
    struct Found { var logins: [Login] = []; var cookies: [String: [HTTPCookie]] = [:] }   // cookies by profile folder
    /// `refused`: macOS or the person said no. `unreadable`: the key fits none of what is there.
    enum Trouble: Error { case refused, unreadable }

    /// Blocks while macOS asks, so never on the main thread.
    static func read(root: URL, service: String, account: String, folders: [String]) throws -> Found {
        guard let passphrase = passphrase(service: service, account: account) else { throw Trouble.refused }
        return try read(root: root, passphrase: passphrase, folders: folders)
    }

    static func read(root: URL, passphrase: String, folders: [String]) throws -> Found {
        let key = stretch(passphrase)
        var found = Found(), locked = 0
        for folder in folders {
            let profile = folder.isEmpty ? root : root.appendingPathComponent(folder)
            for name in ["Login Data", "Login Data For Account"] {
                let (some, shut) = logins(profile.appendingPathComponent(name), key: key)
                found.logins += some
                locked += shut
            }
            let new = profile.appendingPathComponent("Network/Cookies")
            let file = FileManager.default.fileExists(atPath: new.path) ? new : profile.appendingPathComponent("Cookies")
            let (some, shut) = cookies(file, key: key)
            found.cookies[folder] = some
            locked += shut
        }
        // The most recently used password for each site and name.
        found.logins = Dictionary(found.logins.map { ($0.origin + "\u{1F}" + $0.user, $0) }, uniquingKeysWith: { $0.used >= $1.used ? $0 : $1 }).values
            .sorted { ($0.origin, $0.user) < ($1.origin, $1.user) }
        if found.logins.isEmpty, found.cookies.values.allSatisfy(\.isEmpty), locked > 0 { throw Trouble.unreadable }
        return found
    }

    private static func passphrase(service: String, account: String) -> String? {
        #if DEBUG
        if let test = ProcessInfo.processInfo.environment["ALBOR_TEST_KEY"] { return test }   // pretend browsers; no keychain
        #endif
        var out: CFTypeRef?
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account, kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
              let text = String(data: data, encoding: .utf8), !text.isEmpty else { return nil }
        return text
    }

    /// Chromium's recipe: PBKDF2 over SHA-1, the salt "saltysalt", 1003 rounds, sixteen bytes.
    static func stretch(_ passphrase: String) -> [UInt8] {
        var key = [UInt8](repeating: 0, count: 16)
        let salt = Array("saltysalt".utf8)
        _ = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), passphrase, passphrase.utf8.count, salt, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1), 1003, &key, key.count)
        return key
    }

    /// "v10", then AES-128-CBC with sixteen spaces as its start. Any other version is left alone, never taken as text.
    static func decrypt(_ blob: Data, key: [UInt8]) -> Data? {
        guard blob.count > 3, blob.prefix(3) == Data("v10".utf8) else { return nil }
        let body = [UInt8](blob.dropFirst(3)), start = [UInt8](repeating: 0x20, count: 16)
        var out = [UInt8](repeating: 0, count: body.count + kCCBlockSizeAES128), moved = 0
        guard CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES128), CCOptions(kCCOptionPKCS7Padding),
                      key, key.count, start, body, body.count, &out, out.count, &moved) == kCCSuccess else { return nil }
        return Data(out.prefix(moved))
    }

    private static func logins(_ file: URL, key: [UInt8]) -> ([Login], locked: Int) {
        AlborCopiedDB.with(file) { db in
            var out: [Login] = [], locked = 0
            for row in AlborCopiedDB.rows(db, """
                SELECT origin_url, username_value, password_value, date_last_used FROM logins WHERE blacklisted_by_user = 0
                """) {
                guard let origin = row["origin_url"] as? String, let blob = row["password_value"] as? Data, !blob.isEmpty else { continue }
                guard let plain = decrypt(blob, key: key), let password = String(data: plain, encoding: .utf8) else { locked += 1; continue }
                guard !password.isEmpty else { continue }
                out.append(Login(origin: origin, user: row["username_value"] as? String ?? "", password: password, used: row["date_last_used"] as? Int64 ?? 0))
            }
            return (out, locked)
        } ?? ([], 0)
    }

    /// The live cookies. Expired ones are left behind, and so are those a site set only inside another site.
    private static func cookies(_ file: URL, key: [UInt8]) -> ([HTTPCookie], locked: Int) {
        AlborCopiedDB.with(file) { db in
            let version = (AlborCopiedDB.rows(db, "SELECT CAST(value AS INTEGER) AS v FROM meta WHERE key = 'version'").first?["v"] as? Int64) ?? 0
            let split = AlborCopiedDB.rows(db, "PRAGMA table_info(cookies)").contains { $0["name"] as? String == "top_frame_site_key" }
            var out: [HTTPCookie] = [], locked = 0
            for row in AlborCopiedDB.rows(db, """
                SELECT host_key, name, encrypted_value, value, path, expires_utc, has_expires, is_secure, is_httponly, samesite
                FROM cookies \(split ? "WHERE top_frame_site_key = ''" : "")
                """) {
                guard let host = row["host_key"] as? String, let name = row["name"] as? String, !host.isEmpty, !name.isEmpty else { continue }
                var value = row["value"] as? String ?? ""
                if let blob = row["encrypted_value"] as? Data, !blob.isEmpty {
                    guard var plain = decrypt(blob, key: key) else { locked += 1; continue }
                    if version >= 24 {   // led by a hash of the site it belongs to
                        guard plain.count >= 32, plain.prefix(32) == Data(SHA256.hash(data: Data(host.utf8))) else { locked += 1; continue }
                        plain = Data(plain.dropFirst(32))
                    }
                    guard let text = String(data: plain, encoding: .utf8) else { continue }
                    value = text
                }
                func on(_ column: String) -> Bool { row[column] as? Int64 ?? 0 != 0 }
                var parts: [HTTPCookiePropertyKey: Any] = [.name: name, .value: value, .domain: host,
                                                           .path: (row["path"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "/"]
                if on("has_expires"), let micros = row["expires_utc"] as? Int64, micros > 0 {
                    let expires = Date(timeIntervalSince1970: Double(micros) / 1_000_000 - 11_644_473_600)
                    guard expires > Date() else { continue }
                    parts[.expires] = expires
                } else { parts[.discard] = "TRUE" }
                if on("is_secure") { parts[.secure] = "TRUE" }
                // No public key sets HttpOnly; WebKit reads this one from a header, and honours it here too.
                if on("is_httponly") { parts[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
                switch row["samesite"] as? Int64 {
                case 1: parts[.sameSitePolicy] = HTTPCookieStringPolicy.sameSiteLax.rawValue
                case 2: parts[.sameSitePolicy] = HTTPCookieStringPolicy.sameSiteStrict.rawValue
                default: break
                }
                if let cookie = HTTPCookie(properties: parts) { out.append(cookie) }
            }
            return (out, locked)
        } ?? ([], 0)
    }
}
