// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPrefs.swift
//  Albor
//
//  Albor's own settings (the Search benchmark's quick wins), kept apart from Nook's settings
//  service so upstream merges stay easy. Plain UserDefaults keys: code reads them through
//  `AlborPrefs`, Settings binds them with `@AppStorage(AlborPrefs.Key…)`.
//

import Foundation

public enum AlborPrefs {
    public enum Key {
        public static let backspaceGoesBack = "albor.backspaceGoesBack"
        public static let videosWaitForClick = "albor.videosWaitForClick"
        public static let defaultPageZoom = "albor.defaultPageZoom"
        public static let highContrastTabTitles = "albor.highContrastTabTitles"
        public static let showLoadingLine = "albor.showLoadingLine"
        public static let downloadsFolder = "albor.downloadsFolder"
        public static let askWhereToSave = "albor.askWhereToSave"
        public static let videoKeys = "albor.videoKeys"
        public static let shiftReturnEngine = "albor.shiftReturnEngine"
        public static let globalShortcut = "albor.globalShortcut"
        public static let webmail = "albor.webmail"
        public static let showChatButton = "albor.toolbar.chat"
        public static let showNotesButton = "albor.toolbar.notes"
        public static let showSiteControlsButton = "albor.toolbar.siteControls"
        public static let addressOnCurrentTab = "albor.addressOnCurrentTab"
        public static let tabNumbers = "albor.tabNumbers"
        public static let offerToSavePasswords = "albor.passwords.offerSave"
        public static let fillSignIns = "albor.passwords.fill"
        public static let touchIDBeforeFilling = "albor.passwords.touchID"
        public static let neverSaveSites = "albor.passwords.never"
        // Appearance, the rest of Search's list (28 Nov 2026).
        public static let pageCard = "albor.layout.cards"
        public static let pageCardFullScreen = "albor.layout.cardsFullScreen"
        public static let fadeScrollBars = "albor.scrollbars.fade"
        public static let glassStyle = "albor.glass.style"          // "frosted" | "liquid"
        public static let glassClear = "albor.glass.clear"          // 0 = the space's colour, 1 = clear
        public static let glassGrain = "albor.glass.grain"
        public static let liquidGlassTab = "albor.tabs.liquid"
        public static let liquidGlass = "albor.glass.surfaces"      // everything but tabs and the window itself
        public static let insteadOfGlass = "albor.glass.instead"    // "solid" | "frosted"
        public static let showBackButton = "albor.toolbar.back"
        public static let showForwardButton = "albor.toolbar.forward"
        public static let showReloadButton = "albor.toolbar.reload"
        public static let showSidebarButton = "albor.toolbar.sidebar"
        public static let showLibraryButton = "albor.spacebar.library"
        public static let showSpaceIcons = "albor.spacebar.spaces"
        public static let showNewSpaceButton = "albor.spacebar.newSpace"
        public static let commandSIconsOnly = "albor.sidebar.commandSIcons"
        public static let slideColumn = "albor.sidebar.slide"
        public static let tabsShowLetter = "albor.tabs.letter"      // a letter, not the site's icon
        public static let pinCounts = "albor.pins.counts"
        public static let pinsPeek = "albor.pins.peek"              // a link to another site opens in Peek; off, in a new tab
        public static let bookmarksBarAbovePage = "albor.bookmarks.abovePage"
        public static let bookmarksIconsOnly = "albor.bookmarks.iconsOnly"
        public static let bookmarksNewTabsOnly = "albor.bookmarks.newTabsOnly"
        public static let reduceAnimations = "albor.motion.reduce"
        public static let lowPowerSimple = "albor.motion.lowPower"
    }

    /// Defaults, registered once so `@AppStorage` and these getters agree before anything is set.
    public static let defaults: [String: Any] = [
        Key.backspaceGoesBack: false,
        Key.videosWaitForClick: false,
        Key.defaultPageZoom: 1.0,
        Key.highContrastTabTitles: false,
        Key.showLoadingLine: true,
        Key.askWhereToSave: false,
        Key.videoKeys: true,
        Key.shiftReturnEngine: "",
        Key.globalShortcut: "",
        Key.webmail: "",
        Key.showChatButton: true,
        Key.showNotesButton: true,
        Key.showSiteControlsButton: true,
        Key.addressOnCurrentTab: false,
        Key.tabNumbers: true,
        Key.offerToSavePasswords: true,
        Key.fillSignIns: true,
        Key.touchIDBeforeFilling: true,
        Key.pageCard: true,
        Key.pageCardFullScreen: true,
        Key.fadeScrollBars: false,
        Key.glassStyle: "frosted",
        Key.glassClear: 0.4,
        Key.glassGrain: 0.0,
        Key.liquidGlassTab: true,   // the owner's pick (2026-12-03)
        Key.liquidGlass: true,
        Key.insteadOfGlass: "solid",
        Key.showBackButton: true,
        Key.showForwardButton: true,
        Key.showReloadButton: true,
        Key.showSidebarButton: true,
        Key.showLibraryButton: true,
        Key.showSpaceIcons: true,
        Key.showNewSpaceButton: true,
        Key.commandSIconsOnly: false,
        Key.slideColumn: true,
        Key.tabsShowLetter: false,
        Key.pinCounts: true,
        Key.pinsPeek: true,
        Key.bookmarksBarAbovePage: false,
        Key.bookmarksIconsOnly: false,
        Key.bookmarksNewTabsOnly: true,   // the owner's pick (2026-12-19): the bar on new tabs only
        Key.reduceAnimations: false,
        Key.lowPowerSimple: true,
    ]

    /// Safe to call more than once; the getters call it on first use.
    public static func register() {
        lock.lock(); defer { lock.unlock() }
        guard !didRegister else { return }
        didRegister = true
        UserDefaults.standard.register(defaults: defaults)
    }

    nonisolated(unsafe) private static var didRegister = false
    private static let lock = NSRecursiveLock()
    private static var d: UserDefaults { register(); return .standard }

    public static var backspaceGoesBack: Bool { d.bool(forKey: Key.backspaceGoesBack) }
    public static var videosWaitForClick: Bool { d.bool(forKey: Key.videosWaitForClick) }
    public static var defaultPageZoom: Double {
        let z = d.double(forKey: Key.defaultPageZoom)
        return z > 0 ? z : 1
    }
    public static var highContrastTabTitles: Bool { d.bool(forKey: Key.highContrastTabTitles) }
    public static var showLoadingLine: Bool { d.bool(forKey: Key.showLoadingLine) }
    public static var askWhereToSave: Bool { d.bool(forKey: Key.askWhereToSave) }
    public static var pinsPeek: Bool { d.bool(forKey: Key.pinsPeek) }
    public static var videoKeys: Bool { d.bool(forKey: Key.videoKeys) }
    /// A search engine's id for ⇧Return, or empty for "same as Return".
    public static var shiftReturnEngine: String { d.string(forKey: Key.shiftReturnEngine) ?? "" }
    /// `AlborGlobalShortcut` raw value, or empty for off.
    public static var globalShortcut: String { d.string(forKey: Key.globalShortcut) ?? "" }
    /// `AlborWebmail` raw value, or empty for the Mac's mail app.
    public static var webmail: String { d.string(forKey: Key.webmail) ?? "" }

    public static var offerToSavePasswords: Bool { d.bool(forKey: Key.offerToSavePasswords) }
    public static var fillSignIns: Bool { d.bool(forKey: Key.fillSignIns) }
    public static var touchIDBeforeFilling: Bool { d.bool(forKey: Key.touchIDBeforeFilling) }
    /// Sites where "Never for this site" was chosen.
    public static var neverSaveSites: [String] {
        get { d.stringArray(forKey: Key.neverSaveSites) ?? [] }
        set { d.set(newValue, forKey: Key.neverSaveSites) }
    }

    /// Where downloads go: the folder chosen in Settings, else the Mac's Downloads folder.
    public static var downloadsFolder: URL? {
        if let path = d.string(forKey: Key.downloadsFolder), !path.isEmpty {
            let url = URL(fileURLWithPath: path, isDirectory: true)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    }

    /// Page zoom steps offered in Settings.
    public static let zoomSteps: [Double] = [0.75, 0.85, 0.9, 1.0, 1.1, 1.15, 1.25, 1.5]
}
