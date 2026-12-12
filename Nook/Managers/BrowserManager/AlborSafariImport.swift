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
import NookTabsCore
import NookWeb
import SQLite3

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

    // MARK: SQLite

    /// Opens a copy, since Safari keeps its databases open (and in WAL mode).
    static func withCopy<T>(of source: URL, _ body: (OpaquePointer) -> T) -> T? {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("albor-safari-\(UUID().uuidString)")
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil else { return nil }
        defer { try? fm.removeItem(at: dir) }
        let copy = dir.appendingPathComponent(source.lastPathComponent)
        guard (try? fm.copyItem(at: source, to: copy)) != nil else { return nil }
        for suffix in ["-wal", "-shm"] {
            let side = URL(fileURLWithPath: source.path + suffix)
            if fm.fileExists(atPath: side.path) { try? fm.copyItem(at: side, to: URL(fileURLWithPath: copy.path + suffix)) }
        }
        var db: OpaquePointer?
        guard sqlite3_open_v2(copy.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else { return nil }
        defer { sqlite3_close(db) }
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
        withCopy(of: tabsDB) { db -> [Profile] in
            let colors: [Int64: String] = Dictionary(rows(db, "SELECT parent, value FROM settings WHERE key = 'ProfileColor' AND COALESCE(deleted, 0) = 0")
                .compactMap { row -> (Int64, String)? in
                    guard let parent = row["parent"] as? Int64, let data = row["value"] as? Data,
                          let rgb = SafariColor.decode(data) else { return nil }
                    return (parent, String(format: "#%02X%02X%02X", Int(rgb.0 * 255), Int(rgb.1 * 255), Int(rgb.2 * 255)))
                }, uniquingKeysWith: { first, _ in first })
            let found = rows(db, """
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
    static func history(_ profile: Profile, limit: Int = 5000) -> [AlborChromeImport.Visit] {
        guard let file = historyFile(profile) else { return [] }
        return withCopy(of: file) { db in
            rows(db, """
                SELECT i.url AS url, v.title AS title, MAX(v.visit_time) AS time FROM history_items i
                JOIN history_visits v ON v.history_item = i.id
                GROUP BY i.id ORDER BY time DESC LIMIT \(limit)
                """).compactMap { row -> AlborChromeImport.Visit? in
                guard let url = row["url"] as? String, url.hasPrefix("http") else { return nil }
                let seconds = (row["time"] as? Double) ?? Double(row["time"] as? Int64 ?? 0)
                // Seconds since 1 Jan 2001.
                return AlborChromeImport.Visit(url: url, title: row["title"] as? String ?? "",
                                               date: Date(timeIntervalSinceReferenceDate: seconds))
            }
        } ?? []
    }

    // MARK: Tabs

    struct Tabs { var open: [String] = []; var groups: [(name: String, urls: [String])] = [] }

    /// A profile's saved tabs: its named tab groups, and the tabs of its unnamed (window) groups.
    /// The default profile's groups sit at Safari's root; another profile's under its own row.
    static func tabs(_ profile: Profile) -> Tabs {
        withCopy(of: tabsDB) { db -> Tabs in
            let all = rows(db, """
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

extension BrowserManager {
    /// Albor (owner, 12 Dec 2026): each chosen Safari profile becomes a space with its name, colour
    /// and symbol (merged into a same-named space; the onboarding starter space dropped), holding
    /// its bookmarks, history, saved tab groups and saved tabs. A running Safari's open tabs, which
    /// AppleScript doesn't tie to a profile, go to the first chosen profile's space.
    func importSafariProfiles(_ profiles: [AlborSafariImport.Profile], bookmarks: Bool, history: Bool,
                              tabs wantTabs: Bool, openTabs: [String]) async -> String {
        guard let window = importWindow else { return "Open a window first." }
        guard !profiles.isEmpty else { return "Nothing to bring over." }
        let starters = nookSettings?.didFinishOnboarding == false
            ? tabs.orderedSpaces.filter { space in
                !space.isAgent && tabs.items(inSpace: space.id).allSatisfy {
                    $0.parent == .tabs(spaceID: space.id) && $0.url?.host == TabsController.homeURL.host
                }
            }.map(\.id) : []
        let marks = bookmarks ? AlborSafariImport.bookmarks(for: AlborSafariImport.profiles()) : [:]
        let fallbackAccents = ["#5A8DE8", "#E8955A", "#5AB87A", "#C56BD6", "#E8C35A", "#5AC4C4", "#E86B6B"]
        var last = tabs.orderedSpaces.last { !$0.isAgent }?.id
        var made = 0, merged = 0, markCount = 0, pages = 0, tabCount = 0, groupCount = 0
        for (index, profile) in profiles.enumerated() {
            let spaceID: UUID
            if let existing = tabs.orderedSpaces.first(where: {
                !$0.isAgent && !starters.contains($0.id) && $0.name.caseInsensitiveCompare(profile.name) == .orderedSame
            }) {
                spaceID = existing.id
                merged += 1
            } else {
                guard let created = tabs.createSpace(name: profile.name, icon: profile.symbol ?? "",
                                                     accentHex: profile.colorHex ?? fallbackAccents[index % fallbackAccents.count],
                                                     after: last, profileName: profile.name) else { continue }
                spaceID = created
                last = created
                made += 1
            }
            if bookmarks { markCount += importBookmarks(marks[profile.rowID] ?? [], into: spaceID) }
            if history {
                let visits = AlborSafariImport.history(profile)
                let profileId = historyManager.currentProfileId
                historyManager.importVisits(visits.compactMap { visit in
                    guard let url = URL(string: visit.url) else { return nil }
                    return HistoryVisit(url: url, title: visit.title, timestamp: visit.date, tabId: nil, profileId: profileId)
                })
                pages += visits.count
            }
            if wantTabs {
                let saved = AlborSafariImport.tabs(profile)
                let open = (index == 0 ? openTabs : []) + saved.open
                importTabs(open, into: .tabs(spaceID: spaceID), window: window)
                tabCount += open.count
                for group in saved.groups.reversed() {
                    guard let folder = tabs.createFolder(title: group.name, in: .pinned(spaceID: spaceID), after: nil) else { continue }
                    importTabs(group.urls, into: .folder(itemID: folder), window: window)
                    groupCount += 1
                    tabCount += group.urls.count
                }
                tabs.setAllFolders(open: false, space: spaceID)
            }
        }
        if made > 0 || merged > 0 {
            if let first = tabs.orderedSpaces.first(where: { $0.name.caseInsensitiveCompare(profiles[0].name) == .orderedSame }),
               window.spaceID.map(starters.contains) ?? true {
                tabs.setSpace(first.id, in: window)
            }
            starters.forEach { tabs.deleteSpace($0) }
        }
        var parts: [String] = []
        if made > 0 { parts.append(made == 1 ? "1 new space" : "\(made) new spaces") }
        if merged > 0 { parts.append(merged == 1 ? "1 space merged" : "\(merged) spaces merged") }
        if markCount > 0 { parts.append("\(markCount) bookmarks") }
        if pages > 0 { parts.append("\(pages) pages of history") }
        if groupCount > 0 { parts.append(groupCount == 1 ? "1 tab group" : "\(groupCount) tab groups") }
        if tabCount > 0 { parts.append("\(tabCount) tabs") }
        return parts.isEmpty ? "Nothing new to bring over from Safari."
            : "Brought over " + ListFormatter.localizedString(byJoining: parts) + "."
    }
}
