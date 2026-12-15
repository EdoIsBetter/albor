// Licensed under GPL-3.0. See LICENSE.
//
//  AlborFolderSync.swift
//  Albor
//
//  Sync Macs through a folder you pick, in iCloud Drive, Dropbox or a shared drive (Settings ›
//  General › Sync). Each Mac writes only its own file there (`<this Mac's id>.v2.albor-sync`), so two
//  Macs never write the same file and the folder's service never makes conflict copies; each
//  reads the others' files and merges them in. What travels: spaces, favorites and pinned tabs
//  with their folders (see TabTree+AlborSync), and selected appearance settings, each with the time it was
//  last changed. The newer change wins; deletions travel as markers, so nothing disappears
//  unless it was deleted on a Mac.
//

import AppKit
import CryptoKit
import OSLog
import Foundation
import NookSettings
import NookTabsCore

@MainActor @Observable
public final class AlborFolderSync {
    public static let shared = AlborFolderSync()

    public enum Key {
        public static let enabled = "albor.sync.enabled"
        public static let folder = "albor.sync.folder"
        static let identity = "albor.sync.keyID"
        static let setup = "albor.sync.setup"
        static let reveal = "albor.sync.reveal"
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
    @ObservationIgnored private var lastRead: [String: SHA256.Digest] = [:]
    @ObservationIgnored private var seal: AlborSyncSeal?
    @ObservationIgnored var vault = AlborSyncVault.keychain
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nook", category: "FolderSync")
    public private(set) var needsCode = false
    public private(set) var ready = false
    public private(set) var oldFiles = false
    public private(set) var displayedCode: String?
    private static let wrapper = "Albor.key-v2"

    public func hideCode() {
        if displayedCode != nil { UserDefaults.standard.removeObject(forKey: Key.reveal) }
        displayedCode = nil
    }

    public func showCode() {
        guard ready, !AlborKeychainGate.isHeld else { return }
        displayedCode = seal?.displayCode
    }

    public func resetSession(choosing: Bool) {
        displayedCode = nil
        lastWritten = nil
        lastRead = [:]
        lastSync = nil
        seal = nil
        ready = false
        needsCode = false
        problem = nil
        oldFiles = false
        if choosing { UserDefaults.standard.set(true, forKey: Key.setup) }
    }

    public func connect(code: String? = nil) {
        guard let folder, !ready, !AlborKeychainGate.isHeld else { return }
        let wrapper = folder.appendingPathComponent(Self.wrapper)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let candidate: AlborSyncSeal
            if let code {
                candidate = try .join(AlborSyncSeal.read(wrapper, limit: 93), code: code)
            } else {
                // A missing cloud file on an already paired Mac must never trigger rotation.
                guard UserDefaults.standard.string(forKey: Key.identity) == nil ||
                        UserDefaults.standard.bool(forKey: Key.setup) else {
                    throw AlborSyncSeal.Failure.invalid
                }
                let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
                guard !files.contains(Self.wrapper), !files.contains(where: { $0.hasSuffix(".v2.albor-sync") }) else {
                    needsCode = true
                    return
                }
                candidate = .generate()
            }
            try vault.save(candidate)
            let verified = try vault.load(candidate.identifier)
            guard verified.identifier == candidate.identifier, verified.code == candidate.code else {
                throw AlborSyncSeal.Failure.locked
            }
            if code == nil {
                try candidate.wrap().write(to: wrapper, options: .withoutOverwriting)
                UserDefaults.standard.set(true, forKey: Key.reveal)
            } else {
                UserDefaults.standard.removeObject(forKey: Key.reveal)
            }
            UserDefaults.standard.set(candidate.identifier, forKey: Key.identity)
            UserDefaults.standard.removeObject(forKey: Key.setup)
            seal = verified
            needsCode = false
            ready = true
            problem = nil
            if code == nil { showCode() }
        } catch AlborSyncSeal.Failure.locked {
            problem = "Couldn't access the sync key in Keychain."
        } catch {
            problem = code == nil ? "Couldn't create the sync key." : "Check the sync code and folder."
        }
        if ready { syncNow() }
    }
    @ObservationIgnored private var settingSnapshot: [String: Data] = [:]
    @ObservationIgnored private var applyingSettings = false
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    private static let interval: TimeInterval = 20
    private static let fileExtension = "v2.albor-sync"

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
        if let id = UserDefaults.standard.string(forKey: Key.deviceID), UUID(uuidString: id)?.uuidString == id { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: Key.deviceID)
        return id
    }

    /// Merges the other Macs' files in, then writes this Mac's.
    public func syncNow() {
        guard let folder, let tabs, !AlborKeychainGate.isHeld else { return }
        let defaults = UserDefaults.standard
        do {
            let url = folder.appendingPathComponent(Self.wrapper)
            if defaults.bool(forKey: Key.setup) {
                needsCode = FileManager.default.fileExists(atPath: url.path)
                return
            }
            guard let id = defaults.string(forKey: Key.identity) else {
                // Only an already enabled v1 installation reaches this path without setup.
                guard !needsCode else { return }
                connect()
                return
            }
            // Avoid repeated Keychain prompts after a denial. Toggling sync retries the read.
            guard problem == nil || seal != nil else { return }
            if seal == nil { seal = try vault.load(id) }
            guard let seal, seal.identifier == id,
                  try AlborSyncSeal.join(AlborSyncSeal.read(url, limit: 93), code: seal.code).identifier == id else {
                throw AlborSyncSeal.Failure.invalid
            }
            ready = true
            if defaults.bool(forKey: Key.reveal) { showCode() }
            oldFiles = false
            try writeOwn(to: folder, tabs: tabs, seal: seal)
            otherMacs = try readOthers(in: folder, tabs: tabs, seal: seal)
            lastSync = Date()
            problem = nil
        } catch {
            ready = false
            problem = "Couldn't verify this sync folder or access its key."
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

    private func writeOwn(to folder: URL, tabs: TabsController, seal: AlborSyncSeal) throws {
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
        let url = folder.appendingPathComponent("\(deviceID).\(Self.fileExtension)")
        guard data != lastWritten || !FileManager.default.fileExists(atPath: url.path) else { return }
        let legacy = folder.appendingPathComponent("\(deviceID).albor-sync")
        let defaults = UserDefaults.standard
        let migration = "albor.sync.migrated." + seal.identifier + deviceID
        let migrate = !defaults.bool(forKey: migration)
        var removeLegacy = false
        if migrate && FileManager.default.fileExists(atPath: legacy.path) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let bytes = try? AlborSyncSeal.read(legacy),
               let old = try? decoder.decode(SyncFile.self, from: bytes), old.device == deviceID {
                // The old folder was never authenticated. Compare only. Local data wins.
                if (try? encoder.encode(old)) != data { Self.log.notice("Local v1 snapshot differs. Keeping local data.") }
                removeLegacy = true
            } else {
                Self.log.warning("Ignoring invalid or mismatched local v1 snapshot.")
            }
        }
        let key = counterKey(seal, deviceID)
        var previous = (defaults.object(forKey: key) as? NSNumber)?.uint64Value ?? 0
        if lastWritten == nil, let bytes = try? AlborSyncSeal.read(url),
           let (_, n) = try? seal.open(bytes, mac: deviceID, after: previous) { previous = n }
        guard previous < UInt64.max else { throw AlborSyncSeal.Failure.invalid }
        let bytes = try seal.seal(data, mac: deviceID, counter: previous + 1)
        guard bytes.count <= 32 * 1024 * 1024 else { throw AlborSyncSeal.Failure.invalid }
        defaults.set(NSNumber(value: previous + 1), forKey: key)
        try bytes.write(to: url, options: .atomic)
        if migrate {
            guard try AlborSyncSeal.read(url) == bytes else { throw AlborSyncSeal.Failure.invalid }
            if removeLegacy {
                // unlink cannot recursively remove a substituted directory.
                guard unlink(legacy.path) == 0 || errno == ENOENT else { throw AlborSyncSeal.Failure.invalid }
            }
            defaults.set(true, forKey: migration)
        }
        lastWritten = data
    }

    private func counterKey(_ seal: AlborSyncSeal, _ mac: String) -> String {
        "albor.sync.counter." + seal.identifier + "." + mac
    }

    private func readOthers(in folder: URL, tabs: TabsController, seal: AlborSyncSeal) throws -> Int {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var count = 0
        for url in files where url.pathExtension == "albor-sync" {
            let name = url.lastPathComponent
            guard name.hasSuffix("." + Self.fileExtension) else {
                if name != deviceID + ".albor-sync" {
                    oldFiles = true
                    Self.log.notice("Ignoring an unsigned sync file from another Mac.")
                }
                continue
            }
            let mac = String(name.dropLast(Self.fileExtension.count + 1))
            guard UUID(uuidString: mac)?.uuidString == mac, mac != deviceID else { continue }
            do {
                let bytes = try AlborSyncSeal.read(url)
                let digest = SHA256.hash(data: bytes)
                if lastRead[mac] == digest { count += 1; continue }
                let key = counterKey(seal, mac)
                let previous = (UserDefaults.standard.object(forKey: key) as? NSNumber)?.uint64Value ?? 0
                let (data, counter) = try seal.open(bytes, mac: mac, after: previous)
                let file = try decoder.decode(SyncFile.self, from: data)
                guard file.device == mac else { throw AlborSyncSeal.Failure.invalid }
                if counter == previous {
                    lastRead[mac] = digest
                    count += 1
                    continue
                }
                merge(file.tree, into: tabs)
                merge(file.settings)
                if let marks = file.bookmarks { AlborBookmarkStore.shared.merge(marks) }
                UserDefaults.standard.set(NSNumber(value: counter), forKey: key)
                lastRead[mac] = digest
                count += 1
            } catch {
                Self.log.notice("Ignored a previous, invalid or unauthenticated sync snapshot.")
            }
        }
        return count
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

    static let allowedSettings = switches.union([
        KeyName.glassStyle, "albor.tabLayout", KeyName.glassClear, KeyName.glassGrain,
        KeyName.addressWidth, KeyName.defaultPageZoom
    ])

    static func accepts(_ value: Any, for key: String) -> Bool {
        guard allowedSettings.contains(key) else { return false }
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
