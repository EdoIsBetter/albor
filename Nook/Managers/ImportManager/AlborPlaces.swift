// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPlaces.swift
//  Albor
//
//  What another browser holds, in one shape whichever browser it is (owner, 26 Dec 2026): a place is
//  a profile, an Arc or Zen space, or a Firefox container, and each becomes a space in Albor. Files
//  only, read from copies; nothing here opens an app, asks for a permission or changes anything.
//
//  The Chromium session reader (`AlborSessionFile`) and the Firefox bookmark and profiles.ini rules
//  come from Yab (Sources/Fast/TabImport.swift and FirefoxImport.swift), Apache License 2.0,
//  Copyright 2026 Serafim Korablev, changed for Albor.
//

import Compression
import Foundation
import SQLite3

/// A tab or a folder of them.
indirect enum AlborPlaceNode: Equatable {
    /// `name` is one the person gave the tab.
    case tab(url: String, title: String?, name: String?)
    /// `color` as #RRGGBB, when the folder or tab group has one.
    case folder(title: String, color: String?, children: [AlborPlaceNode])

    var tabCount: Int {
        switch self {
        case .tab: 1
        case let .folder(_, _, children): children.reduce(0) { $0 + $1.tabCount }
        }
    }
}

struct AlborPlaceLook: Equatable {
    /// #RRGGBB, the main colour first. More than one is a gradient.
    var colors: [String] = []
    /// 0...1, and the texture's name: grain, sand, denim or tweed.
    var grain: Double = 0
    var texture: String?
}

struct ChromeBookmark: Equatable {
    let title: String
    let url: String
    /// The bookmark's folder path under its root, nil at the root itself.
    let folder: String?
    /// On the bookmarks bar (rather than Other or Mobile bookmarks).
    let onBar: Bool
}

struct AlborVisit: Equatable { let url: String; let title: String; let date: Date }

struct AlborPlace: Identifiable {
    /// Where it came from, remembered with the space it becomes: "chrome:Profile 1", "zen:<profile>:<space>".
    let id: String
    var name: String
    /// The browser profile it is in, when that says more than the name.
    var profileName: String?
    /// Places with the same key share their logins, so their spaces do too.
    var logins: String
    /// The profile's folder: whose bookmarks, history and sign-ins are its.
    var folder: String
    /// A whole browser profile. An Arc or Zen space, or a container, is not.
    var isProfile = true
    var look = AlborPlaceLook()
    /// An emoji or an SF Symbol.
    var icon: String?
    var favorites: [AlborPlaceNode] = []
    var pinned: [AlborPlaceNode] = []
    var open: [AlborPlaceNode] = []
    var bookmarks: [ChromeBookmark] = []
    var history: [AlborVisit] = []

    var tabCount: Int { (favorites + pinned + open).reduce(0) { $0 + $1.tabCount } }
    var isEmpty: Bool { tabCount == 0 && bookmarks.isEmpty && history.isEmpty }
}

func alborIsWeb(_ url: String) -> Bool {
    let start = url.prefix(8).lowercased()
    return start.hasPrefix("https://") || start.hasPrefix("http://")
}

// MARK: - SQLite

enum AlborCopiedDB {
    /// Opens a copy with its log beside it, since a running browser keeps its databases locked.
    static func with<T>(_ source: URL, _ body: (OpaquePointer) -> T) -> T? {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("albor-import-\(UUID().uuidString)")
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true,
                                       attributes: [.posixPermissions: 0o700])) != nil else { return nil }
        defer { try? fm.removeItem(at: dir) }
        let copy = dir.appendingPathComponent(source.lastPathComponent)
        guard (try? fm.copyItem(at: source, to: copy)) != nil else { return nil }
        let log = URL(fileURLWithPath: source.path + "-wal")
        if fm.fileExists(atPath: log.path) { try? fm.copyItem(at: log, to: URL(fileURLWithPath: copy.path + "-wal")) }
        var db: OpaquePointer?
        let opened = sqlite3_open_v2(copy.path, &db, SQLITE_OPEN_READWRITE, nil)
        defer { sqlite3_close(db) }
        guard opened == SQLITE_OK, let db else { return nil }
        return body(db)
    }

    static func rows(_ db: OpaquePointer, _ sql: String) -> [[String: Any]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }
        var out: [[String: Any]] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            var row: [String: Any] = [:]
            for i in 0..<sqlite3_column_count(statement) {
                let name = String(cString: sqlite3_column_name(statement, i))
                switch sqlite3_column_type(statement, i) {
                case SQLITE_INTEGER: row[name] = sqlite3_column_int64(statement, i)
                case SQLITE_FLOAT: row[name] = sqlite3_column_double(statement, i)
                case SQLITE_TEXT: row[name] = String(cString: sqlite3_column_text(statement, i))
                case SQLITE_BLOB:
                    if let bytes = sqlite3_column_blob(statement, i) {
                        row[name] = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, i)))
                    }
                default: break
                }
            }
            out.append(row)
        }
        return out
    }
}

// MARK: - Chrome and everything built like it

struct ChromeProfile: Identifiable, Hashable {
    let directory: String   // "Default", "Profile 1", ... or "" where the data folder is itself the profile
    let name: String
    var colorHex: String?
    /// The number of the picture chosen from Chrome's own set.
    var avatar: Int?
    var id: String { directory }

    func file(_ name: String, in root: URL) -> URL {
        (directory.isEmpty ? root : root.appendingPathComponent(directory)).appendingPathComponent(name)
    }
}

enum AlborChromium {
    static func localState(_ root: URL) -> [String: Any]? {
        (try? Data(contentsOf: root.appendingPathComponent("Local State")))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    /// The profiles in the browser's own order, Default first when it has none.
    static func profiles(_ root: URL) -> [ChromeProfile] {
        let fm = FileManager.default
        let state = localState(root)?["profile"] as? [String: Any]
        let cache = state?["info_cache"] as? [String: Any] ?? [:]
        let order = state?["profiles_order"] as? [String] ?? []
        func rank(_ key: String) -> (Int, Int, String) {
            (order.firstIndex(of: key) ?? .max, key == "Default" ? -1 : Int(key.split(separator: " ").last ?? "") ?? .max, key)
        }
        let listed = cache.compactMap { key, value -> ChromeProfile? in
            guard fm.fileExists(atPath: root.appendingPathComponent(key).path) else { return nil }
            let info = value as? [String: Any]
            var name = info?["name"] as? String ?? key
            // "Person 1" is Chrome's own filler: the account's first name says more.
            if info?["is_using_default_name"] as? Bool == true, let given = info?["gaia_given_name"] as? String, !given.isEmpty { name = given }
            return ChromeProfile(directory: key, name: name, colorHex: color(info), avatar: avatar(info))
        }.sorted { rank($0.directory) < rank($1.directory) }
        if !listed.isEmpty { return listed }
        if fm.fileExists(atPath: root.appendingPathComponent("Default").path) { return [ChromeProfile(directory: "Default", name: "Personal")] }
        // Older Opera keeps its one profile in the data folder itself.
        let bare = ["Bookmarks", "History", "Preferences"].contains { fm.fileExists(atPath: root.appendingPathComponent($0).path) }
        return bare ? [ChromeProfile(directory: "", name: "Personal")] : []
    }

    /// "chrome://theme/IDR_PROFILE_AVATAR_27" → 27, unless it is only the one a new profile is given.
    static func avatar(_ info: [String: Any]?) -> Int? {
        guard info?["is_using_default_avatar"] as? Bool != true, let icon = info?["avatar_icon"] as? String,
              let mark = icon.range(of: "IDR_PROFILE_AVATAR_") else { return nil }
        return Int(icon[mark.upperBound...])
    }

    /// Chrome's pictures (profile_avatar_icon_util.cc), each as the emoji of the same thing. Edge and Brave have sets
    /// of their own under the same numbers, so only the browsers that keep Chrome's are asked.
    static let avatars = [27: "🐱", 28: "🐶", 29: "🐉", 30: "🐘", 31: "🦊", 32: "🐵", 33: "🐼", 34: "🐧", 35: "🦋", 36: "🐰", 37: "🦄",
                          38: "🏀", 39: "🚲", 40: "🐦", 41: "🧀", 42: "🏈", 43: "🍜", 44: "🕶️", 45: "🍣", 46: "👾", 47: "🎵",
                          48: "🥑", 49: "☕", 50: "🍦", 51: "🧊", 52: "🍉", 53: "🍙", 54: "🍕", 55: "🥪"]

    /// The colour picked for the profile, a signed ARGB integer, as #RRGGBB. Its `profile_highlight_color` is there
    /// for every profile, picked or not, so it says nothing.
    static func color(_ info: [String: Any]?) -> String? {
        guard let seed = info?["profile_color_seed"] as? NSNumber, seed.int64Value != 0 else { return nil }
        return String(format: "#%06X", UInt32(truncatingIfNeeded: seed.int64Value) & 0xFFFFFF)
    }

    /// Both sets Chrome keeps: this Mac's and, in newer versions, the account's.
    static func bookmarks(_ profile: ChromeProfile, root: URL) -> [ChromeBookmark] {
        var out: [ChromeBookmark] = []
        func walk(_ node: [String: Any], path: [String], onBar: Bool) {
            for child in node["children"] as? [[String: Any]] ?? [] {
                if child["type"] as? String == "folder" {
                    walk(child, path: path + [child["name"] as? String ?? "Folder"], onBar: onBar)
                } else if let url = child["url"] as? String, alborIsWeb(url) {
                    out.append(ChromeBookmark(title: child["name"] as? String ?? url, url: url,
                                              folder: path.isEmpty ? nil : path.joined(separator: " › "), onBar: onBar))
                }
            }
        }
        for name in ["Bookmarks", "AccountBookmarks"] {
            guard let data = try? Data(contentsOf: profile.file(name, in: root)),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let roots = json["roots"] as? [String: Any] else { continue }
            if let bar = roots["bookmark_bar"] as? [String: Any] { walk(bar, path: [], onBar: true) }
            if let other = roots["other"] as? [String: Any] { walk(other, path: ["Other bookmarks"], onBar: false) }
            if let synced = roots["synced"] as? [String: Any] { walk(synced, path: ["Mobile bookmarks"], onBar: false) }
        }
        return out
    }

    /// The pages visited since `cutoff`, newest first, up to `limit`.
    static func history(_ profile: ChromeProfile, root: URL, since cutoff: Date, limit: Int = 5000) -> [AlborVisit] {
        // Microseconds since 1 Jan 1601.
        let from = Int64((cutoff.timeIntervalSince1970 + 11_644_473_600) * 1_000_000)
        return AlborCopiedDB.with(profile.file("History", in: root)) { db in
            AlborCopiedDB.rows(db, """
                SELECT url, title, last_visit_time AS time FROM urls
                WHERE hidden = 0 AND last_visit_time > \(from) AND url LIKE 'http%'
                ORDER BY last_visit_time DESC LIMIT \(limit)
                """).compactMap { row in
                guard let url = row["url"] as? String, alborIsWeb(url), let micros = row["time"] as? Int64 else { return nil }
                return AlborVisit(url: url, title: row["title"] as? String ?? "",
                                  date: Date(timeIntervalSince1970: Double(micros) / 1_000_000 - 11_644_473_600))
            }
        } ?? []
    }

    /// The newest session file that can be read. The browser may be open or closed.
    static func session(_ profile: ChromeProfile, root: URL) -> AlborSessionFile.Tabs {
        let fm = FileManager.default
        func changed(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        let recent = ((try? fm.contentsOfDirectory(at: profile.file("Sessions", in: root), includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("Session_") }.sorted { changed($0) > changed($1) }
        for file in recent + ["Current Session", "Last Session"].map({ profile.file($0, in: root) }) {
            guard let data = try? Data(contentsOf: file), AlborSessionFile.valid(data) else { continue }
            let tabs = AlborSessionFile.tabs(in: data)
            if !tabs.pinned.isEmpty || !tabs.open.isEmpty { return tabs }
        }
        return ([], [])
    }

    static func places(_ root: URL, id: String, chromePictures: Bool = false, since cutoff: Date) -> [AlborPlace] {
        profiles(root).map { profile in
            let tabs = session(profile, root: root)
            var place = AlborPlace(id: "\(id):\(profile.directory)", name: profile.name, logins: "\(id):\(profile.directory)", folder: profile.directory)
            place.look.colors = [profile.colorHex].compactMap { $0 }
            if chromePictures { place.icon = profile.avatar.flatMap { avatars[$0] } }
            place.favorites = tabs.pinned
            place.open = tabs.open
            place.bookmarks = bookmarks(profile, root: root)
            place.history = history(profile, root: root, since: cutoff)
            return place
        }
    }
}

/// Chromium's "SNSS" file: a header, then one command after another, each a little-endian size, a
/// one-byte id and a body. Replaying them gives the windows and tabs as they are now. Only the
/// commands that say where a tab is, what it shows, whether it is pinned and its group matter here.
enum AlborSessionFile {
    typealias Tabs = (pinned: [AlborPlaceNode], open: [AlborPlaceNode])

    private struct Tab {
        var window: Int32 = 0
        var index: Int32 = 0
        var pinned = false
        var selected: Int32?
        var pages: [Int32: (url: String, title: String)] = [:]
        var group: [UInt8]?

        mutating func prune(from index: Int32, count: Int32) {
            guard index >= 0, count > 0, Int64(index) + Int64(count) <= Int64(Int32.max) else { return }
            let end = index + count
            if let selected {
                if selected >= index && selected < end { self.selected = index - 1 }
                else if selected >= end { self.selected = selected - count }
            }
            pages = Dictionary(uniqueKeysWithValues: pages.compactMap { key, value in
                key >= index && key < end ? nil : (key >= end ? key - count : key, value)
            })
        }
    }

    /// Chrome's tab group colours, by the number the file keeps.
    static let groupColors = ["#5F6368", "#1A73E8", "#D93025", "#F9AB00", "#188038", "#D01884", "#A142F4", "#007B83", "#FA903E"]

    static func valid(_ data: Data) -> Bool {
        let head = [UInt8](data.prefix(8))
        return head.count == 8 && head[0..<4] == [0x53, 0x4E, 0x53, 0x53] && (1...3).contains(int(head, 4))
    }

    static func tabs(in data: Data) -> Tabs {
        guard valid(data) else { return ([], []) }
        let bytes = [UInt8](data)
        var tabs: [Int32: Tab] = [:]
        var closed = Set<Int32>(), windows: [Int32] = []
        var groups: [[UInt8]: (name: String, color: String?)] = [:]
        var at = 8
        while at + 2 <= bytes.count {
            let size = Int(bytes[at]) | Int(bytes[at + 1]) << 8
            at += 2
            guard size > 0, at + size <= bytes.count else { break }
            let command = bytes[at]
            let body = Array(bytes[(at + 1)..<(at + size)])
            at += size
            switch command {
            case 0 where body.count >= 8:   // the tab's window
                let window = int(body, 0)
                tabs[int(body, 4), default: Tab()].window = window
                if !windows.contains(window) { windows.append(window) }
            case 2 where body.count >= 8: tabs[int(body, 0), default: Tab()].index = int(body, 4)
            case 5 where body.count >= 8:   // pages after this one dropped
                let index = int(body, 4)
                guard index >= 0, var tab = tabs[int(body, 0)] else { continue }
                tab.pages = tab.pages.filter { $0.key < index }
                tabs[int(body, 0)] = tab
            case 6 where body.count >= 16:
                // A pickle: its length, the tab, the index, the address as UTF-8 padded to four bytes, the title as UTF-16.
                var p = 16
                let length = Int(int(body, 12))
                guard length >= 0, p + length <= body.count else { continue }
                let url = String(decoding: body[p..<(p + length)], as: UTF8.self)
                p += (length + 3) / 4 * 4
                var title = ""
                if p + 4 <= body.count {
                    let units = Int(int(body, p)); p += 4
                    if units >= 0, units <= (body.count - p) / 2 { title = utf16(body, p, units) }
                }
                tabs[int(body, 4), default: Tab()].pages[int(body, 8)] = (url, title)
            case 7 where body.count >= 8: tabs[int(body, 0), default: Tab()].selected = int(body, 4)
            case 11 where body.count >= 8: tabs[int(body, 0)]?.prune(from: 0, count: int(body, 4))
            case 12 where body.count >= 5: tabs[int(body, 0), default: Tab()].pinned = body[4] != 0
            case 16 where body.count >= 4: tabs[int(body, 0)] = nil
            case 17 where body.count >= 4: closed.insert(int(body, 0))
            case 24 where body.count >= 12: tabs[int(body, 0)]?.prune(from: int(body, 4), count: int(body, 8))
            case 25 where body.count >= 25: tabs[int(body, 0), default: Tab()].group = body[24] == 0 ? nil : Array(body[8..<24])
            case 27 where body.count >= 24:   // the group's name and colour
                let units = Int(int(body, 20))
                guard units >= 0, units <= (body.count - 24) / 2 else { continue }
                let after = 24 + (units * 2 + 3) / 4 * 4
                let color = after + 4 <= body.count ? Int(int(body, after)) : -1
                let name = utf16(body, 24, units)
                groups[Array(body[4..<20])] = (name.isEmpty ? "Tab group" : name, groupColors.indices.contains(color) ? groupColors[color] : nil)
            default: continue
            }
        }

        var pinned: [AlborPlaceNode] = [], open: [AlborPlaceNode] = []
        var slot: [[UInt8]: Int] = [:]
        let live = tabs.values.filter { !closed.contains($0.window) && !$0.pages.isEmpty }.sorted {
            let a = windows.firstIndex(of: $0.window) ?? .max, b = windows.firstIndex(of: $1.window) ?? .max
            return a != b ? a < b : $0.index < $1.index
        }
        for tab in live {
            let last = tab.pages.max { $0.key < $1.key }?.value
            let shown = tab.selected.flatMap { selected in
                tab.pages[selected] ?? tab.pages.filter { $0.key >= selected }.min { $0.key < $1.key }?.value
            } ?? last
            guard let shown, alborIsWeb(shown.url) else { continue }
            let node = AlborPlaceNode.tab(url: shown.url, title: shown.title.isEmpty ? nil : shown.title, name: nil)
            if tab.pinned { pinned.append(node) }
            else if let id = tab.group, let group = groups[id] {
                if let i = slot[id], case let .folder(title, color, children) = open[i] {
                    open[i] = .folder(title: title, color: color, children: children + [node])
                } else {
                    slot[id] = open.count
                    open.append(.folder(title: group.name, color: group.color, children: [node]))
                }
            } else { open.append(node) }
        }
        return (pinned, open)
    }

    private static func utf16(_ bytes: [UInt8], _ at: Int, _ units: Int) -> String {
        String(decoding: stride(from: at, to: at + units * 2, by: 2).map { UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8 }, as: UTF16.self)
    }

    private static func int(_ bytes: [UInt8], _ at: Int) -> Int32 {
        Int32(bitPattern: UInt32(bytes[at]) | UInt32(bytes[at + 1]) << 8 | UInt32(bytes[at + 2]) << 16 | UInt32(bytes[at + 3]) << 24)
    }
}

// MARK: - Firefox and Zen

enum AlborGecko {
    struct Profile { let folder: URL; let name: String }

    /// The profiles with something in them, the one in use first.
    static func profiles(_ root: URL) -> [Profile] {
        guard let text = try? String(contentsOf: root.appendingPathComponent("profiles.ini"), encoding: .utf8) else { return [] }
        var sections: [(name: String, values: [String: String])] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("["), line.hasSuffix("]") { sections.append((String(line.dropFirst().dropLast()), [:])) }
            else if let equals = line.firstIndex(of: "="), !sections.isEmpty, !line.hasPrefix(";"), !line.hasPrefix("#") {
                sections[sections.count - 1].values[String(line[..<equals])] = String(line[line.index(after: equals)...])
            }
        }
        func folder(_ path: String, _ relative: Bool) -> URL { relative ? root.appendingPathComponent(path) : URL(fileURLWithPath: path) }
        var first: [URL] = [], listed: [Profile] = []
        for section in sections {
            if section.name.hasPrefix("Install"), let path = section.values["Default"] { first.append(folder(path, !path.hasPrefix("/"))) }
            guard section.name.hasPrefix("Profile"), let path = section.values["Path"] else { continue }
            let url = folder(path, section.values["IsRelative"] != "0")
            if section.values["Default"] == "1" { first.append(url) }
            listed.append(Profile(folder: url, name: section.values["Name"] ?? url.lastPathComponent))
        }
        func rank(_ profile: Profile) -> Int { first.firstIndex { $0.standardizedFileURL.path == profile.folder.standardizedFileURL.path } ?? .max }
        var seen = Set<String>()
        return listed.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
            .filter { FileManager.default.fileExists(atPath: $0.folder.appendingPathComponent("places.sqlite").path)
                && seen.insert($0.folder.standardizedFileURL.path).inserted }
    }

    /// Firefox's .jsonlz4: "mozLz40\0", the size, then one LZ4 block.
    static func json(_ file: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: file), data.count > 12, data.prefix(8) == Data("mozLz40\0".utf8) else { return nil }
        let size = data[8..<12].reversed().reduce(0) { $0 << 8 | Int($1) }
        guard size > 0, size < 1 << 29 else { return nil }
        var out = Data(count: size)
        let packed = [UInt8](data.dropFirst(12))
        let wrote = out.withUnsafeMutableBytes {
            compression_decode_buffer($0.bindMemory(to: UInt8.self).baseAddress!, size, packed, packed.count, nil, COMPRESSION_LZ4_RAW)
        }
        guard wrote == size else { return nil }
        return try? JSONSerialization.jsonObject(with: out) as? [String: Any]
    }

    // MARK: Containers

    struct Container { let name: String; let color: String?; let icon: String? }

    private static let containerColors = ["blue": "#37ADFF", "turquoise": "#00C79A", "green": "#51CD00", "yellow": "#FFCB00",
                                          "orange": "#FF9F00", "red": "#FF613D", "pink": "#FF4BDA", "purple": "#AF51F5"]
    private static let containerIcons = ["briefcase": "briefcase", "dollar": "dollarsign.circle", "cart": "cart", "gift": "gift",
                                         "vacation": "airplane", "food": "fork.knife", "fruit": "carrot", "pet": "pawprint", "tree": "tree"]

    static func containers(_ profile: URL) -> [Int: Container] {
        guard let data = try? Data(contentsOf: profile.appendingPathComponent("containers.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        var out: [Int: Container] = [:]
        for one in json["identities"] as? [[String: Any]] ?? [] where (one["public"] ?? one["isPublic"]) as? Bool != false {
            guard let id = one["userContextId"] as? Int else { continue }
            // The four it comes with have a label's id for a name: "userContextWork.label", "user-context-work".
            let label = (one["label"] ?? one["l10nId"] ?? one["l10nID"]) as? String ?? ""
            let known = ["Personal", "Work", "Banking", "Shopping"].first { label.lowercased().contains($0.lowercased()) }
            let given = (one["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            out[id] = Container(name: given ?? known ?? "Container \(id)", color: containerColors[one["color"] as? String ?? ""],
                                icon: containerIcons[one["icon"] as? String ?? ""])
        }
        return out
    }

    // MARK: Tabs

    private static func tab(_ raw: [String: Any]) -> AlborPlaceNode? {
        let entries = raw["entries"] as? [[String: Any]] ?? []
        guard !entries.isEmpty else { return nil }
        let index = (raw["index"] as? Int ?? entries.count) - 1
        let shown = entries[min(max(index, 0), entries.count - 1)]
        guard let url = shown["url"] as? String, alborIsWeb(url) else { return nil }
        let name = (raw["zenStaticLabel"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return .tab(url: url, title: (shown["title"] as? String).flatMap { $0.isEmpty ? nil : $0 }, name: name)
    }

    private static func context(_ raw: [String: Any]) -> Int {
        (raw["userContextId"] as? Int) ?? (raw["userContextId"] as? String).flatMap(Int.init) ?? 0
    }

    private static let groupColors = ["blue": "#1A73E8", "purple": "#A142F4", "cyan": "#007B83", "orange": "#FA903E", "yellow": "#F9AB00",
                                      "pink": "#D01884", "green": "#188038", "gray": "#5F6368", "red": "#D93025"]

    /// Tabs in order, those of a group gathered in a folder where its first tab was.
    private static func gather(_ tabs: [[String: Any]], groups: [String: (name: String, color: String?)]) -> [AlborPlaceNode] {
        var out: [AlborPlaceNode] = [], slot: [String: Int] = [:]
        for raw in tabs {
            guard let node = tab(raw) else { continue }
            guard let id = raw["groupId"] as? String, let group = groups[id] else { out.append(node); continue }
            if let i = slot[id], case let .folder(title, color, children) = out[i] {
                out[i] = .folder(title: title, color: color, children: children + [node])
            } else {
                slot[id] = out.count
                out.append(.folder(title: group.name, color: group.color, children: [node]))
            }
        }
        return out
    }

    // MARK: Firefox

    /// Each profile a place, and each container with open tabs one of its own, with its own logins.
    static func firefoxPlaces(_ root: URL, id: String, since cutoff: Date) -> [AlborPlace] {
        let found = profiles(root)
        return found.flatMap { profile -> [AlborPlace] in
            let session = ["sessionstore.jsonlz4", "sessionstore-backups/recovery.jsonlz4", "sessionstore-backups/recovery.baklz4",
                           "sessionstore-backups/previous.jsonlz4"]
                .map { profile.folder.appendingPathComponent($0) }
                .sorted { changed($0) > changed($1) }
                .lazy.compactMap { json($0) }.first
            let windows = session?["windows"] as? [[String: Any]] ?? []
            var groups: [String: (name: String, color: String?)] = [:]
            for group in windows.flatMap({ $0["groups"] as? [[String: Any]] ?? [] }) {
                guard let id = group["id"] as? String else { continue }
                let name = group["name"] as? String ?? ""
                groups[id] = (name.isEmpty ? "Tab group" : name, groupColors[group["color"] as? String ?? ""])
            }
            let tabs = windows.flatMap { $0["tabs"] as? [[String: Any]] ?? [] }
            let folder = profile.folder.lastPathComponent, key = "\(id):\(folder)"
            func fill(_ place: inout AlborPlace, _ mine: [[String: Any]]) {
                place.favorites = gather(mine.filter { $0["pinned"] as? Bool == true }, groups: [:])
                place.open = gather(mine.filter { $0["pinned"] as? Bool != true }, groups: groups)
            }
            let known = containers(profile.folder)
            var main = AlborPlace(id: key, name: plain(profile.name), logins: key, folder: folder)
            fill(&main, tabs.filter { known[context($0)] == nil })
            (main.bookmarks, main.history) = kept(profile.folder, since: cutoff)
            var out = [main]
            for (number, container) in known.sorted(by: { $0.key < $1.key }) {
                let mine = tabs.filter { context($0) == number }
                var place = AlborPlace(id: "\(key):container-\(number)", name: container.name, profileName: "Container in \(plain(profile.name))",
                                       logins: "\(key):\(number)", folder: folder, isProfile: false)
                place.look.colors = [container.color].compactMap { $0 }
                place.icon = container.icon
                fill(&place, mine)
                if place.tabCount > 0 { out.append(place) }
            }
            return out
        }.filter { !$0.isEmpty }
    }

    /// "default-release" and the like are Firefox's own words, not a name anyone gave.
    private static func plain(_ name: String) -> String {
        let own = name.lowercased()
        return own.hasPrefix("default") || own == "original profile" ? "Personal" : name
    }

    private static func changed(_ url: URL) -> Date {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? .distantPast
    }

    // MARK: Zen

    /// Each Zen space a place, with its Essentials, its pinned tabs in their folders, its open tabs and its
    /// colours. Zen's spaces share logins unless they open in a container, so theirs do too.
    static func zenPlaces(_ root: URL, id: String, since cutoff: Date) -> [AlborPlace] {
        let found = profiles(root)
        return found.flatMap { profile -> [AlborPlace] in
            let backups = profile.folder.appendingPathComponent("zen-sessions-backup")
            let files = [profile.folder.appendingPathComponent("zen-sessions.jsonlz4"), backups.appendingPathComponent("clean.jsonlz4"),
                         backups.appendingPathComponent("recovery.baklz4")]
            let saved = files.lazy.compactMap { json($0) }.first { ($0["spaces"] as? [Any])?.isEmpty == false }
            let folder = profile.folder.lastPathComponent, key = "\(id):\(folder)"
            var (bookmarks, history) = kept(profile.folder, since: cutoff)
            guard let saved, let spaces = saved["spaces"] as? [[String: Any]] else {
                // A Zen from before its spaces had a file: the profile as it is.
                var place = AlborPlace(id: key, name: plain(profile.name), logins: key, folder: folder)
                (place.bookmarks, place.history) = (bookmarks, history)
                return [place]
            }
            let tabs = (saved["tabs"] as? [[String: Any]] ?? []).filter { $0["zenIsEmpty"] as? Bool != true }
            let folders = saved["folders"] as? [[String: Any]] ?? []
            let used = Set(spaces.map { $0["containerTabId"] as? Int ?? 0 })
            var out: [AlborPlace] = []
            for space in spaces {
                guard let uuid = space["uuid"] as? String else { continue }
                let container = space["containerTabId"] as? Int ?? 0
                let name = (space["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Space"
                var place = AlborPlace(id: "\(key):\(uuid)", name: name, profileName: found.count > 1 ? profile.name : nil,
                                       logins: "\(key):\(container)", folder: folder, isProfile: false)
                place.look = look(space["theme"] as? [String: Any])
                place.icon = icon(space["icon"] as? String)
                // An Essential shows in every space, except that one signed in to a container belongs where that container is.
                place.favorites = gather(tabs.filter {
                    guard $0["zenEssential"] as? Bool == true else { return false }
                    let own = context($0)
                    return own == container || !used.contains(own)  || own == 0
                }, groups: [:])
                let mine = tabs.filter { $0["zenEssential"] as? Bool != true && $0["zenWorkspace"] as? String == uuid }
                place.pinned = tree(mine.filter { $0["pinned"] as? Bool == true }, folders: folders.filter { $0["workspaceId"] as? String == uuid })
                place.open = gather(mine.filter { $0["pinned"] as? Bool != true }, groups: [:])
                // One set of bookmarks and history per profile: with its first space.
                (place.bookmarks, place.history) = (bookmarks, history)
                (bookmarks, history) = ([], [])
                out.append(place)
            }
            return out
        }
    }

    /// Pinned tabs inside Zen's folders, folders inside folders. A folder sits where its first tab was.
    private static func tree(_ tabs: [[String: Any]], folders: [[String: Any]]) -> [AlborPlaceNode] {
        let byID = Dictionary(folders.compactMap { f in (f["id"] as? String).map { ($0, f) } }, uniquingKeysWith: { a, _ in a })
        func parent(_ id: String) -> String? { (byID[id]?["parentId"] as? String).flatMap { byID[$0] == nil ? nil : $0 } }
        func path(_ id: String?) -> [String] {
            var out: [String] = [], at = id
            while let one = at, byID[one] != nil, !out.contains(one) { out.insert(one, at: 0); at = parent(one) }
            return out
        }
        final class Box { var order: [Any] = []; var kids: [String: Box] = [:] }
        let top = Box()
        for raw in tabs {
            guard let node = tab(raw) else { continue }
            var box = top
            for step in path(raw["groupId"] as? String) {
                if box.kids[step] == nil { box.kids[step] = Box(); box.order.append(step) }
                box = box.kids[step]!
            }
            box.order.append(node)
        }
        func nodes(_ box: Box) -> [AlborPlaceNode] {
            box.order.compactMap { one in
                if let node = one as? AlborPlaceNode { return node }
                guard let id = one as? String, let kid = box.kids[id] else { return nil }
                let name = byID[id]?["name"] as? String ?? ""
                return .folder(title: name.isEmpty ? "Folder" : name, color: nil, children: nodes(kid))
            }
        }
        return nodes(top)
    }

    static func look(_ theme: [String: Any]?) -> AlborPlaceLook {
        var out = AlborPlaceLook()
        let dots = theme?["gradientColors"] as? [[String: Any]] ?? []
        let ordered = dots.filter { $0["isPrimary"] as? Bool == true } + dots.filter { $0["isPrimary"] as? Bool != true }
        out.colors = ordered.compactMap { dot in
            if let c = dot["c"] as? [NSNumber], c.count >= 3 {
                let byte = { (n: NSNumber) in Int(min(255, max(0, n.doubleValue)).rounded()) }
                return String(format: "#%02X%02X%02X", byte(c[0]), byte(c[1]), byte(c[2]))
            }
            guard let text = dot["c"] as? String, text.range(of: "^#[0-9A-Fa-f]{6}", options: .regularExpression) != nil else { return nil }
            return String(text.prefix(7)).uppercased()
        }
        out.grain = min(1, max(0, (theme?["texture"] as? NSNumber)?.doubleValue ?? 0))
        out.texture = theme?["textureType"] as? String
        return out
    }

    /// Zen's icons are an emoji or one of its own drawings, by file name.
    static func icon(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        guard raw.hasSuffix(".svg") else { return raw.count <= 2 ? raw : nil }
        return icons[String((raw as NSString).lastPathComponent.dropLast(4))]
    }

    /// Every drawing Zen offers (its zen-icons/common/selectable, 26 Dec 2026) but its circle, which is Albor's plain dot:
    /// the picker's own symbol where it has one, the matching emoji where it doesn't.
    static let icons = [
        "airplane": "airplane", "american-football": "football", "baseball": "⚾", "basket": "🧺", "bed": "🛏️", "bell": "bell",
        "book": "book", "bookmark": "bookmark", "briefcase": "briefcase", "brush": "paintbrush", "bug": "ladybug", "build": "hammer",
        "cafe": "cup.and.saucer", "call": "phone", "card": "creditcard", "chat": "bubble.left", "checkbox": "checklist", "cloud": "cloud",
        "code": "chevron.left.forwardslash.chevron.right", "coins": "dollarsign.circle", "construct": "wrench.and.screwdriver",
        "cutlery": "fork.knife", "egg": "🥚", "extension-puzzle": "puzzlepiece", "eye": "eyes", "fast-food": "🍔", "fish": "fish",
        "flag": "flag", "flame": "flame", "flask": "🧪", "folder": "folder", "game-controller": "gamecontroller", "globe": "globe",
        "globe-1": "globe", "grid-2x2": "square.grid.3x3", "grid-3x3": "square.grid.3x3", "heart": "heart", "ice-cream": "🍦",
        "image": "photo", "inbox": "tray.full", "key": "key", "layers": "books.vertical", "leaf": "leaf", "lightning": "bolt",
        "location": "location", "lock-closed": "lock", "logo-github": "chevron.left.forwardslash.chevron.right", "logo-rss": "newspaper",
        "logo-usd": "dollarsign.circle", "mail": "envelope", "map": "map", "megaphone": "megaphone", "moon": "moon", "music": "music.note",
        "navigate": "paperplane", "nuclear": "☢️", "page": "doc.text", "palette": "paintpalette", "paw": "pawprint", "people": "person.2",
        "pizza": "🍕", "planet": "🪐", "present": "gift", "rocket": "🚀", "school": "graduationcap", "shapes": "scribble", "shirt": "👕",
        "skull": "💀", "square": "⬜", "squares": "square.grid.3x3", "star": "star", "star-1": "star", "stats-chart": "chart.line.uptrend.xyaxis",
        "sun": "sun.max", "tada": "🎉", "terminal": "terminal", "ticket": "🎟️", "time": "clock", "trash": "trash", "triangle": "🔺",
        "video": "video", "volume-high": "speaker.wave.2", "wallet": "creditcard", "warning": "⚠️", "water": "drop", "weight": "dumbbell",
    ]

    // MARK: Bookmarks and history

    /// A profile's bookmarks (the toolbar at the top, the rest in folders; tags left out) and its pages.
    static func kept(_ profile: URL, since cutoff: Date, limit: Int = 5000) -> ([ChromeBookmark], [AlborVisit]) {
        AlborCopiedDB.with(profile.appendingPathComponent("places.sqlite")) { db in
            let all = AlborCopiedDB.rows(db, """
                SELECT b.id AS id, b.type AS type, b.parent AS parent, b.title AS title, b.guid AS guid, p.url AS url
                FROM moz_bookmarks b LEFT JOIN moz_places p ON p.id = b.fk ORDER BY b.parent, b.position
                """)
            var children: [Int64: [[String: Any]]] = [:], roots: [String: Int64] = [:]
            for row in all {
                guard let id = row["id"] as? Int64, let parent = row["parent"] as? Int64 else { continue }
                children[parent, default: []].append(row)
                if let guid = row["guid"] as? String { roots[guid] = id }
            }
            var marks: [ChromeBookmark] = [], walked = Set<Int64>()
            func walk(_ id: Int64, path: [String], onBar: Bool) {
                guard walked.insert(id).inserted else { return }
                for row in children[id] ?? [] {
                    let title = row["title"] as? String ?? ""
                    if row["type"] as? Int64 == 2, let folder = row["id"] as? Int64 {
                        walk(folder, path: path + [title.isEmpty ? "Folder" : title], onBar: onBar)
                    } else if row["type"] as? Int64 == 1, let url = row["url"] as? String, alborIsWeb(url) {
                        marks.append(ChromeBookmark(title: title.isEmpty ? url : title, url: url,
                                                    folder: path.isEmpty ? nil : path.joined(separator: " › "), onBar: onBar))
                    }
                }
            }
            for (guid, path) in [("toolbar_____", []), ("menu________", ["Bookmarks Menu"]), ("unfiled_____", ["Other bookmarks"]),
                                 ("mobile______", ["Mobile bookmarks"])] {
                if let id = roots[guid] { walk(id, path: path, onBar: path.isEmpty) }
            }
            // Microseconds since 1970.
            let visits = AlborCopiedDB.rows(db, """
                SELECT url, title, last_visit_date AS time FROM moz_places
                WHERE hidden = 0 AND last_visit_date > \(Int64(cutoff.timeIntervalSince1970 * 1_000_000)) AND url LIKE 'http%'
                ORDER BY last_visit_date DESC LIMIT \(limit)
                """).compactMap { row -> AlborVisit? in
                guard let url = row["url"] as? String, alborIsWeb(url), let micros = row["time"] as? Int64 else { return nil }
                return AlborVisit(url: url, title: row["title"] as? String ?? "", date: Date(timeIntervalSince1970: Double(micros) / 1_000_000))
            }
            return (marks, visits)
        } ?? ([], [])
    }
}
