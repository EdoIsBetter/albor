// Licensed under GPL-3.0. See LICENSE.
//
//  AlborChromeImport.swift
//  Albor
//
//  Moving over from Google Chrome (28 Nov 2026): bookmarks (the Bookmarks JSON file), history
//  (the History SQLite database, read from a copy because Chrome keeps it locked), the open tabs
//  (asked of a running Chrome over Apple Events) and passwords (the CSV Chrome exports, saved to
//  the login keychain like Albor's own). Everything is read from the chosen Chrome profile.
//

import AppKit
import Foundation
import NookTabsCore
import NookWeb
import SQLite3

struct ChromeProfile: Identifiable, Hashable {
    let directory: String   // "Default", "Profile 1", ...
    let name: String
    var id: String { directory }
}

struct ChromeBookmark {
    let title: String
    let url: String
    /// The bookmark's folder path under its root, nil at the root itself.
    let folder: String?
    /// On the bookmarks bar (rather than Other or Mobile bookmarks).
    let onBar: Bool
}

enum AlborChromeImport {
    static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Google/Chrome")
    /// Dia keeps its spaces as Chromium profiles, in the same formats as Chrome.
    static let diaRoot = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Dia/User Data")

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: root.path) }

    /// The profiles from Chrome's Local State, Default first; Default alone when that can't be read.
    static func profiles(root: URL = root) -> [ChromeProfile] {
        let fallback = [ChromeProfile(directory: "Default", name: "Default")]
        guard let data = try? Data(contentsOf: root.appendingPathComponent("Local State")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cache = (json["profile"] as? [String: Any])?["info_cache"] as? [String: Any], !cache.isEmpty
        else { return FileManager.default.fileExists(atPath: root.path) ? fallback : [] }
        return cache.compactMap { key, value -> ChromeProfile? in
            guard FileManager.default.fileExists(atPath: root.appendingPathComponent(key).path) else { return nil }
            let name = (value as? [String: Any])?["name"] as? String ?? key
            return ChromeProfile(directory: key, name: name)
        }
        .sorted { ($0.directory == "Default" ? 0 : 1, $0.directory) < ($1.directory == "Default" ? 0 : 1, $1.directory) }
    }

    // MARK: Bookmarks

    static func bookmarks(_ profile: ChromeProfile, root: URL = root) -> [ChromeBookmark] {
        let file = root.appendingPathComponent(profile.directory).appendingPathComponent("Bookmarks")
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let roots = json["roots"] as? [String: Any] else { return [] }
        var out: [ChromeBookmark] = []
        func walk(_ node: [String: Any], path: [String], onBar: Bool) {
            if node["type"] as? String == "url" {
                if let url = node["url"] as? String, url.hasPrefix("http") {
                    out.append(ChromeBookmark(title: node["name"] as? String ?? url, url: url,
                                              folder: path.isEmpty ? nil : path.joined(separator: " › "), onBar: onBar))
                }
                return
            }
            for child in node["children"] as? [[String: Any]] ?? [] {
                let isFolder = child["type"] as? String == "folder"
                walk(child, path: isFolder ? path + [child["name"] as? String ?? "Folder"] : path, onBar: onBar)
            }
        }
        if let bar = roots["bookmark_bar"] as? [String: Any] { walk(bar, path: [], onBar: true) }
        if let other = roots["other"] as? [String: Any] { walk(other, path: ["Other bookmarks"], onBar: false) }
        if let synced = roots["synced"] as? [String: Any] { walk(synced, path: ["Mobile bookmarks"], onBar: false) }
        return out
    }

    // MARK: History

    struct Visit { let url: String; let title: String; let date: Date }

    /// The most recently visited pages (up to `limit`), newest first.
    static func history(_ profile: ChromeProfile, root: URL = root, limit: Int = 5000) -> [Visit] {
        let source = root.appendingPathComponent(profile.directory).appendingPathComponent("History")
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("albor-chrome-history-\(UUID().uuidString).sqlite")
        guard (try? FileManager.default.copyItem(at: source, to: copy)) != nil else { return [] }
        defer { try? FileManager.default.removeItem(at: copy) }
        var db: OpaquePointer?
        guard sqlite3_open_v2(copy.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_close(db) }
        var statement: OpaquePointer?
        let sql = "SELECT url, title, last_visit_time FROM urls WHERE hidden = 0 ORDER BY last_visit_time DESC LIMIT \(limit)"
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }
        var visits: [Visit] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let urlC = sqlite3_column_text(statement, 0) else { continue }
            let url = String(cString: urlC)
            guard url.hasPrefix("http") else { continue }
            let title = sqlite3_column_text(statement, 1).map { String(cString: $0) } ?? ""
            // Microseconds since 1 Jan 1601.
            let micros = sqlite3_column_int64(statement, 2)
            let date = Date(timeIntervalSince1970: Double(micros) / 1_000_000 - 11_644_473_600)
            visits.append(Visit(url: url, title: title, date: date))
        }
        return visits
    }

    // MARK: Open tabs

    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").isEmpty
    }

    /// The open tabs of a running Chrome, window by window. Asks permission the first time (macOS
    /// Automation). Empty when Chrome is closed or permission is refused.
    static func openTabs() -> [String] {
        guard isRunning else { return [] }
        let source = """
            set out to ""
            tell application "Google Chrome"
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

    // MARK: Passwords

    /// Saves every login in Chrome's exported CSV (name,url,username,password[,note]) to the keychain.
    /// Returns how many were saved.
    static func importPasswords(csv file: URL) -> Int {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return 0 }
        let rows = parseCSV(text)
        guard let header = rows.first?.map({ $0.lowercased() }),
              let urlIndex = header.firstIndex(of: "url"),
              let userIndex = header.firstIndex(of: "username"),
              let passIndex = header.firstIndex(of: "password") else { return 0 }
        var saved = 0
        for row in rows.dropFirst() where row.count > max(urlIndex, userIndex, passIndex) {
            guard let host = URL(string: row[urlIndex])?.host, !row[passIndex].isEmpty else { continue }
            switch AlborPasswordStore.save(host: host, account: row[userIndex], password: row[passIndex]) {
            case .saved, .updated, .unchanged: saved += 1
            case .failed: break
            }
        }
        return saved
    }

    /// RFC 4180: commas, quotes doubled inside quoted fields, newlines inside quotes.
    private static func parseCSV(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = ""
        var quoted = false
        var chars = Array(text.unicodeScalars)[...]
        while let c = chars.popFirst() {
            if quoted {
                if c == "\"" {
                    if chars.first == "\"" { field.unicodeScalars.append("\""); chars.removeFirst() } else { quoted = false }
                } else { field.unicodeScalars.append(c) }
            } else {
                switch c {
                case "\"": quoted = true
                case ",": row.append(field); field = ""
                case "\n", "\r":
                    if c == "\r", chars.first == "\n" { chars.removeFirst() }
                    row.append(field); field = ""
                    if row != [""] { rows.append(row) }
                    row = []
                default: field.unicodeScalars.append(c)
                }
            }
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }
}

extension BrowserManager {
    /// Brings the chosen parts of a Chrome profile into the current (first) space. Returns a short
    /// summary for the done screen.
    func importChromeData(profile: ChromeProfile, bookmarks: Bool, history: Bool, openTabs: [String],
                          root: URL = AlborChromeImport.root, into space: UUID? = nil) async -> String {
        var parts: [String] = []
        guard let window = importWindow, let spaceID = space ?? importSpaceID(window) else { return "" }

        if bookmarks {
            let all = AlborChromeImport.bookmarks(profile, root: root)
            // The bar's own links become favorites (12 at most, the rest in a folder); every folder
            // becomes a pinned folder, in Chrome's order.
            let barLinks = all.filter { $0.onBar && $0.folder == nil }
            importTabs(barLinks.prefix(12).map(\.url), into: .favorites(spaceID: spaceID), window: window)
            var groups: [(String, [ChromeBookmark])] = []
            if barLinks.count > 12 { groups.append(("Bookmarks bar", Array(barLinks.dropFirst(12)))) }
            var order: [String] = []
            var byFolder: [String: [ChromeBookmark]] = [:]
            for mark in all where mark.folder != nil {
                if byFolder[mark.folder!] == nil { order.append(mark.folder!) }
                byFolder[mark.folder!, default: []].append(mark)
            }
            groups += order.map { ($0, byFolder[$0]!) }
            for (name, marks) in groups.reversed() {
                guard let folderID = tabs.createFolder(title: name, in: .pinned(spaceID: spaceID), after: nil) else { continue }
                importTabs(marks.map(\.url), into: .folder(itemID: folderID), window: window)
            }
            if !all.isEmpty { parts.append("\(all.count) bookmarks") }
        }

        if history {
            let visits = AlborChromeImport.history(profile, root: root)
            let profileId = historyManager.currentProfileId
            historyManager.importVisits(visits.compactMap { visit in
                guard let url = URL(string: visit.url) else { return nil }
                return HistoryVisit(url: url, title: visit.title, timestamp: visit.date, tabId: nil, profileId: profileId)
            })
            if !visits.isEmpty { parts.append("\(visits.count) pages of history") }
        }

        if !openTabs.isEmpty {
            importTabs(openTabs, into: .tabs(spaceID: spaceID), window: window)
            parts.append("\(openTabs.count) open tabs")
        }
        return parts.isEmpty ? "Nothing to bring over." : "Brought over " + ListFormatter.localizedString(byJoining: parts) + "."
    }
}


extension BrowserManager {
    /// Albor (28 Nov 2026): Dia's spaces are Chromium profiles. Each becomes an Albor space with
    /// the same name, holding that profile's bookmarks; its history joins Albor's. The starter
    /// space onboarding made goes, as with Arc.
    func importDiaSpaces() async -> String {
        let profiles = AlborChromeImport.profiles(root: AlborChromeImport.diaRoot)
        guard !profiles.isEmpty else { return "Dia's data wasn't found on this Mac." }
        let starters = nookSettings?.didFinishOnboarding == false
            ? tabs.orderedSpaces.filter { space in
                !space.isAgent && tabs.items(inSpace: space.id).allSatisfy {
                    $0.parent == .tabs(spaceID: space.id) && $0.url?.host == TabsController.homeURL.host
                }
            }.map(\.id) : []
        let accents = ["#E8955A", "#5A8DE8", "#5AB87A", "#C56BD6", "#E8C35A", "#5AC4C4", "#E86B6B"]
        var last = tabs.orderedSpaces.last { !$0.isAgent }?.id
        var made = 0
        for (index, profile) in profiles.enumerated() {
            guard let spaceID = tabs.createSpace(name: profile.name, icon: "", accentHex: accents[index % accents.count],
                                                 after: last, profileName: profile.name) else { continue }
            last = spaceID
            made += 1
            _ = await importChromeData(profile: profile, bookmarks: true, history: true, openTabs: [],
                                       root: AlborChromeImport.diaRoot, into: spaceID)
        }
        if made > 0 { starters.forEach { tabs.deleteSpace($0) } }
        return made == 1 ? "Brought over 1 space from Dia." : "Brought over \(made) spaces from Dia."
    }
}
