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

    /// Albor: whether macOS lets Albor read Chrome's files. Chrome's folder is protected; without
    /// the "data from other apps" permission every read fails, which used to show one profile and
    /// "Nothing to bring over" instead of saying why.
    enum Access { case readable, blocked, missing }
    static func access(root: URL = root) -> Access {
        guard FileManager.default.fileExists(atPath: root.path) else { return .missing }
        do {
            _ = try Data(contentsOf: root.appendingPathComponent("Local State"))
            return .readable
        } catch let error as NSError {
            let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError
            let denied = error.code == NSFileReadNoPermissionError
                || (underlying?.domain == NSPOSIXErrorDomain && (underlying?.code == Int(EPERM) || underlying?.code == Int(EACCES)))
            return denied ? .blocked : .readable
        }
    }

    /// System Settings › Privacy & Security › Full Disk Access, which always covers Chrome's files.
    static let fullDiskAccessURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!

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
            guard let host = AlborPasswordStore.secureHost(URL(string: row[urlIndex])), !row[passIndex].isEmpty else { continue }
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
            // Albor (bookmarks spec): bookmarks stay bookmarks, folders kept; the bar's own links
            // at the top level, so they show on the bookmarks bar.
            let added = importBookmarks(all, into: spaceID)
            if added > 0 { parts.append("\(added) bookmarks") }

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


/// Albor (3 Dec 2026): Dia, read through its own AppleScript dictionary. Its tabs database is
/// encrypted with a key other apps can't read, but a running Dia answers for every space
/// ("profile", a space of tabs): its name and its tabs, favourites first. Colours and history
/// come from the profile folders, matched by position (Local State's profiles_order).
enum AlborDiaImport {
    struct Tab { let title: String; let url: String; let pinned: Bool }
    struct Space { let name: String; let directory: String?; let colorHex: String?; let tabs: [Tab] }

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: AlborChromeImport.diaRoot.path) }

    /// Every space in Dia's front window, in Dia's order. Nil when Dia couldn't be asked (not
    /// running with a window, or Automation permission refused).
    static func spaces() -> [Space]? {
        // Fields split by US (31), tabs by RS (30), a space's name from its tabs by GS (29), spaces
        // ended by FS (28): none of them appear in titles or URLs.
        let source = """
            set us to (ASCII character 31)
            set rs to (ASCII character 30)
            set gs to (ASCII character 29)
            set fs to (ASCII character 28)
            set out to ""
            tell application "Dia"
                if (count of windows) = 0 then return "NOWINDOW"
                repeat with p in profiles of window 1
                    set out to out & (name of p) & gs
                    repeat with t in tabs of p
                        set u to URL of t
                        if u is missing value then set u to ""
                        set out to out & (title of t) & us & u & us & ((isPinned of t) as text) & rs
                    end repeat
                    set out to out & fs
                end repeat
            end tell
            return out
            """
        var error: NSDictionary?
        guard let result = NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue,
              error == nil, result != "NOWINDOW" else { return nil }
        let order = profileOrder()
        let blocks = result.components(separatedBy: "\u{1C}").filter { !$0.isEmpty }
        return blocks.enumerated().map { index, block in
            let parts = block.components(separatedBy: "\u{1D}")
            let name = parts.first ?? "Space"
            let rows = (parts.count > 1 ? parts[1] : "").components(separatedBy: "\u{1E}").filter { !$0.isEmpty }
            let tabs = rows.compactMap { row -> Tab? in
                let f = row.components(separatedBy: "\u{1F}")
                guard f.count >= 3, f[1].hasPrefix("http") else { return nil }
                return Tab(title: f[0], url: f[1], pinned: f[2] == "true")
            }
            let directory = index < order.count ? order[index] : nil
            return Space(name: name, directory: directory, colorHex: directory.flatMap { colorHex(directory: $0) }, tabs: tabs)
        }
    }

    private static func localState(root: URL = AlborChromeImport.diaRoot) -> [String: Any]? {
        guard let data = try? Data(contentsOf: root.appendingPathComponent("Local State")) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// Profile folders in Dia's own order ("Default", "Profile 5", ...).
    static func profileOrder() -> [String] {
        (localState()?["profile"] as? [String: Any])?["profiles_order"] as? [String] ?? []
    }

    /// The space's colour: the profile's colour seed (a signed ARGB integer) as #RRGGBB. Chrome
    /// keeps it the same way (pass its `root`).
    static func colorHex(directory: String, root: URL = AlborChromeImport.diaRoot) -> String? {
        let cache = (localState(root: root)?["profile"] as? [String: Any])?["info_cache"] as? [String: Any]
        guard let seed = (cache?[directory] as? [String: Any])?["profile_color_seed"] as? Int else { return nil }
        return String(format: "#%06X", UInt32(truncatingIfNeeded: seed) & 0xFFFFFF)
    }
}

extension BrowserManager {
    /// Albor (owner, 4 Dec 2026): several Chrome profiles at once. One profile still goes into the
    /// current space (`importChromeData`); with more, each becomes a space named after it (merged into
    /// a same-named one, the onboarding starter space dropped), as the Dia import does. Open tabs, which
    /// Chrome doesn't tie to a profile, go to the first chosen profile's space.
    func importChromeProfiles(_ profiles: [ChromeProfile], bookmarks: Bool, history: Bool, openTabs: [String]) async -> String {
        guard profiles.count > 1 else {
            guard let only = profiles.first else { return "Nothing to bring over." }
            return await importChromeData(profile: only, bookmarks: bookmarks, history: history, openTabs: openTabs)
        }
        let starters = nookSettings?.didFinishOnboarding == false
            ? tabs.orderedSpaces.filter { space in
                !space.isAgent && tabs.items(inSpace: space.id).allSatisfy {
                    $0.parent == .tabs(spaceID: space.id) && $0.url?.host == TabsController.homeURL.host
                }
            }.map(\.id) : []
        let fallbackAccents = ["#5A8DE8", "#E8955A", "#5AB87A", "#C56BD6", "#E8C35A", "#5AC4C4", "#E86B6B"]
        var last = tabs.orderedSpaces.last { !$0.isAgent }?.id
        var made = 0, merged = 0
        var parts: [String] = []
        for (index, profile) in profiles.enumerated() {
            let spaceID: UUID
            if let existing = tabs.orderedSpaces.first(where: {
                !$0.isAgent && !starters.contains($0.id) && $0.name.caseInsensitiveCompare(profile.name) == .orderedSame
            }) {
                spaceID = existing.id
                merged += 1
            } else {
                let color = AlborDiaImport.colorHex(directory: profile.directory, root: AlborChromeImport.root)
                guard let created = tabs.createSpace(name: profile.name, icon: "",
                                                     accentHex: color ?? fallbackAccents[index % fallbackAccents.count],
                                                     after: last, profileName: profile.name) else { continue }
                spaceID = created
                last = created
                made += 1
            }
            let text = await importChromeData(profile: profile, bookmarks: bookmarks, history: history,
                                              openTabs: index == 0 ? openTabs : [], into: spaceID)
            if !text.isEmpty, text != "Nothing to bring over." { parts.append("\(profile.name): " + text) }
        }
        if made > 0 || merged > 0 { starters.forEach { tabs.deleteSpace($0) } }
        let head = [made > 0 ? (made == 1 ? "1 new space" : "\(made) new spaces") : nil,
                    merged > 0 ? (merged == 1 ? "1 space merged" : "\(merged) spaces merged") : nil].compactMap { $0 }
        return ([head.isEmpty ? nil : ListFormatter.localizedString(byJoining: head) + "."] + parts).compactMap { $0 }
            .joined(separator: "\n")
    }

    /// Brings Dia's spaces over: each space by name (merged into an Albor space of the same name),
    /// its pinned items as favourite tiles, its open tabs at the top of the space's list, its
    /// bookmarks (folders kept) and its history. Returns a summary for the user.
    func importDiaSpaces() async -> String {
        guard let window = importWindow else { return "Open a window first." }
        guard let spaces = AlborDiaImport.spaces() else {
            return AlborDiaImport.isInstalled
                ? "Open Dia with a window, then try again. The first time, allow Albor to control Dia."
                : "Dia wasn't found on this Mac."
        }
        let starters = nookSettings?.didFinishOnboarding == false
            ? tabs.orderedSpaces.filter { space in
                !space.isAgent && tabs.items(inSpace: space.id).allSatisfy {
                    $0.parent == .tabs(spaceID: space.id) && $0.url?.host == TabsController.homeURL.host
                }
            }.map(\.id) : []
        let fallbackAccents = ["#E8955A", "#5A8DE8", "#5AB87A", "#C56BD6", "#E8C35A", "#5AC4C4", "#E86B6B"]
        var last = tabs.orderedSpaces.last { !$0.isAgent }?.id
        var made = 0, merged = 0, favourites = 0, open = 0, pages = 0, marks = 0
        for (index, dia) in spaces.enumerated() {
            let spaceID: UUID
            if let existing = tabs.orderedSpaces.first(where: {
                !$0.isAgent && !starters.contains($0.id)
                    && $0.name.caseInsensitiveCompare(dia.name) == .orderedSame
            }) {
                spaceID = existing.id
                merged += 1
            } else {
                guard let created = tabs.createSpace(name: dia.name, icon: "",
                                                     accentHex: dia.colorHex ?? fallbackAccents[index % fallbackAccents.count],
                                                     after: last, profileName: dia.name) else { continue }
                spaceID = created
                last = created
                made += 1
            }
            // Skip pages the space already has, so importing twice doesn't double them.
            let have = Set(tabs.items(inSpace: spaceID).compactMap { $0.url.map(Self.diaPageKey) }
                           + tabs.favorites(of: spaceID).compactMap { $0.url.map(Self.diaPageKey) })
            let fresh = dia.tabs.filter { URL(string: $0.url).map { !have.contains(Self.diaPageKey($0)) } ?? false }
            let pinned = fresh.filter(\.pinned).map(\.url)
            let others = fresh.filter { !$0.pinned }.map(\.url)
            importTabs(pinned, into: .favorites(spaceID: spaceID), window: window)
            importTabs(others, into: .tabs(spaceID: spaceID), window: window)
            favourites += pinned.count
            open += others.count
            if let directory = dia.directory {
                marks += importBookmarks(AlborChromeImport.bookmarks(ChromeProfile(directory: directory, name: dia.name),
                                                                     root: AlborChromeImport.diaRoot), into: spaceID)
                let visits = AlborChromeImport.history(ChromeProfile(directory: directory, name: dia.name), root: AlborChromeImport.diaRoot)
                let profileId = historyManager.currentProfileId
                historyManager.importVisits(visits.compactMap { visit in
                    guard let url = URL(string: visit.url) else { return nil }
                    return HistoryVisit(url: url, title: visit.title, timestamp: visit.date, tabId: nil, profileId: profileId)
                })
                pages += visits.count
            }
        }
        if made > 0 || merged > 0 { starters.forEach { tabs.deleteSpace($0) } }
        var parts: [String] = []
        if made > 0 { parts.append(made == 1 ? "1 new space" : "\(made) new spaces") }
        if merged > 0 { parts.append(merged == 1 ? "1 space merged" : "\(merged) spaces merged") }
        if favourites > 0 { parts.append("\(favourites) favourites") }
        if open > 0 { parts.append("\(open) open tabs") }
        if marks > 0 { parts.append("\(marks) bookmarks") }
        if pages > 0 { parts.append("\(pages) pages of history") }
        return parts.isEmpty ? "Nothing new to bring over from Dia."
            : "Brought over " + ListFormatter.localizedString(byJoining: parts) + "."
    }

    /// Chrome-format bookmarks into Albor's bookmarks for a space, folder paths ("A › B") rebuilt,
    /// pages the space already has skipped. Returns how many were added.
    @discardableResult
    func importBookmarks(_ marks: [ChromeBookmark], into spaceID: UUID) -> Int {
        let store = AlborBookmarkStore.shared
        var have = Set(store.links(in: spaceID).compactMap { $0.url.map(AlborBookmarkStore.pageKey) })
        var folders: [String: UUID] = [:]
        func folder(for path: String?) -> UUID? {
            guard let path, !path.isEmpty else { return nil }
            if let id = folders[path] { return id }
            let names = path.components(separatedBy: " › ")
            let parent = folder(for: names.dropLast().joined(separator: " › "))
            let name = names.last ?? path
            let id = store.children(of: parent, in: spaceID).first { $0.isFolder && $0.title == name }?.id
                ?? store.addFolder(title: name, in: spaceID, folder: parent).id
            folders[path] = id
            return id
        }
        var added = 0
        for mark in marks {
            guard let url = URL(string: mark.url) else { continue }
            let key = AlborBookmarkStore.pageKey(url)
            guard !have.contains(key) else { continue }
            store.addLink(title: mark.title, url: url, in: spaceID, folder: folder(for: mark.folder))
            have.insert(key)
            added += 1
        }
        return added
    }

    /// One key for a page however its URL was written: no scheme, `www.` or trailing slash.
    fileprivate static func diaPageKey(_ url: URL) -> String {
        var key = (url.host ?? "") + url.path + (url.query.map { "?" + $0 } ?? "")
        if key.hasPrefix("www.") { key.removeFirst(4) }
        if key.hasSuffix("/") { key.removeLast() }
        return key.lowercased()
    }
}
