// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSafariImport.swift
//  Albor
//
//  Albor (owner, 12 Dec 2026): Safari read directly, profile by profile, so each Safari profile
//  becomes a space of its own. Safari keeps its profiles, tab groups and open tabs in
//  SafariTabs.db, each profile's history in its own History.db, and one set of bookmarks shared by
//  every profile in Bookmarks.plist. All of it sits behind macOS's Full Disk Access, like Chrome's.
//

import AppKit
import Foundation

/// Safari keeps a profile's colour as an archived WBSNamedColorOption: a name and red, green, blue
/// components, stored as text ("0.307263"). Read from the archive's plain structure; a colour
/// named "clear" means the profile has none.
enum SafariColor {
    static func decode(_ data: Data) -> (Double, Double, Double)? {
        guard let archive = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let objects = archive["$objects"] as? [Any] else { return nil }
        /// An archive reference prints as "<CFKeyedArchiverUID …>{value = N}".
        func resolve(_ ref: Any?) -> Any? {
            guard let ref else { return nil }
            let text = String(describing: ref)
            guard let range = text.range(of: #"value = (\d+)"#, options: .regularExpression),
                  let index = Int(text[range].dropFirst(8)), objects.indices.contains(index) else { return ref }
            return objects[index]
        }
        guard let root = resolve((archive["$top"] as? [String: Any])?["root"]) as? [String: Any],
              (resolve(root["colorName"]) as? String) != "clear" else { return nil }
        func component(_ key: String) -> Double? {
            switch resolve(root[key]) {
            case let n as NSNumber: return n.doubleValue
            case let t as String: return Double(t)
            default: return nil
            }
        }
        guard let r = component("redComponent"), let g = component("greenComponent"), let b = component("blueComponent")
        else { return nil }
        return (r, g, b)
    }
}

enum AlborSafariImport {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let container = home.appendingPathComponent("Library/Containers/com.apple.Safari/Data/Library/Safari")
    static let legacy = home.appendingPathComponent("Library/Safari")
    static var tabsDB: URL { container.appendingPathComponent("SafariTabs.db") }

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: "/Applications/Safari.app") }

    /// Whether macOS lets Albor read Safari's files (Full Disk Access).
    static func access() -> AlborChromeImport.Access {
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: legacy.path)
            return FileManager.default.fileExists(atPath: tabsDB.path) || FileManager.default.fileExists(atPath: legacy.appendingPathComponent("History.db").path)
                ? .readable : .missing
        } catch {
            return isInstalled ? .blocked : .missing
        }
    }

    // MARK: Profiles

    /// Safari's profiles in its own order, the default one ("Personal") first. Each carries its
    /// colour (Settings › Profiles) and its symbol.
    struct Profile: Identifiable, Hashable {
        let rowID: Int64
        let name: String
        let isDefault: Bool
        let serverID: String?
        let externalUUID: String?
        let colorHex: String?
        let symbol: String?
        /// The bookmarks folder this profile shows as its Favourites (its ServerID in Bookmarks.plist).
        let favoritesFolder: String?
        var id: Int64 { rowID }
    }

    static func profiles() -> [Profile] {
        AlborCopiedDB.with(tabsDB) { db -> [Profile] in
            let colors: [Int64: String] = Dictionary(AlborCopiedDB.rows(db, "SELECT parent, value FROM settings WHERE key = 'ProfileColor' AND COALESCE(deleted, 0) = 0")
                .compactMap { row -> (Int64, String)? in
                    guard let parent = row["parent"] as? Int64, let data = row["value"] as? Data,
                          let rgb = SafariColor.decode(data) else { return nil }
                    return (parent, String(format: "#%02X%02X%02X", Int(rgb.0 * 255), Int(rgb.1 * 255), Int(rgb.2 * 255)))
                }, uniquingKeysWith: { first, _ in first })
            let found = AlborCopiedDB.rows(db, """
                SELECT id, title, external_uuid, server_id, extra_attributes FROM bookmarks
                WHERE type = 1 AND subtype = 2 AND COALESCE(deleted, 0) = 0 ORDER BY order_index, id
                """).compactMap { row -> Profile? in
                guard let id = row["id"] as? Int64 else { return nil }
                let external = row["external_uuid"] as? String
                let server = row["server_id"] as? String
                let isDefault = external == "DefaultProfile" || server == "DefaultProfile"
                let extra = (row["extra_attributes"] as? Data).flatMap {
                    try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any]
                }
                let title = (row["title"] as? String ?? "").trimmingCharacters(in: .whitespaces)
                let symbol = (extra?["SymbolImageName"] as? String).flatMap {
                    NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil ? nil : $0
                }
                return Profile(rowID: id, name: title.isEmpty ? (isDefault ? "Personal" : "Profile") : title,
                               isDefault: isDefault, serverID: server, externalUUID: external,
                               colorHex: colors[id], symbol: symbol,
                               favoritesFolder: extra?["CustomFavoritesFolderServerID"] as? String)
            }
            return found.filter(\.isDefault) + found.filter { !$0.isDefault }
        } ?? []
    }

    // MARK: History

    static func historyFile(_ profile: Profile) -> URL? {
        let fm = FileManager.default
        if profile.isDefault {
            let file = legacy.appendingPathComponent("History.db")
            return fm.fileExists(atPath: file.path) ? file : nil
        }
        // The folder is named after the profile's server_id (seen on Safari 27), or its external_uuid.
        for name in [profile.serverID, profile.externalUUID].compactMap({ $0 }) {
            let file = container.appendingPathComponent("Profiles/\(name)/History.db")
            if fm.fileExists(atPath: file.path) { return file }
        }
        return nil
    }

    /// The most recently visited pages (up to `limit`), newest first.
    static func history(_ profile: Profile, limit: Int = 5000) -> [AlborVisit] {
        guard let file = historyFile(profile) else { return [] }
        return AlborCopiedDB.with(file) { db in
            AlborCopiedDB.rows(db, """
                SELECT i.url AS url, v.title AS title, MAX(v.visit_time) AS time FROM history_items i
                JOIN history_visits v ON v.history_item = i.id
                GROUP BY i.id ORDER BY time DESC LIMIT \(limit)
                """).compactMap { row -> AlborVisit? in
                guard let url = row["url"] as? String, url.hasPrefix("http") else { return nil }
                let seconds = (row["time"] as? Double) ?? Double(row["time"] as? Int64 ?? 0)
                // Seconds since 1 Jan 2001.
                return AlborVisit(url: url, title: row["title"] as? String ?? "",
                                               date: Date(timeIntervalSinceReferenceDate: seconds))
            }
        } ?? []
    }

    // MARK: Tabs

    struct Tabs { var open: [String] = []; var groups: [(name: String, urls: [String])] = [] }

    /// A profile's saved tabs: its named tab groups, and the tabs of its unnamed (window) groups.
    /// The default profile's groups sit at Safari's root; another profile's under its own row.
    static func tabs(_ profile: Profile) -> Tabs {
        AlborCopiedDB.with(tabsDB) { db -> Tabs in
            let all = AlborCopiedDB.rows(db, """
                SELECT id, parent, type, subtype, hidden, title, url FROM bookmarks
                WHERE COALESCE(deleted, 0) = 0 ORDER BY parent, order_index, id
                """)
            var children: [Int64: [[String: Any]]] = [:]
            for row in all { if let parent = row["parent"] as? Int64 { children[parent, default: []].append(row) } }
            let top: [[String: Any]] = profile.isDefault
                ? (children[0] ?? []).filter { ($0["subtype"] as? Int64 ?? 0) != 2 }
                : children[profile.rowID] ?? []
            var result = Tabs()
            func urls(in folder: Int64) -> [String] {
                (children[folder] ?? []).filter { ($0["type"] as? Int64) == 0 }
                    .compactMap { $0["url"] as? String }.filter { $0.hasPrefix("http") }
            }
            func visit(_ folder: [String: Any]) {
                guard (folder["type"] as? Int64) == 1, (folder["hidden"] as? Int64 ?? 0) == 0,
                      let id = folder["id"] as? Int64 else { return }
                let title = (folder["title"] as? String ?? "").trimmingCharacters(in: .whitespaces)
                let unnamed = (folder["subtype"] as? Int64) == 3 || title.isEmpty || ["local", "private"].contains(title.lowercased())
                guard title.lowercased() != "private" else { return }
                let pages = urls(in: id)
                if unnamed { result.open += pages } else if !pages.isEmpty { result.groups.append((title, pages)) }
                (children[id] ?? []).forEach(visit)
            }
            top.forEach(visit)
            return result
        } ?? Tabs()
    }

    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").isEmpty
    }

    /// The open tabs of a running Safari, window by window (macOS asks once to let Albor see them).
    static func openTabs() -> [String] {
        guard isRunning else { return [] }
        let source = """
            set out to ""
            tell application "Safari"
                repeat with w in windows
                    repeat with t in tabs of w
                        set out to out & (URL of t) & linefeed
                    end repeat
                end repeat
            end tell
            return out
            """
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue ?? ""
        return result.split(separator: "\n").map(String.init).filter { $0.hasPrefix("http") }
    }

    // MARK: Bookmarks

    /// Safari's bookmarks, one set for every profile. Each profile's Favourites folder goes to that
    /// profile (at the top, so it shows on Albor's bookmarks bar); the rest goes to the default
    /// profile: the Favourites Bar at the top, the Bookmarks Menu and Reading List as folders.
    static func bookmarks(for profiles: [Profile]) -> [Int64: [ChromeBookmark]] {
        guard let data = try? Data(contentsOf: legacy.appendingPathComponent("Bookmarks.plist")),
              let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return [:] }
        func serverID(_ node: [String: Any]) -> String? { (node["Sync"] as? [String: Any])?["ServerID"] as? String }
        func isFolder(_ node: [String: Any]) -> Bool { node["WebBookmarkType"] as? String == "WebBookmarkTypeList" }
        func walk(_ node: [String: Any], path: [String], onBar: Bool, into out: inout [ChromeBookmark]) {
            for child in node["Children"] as? [[String: Any]] ?? [] {
                if isFolder(child) {
                    walk(child, path: path + [child["Title"] as? String ?? "Folder"], onBar: onBar, into: &out)
                } else if let url = child["URLString"] as? String, url.hasPrefix("http") {
                    let title = (child["URIDictionary"] as? [String: Any])?["title"] as? String ?? url
                    out.append(ChromeBookmark(title: title, url: url,
                                              folder: path.isEmpty ? nil : path.joined(separator: " › "), onBar: onBar))
                }
            }
        }
        var result: [Int64: [ChromeBookmark]] = [:]
        let byFolder = Dictionary(profiles.compactMap { p in p.favoritesFolder.map { ($0, p.rowID) } }, uniquingKeysWith: { a, _ in a })
        let main = (profiles.first(where: \.isDefault) ?? profiles.first)?.rowID
        for child in root["Children"] as? [[String: Any]] ?? [] {
            guard isFolder(child) else { continue }
            let title = child["Title"] as? String ?? ""
            if let owner = serverID(child).flatMap({ byFolder[$0] }) {
                walk(child, path: [], onBar: true, into: &result[owner, default: []])
                continue
            }
            guard let main else { continue }
            switch title {
            case "BookmarksBar": walk(child, path: [], onBar: true, into: &result[main, default: []])
            case "BookmarksMenu": walk(child, path: ["Bookmarks Menu"], onBar: false, into: &result[main, default: []])
            case "com.apple.ReadingList": walk(child, path: ["Reading List"], onBar: false, into: &result[main, default: []])
            default: walk(child, path: [title.isEmpty ? "Folder" : title], onBar: false, into: &result[main, default: []])
            }
        }
        return result
    }
}
