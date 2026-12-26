// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSettingsIndex.swift
//  Albor
//
//  Every setting a person can ask about, in one list: its page, its title as the Settings row
//  reads, the words people use for it, and the control that changes it. Albor AI uses it to show
//  the real setting in the chat (AlborSettingCard) and to open Settings at that row.
//
//  The idea (id, page, title, search words for every row) is Yab's SettingsIndex
//  (Sources/Fast/SettingsIndex.swift, Apache-2.0), rewritten for Albor's pages and controls.
//

import Foundation
import NookSettings
import NookDesign
import NookTweaks
import NookUI

/// One setting: where it lives, what it is called, and how the card changes it.
struct AlborSettingEntry: Identifiable {
    /// How a setting is stored, which decides the control the card draws.
    enum Control {
        /// A plain on/off kept in UserDefaults. `inverted`: the switch reads the opposite of the key.
        case toggle(key: String, default: Bool, inverted: Bool = false)
        /// A small fixed choice kept in UserDefaults as a string.
        case choice(key: String, default: String, options: [(value: String, label: String)])
        /// The same, kept as an Int.
        case choiceInt(key: String, default: Int, options: [(Int, String)])
        /// The same, kept as a Bool (two options: false first).
        case choiceBool(key: String, default: Bool, options: [(Bool, String)])
        /// An on/off held by NookSettingsService. It keeps its own copy in memory and does extra
        /// work when it changes, so the card writes through the service, never the key.
        case serviceToggle(ReferenceWritableKeyPath<NookSettingsService, Bool>)
        /// A small fixed choice held by NookSettingsService.
        case serviceChoice(get: @MainActor (NookSettingsService) -> String, set: @MainActor (NookSettingsService, String) -> Void,
                           options: [(value: String, label: String)])
        /// Anything else (lists, editors, sliders, per-site things): the card only opens Settings.
        case link
    }

    let id: String
    /// The page the setting came from, which decides whether the AI may change it (AlborMoreTools).
    let page: SettingsTabs
    /// The section that shows it, when that isn't the page's own.
    let shown: SettingsTabs?
    /// The page inside the section that holds it, if it isn't on the section itself.
    let pane: AlborSettingsPane?
    /// As the Settings row reads.
    let title: String
    /// The row's line under the title, if it has one.
    let detail: String?
    /// What people call it: synonyms and phrases.
    let words: [String]
    let control: Control
    /// The Settings row to scroll to and light up, when the card's title is not the row's own.
    let row: String?

    init(_ id: String, _ page: SettingsTabs, _ title: String, detail: String? = nil, words: [String] = [],
         row: String? = nil, shown: SettingsTabs? = nil, pane: AlborSettingsPane? = nil, _ control: Control) {
        self.id = id
        self.shown = shown
        self.pane = pane
        self.page = page
        self.title = title
        self.detail = detail
        self.words = words
        self.row = row
        self.control = control
    }

    var isLink: Bool { if case .link = control { return true } else { return false } }
    var rowTitle: String { row ?? title }
    var section: SettingsTabs { (shown ?? page).section }
}

enum AlborSettingsIndex {
    typealias Key = AlborPrefs.Key

    static func entry(_ id: String) -> AlborSettingEntry? { all.first { $0.id == id } }

    /// Other words for each Settings row, by its name, for "Find a setting".
    static let wordsByRow: [String: String] = Dictionary(all.map { ($0.rowTitle, ([$0.title] + $0.words).joined(separator: " ")) }) { $0 + " " + $1 }

    // MARK: - Search

    /// Albor (top-tabs plan): settings that do nothing with tabs on top. The Settings pages hide
    /// their rows, so search must not offer them either.
    private static let sidebarOnly: Set<String> = [
        "appearance.sidebarPosition",
        "appearance.slideColumn", "appearance.commandSIcons", "appearance.pinCounts",
        "appearance.favoritePreviews", "appearance.button.sidebar", "appearance.button.spaces",
    ]

    /// The best matches for a question or a few words, best first; empty when nothing fits.
    static func search(_ query: String, limit: Int = 3) -> [AlborSettingEntry] {
        let asked = Array(NSOrderedSet(array: tokens(query))) as? [String] ?? tokens(query)
        guard !asked.isEmpty else { return [] }
        let askedSet = Set(asked)
        var hidden = AlborTabLayout.isTop ? sidebarOnly : []
        // Its row is only there from macOS 26.
        if #unavailable(macOS 26) { hidden.insert("appearance.liquidTab") }
        var scored: [(index: Int, score: Int)] = []
        for (index, item) in prepared.enumerated() where !hidden.contains(all[index].id) {
            var score = 0
            var matched = 0
            for word in asked {
                var hit = 0
                if item.title.contains(word) { hit += 3 }
                if item.words.contains(word) { hit += 2 }
                if item.detail.contains(word) { hit += 1 }
                if hit > 0 { matched += 1; score += hit }
            }
            // A synonym phrase the question holds whole ("sidebar tabs") counts for more.
            if let best = item.phrases.filter({ $0.count > 1 && askedSet.isSuperset(of: $0) }).map(\.count).max() {
                score += 2 + best
            }
            // Most of what was asked has to be found, or "new tab page" lands on any tab setting.
            guard score >= 2, matched * 2 >= asked.count else { continue }
            scored.append((index, score))
        }
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
        // Only close runners-up: a weak match under a strong one is noise ("sidebar" → picture in picture).
        guard let best = scored.first?.score else { return [] }
        return scored.prefix(limit).filter { $0.score * 10 >= best * 6 }.map { all[$0.index] }
    }

    /// The setting the words plainly name, or nil: one of its phrases is there whole ("sidebar right"),
    /// or every word of its title is. Lets "switch my sidebar to the right" find Sidebar position
    /// without the word "setting", and keeps a lone shared word ("chat") from naming one.
    static func clearMatch(_ query: String) -> AlborSettingEntry? {
        guard let best = search(query, limit: 1).first,
              let item = prepared[safe: all.firstIndex { $0.id == best.id }] else { return nil }
        let asked = Set(tokens(query))
        if item.phrases.contains(where: { $0.count > 1 && asked.isSuperset(of: $0) }) { return best }
        if item.title.count > 1, asked.isSuperset(of: item.title) { return best }
        return nil
    }

    private struct Prepared {
        let title: Set<String>
        let detail: Set<String>
        let words: Set<String>
        let phrases: [Set<String>]
    }

    private static let prepared: [Prepared] = all.map { item in
        let phrases = item.words.map { Set(tokens($0)) }.filter { !$0.isEmpty }
        return Prepared(
            title: Set(tokens(item.title)),
            detail: Set(tokens(item.detail ?? "")),
            words: phrases.reduce(into: Set<String>()) { $0.formUnion($1) },
            phrases: phrases)
    }

    private static let filler: Set<String> = [
        "how", "do", "does", "i", "me", "my", "we", "you", "can", "could", "would", "should", "the", "a", "an", "to", "in", "on",
        "off", "of", "and", "or", "is", "it", "its", "this", "that", "what", "where", "which", "put", "get", "make", "want",
        "need", "please", "turn", "set", "change", "enable", "disable", "show", "hide", "use", "with", "for", "from", "at",
        "be", "are", "am", "there", "way", "setting", "option", "preference", "albor", "browser",
    ]

    /// Lowercase whole words, plurals folded ("tabs" is "tab"), filler dropped.
    static func tokens(_ text: String) -> [String] {
        text.lowercased()
            .split { !($0.isLetter || $0.isNumber) }
            .map { stem(String($0)) }
            .filter { !filler.contains($0) }
    }

    private static func stem(_ word: String) -> String {
        if word.count > 4, word.hasSuffix("ies") { return String(word.dropLast(3)) + "y" }
        if word.count > 2, word.hasSuffix("s"), !word.hasSuffix("ss"), !word.hasSuffix("us") { return String(word.dropLast()) }
        return word
    }

    // MARK: - The list

    static let all: [AlborSettingEntry] = {
        typealias E = AlborSettingEntry
        let sideTop = [(value: "sidebar", label: "Down the side"), (value: "top", label: "Across the top")]
        var list: [E] = []

        // MARK: Appearance (page: Appearance)
        list += [
            E("appearance.mode", .appearance, "Light or dark",
              words: ["dark mode", "light mode", "theme", "night mode", "dark", "light", "auto theme", "match mac"],
              .serviceChoice(get: { $0.appearanceMode.rawValue },
                             set: { if let mode = AppearanceMode(rawValue: $1) { $0.appearanceMode = mode } },
                             options: [(value: "light", label: "Light"), (value: "dark", label: "Dark"), (value: "system", label: "Auto")])),
            E("appearance.sidebarPosition", .tabs, "Sidebar position", detail: "The side the tabs sit on",
              words: ["move sidebar", "sidebar left", "sidebar right", "sidebar side", "tabs on the right", "tabs on the left"],
              .serviceChoice(get: { $0.sidebarPosition.rawValue },
                             set: { if let side = SidebarPosition(rawValue: $1) { $0.sidebarPosition = side } },
                             options: [(value: "left", label: "Left"), (value: "right", label: "Right")])),
            E("appearance.slideColumn", .tabs, "Slide the sidebar in and out",
              words: ["slide the column in and out", "sidebar animation", "hide sidebar animation", "slide sidebar", "column"],
              .toggle(key: Key.slideColumn, default: true)),
            E("appearance.commandSIcons", .tabs, "⌘S leaves a strip of icons",
              detail: "Instead of hiding the sidebar",
              words: ["⌘s makes the column icons only", "collapse sidebar", "narrow sidebar", "icons only sidebar", "compact sidebar", "mini sidebar", "shrink sidebar"],
              .toggle(key: Key.commandSIconsOnly, default: false)),
            E("appearance.loadingLine", .appearance, "Loading line at the top of the page",
              words: ["loading line along the page's top", "progress bar", "loading bar", "page load progress"],
              .toggle(key: Key.showLoadingLine, default: true)),
            E("appearance.pageCard", .appearance, "Page edges",
              detail: "A little room around the page, with rounded corners",
              words: ["the page as a card", "rounded corners", "page border", "edge to edge", "web content border", "margin around page", "card"],
              .serviceChoice(get: { $0.hideWebContentBorder ? "edge" : "card" },
                             set: { $0.hideWebContentBorder = ($1 == "edge") },
                             options: [(value: "card", label: "As a card"), (value: "edge", label: "Edge to edge")])),
            E("appearance.cardFullScreen", .appearance, "Keep the card in full screen",
              detail: "Off, the page goes edge to edge when the window fills the screen",
              words: ["full screen card", "fullscreen border"],
              .toggle(key: Key.pageCardFullScreen, default: true)),
            E("appearance.fadeScrollBars", .appearance, "Hide scroll bars when you stop scrolling",
              detail: "In pages you open from now on",
              words: ["fade scroll bars when scrolling stops", "scrollbar", "scroll bar", "overlay scrollbars"],
              .toggle(key: Key.fadeScrollBars, default: false)),
            E("appearance.linkStatusBar", .appearance, "Show a link's address",
              detail: "At the foot of the page, when you point at a link",
              words: ["preview link addresses", "link url", "hover link", "status bar", "see where link goes"],
              .serviceToggle(\.showLinkStatusBar)),
            E("appearance.tabLayout", .tabs, "Tab layout",
              detail: "Down the side, or in a row across the top",
              words: ["sidebar tabs", "tabs in the sidebar", "vertical tabs", "horizontal tabs", "top tabs", "tabs across the top",
                      "tab bar", "tabs on the side", "tabs on top", "sidebar", "layout"],
              .choice(key: "albor.tabLayout", default: "sidebar", options: sideTop)),
            E("appearance.liquidTab", .appearance, "Liquid Glass on tabs",
              detail: "The open tab and favourite",
              words: ["glass on the open tab", "liquid glass tab", "glass", "selected tab", "tab highlight"],
              .toggle(key: Key.liquidGlassTab, default: true)),
            E("appearance.liquidGlass", .appearance, "Liquid Glass everywhere else",
              detail: "Menus, cards, buttons, and the AI and Notes panels. The window keeps its own",
              words: ["remove liquid glass", "turn off liquid glass", "no glass", "transparency", "glass"],
              .toggle(key: Key.liquidGlass, default: true)),
            E("appearance.insteadOfGlass", .appearance, "Instead of Liquid Glass",
              words: ["solid", "frosted", "no glass", "blur"],
              .choice(key: Key.insteadOfGlass, default: "solid", options: [(value: "solid", label: "Solid"), (value: "frosted", label: "Frosted")])),
            E("appearance.roomier", .tabs, "Larger tabs",
              words: ["roomier tabs", "bigger tabs", "larger tabs", "tab size", "tab height", "spacious tabs", "bigger text tabs"],
              .toggle(key: NookDesign.Tab.roomierKey, default: false)),
            E("appearance.tabsShow", .tabs, "Tabs show", detail: "The site's icon, or the first letter of its name",
              words: ["favicon", "tab icon", "site icon", "letter icon", "first letter"],
              .choiceBool(key: Key.tabsShowLetter, default: false, options: [(false, "Site icon"), (true, "First letter")])),
            E("appearance.contrast", .tabs, "Stronger tab titles",
              detail: "Black or white instead of soft grey",
              words: ["high contrast text", "tab title color", "readable tabs", "accessibility", "darker text", "contrast"],
              .toggle(key: Key.highContrastTabTitles, default: false)),
            E("appearance.addressOnTab", .tabs, "Show the address on the open tab",
              detail: "Its title comes back when you point at it",
              words: ["show the address on the current tab", "url on tab", "domain on tab", "tab title or address"],
              .toggle(key: Key.addressOnCurrentTab, default: false)),
            E("appearance.tabNumbers", .tabs, "Tab numbers while you hold ⌘", detail: "Go to a tab with ⌘1 to ⌘9",
              words: ["tab numbers while ⌘ is held", "number tabs", "tab shortcuts", "command number", "switch tabs with numbers"],
              .toggle(key: Key.tabNumbers, default: true)),
            E("appearance.pinsPeek", .tabs, "Pinned tabs open links in Peek",
              detail: "Links to other sites, from favourites too. Off, they open in a new tab",
              words: ["peek", "preview link", "small window", "link preview", "links from pinned tabs", "links from favourites"],
              .toggle(key: Key.pinsPeek, default: true)),
            E("appearance.pinCounts", .tabs, "Unread counts on favourites",
              words: ["show counts on pins", "unread badge", "pinned tab badge", "notification count", "unread count"],
              .toggle(key: Key.pinCounts, default: true)),
            E("appearance.bookmarksBar", .tabs, "Show the bookmarks bar",
              detail: "Once this space has bookmarks (⇧⌘B)",
              words: ["bookmark bar", "favorites bar", "show bookmarks"],
              .toggle(key: "albor.bookmarks.barHidden", default: false, inverted: true)),
            E("appearance.bookmarksIconsOnly", .tabs, "Bookmarks bar shows only icons",
              words: ["icons only on the bookmarks bar", "bookmark names", "compact bookmarks"],
              .toggle(key: Key.bookmarksIconsOnly, default: false)),
            E("appearance.bookmarksNewTabsOnly", .tabs, "Bookmarks bar only on new tabs",
              words: ["bookmark bar new tab", "hide bookmarks bar on pages"],
              .toggle(key: Key.bookmarksNewTabsOnly, default: true)),
            E("appearance.favoritePreviews", .tabs, "Preview favourites when you point at them",
              detail: "For GitHub: your open pull requests",
              words: ["previews when hovering favorites", "favorite preview", "hover preview", "peek favorite"],
              .serviceToggle(\.favoritePreviews)),
        ]
        // The checkboxes of "Buttons at the top" and "Buttons under the column".
        let topWords = ["toolbar button", "toolbar buttons", "toolbar"]
        list += [
            E("appearance.button.sidebar", .tabs, "Sidebar button", words: topWords + ["sidebar toggle", "show sidebar button"], .toggle(key: Key.showSidebarButton, default: true)),
            E("appearance.button.back", .tabs, "Back button", words: topWords,
              .toggle(key: Key.showBackButton, default: true)),
            E("appearance.button.forward", .tabs, "Forward button", words: topWords,
              .toggle(key: Key.showForwardButton, default: true)),
            E("appearance.button.reload", .tabs, "Reload button", words: topWords + ["refresh button"],
              .toggle(key: Key.showReloadButton, default: true)),
            E("appearance.button.notes", .tabs, "Notes button", words: topWords,
              .toggle(key: Key.showNotesButton, default: true)),
            E("appearance.button.chat", .tabs, "Albor AI button", words: topWords + ["chat button", "ai button", "assistant button"], .toggle(key: Key.showChatButton, default: true)),
            E("appearance.button.siteControls", .tabs, "Site controls button",
              words: topWords + ["permissions button", "site settings button"],
              .toggle(key: Key.showSiteControlsButton, default: true)),
            E("appearance.button.spaces", .tabs, "Spaces at the foot of the sidebar",
              words: ["spaces button", "bottom bar", "space switcher", "space icons", "buttons under the column"],
              .toggle(key: Key.showSpaceIcons, default: true)),
            E("appearance.reduceAnimations", .appearance, "Reduce animations",
              detail: "Switching tabs, spaces and panels happens at once, without sliding or fading",
              words: ["motion", "animation", "disable animations", "less motion", "accessibility", "faster", "no animations"],
              .toggle(key: Key.reduceAnimations, default: false)),
            E("appearance.lowPower", .appearance, "Simpler motion in Low Power Mode",
              words: ["save power in low power mode", "battery", "low power", "energy", "power saving"],
              .toggle(key: Key.lowPowerSimple, default: true)),
            E("appearance.spaceStyle", .appearance, "Colour",
              detail: "Each space has its own colour, glass and texture",
              words: ["space style", "theme", "colour", "color", "glass", "texture", "background", "wallpaper", "space color", "gradient", "accent"], .link),
        ]

        // MARK: Appearance > Tweaks (page: Tweaks)
        list += [
            E("tweaks.downloadButton", .tweaks, "Download button on photos and videos",
              detail: "Shows a download button on photos and videos, and saves the largest size the page offers to Downloads",
              words: ["download button", "download photos", "download videos", "save images", "instagram download", "media download"], .link),
            E("tweaks.facebookReels", .tweaks, "Hide Reels on Facebook",
              words: ["hide reels", "facebook", "facebook reels", "reels"], .serviceToggle(\.facebookHideReels)),
            E("tweaks.facebookSuggested", .tweaks, "Hide suggested posts on Facebook",
              words: ["hide suggested posts", "facebook", "suggested posts", "people you may know"], .serviceToggle(\.facebookHideSuggested)),
            E("tweaks.redditHot", .tweaks, "Sort Reddit by Hot",
              words: ["sort feeds by hot", "reddit", "reddit sort", "best or hot"], .serviceToggle(\.redditSortHot)),
            E("tweaks.youtubeVideosPerRow", .tweaks, "Videos in a row on YouTube",
              words: ["videos per row", "youtube", "youtube grid", "youtube columns", "youtube layout"],
              .serviceChoice(get: { String($0.youTubeVideosPerRow) },
                             set: { $0.youTubeVideosPerRow = Int($1) ?? 0 },
                             options: [(value: "0", label: "Automatic")] + YouTubeTweaks.videosPerRowRange.map { (value: String($0), label: String($0)) })),
            E("tweaks.youtubeFrameThumbnails", .tweaks, "Show a frame of the video on YouTube",
              detail: "Instead of the picture its maker chose",
              words: ["frame thumbnails", "youtube", "youtube thumbnails", "clickbait thumbnails"], .serviceToggle(\.youTubeFrameThumbnails)),
            E("tweaks.youtubeNoHover", .tweaks, "Stop YouTube previews when you point",
              words: ["disable hover previews", "youtube", "youtube previews", "autoplay preview"], .serviceToggle(\.youTubeNoHoverPreview)),
            E("tweaks.youtubeShorts", .tweaks, "Hide Shorts on YouTube",
              words: ["youtube", "youtube shorts", "hide shorts", "remove shorts"], .serviceToggle(\.youTubeHideShorts)),
            E("tweaks.youtubeHomeSections", .tweaks, "More for YouTube", detail: "Hide parts of the YouTube home page",
              words: ["hide on youtube", "youtube", "youtube home", "hide youtube sections"], .link),
            E("tweaks.sponsorBlock", .tweaks, "Skip sponsors in YouTube videos",
              detail: "Skip sponsored segments, intros, and other non-content on YouTube",
              words: ["youtube", "skip sponsors", "skip ads youtube", "sponsor"], .serviceToggle(\.sponsorBlockEnabled)),
        ]

        // MARK: General (page: General)
        let hold = [(value: "rightOption", label: "Right ⌥"), (value: "rightCommand", label: "Right ⌘"),
                    (value: "function", label: "Fn"), (value: "off", label: "Off")]
        list += [
            E("general.ramble", .general, "Talk instead of typing",
              detail: "Hold the key, talk, let go. Your voice stays on this Mac",
              words: ["voice", "dictation", "speech to text", "talk", "microphone", "voice typing"],
              .toggle(key: "albor.ramble.enabled", default: true)),
            E("general.rambleKey", .general, "Hold to talk", words: ["ramble key", "voice key", "dictation key", "push to talk"],
              .choice(key: "albor.ramble.holdKey", default: "rightOption", options: hold)),
            E("general.rambleAI", .general, "Tidy what I said with my AI", words: ["tidy with your ai", "ramble", "clean up dictation", "voice cleanup"],
              .toggle(key: "albor.ramble.ai", default: true)),
            E("general.callOffer", .general, "Offer to record calls",
              detail: "When a call starts in a tab, Zoom, FaceTime and others. It never records by itself",
              words: ["call", "meeting", "zoom", "facetime", "teams", "record", "transcript", "meeting notes"],
              .toggle(key: "albor.calls.offer", default: true)),
            E("general.askBeforeQuit", .general, "Ask before quitting",
              words: ["warn before quitting albor", "quit warning", "confirm quit", "ask before quitting", "quit", "quitting", "command q", "close app warning"],
              .serviceToggle(\.askBeforeQuit)),
            E("general.autoUpdate", .general, "Update Albor automatically",
              words: ["automatically update albor", "updates", "auto update", "install updates", "software update", "new version"],
              .toggle(key: "SUAutomaticallyUpdate", default: true)),
            E("general.videosWait", .general, "Videos wait for a click",
              words: ["autoplay", "auto play", "stop videos playing", "video autoplay"],
              .toggle(key: Key.videosWaitForClick, default: false)),
            E("general.backspace", .general, "Backspace goes back a page",
              words: ["backspace goes back", "delete key back", "back with backspace", "navigate back"],
              .toggle(key: Key.backspaceGoesBack, default: false)),
            E("general.videoKeys", .general, "Space and arrow keys control videos",
              words: ["video shortcuts", "pause with space", "skip video keys"],
              .toggle(key: Key.videoKeys, default: true)),
            E("general.mergedBookmarks", .tabs, "Show every space's bookmarks together",
              words: ["bookmarks", "merge bookmarks", "all bookmarks"],
              .toggle(key: AlborBookmarkStoreKey.merged, default: false)),
            E("general.pageZoom", .general, "Page zoom", detail: "Where every site starts",
              words: ["zoom", "text size", "default zoom", "bigger text", "smaller text", "font size", "magnify"], .link),
            E("general.translation", .general, "Translation", detail: "Languages and sites you chose always or never for",
              words: ["translate", "translate page", "always translate", "never translate", "language", "foreign language"], .link),
            E("general.downloadsFolder", .general, "Save to", detail: "The folder downloads go to",
              words: ["downloads folder", "download location", "where downloads go", "save downloads"], row: "Save to", .link),
            E("general.askWhereToSave", .general, "Ask where to save each file",
              words: ["download location prompt", "choose download folder each time", "save as"],
              .toggle(key: Key.askWhereToSave, default: false)),
            E("general.globalShortcut", .search, "Open the address field from any app",
              words: ["global shortcut", "hotkey", "spotlight", "quick open", "launcher"], .link),
            E("general.webmail", .search, "Email links open in", words: ["mailto", "gmail", "webmail", "email links", "mail app"], .link),
            E("general.exportSpaces", .general, "Export spaces", words: ["export bookmarks", "backup", "export tabs"], .link),
            E("general.sync", .general, "Sync through a folder",
              words: ["sync", "icloud", "dropbox", "another mac", "backup settings", "sync macs"], .link),
            E("general.autoPiP", .general, "Keep videos playing when you change tab",
              detail: "In a small window",
              words: ["keep videos playing in the sidebar", "picture in picture", "pip", "floating video", "video window", "background video"],
              .serviceToggle(\.autoPictureInPicture)),
            E("general.nestTabs", .tabs, "Group tabs under the page that opened them",
              words: ["nest tabs opened from links", "child tabs", "tab tree", "tabs under parent", "link tabs"],
              .serviceToggle(\.nestTabsFromLinks)),
            E("general.tabManagement", .tabs, "Put unused tabs to sleep",
              words: ["tab management", "unload tabs", "memory", "performance", "sleeping tabs", "tab sleep", "ram", "speed", "battery"],
              .serviceChoice(get: { $0.tabManagementMode.rawValue },
                             set: { if let mode = TabManagementMode(rawValue: $1) { $0.tabManagementMode = mode } },
                             options: [(value: TabManagementMode.powerSaving.rawValue, label: "Sooner, saves battery"),
                                       (value: TabManagementMode.standard.rawValue, label: "Normally"),
                                       (value: TabManagementMode.performance.rawValue, label: "Later, keeps them ready"),
                                       (value: TabManagementMode.never.rawValue, label: "Never")])),
            E("general.startup", .general, "When Albor opens, load",
              words: ["on startup", "launch", "restore tabs", "startup", "opening", "load tabs at launch"],
              .serviceChoice(get: { $0.startupLoadMode.rawValue },
                             set: { if let mode = StartupLoadMode(rawValue: $1) { $0.startupLoadMode = mode } },
                             options: [(value: StartupLoadMode.nothing.rawValue, label: "The last tab"),
                                       (value: StartupLoadMode.favorites.rawValue, label: "The last tab and favourites"),
                                       (value: StartupLoadMode.favoritesAndSpace.rawValue, label: "The last tab, favourites and space")])),
            E("general.archiveAfter", .tabs, "Move old tabs to the Archive after",
              detail: "Pinned tabs and favourites stay",
              words: ["archive tabs after", "auto archive", "old tabs", "close old tabs", "tab clean up", "archive"],
              .serviceChoice(get: { String($0.archiveAfter) },
                             set: { $0.archiveAfter = Int($1) ?? 12 },
                             options: [(value: "12", label: "12 hours"), (value: "24", label: "24 hours"), (value: "168", label: "7 days"),
                                       (value: "720", label: "30 days"), (value: "0", label: "Never")])),
            E("general.searchEngine", .search, "Search engine",
              words: ["default search engine", "google", "duckduckgo", "bing", "search provider", "change search", "ecosia", "brave search"], .link),
            E("general.siteSearch", .search, "Search another site",
              detail: "Type a site's name in the address field and press Tab",
              words: ["site search", "search shortcuts", "bang", "search a site", "prefix"], .link),
        ]

        // MARK: Links (page: Links)
        list += [
            E("links.miniWindow", .search, "Links from other apps open in",
              words: ["open in", "external links", "links from other apps", "mini window", "default browser links", "open links"],
              .serviceChoice(get: { $0.externalLinksInMiniWindow ? "mini" : "tab" },
                             set: { $0.externalLinksInMiniWindow = ($1 == "mini") },
                             options: [(value: "mini", label: "A small window"), (value: "tab", label: "A new tab")])),
            E("links.nookURLs", .links, "Let other apps control Albor", detail: "For launchers such as Raycast and Alfred, with nook:// links",
              words: ["allow nook:// links", "raycast", "alfred", "url scheme", "launcher", "automation"], .serviceToggle(\.allowNookURLs)),
            E("links.airTraffic", .links, "Always open a site in one space",
              words: ["air traffic control", "routing", "link rules", "open links in space", "site rules", "route links"], .link),
        ]

        // MARK: AI (page: AI)
        list += [
            E("ai.assistant", .ai, "Show Albor AI",
              words: ["ai assistant", "albor ai", "chat", "assistant", "ai chat", "hide ai", "apple intelligence"], .serviceToggle(\.showAIAssistant)),
            E("ai.lookItUp", .ai, "Read the results for me",
              detail: "⇧Return in the address field reads the top pages and writes one page from them",
              words: ["look it up", "shift return", "ai search", "answer page", "lookup"], shown: .search, .serviceToggle(\.lookupEnabled)),
            E("ai.tabOrganizer", .ai, "Tidy tabs into groups",
              words: ["tab organizer", "organize tabs", "group tabs", "sort tabs", "clean up tabs", "duplicate tabs", "dedupe"],
              .serviceToggle(\.tabOrganizerEnabled)),
            E("ai.renamePinned", .ai, "Shorten names of pinned tabs",
              words: ["rename pinned tabs", "pinned tab names", "shorten titles", "auto rename"], .serviceToggle(\.autoRenamePinnedTabs)),
            E("ai.linkPreviews", .ai, "Sum up a link",
              detail: "Hold Shift while you point at it",
              words: ["link previews", "summarize link", "link summary", "hover summary"], .serviceToggle(\.linkPreviews)),
            E("ai.tidyDownloads", .ai, "Give files a clear name",
              detail: "Renames downloads with meaningless names after the page they came from",
              words: ["tidy downloads", "rename downloads", "download names", "file names"], shown: .general, .serviceToggle(\.tidyDownloads)),
            // The AI can't change this one (AlborToolsMore.setting_change refuses the AI page).
            E("ai.controlLevel", .ai, "Without asking, it may",
              detail: "It still asks before it sends, pays or deletes, unless you've said otherwise below",
              words: ["what the ai may do on its own", "control", "permission", "permissions", "ask", "approve", "approval", "read only", "autonomy", "access level",
                      "ai control", "ai permissions", "let the ai", "ai asks"],
              .choice(key: AlborControlLevel.key, default: AlborControlLevel.default.rawValue,
                      options: AlborControlLevel.allCases.map { (value: $0.rawValue, label: $0.settingsLabel) })),
            E("ai.payLimit", .ai, "Pay without asking, up to",
              detail: "Per payment. Off means every payment asks",
              words: ["payment limit", "spending limit", "ai payments", "ai pay", "budget", "buy without asking", "money"],
              .choiceInt(key: AlborSiteRules.payLimitKey, default: 0, options: AlborSiteRules.limitOptions)),
            E("ai.textSize", .ai, "Chat text size",
              words: ["bigger text", "larger text", "font size", "text size", "zoom chat", "smaller text", "make text bigger", "readability", "accessibility"], .link),
            E("ai.boldText", .ai, "Bold text", detail: nil,
              words: ["bold", "heavier text", "thicker text", "chat bold", "readability"], .toggle(key: AlborAIAccess.boldKey, default: false)),
            E("ai.largeButtons", .ai, "Larger buttons", detail: nil,
              words: ["large buttons", "bigger buttons", "big buttons", "tap targets", "accessibility", "motor"], .toggle(key: AlborAIAccess.largeButtonsKey, default: false)),
            E("ai.escCloses", .ai, "Esc closes it",
              words: ["esc closes the panel", "esc", "escape", "close panel", "close chat", "keyboard"], .toggle(key: AlborAIAccess.escClosesKey, default: true)),
            E("ai.focusOnOpen", .ai, "Start typing when it opens",
              words: ["cursor goes to the chat box", "focus", "cursor", "keyboard", "type right away", "chat box", "autofocus"], .toggle(key: AlborAIAccess.focusOnOpenKey, default: true)),
            E("ai.shortcut", .ai, "Shortcut to open it",
              words: ["shortcut to open the panel", "keyboard shortcut", "hotkey", "key combination", "open ai", "open chat", "shortcut", "keyboard"], .link),
            E("ai.announce", .ai, "Tell VoiceOver when it's working",
              words: ["tell voiceover when the ai is working", "voiceover", "screen reader", "announce", "blind", "accessibility", "working", "done"], .toggle(key: AlborAIAccess.announceKey, default: true)),
            E("ai.sendPageInfo", .ai, "Send the page's address with my questions",
              detail: "And its title. Never from private windows",
              words: ["send the page's address and title", "privacy", "url", "address", "page title", "page info", "share page", "send page", "tracking"], .toggle(key: AlborAIAccess.sendPageInfoKey, default: true)),
            E("ai.memory", .ai, "Remember what I tell it",
              detail: "Kept as notes on this Mac",
              words: ["remember", "memory", "forget", "notes", "ai memory", "remembers", "what it knows about me", "privacy"], .toggle(key: AlborMemory.key, default: true)),
            E("ai.memoryNotes", .ai, "Notes it has kept", detail: "Read, edit or forget what Your AI has kept",
              words: ["memory notes", "memory", "forget", "forget everything", "delete memory", "edit memory", "remembered", "notes", "show in finder"], .link),
            E("ai.selectionCommands", .ai, "When you select text",
              detail: "Improve, translate or sum up from the right-click menu",
              words: ["selection commands", "selection", "selected text", "right click", "context menu", "improve writing", "fix grammar", "spelling", "translate", "summarize", "explain", "rewrite", "commands", "ai commands", "custom command", "albor ai menu"], .link),
            E("ai.selectionTranslateTo", .ai, "Translate to", detail: "The language Translate uses in the Albor AI menu",
              words: ["translate", "translation language", "selection translate", "target language"], row: "When you select text", .link),
            E("ai.providers", .ai, "Other AI services and tools", detail: "Gemini, OpenRouter, Ollama and other AI services",
              words: ["providers", "api key", "gemini", "openrouter", "ollama", "model", "openai", "ai provider", "custom provider", "models"], shown: .advanced, .link),
            E("ai.webSearch", .ai, "Web Search", words: ["ai web search", "search the web ai", "search engine ai"], row: "Other AI services and tools", shown: .advanced, .link),
            E("ai.browserTools", .ai, "Browser Tools", detail: "What the AI is allowed to do in your tabs",
              words: ["agent", "ai tools", "execution mode", "ai permissions"], row: "Other AI services and tools", shown: .advanced, .link),
            E("ai.mcp", .ai, "MCP Servers", words: ["mcp", "model context protocol", "tools server", "agent tools"], row: "Other AI services and tools", shown: .advanced, .link),
        ]

        // MARK: Privacy, Passwords, Ad Blocker (page: Privacy, Passwords, Ad Blocker)
        list += [
            E("privacy.fingerprinting", .privacy, "Stop sites recognising your Mac",
              detail: "Makes it harder for websites to recognize your Mac and follow you around the web",
              words: ["enhanced fingerprinting protection", "fingerprint", "tracking protection", "anti tracking", "privacy"], .link),
            E("privacy.linkTracking", .privacy, "Remove tracking from links",
              detail: "Removes tracking added to links, so advertisers can't see which link brought you to a site",
              words: ["utm", "tracking parameters", "clean links", "tracker links"], .link),
            E("privacy.warnHTTP", .privacy, "Warn me about sites that aren't secure",
              words: ["warn before opening a site over http", "insecure site", "http warning", "unencrypted", "https", "not secure"], .serviceToggle(\.warnBeforeHTTP)),
            E("privacy.httpsOnly", .privacy, "Secure sites only",
              detail: "Asks before opening any other",
              words: ["https only", "https", "secure connection", "force https", "encrypted only"],
              .toggle(key: "albor.httpsOnly", default: false)),
            E("privacy.searchPageText", .privacy, "Search the text of pages I've read",
              detail: "Kept on this Mac, never from private windows",
              words: ["search page text in history", "history search", "full text history", "page content history", "history privacy"], .link),
            E("privacy.websiteData", .privacy, "Cookies and site data",
              words: ["cookies", "cache", "clear history", "browsing history", "delete cookies", "clear cache", "clear browsing data", "website data"],
              .link),
            E("passwords.offerSave", .passwords, "Offer to save passwords",
              words: ["save passwords", "password manager", "keychain", "remember passwords", "password prompt"],
              .toggle(key: Key.offerToSavePasswords, default: true)),
            E("passwords.fill", .passwords, "Fill in sign-ins",
              words: ["autofill", "auto fill", "fill passwords", "login fill", "saved logins"],
              .toggle(key: Key.fillSignIns, default: true)),
            E("passwords.touchID", .passwords, "Ask for Touch ID first",
              words: ["ask for touch id before filling", "touch id", "biometric", "fingerprint unlock", "verify before fill", "password security"], .link),
            E("passwords.list", .passwords, "Saved passwords", words: ["saved passwords", "see passwords", "view passwords", "delete password", "logins", "accounts"], .link),
            E("adblock.enabled", .adBlocker, "Block ads and trackers",
              words: ["ad & tracker blocker", "ad blocker", "adblock", "block ads", "ads", "advertisements", "trackers", "ublock", "popups", "ad block"],
              .serviceToggle(\.adBlockerEnabled)),
            E("adblock.filters", .adBlocker, "What gets blocked", words: ["filter lists", "allowlist", "whitelist", "allow ads on site", "filters", "update filters"], .link),
        ]

        // MARK: Spaces, Shortcuts, Extensions, Developer
        list += [
            E("spaces.profiles", .spaces, "Sign-ins",
              detail: "Give a space its own logins, cookies and history",
              words: ["profiles", "separate logins", "work and personal", "multiple accounts", "profile"], .link),
            E("spaces.spaces", .spaces, "Your spaces", detail: "Rename, recolour or move a space",
              words: ["spaces", "rename space", "space icon", "space color", "space accent", "new space", "delete space", "workspace"], .link),
            E("shortcuts.websiteFirst", .shortcuts, "Let sites use their own shortcuts first",
              words: ["websites use their own shortcuts first", "site shortcuts", "keyboard conflict", "shortcut conflict", "page shortcuts"], .link),
            E("shortcuts.list", .shortcuts, "All shortcuts", words: ["keyboard shortcuts", "keys", "hotkeys", "rebind", "change shortcut", "key bindings", "reset shortcuts"], .link),
            E("extensions.list", .extensions, "Extensions", detail: "Add, turn on or remove web extensions",
              words: ["chrome extensions", "add ons", "plugins", "install extension", "web extensions", "safari extensions", "remove extension"], .link),
            E("extensions.private", .extensions, "Allow in private windows",
              words: ["extension private", "extensions incognito", "private window extensions"], .link),
            E("developer.mode", .developer, "Developer Mode", detail: "Shows developer tools and lets you turn on Browser Control",
              words: ["devtools", "inspector", "developer tools", "web inspector", "console", "debug"], .link),
            E("developer.browserControl", .developer, "Let outside agents control Albor",
              detail: "Serves MCP on 127.0.0.1:47823 so a coding agent can drive Albor",
              words: ["allow agents to control this browser", "browser control", "mcp server", "agent control", "automation", "claude code control"], .link),
        ]
        return list
    }()
}

/// The bookmark store's key lives in NookWeb; named here so the index reads without importing it.
enum AlborBookmarkStoreKey {
    static let merged = "albor.bookmarks.merged"
}

private extension Array {
    subscript(safe index: Int?) -> Element? {
        guard let index, indices.contains(index) else { return nil }
        return self[index]
    }
}
