// Licensed under GPL-3.0. See LICENSE.
//
//  AlborFolderSync.swift
//  Albor
//
//  Sync Macs through a folder you pick, in iCloud Drive, Dropbox or a shared drive (Settings ›
//  General › Sync). Each Mac writes only its own file there (`<this Mac's id>.albor-sync`), so two
//  Macs never write the same file and the folder's service never makes conflict copies; each
//  reads the others' files and merges them in. What travels: spaces, favorites and pinned tabs
//  with their folders (see TabTree+AlborSync), and selected appearance settings, each with the time it was
//  last changed. The newer change wins; deletions travel as markers, so nothing disappears
//  unless it was deleted on a Mac.
//

import AppKit
import Foundation
import NookSettings
import NookTabsCore

@MainActor @Observable
public final class AlborFolderSync {
    public static let shared = AlborFolderSync()

    public enum Key {
        public static let enabled = "albor.sync.enabled"
        public static let folder = "albor.sync.folder"
        static let deviceID = "albor.sync.deviceID"
        static let settingTimes = "albor.sync.settingTimes"
    }

    /// Shown in Settings.
    public private(set) var lastSync: Date?
    public private(set) var otherMacs = 0
    public private(set) var problem: String?

    @ObservationIgnored private weak var tabs: TabsController?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastWritten: Data?
    @ObservationIgnored private var lastRead: [String: Date] = [:]
    @ObservationIgnored private var settingSnapshot: [String: Data] = [:]
    @ObservationIgnored private var applyingSettings = false
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    private static let interval: TimeInterval = 20
    private static let fileExtension = "albor-sync"

    public func start(tabs: TabsController) {
        self.tabs = tabs
        guard timer == nil else { return }
        settingSnapshot = Self.currentSettings()
        observers.append(NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            // Never inside the notice itself (registering defaults posts one): next turn.
            DispatchQueue.main.async { MainActor.assumeIsolated { AlborFolderSync.shared.stampChangedSettings() } }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AlborFolderSync.shared.syncNow() }
        })
        timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { _ in
            MainActor.assumeIsolated { AlborFolderSync.shared.syncNow() }
        }
        syncNow()
    }

    private var folder: URL? {
        guard UserDefaults.standard.bool(forKey: Key.enabled),
              let path = UserDefaults.standard.string(forKey: Key.folder), !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private var deviceID: String {
        if let id = UserDefaults.standard.string(forKey: Key.deviceID) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: Key.deviceID)
        return id
    }

    /// Merges the other Macs' files in, then writes this Mac's.
    public func syncNow() {
        guard let folder, let tabs else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            otherMacs = try readOthers(in: folder, tabs: tabs)
            try writeOwn(to: folder, tabs: tabs)
            lastSync = Date()
            problem = nil
        } catch {
            problem = "Couldn't use that folder: \(error.localizedDescription)"
        }
    }

    // MARK: Files

    struct SyncFile: Codable {
        var device: String
        var deviceName: String
        var tree: AlborSyncSnapshot
        var settings: [String: Setting]
        /// Albor bookmarks, tombstones included. Optional, so files from before them still read.
        var bookmarks: [AlborBookmark]?
        struct Setting: Codable { var value: Data; var changedAt: Date }
    }

    private func writeOwn(to folder: URL, tabs: TabsController) throws {
        let times = Self.settingTimes
        let file = SyncFile(
            device: deviceID,
            deviceName: Host.current().localizedName ?? "Mac",
            tree: tabs.tree.alborSyncSnapshot(),
            settings: Self.currentSettings().reduce(into: [:]) { out, pair in
                out[pair.key] = .init(value: pair.value, changedAt: times[pair.key] ?? .distantPast)
            },
            bookmarks: AlborBookmarkStore.shared.syncRecords())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(file)
        guard data != lastWritten else { return }
        try data.write(to: folder.appendingPathComponent("\(deviceID).\(Self.fileExtension)"), options: .atomic)
        lastWritten = data
    }

    private func readOthers(in folder: URL, tabs: TabsController) throws -> Int {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
            .filter { $0.pathExtension == Self.fileExtension && $0.deletingPathExtension().lastPathComponent != deviceID }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        for url in files {
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
            guard lastRead[url.lastPathComponent] != modified else { continue }
            guard let data = try? Data(contentsOf: url), let file = try? decoder.decode(SyncFile.self, from: data) else { continue }
            lastRead[url.lastPathComponent] = modified
            merge(file.tree, into: tabs)
            merge(file.settings)
            if let marks = file.bookmarks { AlborBookmarkStore.shared.merge(marks) }
        }
        return files.count
    }

    private func merge(_ snapshot: AlborSyncSnapshot, into tabs: TabsController) {
        // A dry run first: nothing newer, no write and no redraw.
        var probe = tabs.tree
        guard !probe.alborMerge(snapshot).isEmpty else { return }
        _ = tabs.perform(.main, "folder sync", undoable: false) { tree in tree.alborMerge(snapshot) }
    }

    // MARK: Settings

    // Only reviewed presentation preferences may travel. Apply the same schema to
    // old sync files, new exports and merges before accepting a remote timestamp.
    private typealias KeyName = AlborPrefs.Key
    private static let switches: Set<String> = [
        KeyName.darkenLightPages, KeyName.highContrastTabTitles, KeyName.showLoadingLine,
        KeyName.showChatButton, KeyName.showNotesButton, KeyName.showSiteControlsButton,
        KeyName.addressOnCurrentTab, KeyName.tabNumbers, KeyName.pageCard, KeyName.pageCardFullScreen,
        KeyName.shortTabBar, KeyName.fadeScrollBars, KeyName.liquidGlassTab, KeyName.showBackButton,
        KeyName.showForwardButton, KeyName.showReloadButton, KeyName.showSidebarButton,
        KeyName.showLibraryButton, KeyName.showSpaceIcons, KeyName.showNewSpaceButton,
        KeyName.commandSIconsOnly, KeyName.slideColumn, KeyName.tabsShowLetter, KeyName.pinCounts,
        KeyName.bookmarksBarAbovePage, KeyName.bookmarksIconsOnly, KeyName.bookmarksNewTabsOnly,
        KeyName.reduceAnimations, KeyName.lowPowerSimple, "albor.favoritesBar", "albor.roomierTabs",
        "albor.bookmarks.barHidden"
    ]

    static func accepts(_ value: Any, for key: String) -> Bool {
        if switches.contains(key) { return CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID() }
        if let text = value as? String {
            switch key {
            case KeyName.glassStyle: return ["frosted", "liquid"].contains(text)
            case "albor.tabLayout": return ["sidebar", "top"].contains(text)
            default: return false
            }
        }
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return false }
        switch key {
        case KeyName.glassClear, KeyName.glassGrain: return (0...1).contains(number.doubleValue)
        case KeyName.addressWidth: return (160...420).contains(number.doubleValue)
        case KeyName.defaultPageZoom: return AlborPrefs.zoomSteps.contains(number.doubleValue)
        default: return false
        }
    }

    private static func currentSettings() -> [String: Data] {
        UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?
            .filter { accepts($0.value, for: $0.key) }
            .compactMapValues { try? PropertyListSerialization.data(fromPropertyList: $0, format: .binary, options: 0) } ?? [:]
    }

    private static var settingTimes: [String: Date] {
        get { UserDefaults.standard.dictionary(forKey: Key.settingTimes) as? [String: Date] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: Key.settingTimes) }
    }

    /// Notes when each synced setting last changed on this Mac.
    private func stampChangedSettings() {
        guard !applyingSettings else { return }
        let now = Self.currentSettings()
        let changed = now.filter { settingSnapshot[$0.key] != $0.value }.map(\.key)
        settingSnapshot = now
        guard !changed.isEmpty else { return }
        var times = Self.settingTimes
        for key in changed { times[key] = Date() }
        Self.settingTimes = times
    }

    private func merge(_ remote: [String: SyncFile.Setting]) {
        var times = Self.settingTimes
        var applied = false
        applyingSettings = true
        defer { applyingSettings = false }
        for (key, setting) in remote {
            guard setting.changedAt > (times[key] ?? .distantPast),
                  setting.value.count <= 1024,
                  let value = try? PropertyListSerialization.propertyList(from: setting.value, format: nil),
                  Self.accepts(value, for: key) else { continue }
            UserDefaults.standard.set(value, forKey: key)
            times[key] = setting.changedAt
            applied = true
        }
        if applied {
            Self.settingTimes = times
            settingSnapshot = Self.currentSettings()
        }
    }
}
