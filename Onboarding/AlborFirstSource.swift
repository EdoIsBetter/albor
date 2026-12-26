// Licensed under GPL-3.0. See LICENSE.
//
//  AlborFirstSource.swift
//  Albor
//
//  The browsers a person can come from, where each keeps its things, and one call that reads them.
//  Folders, bundle ids and key names are Yab's (Apache License 2.0, Copyright 2026 Serafim Korablev) and,
//  for Opera, Ardia's (GPL-3.0).
//

import AppKit
import NookWeb

enum AlborFirstSource: String, CaseIterable, Identifiable {
    case chrome, safari, arc, dia, firefox, zen, brave, edge, vivaldi, opera, comet, helium, chromium
    var id: String { rawValue }

    private var facts: (name: String, bundle: String, folder: String) {
        switch self {
        case .chrome: ("Chrome", "com.google.Chrome", "Google/Chrome")
        case .safari: ("Safari", "com.apple.Safari", "")
        case .arc: ("Arc", "company.thebrowser.Browser", "Arc/User Data")
        case .dia: ("Dia", "company.thebrowser.dia", "Dia/User Data")
        case .firefox: ("Firefox", "org.mozilla.firefox", "Firefox")
        case .zen: ("Zen", "app.zen-browser.zen", "zen")
        case .brave: ("Brave", "com.brave.Browser", "BraveSoftware/Brave-Browser")
        case .edge: ("Edge", "com.microsoft.edgemac", "Microsoft Edge")
        case .vivaldi: ("Vivaldi", "com.vivaldi.Vivaldi", "Vivaldi")
        case .opera: ("Opera", "com.operasoftware.Opera", "com.operasoftware.Opera")
        case .comet: ("Comet", "ai.perplexity.comet", "Comet")
        case .helium: ("Helium", "net.imput.helium", "net.imput.helium")
        case .chromium: ("Chromium", "org.chromium.Chromium", "Chromium")
        }
    }
    var name: String { facts.name }
    var bundleID: String { facts.bundle }
    var root: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/" + facts.folder)
    }

    /// Chrome, or built like it: the same files, extensions and locked sign-ins.
    var isChromium: Bool { ![.safari, .firefox, .zen].contains(self) }

    /// What comes over, in the words of the browser it comes from.
    var brings: String {
        switch self {
        case .arc, .zen: "Spaces with their colours, folders, pins and tabs"
        case .dia: "Profiles as spaces, with their tabs and bookmarks"
        case .firefox: "Profiles and containers as spaces, tabs, bookmarks and history"
        case .safari: "Profiles as spaces, tab groups, bookmarks and history"
        default: "Profiles as spaces, tabs, bookmarks, history and extensions"
        }
    }

    /// The name and account of the key its passwords and sign-ins are locked with, in the Mac's keychain.
    var key: (service: String, account: String)? {
        switch self {
        case .safari, .firefox, .zen: nil
        case .edge: ("Microsoft Edge Safe Storage", "Microsoft Edge")
        case .helium: ("Helium Storage Key", "Helium")
        default: ("\(name) Safe Storage", name)
        }
    }

    /// How to get a passwords file out of it; nil where that isn't known.
    var passwordSteps: [String]? {
        switch self {
        case .chrome: ["In Chrome, open Settings › Passwords and autofill › Google Password Manager › Settings.",
                       "Press Export passwords and save the file."]
        case .safari: ["Open the Passwords app.", "Choose File › Export All Passwords to File."]
        case .firefox, .zen: ["In \(name), open the menu › Passwords.", "Press ⋯, choose Export Passwords and save the file."]
        default: nil
        }
    }

    var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }
    var icon: NSImage? { appURL.map { NSWorkspace.shared.icon(forFile: $0.path) } }
    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

    /// Whether macOS may ask if Albor can control Dia.
    var asksDia: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["ALBOR_TEST_KEY"] != nil { return false }   // a pretend Dia: leave the real one alone
        #endif
        return self == .dia && isRunning
    }

    /// Those on this Mac that have been used, the Mac's default browser first.
    static var installed: [AlborFirstSource] {
        let main = URL(string: "https://example.com").flatMap(NSWorkspace.shared.urlForApplication(toOpen:))
            .flatMap { Bundle(url: $0)?.bundleIdentifier }
        let here = allCases.filter { $0.appURL != nil && ($0 == .safari || FileManager.default.fileExists(atPath: $0.root.path)) }
        return here.filter { $0.bundleID == main } + here.filter { $0.bundleID != main }
    }

    /// Whether macOS lets Albor read its files.
    var access: AlborChromeImport.Access {
        switch self {
        case .safari: AlborSafariImport.access()
        case .firefox, .zen: AlborChromeImport.access(root: root, file: "profiles.ini")
        default: AlborChromeImport.access(root: root)
        }
    }

    /// Everything it holds, one place for each profile, space or container. Changes nothing.
    @MainActor
    func read(for browser: BrowserManager) async -> [AlborPlace] {
        let since = Date().addingTimeInterval(-Double(HistoryManager.retentionDays) * 86_400), root = root, id = rawValue
        var places: [AlborPlace]
        switch self {
        case .dia:
            // An open Dia is asked, since only it says which tabs are pinned. Closed, or when macOS says no, its saved
            // files have the open tabs. A closed one is never asked: that would open it.
            if asksDia, let asked = await AlborDiaImport.places(since: since) { places = asked }
            else { places = await Task.detached { AlborChromium.places(root, id: id, since: since) }.value }
        case .arc:
            let arc = await browser.importManager.importArcSidebarData()
            places = await Task.detached { arc.places(root: root, since: since) }.value
        case .safari:
            places = await Task.detached { AlborSafariImport.places(since: since) }.value
            if places.allSatisfy({ $0.open.isEmpty }), !places.isEmpty {   // nothing saved: ask Safari itself
                places[0].open = AlborSafariImport.openTabs().map { .tab(url: $0, title: nil, name: nil) }
            }
        case .firefox: places = await Task.detached { AlborGecko.firefoxPlaces(root, id: id, since: since) }.value
        case .zen: places = await Task.detached { AlborGecko.zenPlaces(root, id: id, since: since) }.value
        default:
            let pictures = self == .chrome || self == .chromium
            places = await Task.detached { AlborChromium.places(root, id: id, chromePictures: pictures, since: since) }.value
            if self == .chrome, !places.isEmpty, places.allSatisfy({ $0.open.isEmpty && $0.favorites.isEmpty }) {
                places[0].open = AlborChromeImport.openTabs().map { .tab(url: $0, title: nil, name: nil) }
            }
        }
        return places.filter { !$0.isEmpty || !$0.isProfile }   // a space someone made comes even with nothing in it
    }
}
