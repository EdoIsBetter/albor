// Licensed under GPL-3.0. See LICENSE.
//
//  AlborChromeImport.swift
//  Albor
//
//  Asking a running Chrome or Dia over Apple Events, macOS's lock on other browsers' files, and the passwords file
//  a browser exports. What is read from the files themselves is in AlborPlaces.swift, and where it goes in
//  AlborLanding.swift.
//

import AppKit
import Foundation
import NookWeb

enum AlborChromeImport {
    static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Google/Chrome")
    /// Dia keeps its spaces as Chromium profiles, in the same formats as Chrome.
    static let diaRoot = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Dia/User Data")

    /// Albor: whether macOS lets Albor read Chrome's files. Chrome's folder is protected; without
    /// the "data from other apps" permission every read fails, which used to show one profile and
    /// "Nothing to bring over" instead of saying why.
    enum Access { case readable, blocked, missing }
    static func access(root: URL = root, file: String = "Local State") -> Access {
        guard FileManager.default.fileExists(atPath: root.path) else { return .missing }
        do {
            _ = try Data(contentsOf: root.appendingPathComponent(file))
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
        return savePasswords(rows.dropFirst().filter { $0.count > max(urlIndex, userIndex, passIndex) }
            .map { ($0[urlIndex], $0[userIndex], $0[passIndex]) })
    }

    /// Saves each to the keychain, except where Albor already has a password for that site and name: the person's own
    /// newer one stays. Returns how many of them Albor now has.
    static func savePasswords(_ logins: [(site: String, user: String, password: String)]) -> Int {
        guard !logins.isEmpty else { return 0 }
        var have = Set(AlborPasswordStore.all().map { $0.host + "\u{1F}" + $0.account }), held = 0
        for login in logins {
            guard let host = AlborPasswordStore.secureHost(URL(string: login.site)), !login.password.isEmpty else { continue }
            let key = host + "\u{1F}" + login.user
            if have.contains(key) { held += 1; continue }
            guard AlborPasswordStore.save(host: host, account: login.user, password: login.password) != .failed else { continue }
            have.insert(key)
            held += 1
        }
        return held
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
        let cache = (AlborChromium.localState(AlborChromeImport.diaRoot)?["profile"] as? [String: Any])?["info_cache"] as? [String: Any]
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
            return Space(name: name, directory: directory, colorHex: directory.flatMap { AlborChromium.color(cache?[$0] as? [String: Any]) }, tabs: tabs)
        }
    }

    /// Profile folders in Dia's own order ("Default", "Profile 5", ...).
    static func profileOrder() -> [String] {
        (AlborChromium.localState(AlborChromeImport.diaRoot)?["profile"] as? [String: Any])?["profiles_order"] as? [String] ?? []
    }
}
