// Licensed under GPL-3.0. See LICENSE.
//
//  AlborExtensionOrigin.swift
//  Albor
//
//  A Chrome extension's pages are at chrome-extension://<id>/, the address they have in Chrome, so a
//  server that lets only its own extension frame it (Duey's sign-in page) or a site that looks for an
//  extension there finds it. Adapted from Zigzag's ExtensionOrigin (Apache-2.0, ZigaoWang/zigzag)
//  and Search's Extensions.scheme (MIT, driceroland/Search).
//
//  Albor moves every installed Chrome extension, not only new ones (owner, 2026-12-18). What an
//  extension keeps in chrome.storage is filed under its id and stays put. What its pages keep in web
//  storage (localStorage, IndexedDB, caches) is filed under its address, so before any web view
//  exists that is copied to the folder WebKit uses for the new address. The old copy is left alone.
//

import CryptoKit
import Foundation
import NookWeb
import WebKit

enum AlborExtensionOrigin {
    static let webKit = "webkit-extension"
    static let chrome = "chrome-extension"

    /// Every scheme an extension page of Albor's can be at.
    static let schemes: Set<String> = [webKit, chrome, "safari-web-extension"]

    static func isExtensionScheme(_ scheme: String?) -> Bool {
        guard let scheme else { return false }
        return schemes.contains(scheme.lowercased())
    }

    /// A Chrome Web Store id: 32 letters a to p. Other packages (Safari, Firefox, unpacked with a UUID)
    /// keep WebKit's address.
    static func isChromeID(_ id: String) -> Bool { AlborExtensionAddress.isChromeID(id) }

    /// The address WebKit's pages were at before: ext-<hex of the id>, as ExtensionManager built it.
    static func formerHost(for id: String) -> String {
        "ext-" + id.utf8.map { String(format: "%02x", $0) }.joined()
    }

    static func baseURL(for id: String) -> URL? {
        isChromeID(id) ? URL(string: "\(chrome)://\(id)/") : URL(string: "\(webKit)://\(formerHost(for: id))")
    }

    /// A saved address of an extension page from before (a restored tab) at the one it has now.
    static func current(_ url: URL) -> URL { AlborExtensionAddress.current(url) }

    // MARK: - Start-up

    /// Before any web view: tells WebKit chrome-extension: is an extension scheme, and moves web storage.
    static func prepare() {
        if #available(macOS 15.4, *) { WKWebExtension.MatchPattern.registerCustomURLScheme(chrome) }
        StorageMove.run()
    }

    /// Copies each Chrome extension's web storage from its old address's folder to its new one's.
    enum StorageMove {
        private static let doneKey = "albor.extensionOrigin.moved"

        static func run() {
            guard let bundle = Bundle.main.bundleIdentifier else { return }
            let fm = FileManager.default
            let webKit = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/WebKit/\(bundle)", isDirectory: true)
            var done = Set(UserDefaults.standard.stringArray(forKey: doneKey) ?? [])
            // Extensions WebKit keeps storage for: WebExtensions/<controller>/<id>/.
            let ids = ((try? fm.contentsOfDirectory(at: webKit.appendingPathComponent("WebExtensions"), includingPropertiesForKeys: nil)) ?? [])
                .flatMap { (try? fm.contentsOfDirectory(atPath: $0.path)) ?? [] }
                .filter { isChromeID($0) && !done.contains($0) }
            guard !ids.isEmpty else { return }
            for root in dataRoots(in: webKit) {
                for id in Set(ids) { move(id, in: root) }
            }
            done.formUnion(ids)
            UserDefaults.standard.set(Array(done).sorted(), forKey: doneKey)
        }

        /// Folders laid out <hash of top origin>/<hash of origin>/, each with a salt file.
        private static func dataRoots(in webKit: URL) -> [URL] {
            let fm = FileManager.default
            var roots = [webKit.appendingPathComponent("WebsiteData/Default")]
            let stores = webKit.appendingPathComponent("WebsiteDataStore")
            for store in (try? fm.contentsOfDirectory(at: stores, includingPropertiesForKeys: nil)) ?? [] {
                roots.append(store.appendingPathComponent("Origins"))
            }
            return roots.filter { fm.fileExists(atPath: $0.appendingPathComponent("salt").path) }
        }

        /// WebKit's folder name for an origin: base64url(SHA-256(origin + salt)), unpadded.
        static func folderName(_ origin: String, salt: Data) -> String {
            var data = Data(origin.utf8)
            data.append(salt)
            return Data(SHA256.hash(data: data)).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }

        private static func move(_ id: String, in root: URL) {
            let fm = FileManager.default
            guard let salt = try? Data(contentsOf: root.appendingPathComponent("salt")) else { return }
            let old = folderName("\(webKit)://\(formerHost(for: id))", salt: salt)
            let new = folderName("\(chrome)://\(id)", salt: salt)
            let oldOrigin = OriginRecord.Origin(scheme: webKit, host: formerHost(for: id))
            let newOrigin = OriginRecord.Origin(scheme: chrome, host: id)

            // The extension's own pages, and any site framed in them (Duey's sign-in page).
            let oldTop = root.appendingPathComponent(old), newTop = root.appendingPathComponent(new)
            if fm.fileExists(atPath: oldTop.path), !fm.fileExists(atPath: newTop.path) {
                for frame in (try? fm.contentsOfDirectory(atPath: oldTop.path)) ?? [] {
                    let target = newTop.appendingPathComponent(frame == old ? new : frame)
                    copy(oldTop.appendingPathComponent(frame), to: target, replacing: oldOrigin, with: newOrigin)
                }
            }
            // The extension's pages framed in sites (a password manager's menu in a login form).
            for top in (try? fm.contentsOfDirectory(atPath: root.path)) ?? [] where top != old && top != new {
                let from = root.appendingPathComponent(top).appendingPathComponent(old)
                let to = root.appendingPathComponent(top).appendingPathComponent(new)
                if fm.fileExists(atPath: from.path), !fm.fileExists(atPath: to.path) {
                    copy(from, to: to, replacing: oldOrigin, with: newOrigin)
                }
            }
        }

        /// Copies one origin's folder and rewrites its `origin` record. Service worker registrations name
        /// the old address and WebKit makes them again, so they stay behind.
        private static func copy(_ from: URL, to: URL, replacing old: OriginRecord.Origin, with new: OriginRecord.Origin) {
            let fm = FileManager.default
            do {
                try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: from, to: to)
                try? fm.removeItem(at: to.appendingPathComponent("ServiceWorkers"))
                let record = to.appendingPathComponent("origin")
                if let data = try? Data(contentsOf: record), let parsed = OriginRecord(data) {
                    try parsed.replacing(old, with: new).data.write(to: record)
                }
            } catch {
                // A half copy would hide the old data behind an empty new folder: take it back.
                try? fm.removeItem(at: to)
            }
        }
    }

    /// WebKit's `origin` file: the top origin, then the frame's. Each is a scheme and a host (strings
    /// as a 32-bit length, an 8-bit flag and the bytes) and an optional port.
    struct OriginRecord {
        struct Origin: Equatable { var scheme: String; var host: String; var port: Data = Data([0]) }
        var top: Origin
        var frame: Origin

        init?(_ data: Data) {
            var reader = Reader(bytes: [UInt8](data))
            guard let top = reader.origin(), let frame = reader.origin(), reader.atEnd else { return nil }
            self.top = top
            self.frame = frame
        }

        func replacing(_ old: Origin, with new: Origin) -> OriginRecord {
            var copy = self
            if top.scheme == old.scheme, top.host == old.host { copy.top = new }
            if frame.scheme == old.scheme, frame.host == old.host { copy.frame = new }
            return copy
        }

        var data: Data {
            func string(_ s: String) -> Data {
                var length = UInt32(s.utf8.count).littleEndian
                var out = Data(bytes: &length, count: 4)
                out.append(1)
                out.append(contentsOf: Array(s.utf8))
                return out
            }
            var out = Data()
            for origin in [top, frame] { out += string(origin.scheme) + string(origin.host) + origin.port }
            return out
        }

        private struct Reader {
            let bytes: [UInt8]
            var at = 0
            var atEnd: Bool { at == bytes.count }

            mutating func string() -> String? {
                guard at + 5 <= bytes.count else { return nil }
                let length = Int(bytes[at]) | Int(bytes[at + 1]) << 8 | Int(bytes[at + 2]) << 16 | Int(bytes[at + 3]) << 24
                // Only 8-bit strings: anything else is a record this does not understand.
                guard bytes[at + 4] == 1, at + 5 + length <= bytes.count else { return nil }
                defer { at += 5 + length }
                return String(bytes: bytes[(at + 5)..<(at + 5 + length)], encoding: .isoLatin1)
            }

            mutating func port() -> Data? {
                guard at < bytes.count else { return nil }
                if bytes[at] == 0 { at += 1; return Data([0]) }
                guard at + 3 <= bytes.count else { return nil }
                defer { at += 3 }
                return Data(bytes[at..<(at + 3)])
            }

            mutating func origin() -> Origin? {
                guard let scheme = string(), let host = string(), let port = port() else { return nil }
                return Origin(scheme: scheme, host: host, port: port)
            }
        }
    }
}
