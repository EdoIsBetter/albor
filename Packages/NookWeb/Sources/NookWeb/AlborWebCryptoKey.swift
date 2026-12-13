// Licensed under GPL-3.0. See LICENSE.
//
//  AlborWebCryptoKey.swift
//  Albor
//
//  The master key WebKit wraps websites' stored WebCrypto keys with. WebKit's default keeps it in
//  the login Keychain ("Albor WebCrypto Master Key"), tied to the app's signature. Earlier builds
//  could trigger repeated prompts during startup. The owner chose (2026-12-04) to keep it in the app folder
//  instead, readable only by this user (where the sites' stored data already lives).
//
//  First use copies WebKit's existing Keychain key (one last prompt, held back while the intro
//  plays), so keys sites stored before still open. With no Keychain key, a new one is made. If the
//  Keychain read is refused, nothing is saved, so the old key isn't replaced by mistake.
//

import Darwin
import Foundation
import NookSettings
import Security
import WebKit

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

    @MainActor private static let privateKeys = NSMapTable<WKWebsiteDataStore, NSData>(
        keyOptions: [.weakMemory, .objectPointerPersonality], valueOptions: .strongMemory)

    @MainActor public static func masterKey(for store: WKWebsiteDataStore) -> Data? {
        store.isPersistent ? masterKey() : ephemeralKey(for: store)
    }

    /// The store owns the lifetime of private data. Never consult the disk or Keychain here.
    @MainActor static func ephemeralKey(for store: WKWebsiteDataStore) -> Data? {
        guard !store.isPersistent else { return nil }
        if let key = privateKeys.object(forKey: store) { return key as Data }
        guard let key = randomKey() else { return nil }
        privateKeys.setObject(key as NSData, forKey: store)
        return key
    }

    private static func randomKey() -> Data? {
        var bytes = [UInt8](repeating: 0, count: length)
        guard SecRandomCopyBytes(kSecRandomDefault, length, &bytes) == errSecSuccess else { return nil }
        return Data(bytes)
    }

    public static func masterKey() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        if let cached { return cached }
        guard let url = fileURL else { return nil }
        let key = loadOrCreate(at: url) {
            guard !AlborKeychainGate.isHeld else { return nil }
            switch keychainKey() {
            case .found(let key): return key
            case .none: return randomKey()
            case .refused: return nil
            }
        }
        cached = key
        return key
    }

    /// Only a missing file permits creation. Refuse corruption, permission errors and links.
    /// Pin the enclosing directory for both the initial lookup and the atomic publication.
    static func loadOrCreate(at url: URL, candidate: () -> Data?) -> Data? {
        guard url.isFileURL, !url.lastPathComponent.isEmpty else { return nil }
        let folder = url.deletingLastPathComponent().path
        let name = url.lastPathComponent
        guard mkdir(folder, 0o700) == 0 || errno == EEXIST else { return nil }
        let dir = open(folder, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dir >= 0 else { return nil }
        defer { close(dir) }
        var parent = stat()
        guard fstat(dir, &parent) == 0, parent.st_uid == geteuid(), parent.st_mode & 0o022 == 0 else { return nil }
        let flags = O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC
        let existing = openat(dir, name, flags)
        if existing >= 0 { return readKey(existing) }
        guard errno == ENOENT, let key = candidate(), key.count == length else { return nil }

        let temp = ".webcrypto-" + UUID().uuidString
        let fd = openat(dir, temp, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return nil }
        var published = false
        defer {
            close(fd)
            if !published { unlinkat(dir, temp, 0) }
        }
        guard key.withUnsafeBytes({ Darwin.write(fd, $0.baseAddress, $0.count) }) == length,
              fsync(fd) == 0,
              renameatx_np(dir, temp, dir, name, UInt32(RENAME_EXCL)) == 0 else { return nil }
        published = true
        guard fsync(dir) == 0 else { return nil }
        let final = openat(dir, name, flags)
        guard final >= 0, readKey(final) == key else { return nil }
        return key
    }

    private static func readKey(_ fd: Int32) -> Data? {
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_nlink == 1,
              info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o7777 == 0o600,
              info.st_size == length else { return nil }
        var value = Data(count: length)
        let count = value.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
        return count == length ? value : nil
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
}
