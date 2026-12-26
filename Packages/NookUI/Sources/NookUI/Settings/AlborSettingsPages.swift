// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSettingsPages.swift
//  NookUI
//
//  Albor (owner, 22 Dec 2026): Settings in ten sections with plain names. These are the ones about
//  Albor itself (General, Appearance, Tabs, Search, and the sites' part of Advanced); the app adds the
//  ones that need it. Each is a set of Sections, for a Form with `alborSettingsForm()`.
//

#if os(macOS)
import AppKit
import SwiftUI
import NookDesign
import NookSettings
import NookTabsCore
import NookTweaks
import NookWeb

private typealias K = AlborPrefs.Key

// MARK: - General

public struct AlborGeneralSections: View {
    /// Why files can't be renamed on this Mac (no Apple Intelligence), or nil when they can.
    private let tidyNote: String?
    private let showAbout: () -> Void

    public init(tidyNote: String? = nil, showAbout: @escaping () -> Void) {
        self.tidyNote = tidyNote
        self.showAbout = showAbout
    }

    @Environment(\.nookSettings) private var nookSettings
    @Environment(\.alborSettingsQuery) private var query
    @AppStorage("SUAutomaticallyUpdate") private var autoUpdate = true
    @AppStorage(K.downloadsFolder) private var folder = ""
    @AppStorage(K.askWhereToSave) private var ask = false
    @AppStorage(K.defaultPageZoom) private var zoom = 1.0
    @AppStorage(K.videosWaitForClick) private var videosWait = false
    @AppStorage(K.videoKeys) private var videoKeys = true
    @AppStorage(K.backspaceGoesBack) private var backspace = false
    // Ramble. The keys are AlborRamble.Keys, in the app.
    @AppStorage("albor.ramble.enabled") private var rambleOn = true
    @AppStorage("albor.ramble.holdKey") private var rambleKey = "rightOption"
    @AppStorage("albor.ramble.ai") private var rambleAI = true
    @AppStorage("albor.calls.offer") private var callOffer = true

    public var body: some View {
        @Bindable var settings = nookSettings
        Section("Starting up") {
            AlborPrefPicker("When Albor opens, load",
                            [(StartupLoadMode.nothing, "The last tab"), (.favorites, "The last tab and favourites"),
                             (.favoritesAndSpace, "The last tab, favourites and space")],
                            selection: $settings.startupLoadMode)
            AlborPrefToggle("Ask before quitting", isOn: $settings.askBeforeQuit)
            AlborPrefToggle("Update Albor automatically", isOn: $autoUpdate)
        }
        Section("Downloads") {
            AlborPrefButton("Save to", find: "downloads folder",
                            value: folder.isEmpty ? "Downloads" : URL(fileURLWithPath: folder).lastPathComponent, "Change\u{2026}", action: choose)
            AlborPrefToggle("Ask where to save each file", isOn: $ask)
            AlborPrefToggle("Give files a clear name", detail: tidyNote ?? "387494876.pdf is renamed after the page it came from",
                            isOn: $settings.tidyDownloads)
                .disabled(tidyNote != nil)
        }
        Section("Pages and videos") {
            AlborPrefPicker("Page zoom", detail: "Where every site starts. A site you zoom yourself keeps its own",
                            AlborPrefs.zoomSteps.map { ($0, $0.formatted(.percent.precision(.fractionLength(0)))) }, selection: $zoom)
            AlborPrefToggle("Videos wait for a click", isOn: $videosWait)
            AlborPrefToggle("Space and arrow keys control videos", detail: "After you click the video", isOn: $videoKeys)
            AlborPrefToggle("Keep videos playing when you change tab", detail: UserDefaults.standard.string(forKey: "albor.tabLayout") == "top" ? "In a small floating window" : "In a small window above the sidebar",
                            isOn: $settings.autoPictureInPicture)
            AlborPrefPaneButton("Translation", detail: "Languages and sites you chose always or never for", find: "translate language", pane: .translation)
            AlborPrefToggle("Backspace goes back a page", detail: "In pages you open from now on", isOn: $backspace)
        }
        Section("Voice") {
            AlborPrefToggle("Talk instead of typing", detail: "Hold the key, talk, let go. Your voice stays on this Mac", find: "ramble",
                            isOn: $rambleOn)
            if rambleOn {
                AlborPrefPicker("Hold to talk", [("rightOption", "Right Option \u{2325}"), ("rightCommand", "Right Command \u{2318}"),
                                                 ("function", "Fn"), ("off", "Off")], selection: $rambleKey)
                AlborPrefToggle("Tidy what I said with my AI", detail: "The words go to the AI you've connected", isOn: $rambleAI)
            }
            AlborPrefToggle("Offer to record calls", detail: "When a call starts in a tab, Zoom, FaceTime and others. It never records by itself", isOn: $callOffer)
        }
        AlborSyncSettings()
        Section("Moving to another browser") {
            AlborPrefButton("Export spaces", detail: "As a bookmarks file any browser can open", "Export\u{2026}") {
                NotificationCenter.default.post(name: .alborExportSpaces, object: nil)
            }
        }
        // The page's header has it; a search still finds it here.
        if !query.isEmpty {
            Section { AlborPrefButton("About Albor", find: "version", "Show", action: showAbout) }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = AlborPrefs.downloadsFolder
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        folder = url.path
    }
}

// MARK: - The space whose look a page shows

/// The front window's space, for pictures drawn in its colour.
@MainActor private func frontSpace(_ tabs: TabsController) -> SpaceRecord? {
    let spaces = tabs.orderedSpaces.filter { !$0.isAgent }
    let id = tabs.windowRegistry.activeWindow?.spaceID
    return spaces.first { $0.id == id } ?? spaces.first
}

/// Your window in small, in the space's own colour and texture.
public struct AlborWindowPreview: View {
    let space: SpaceRecord?
    var top = false
    var right = false
    var edge = false
    var roomier = false
    let width: CGFloat

    public init(space: SpaceRecord?, top: Bool = false, right: Bool = false, edge: Bool = false, roomier: Bool = false, width: CGFloat) {
        self.space = space
        self.top = top
        self.right = right
        self.edge = edge
        self.roomier = roomier
        self.width = width
    }

    @Environment(\.colorScheme) private var scheme
    private var scale: CGFloat { width / 330 }

    public var body: some View {
        content
            .frame(width: width, height: width * 0.6)
            .background {
                SpaceChromeBackground(theme: space?.theme, accent: space?.accentColor ?? .gray, isActive: true, blursBehind: false)
            }
            .spaceThemeAppearance(space?.theme)
            .clipShape(NookDesign.Radius.shape(13 * max(scale, 0.7)))
            .overlay(NookDesign.Radius.shape(13 * max(scale, 0.7)).strokeBorder(NookDesign.Surface.hairline, lineWidth: 1))
            .accessibilityHidden(true)
    }

    private func bar(_ selected: Bool) -> some View {
        Capsule().fill(Color.primary.opacity(selected ? 0.8 : 0.34)).frame(height: (roomier ? 8 : 6) * scale)
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 8 * scale) {
            ForEach([0.5, 1, 1, 0.75], id: \.self) { part in
                Capsule().fill(Color.primary.opacity(0.07)).frame(width: 190 * part * scale, height: 6 * scale)
            }
        }
        .padding(12 * scale)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(NookDesign.Surface.raised)
        .clipShape(NookDesign.Radius.shape(edge ? 0 : 8 * scale))
        // The page keeps the Mac's own look when the space's colour is always dark.
        .environment(\.colorScheme, scheme)
    }

    @ViewBuilder
    private var content: some View {
        let inset = edge ? 0 : 5 * scale
        if top {
            VStack(spacing: 5 * scale) {
                HStack(spacing: 10 * scale) { ForEach(0..<4, id: \.self) { bar($0 == 1).frame(width: 50 * scale) }; Spacer(minLength: 0) }
                    .padding(.horizontal, 8 * scale).padding(.top, 6 * scale)
                page
            }
            .padding(inset)
        } else {
            let column = VStack(spacing: (roomier ? 11 : 9) * scale) { ForEach(0..<(roomier ? 5 : 6), id: \.self) { bar($0 == 1) }; Spacer(minLength: 0) }
                .padding(.horizontal, 7 * scale).padding(.top, 10 * scale)
                .frame(width: 82 * scale)
            HStack(spacing: 0) {
                if !right { column }
                page
                if right { column }
            }
            .padding(inset)
        }
    }
}

// MARK: - Appearance

public struct AlborAppearanceSections: View {
    public init() {}
    @Environment(TabsController.self) private var tabs
    @Environment(\.nookSettings) private var nookSettings
    @Environment(\.alborSettingsQuery) private var query
    @AppStorage("albor.tabLayout") private var tabLayout = "sidebar"
    @AppStorage(NookDesign.Tab.roomierKey) private var roomier = false
    @AppStorage(K.showLoadingLine) private var loadingLine = true
    @AppStorage(K.pageCardFullScreen) private var cardFullScreen = true
    @AppStorage(K.fadeScrollBars) private var fadeScrollBars = false
    @AppStorage(K.reduceAnimations) private var reduceAnimations = false
    @AppStorage(K.lowPowerSimple) private var lowPower = true
    @AppStorage("albor.glass.style") private var glassStyle = "frosted"
    @AppStorage(K.liquidGlassTab) private var glassTabs = true
    @AppStorage(K.liquidGlass) private var glassElsewhere = true
    @AppStorage(K.insteadOfGlass) private var insteadOfGlass = "solid"
    @State private var spaceID: UUID?

    private var spaces: [SpaceRecord] { tabs.orderedSpaces.filter { !$0.isAgent } }
    private var space: SpaceRecord? { spaces.first { $0.id == spaceID } ?? frontSpace(tabs) }

    public var body: some View {
        @Bindable var settings = nookSettings
        let space = space
        if query.isEmpty {
            Section {
                VStack(spacing: 16) {
                    AlborWindowPreview(space: space, top: tabLayout == "top", right: settings.sidebarPosition == .right,
                                       edge: settings.hideWebContentBorder, roomier: roomier, width: 330)
                        .shadow(color: .black.opacity(0.14), radius: 8, y: 4)
                    VStack(spacing: 2) {
                        Text(space?.theme?.alborColorway?.name ?? "Your own colour").font(NookDesign.Font.titleLarge)
                            .accessibilityAddTraits(.isHeader)
                        if let space { Text("How \(space.name) looks").font(NookDesign.Font.bodyRegular).foregroundStyle(.secondary) }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
        }
        Section("Theme") {
            AlborPrefSegments("Light or dark", detail: "A space can choose its own, with its colour", find: "appearance", [(AppearanceMode.light, "Light"), (.dark, "Dark"), (.system, "Auto")],
                              selection: $settings.appearanceMode)
            if let space {
                AlborPrefRow("Colour", detail: spaces.count > 1 ? "Each space has its own" : nil, find: AlborColorway.all.map(\.name).joined(separator: " ")) {
                    if spaces.count > 1 {
                        AlborSettingsPopup("Space", spaces.map { ($0.id, $0.name) },
                                           selection: Binding(get: { space.id }, set: { spaceID = $0 }))
                    }
                } below: {
                    // The pop-up's own picker, opened out. Its undo goes back to how the space was when it came into view.
                    AlborSpacePicker(theme: theme(space), open: true)
                        .id(space.id)
                        .padding(.top, 4)
                        .padding(.bottom, 6)
                }
                AlborPrefSegments("Glass", detail: "How much of your desktop shows through \(space.name)", glassOptions, selection: glass(space))
            }
        }
        if #available(macOS 26, *) {
            Section("Liquid Glass") {
                AlborPrefToggle("On tabs", detail: "The open tab and favourite", find: "glass on the open tab", isOn: $glassTabs)
                AlborPrefToggle("Everywhere else", detail: "Menus, cards, buttons, and the AI and Notes panels. The window keeps its own", find: "remove turn off liquid glass", isOn: $glassElsewhere)
                if !glassElsewhere {
                    AlborPrefSegments("Instead of glass", [("solid", "Solid"), ("frosted", "Frosted")], selection: $insteadOfGlass)
                }
            }
        }
        Section("Window") {
            AlborPrefRow("Page edges", trailing: { EmptyView() }) {
                HStack(spacing: 16) {
                    AlborPreviewChoice("As a card", selected: !settings.hideWebContentBorder, ring: space?.accentColor ?? .accentColor, action: { settings.hideWebContentBorder = false }) {
                        AlborWindowPreview(space: space, top: tabLayout == "top", right: settings.sidebarPosition == .right,
                                           roomier: roomier, width: 132)
                    }
                    AlborPreviewChoice("Edge to edge", selected: settings.hideWebContentBorder, ring: space?.accentColor ?? .accentColor, action: { settings.hideWebContentBorder = true }) {
                        AlborWindowPreview(space: space, top: tabLayout == "top", right: settings.sidebarPosition == .right,
                                           edge: true, roomier: roomier, width: 132)
                    }
                }
            }
            AlborPrefToggle("Keep the card in full screen", isOn: $cardFullScreen)
                .disabled(settings.hideWebContentBorder)
            AlborPrefToggle("Loading line at the top of the page", isOn: $loadingLine)
            AlborPrefToggle("Show a link's address", detail: "At the foot of the page, when you point at a link", isOn: $settings.showLinkStatusBar)
            AlborPrefToggle("Hide scroll bars when you stop scrolling", detail: "In pages you open from now on", isOn: $fadeScrollBars)
        }
        Section("Motion") {
            AlborPrefToggle("Reduce animations", isOn: $reduceAnimations)
            AlborPrefToggle("Simpler motion in Low Power Mode", isOn: $lowPower)
        }
    }

    /// The space's look, written straight back so the window changes as you drag. Nothing is saved until something moves.
    private func theme(_ space: SpaceRecord) -> Binding<SpaceTheme> {
        Binding {
            let now = tabs.space(space.id) ?? space
            return now.theme ?? SpaceTheme(accentHex: now.accentHex)
        } set: { tabs.setTheme($0, forSpace: space.id) }
    }

    private enum Glass: Hashable { case none, frosted, liquid }
    private var glassOptions: [(Glass, String)] {
        if #available(macOS 26, *) { [(.none, "None"), (.frosted, "Frosted"), (.liquid, "Liquid")] } else { [(.none, "None"), (.frosted, "Frosted")] }
    }

    /// The space's own glass. A space with no theme of its own follows the app's.
    private func glass(_ space: SpaceRecord) -> Binding<Glass> {
        Binding {
            guard space.theme?.glassEnabled ?? nookSettings.themeTranslucency else { return .none }
            return space.theme?.liquidGlass ?? (glassStyle == "liquid") ? .liquid : .frosted
        } set: { choice in
            if var theme = space.theme {
                if choice == .none { theme.glassEnabled = false } else { theme.wearGlass(liquid: choice == .liquid) }
                tabs.setTheme(theme, forSpace: space.id)
            } else {
                nookSettings.themeTranslucency = choice != .none
                if choice != .none { glassStyle = choice == .liquid ? "liquid" : "frosted" }
            }
        }
    }
}

// MARK: - Tabs

public struct AlborTabsSections: View {
    public init() {}
    @Environment(TabsController.self) private var tabs
    @Environment(\.nookSettings) private var nookSettings
    @AppStorage("albor.tabLayout") private var tabLayout = "sidebar"
    @AppStorage(K.slideColumn) private var slideColumn = true
    @AppStorage(K.commandSIconsOnly) private var commandSIcons = false
    @AppStorage(NookDesign.Tab.roomierKey) private var roomier = false
    @AppStorage(K.tabsShowLetter) private var showLetter = false
    @AppStorage(K.highContrastTabTitles) private var contrast = false
    @AppStorage(K.addressOnCurrentTab) private var addressOnTab = false
    @AppStorage(K.tabNumbers) private var tabNumbers = true
    @AppStorage(K.pinCounts) private var pinCounts = true
    @AppStorage(K.pinsPeek) private var pinsPeek = true
    @AppStorage("albor.bookmarks.barHidden") private var barHidden = false
    @AppStorage(K.bookmarksNewTabsOnly) private var newTabsOnly = true
    @AppStorage(K.bookmarksIconsOnly) private var iconsOnly = false
    @AppStorage(AlborBookmarkStore.mergedKey) private var merged = false
    @AppStorage(K.showSidebarButton) private var sidebarButton = true
    @AppStorage(K.showBackButton) private var backButton = true
    @AppStorage(K.showForwardButton) private var forwardButton = true
    @AppStorage(K.showReloadButton) private var reloadButton = true
    @AppStorage(K.showNotesButton) private var notesButton = true
    @AppStorage(K.showChatButton) private var chatButton = true
    @AppStorage(K.showSiteControlsButton) private var siteControls = true
    @AppStorage(K.showSpaceIcons) private var spaceIcons = true

    public var body: some View {
        @Bindable var settings = nookSettings
        let space = frontSpace(tabs)
        let top = tabLayout == "top"
        Section("Layout") {
            AlborPrefRow("Tab layout", trailing: { EmptyView() }) {
                HStack(spacing: 16) {
                    AlborPreviewChoice("Down the side", selected: !top, ring: space?.accentColor ?? .accentColor, action: { tabLayout = "sidebar" }) {
                        AlborWindowPreview(space: space, right: settings.sidebarPosition == .right,
                                           edge: settings.hideWebContentBorder, roomier: roomier, width: 132)
                    }
                    AlborPreviewChoice("Across the top", selected: top, ring: space?.accentColor ?? .accentColor, action: { tabLayout = "top" }) {
                        AlborWindowPreview(space: space, top: true, edge: settings.hideWebContentBorder, roomier: roomier, width: 132)
                    }
                }
            }
            // Albor (top-tabs plan): rows about the sidebar go while there is none.
            if !top {
                AlborPrefSegments("Sidebar position", [(SidebarPosition.left, "Left"), (.right, "Right")], selection: $settings.sidebarPosition)
                AlborPrefToggle("\u{2318}S leaves a strip of icons", detail: "Instead of hiding the sidebar", isOn: $commandSIcons)
                AlborPrefToggle("Slide the sidebar in and out", isOn: $slideColumn)
            }
        }
        Section("How tabs look") {
            AlborPrefToggle("Larger tabs", isOn: $roomier)
            AlborPrefSegments("Tabs show", [(false, "Site icon"), (true, "First letter")], selection: $showLetter)
            AlborPrefToggle("Stronger tab titles", detail: "Black or white instead of soft grey", isOn: $contrast)
            AlborPrefToggle("Show the address on the open tab", detail: "Its title comes back when you point at it", isOn: $addressOnTab)
            AlborPrefToggle("Tab numbers while you hold \u{2318}", detail: "Go to a tab with \u{2318}1 to \u{2318}9", isOn: $tabNumbers)
        }
        Section("Old tabs") {
            AlborPrefPicker("Move old tabs to the Archive after", detail: "Pinned tabs and favourites stay",
                            [(12, "12 hours"), (24, "24 hours"), (168, "7 days"), (720, "30 days"), (0, "Never")], selection: $settings.archiveAfter)
            AlborPrefPicker("Put unused tabs to sleep", detail: "A sleeping tab loads again when you open it",
                            [(TabManagementMode.powerSaving, "Sooner, saves battery"), (.standard, "Normally"),
                             (.performance, "Later, keeps them ready"), (.never, "Never")], selection: $settings.tabManagementMode)
            AlborPrefButton("Put all other tabs to sleep", find: "unload inactive memory", "Sleep now") { tabs.unloadAllHidden() }
            AlborPrefToggle("Group tabs under the page that opened them", isOn: $settings.nestTabsFromLinks)
        }
        Section("Pins and bookmarks") {
            AlborPrefToggle("Pinned tabs open links in Peek", detail: "Links to other sites, from favourites too. Off, they open in a new tab",
                            find: "preview link small window", isOn: $pinsPeek)
            if !top {
                AlborPrefToggle("Unread counts on favourites", isOn: $pinCounts)
                AlborPrefToggle("Preview favourites when you point at them", detail: "For GitHub: your open pull requests",
                                isOn: $settings.favoritePreviews)
            }
            AlborPrefToggle("Show the bookmarks bar", detail: "Once this space has bookmarks (\u{21E7}\u{2318}B)",
                            isOn: Binding(get: { !barHidden }, set: { barHidden = !$0 }))
            AlborPrefToggle("Bookmarks bar only on new tabs", isOn: $newTabsOnly)
                .disabled(barHidden)
            AlborPrefToggle("Bookmarks bar shows only icons", isOn: $iconsOnly)
                .disabled(barHidden)
            AlborPrefToggle("Show every space's bookmarks together", isOn: $merged)
        }
        Section("Buttons") {
            if !top { AlborPrefToggle("Sidebar button", isOn: $sidebarButton) }
            AlborPrefToggle("Back button", isOn: $backButton)
            AlborPrefToggle("Forward button", isOn: $forwardButton)
            AlborPrefToggle("Reload button", isOn: $reloadButton)
            AlborPrefToggle("Notes button", isOn: $notesButton)
            AlborPrefToggle("Albor AI button", isOn: $chatButton)
            AlborPrefToggle("Site controls button", isOn: $siteControls)
            if !top {
                AlborPrefToggle("Spaces at the foot of the sidebar", isOn: $spaceIcons)
            }
        }
    }
}

// MARK: - Search

public struct AlborSearchSections: View {
    public init() {}
    @Environment(\.nookSettings) private var nookSettings
    @AppStorage(K.globalShortcut) private var shortcut = ""
    @AppStorage(K.webmail) private var webmail = ""
    @State private var addingEngine = false
    @State private var addingSite = false

    private var engines: [(String, String)] {
        SearchProvider.allCases.map { ($0.rawValue, $0.displayName) } + nookSettings.customSearchEngines.map { ($0.id.uuidString, $0.name) }
    }

    public var body: some View {
        @Bindable var settings = nookSettings
        Section("Search with") {
            AlborPrefPicker("Search engine", engines, selection: $settings.searchEngineId)
            if let own = nookSettings.customSearchEngines.first(where: { $0.id.uuidString == nookSettings.searchEngineId }) {
                AlborPrefButton("Remove \(own.name)", "Remove") {
                    nookSettings.customSearchEngines.removeAll { $0.id == own.id }
                    nookSettings.searchEngineId = SearchProvider.google.rawValue
                }
            }
            AlborPrefButton("Another search engine", "Add\u{2026}") { addingEngine = true }
                .sheet(isPresented: $addingEngine) { CustomSearchEngineEditor { nookSettings.customSearchEngines.append($0) } }
            AlborPrefToggle("Read the results for me", detail: "\u{21E7}Return in the address field reads the top pages and writes one page from them",
                            find: "look it up", isOn: $settings.lookupEnabled)
        }
        Section {
            ForEach(nookSettings.siteSearchEntries) { entry in
                AlborPrefButton(entry.name, value: entry.domain, "Remove") { nookSettings.siteSearchEntries.removeAll { $0.id == entry.id } }
            }
            AlborPrefButton("Search another site", "Add\u{2026}") { addingSite = true }
                .sheet(isPresented: $addingSite) { SiteSearchEntryEditor(entry: nil) { nookSettings.siteSearchEntries.append($0) } }
            AlborPrefButton("Put back the sites Albor came with", "Reset") { nookSettings.siteSearchEntries = SiteSearchEntry.defaultSites }
        } header: {
            Text("Search one site")
        } footer: {
            Text("Type a site's name in the address field and press Tab.")
        }
        Section("From other apps") {
            AlborPrefPicker("Open the address field from any app",
                            [("", "Off"), ("optionSpace", "\u{2325} Space"), ("controlSpace", "\u{2303} Space"),
                             ("optionCommandSpace", "\u{2325}\u{2318} Space")], selection: $shortcut)
            AlborPrefPicker("Links from other apps open in", [(true, "A small window"), (false, "A new tab")],
                            selection: $settings.externalLinksInMiniWindow)
            AlborPrefPicker("Email links open in", [("", "Your Mac's mail app")] + AlborWebmail.allCases.map { ($0.rawValue, $0.title) },
                            selection: $webmail)
        }
    }
}

// MARK: - Advanced: sites and links

public struct AlborSiteSections: View {
    public init() {}
    @Environment(\.nookSettings) private var nookSettings

    public var body: some View {
        @Bindable var settings = nookSettings
        Section("YouTube") {
            AlborPrefPicker("Videos in a row on YouTube", [(0, "Automatic")] + YouTubeTweaks.videosPerRowRange.map { ($0, "\($0)") },
                            selection: $settings.youTubeVideosPerRow)
            AlborPrefToggle("Skip sponsors in YouTube videos", detail: "Uses SponsorBlock, a list kept by its community", isOn: $settings.sponsorBlockEnabled)
            AlborPrefToggle("Hide Shorts on YouTube", isOn: $settings.youTubeHideShorts)
            AlborPrefToggle("Show a frame of the video on YouTube", detail: "Instead of the picture its maker chose", isOn: $settings.youTubeFrameThumbnails)
            AlborPrefToggle("Stop YouTube previews when you point", isOn: $settings.youTubeNoHoverPreview)
            AlborPrefPaneButton("More for YouTube", detail: "Hide parts of its home page, choose what to skip", pane: .youTube)
        }
        Section("Other sites") {
            AlborPrefToggle("Hide Reels on Facebook", isOn: $settings.facebookHideReels)
            AlborPrefToggle("Hide suggested posts on Facebook", isOn: $settings.facebookHideSuggested)
            AlborPrefToggle("Sort Reddit by Hot", isOn: $settings.redditSortHot)
            AlborPrefPaneButton("Download button on photos and videos", "Choose sites\u{2026}", pane: .downloadSites)
        }
        Section("Links") {
            AlborPrefPaneButton("Always open a site in one space", "Rules\u{2026}", pane: .linkRules)
            AlborPrefToggle("Let other apps control Albor", detail: "For launchers such as Raycast and Alfred, with nook:// links",
                            isOn: $settings.allowNookURLs)
        }
    }
}

/// The sites that get a download button on their photos and videos.
public struct AlborDownloadSitesPage: View {
    public init() {}
    @Environment(\.nookSettings) private var nookSettings
    @State private var adding = false
    @State private var site = ""

    public var body: some View {
        Form {
            Section {
                ForEach(nookSettings.mediaDownloadSites, id: \.self) { site in
                    AlborPrefButton(site, "Remove") { nookSettings.mediaDownloadSites.removeAll { $0 == site } }
                }
                AlborPrefButton("Another site", "Add\u{2026}") { adding = true }
            } footer: {
                Text("A button on each photo and video saves the largest size the page offers.")
            }
        }
        .alborSettingsForm()
        .alert("Add a site", isPresented: $adding) {
            TextField("instagram.com", text: $site)
            Button("Add") {
                let domain = SiteRoutingRule.normalizeDomain(site)
                if !domain.isEmpty, !nookSettings.mediaDownloadSites.contains(domain) { nookSettings.mediaDownloadSites.append(domain) }
                site = ""
            }
            .disabled(SiteRoutingRule.normalizeDomain(site).isEmpty)
            Button("Cancel", role: .cancel) { site = "" }
        }
    }
}

/// YouTube's full list.
public struct AlborYouTubePage: View {
    public init() {}
    public var body: some View {
        Form { YouTubeSettingsSections() }.alborSettingsForm()
    }
}
#endif
