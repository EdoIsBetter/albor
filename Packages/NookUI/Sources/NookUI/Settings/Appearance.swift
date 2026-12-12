// Licensed under GPL-3.0. See LICENSE.
//
//  Appearance.swift
//  Nook
//
//  Created by Maciek Bagiński on 07/12/2025.
//
//  Albor (28 Nov 2026): rebuilt as the Settings page's rows, with the whole of the Search
//  browser's appearance list: the window, glass, the space's style, tabs, pins and bookmarks,
//  the buttons, and motion. Pictures show a choice wherever a picture says it better.
//

import NookSettings
import NookDesign
import SwiftUI
import NookTabsCore
import NookWeb

public struct SettingsAppearanceTab: View {
    @Environment(\.nookSettings) var nookSettings

    public init() {}

    public var body: some View {
        #if os(macOS)
        AlborAppearancePage()
        #else
        @Bindable var settings = nookSettings
        Form {
            Picker("Appearance", selection: $settings.appearanceMode) {
                ForEach(AppearanceMode.allCases) { Text($0.displayName).tag($0) }
            }
        }
        #endif
    }
}

#if os(macOS)
private typealias K = AlborPrefs.Key

public struct AlborAppearancePage: View {
    public init() {}
    @Environment(\.nookSettings) private var nookSettings

    // Window
    @AppStorage(K.slideColumn) private var slideColumn = true
    @AppStorage(K.commandSIconsOnly) private var commandSIcons = false
    @AppStorage(K.showLoadingLine) private var loadingLine = true
    @AppStorage(K.pageCardFullScreen) private var cardFullScreen = true
    @AppStorage(K.fadeScrollBars) private var fadeScrollBars = false
    @AppStorage(K.darkenLightPages) private var darken = false
    // Glass
    @AppStorage(K.glassStyle) private var glassStyle = "frosted"
    @AppStorage(K.glassClear) private var glassClear = 0.4
    @AppStorage(K.glassGrain) private var glassGrain = 0.0
    // Tabs
    @AppStorage("albor.tabLayout") private var tabLayout = "sidebar"
    @AppStorage(K.shortTabBar) private var shortBar = false
    @AppStorage(K.addressWidth) private var addressWidth = 260.0
    @AppStorage(K.liquidGlassTab) private var liquidTab = true
    @AppStorage(NookDesign.Tab.roomierKey) private var roomier = false
    @AppStorage(K.tabsShowLetter) private var showLetter = false
    @AppStorage(K.highContrastTabTitles) private var contrast = false
    @AppStorage(K.addressOnCurrentTab) private var addressOnTab = false
    @AppStorage(K.tabNumbers) private var tabNumbers = true
    // Pins and bookmarks
    @AppStorage(K.pinCounts) private var pinCounts = true
    @AppStorage("albor.favoritesBar") private var favoritesBar = true
    @AppStorage(K.bookmarksBarAbovePage) private var bookmarksAbovePage = false
    @AppStorage(K.bookmarksIconsOnly) private var bookmarksIconsOnly = false
    @AppStorage("albor.bookmarks.barHidden") private var bookmarksBarHidden = false
    @AppStorage(K.bookmarksNewTabsOnly) private var bookmarksNewTabsOnly = false
    // Buttons
    @AppStorage(K.showSidebarButton) private var sidebarButton = true
    @AppStorage(K.showBackButton) private var backButton = true
    @AppStorage(K.showForwardButton) private var forwardButton = true
    @AppStorage(K.showReloadButton) private var reloadButton = true
    @AppStorage(K.showNotesButton) private var notesButton = true
    @AppStorage(K.showChatButton) private var chatButton = true
    @AppStorage(K.showSiteControlsButton) private var siteControls = true
    @AppStorage(K.showLibraryButton) private var libraryButton = true
    @AppStorage(K.showSpaceIcons) private var spaceIcons = true
    @AppStorage(K.showNewSpaceButton) private var newSpaceButton = true
    // Motion
    @AppStorage(K.reduceAnimations) private var reduceAnimations = false
    @AppStorage(K.lowPowerSimple) private var lowPower = true

    private var top: Bool { tabLayout == "top" }

    public var body: some View {
        @Bindable var settings = nookSettings
        VStack(alignment: .leading, spacing: 28) {
            AlborSettingsGroup("Window", icon: "macwindow") {
                AlborSettingRow("Appearance", icon: "circle.lefthalf.filled", detail: "Light, dark, or as your Mac is") {
                    AlborSegmented([(AppearanceMode.light, "Light"), (.dark, "Dark"), (.system, "Auto")],
                                   selection: $settings.appearanceMode)
                }
                AlborSettingRow("Sidebar position", icon: "sidebar.left", detail: "The side the tabs sit on", trailing: { EmptyView() }) {
                    HStack(spacing: 14) {
                        ForEach(SidebarPosition.allCases) { side in
                            AlborPreviewChoice(side.displayName, selected: settings.sidebarPosition == side,
                                               action: { settings.sidebarPosition = side }) {
                                AlborWindowSketch(tabs: .side, sidebarOnRight: side == .right, glass: settings.themeTranslucency)
                                    .frame(width: 120)
                            }
                        }
                    }
                }
                AlborToggleRow("Slide the column in and out", icon: "rectangle.lefthalf.inset.filled.arrow.left",
                               detail: "A gentler slide when ⌘S brings the column out or puts it away", isOn: $slideColumn)
                AlborToggleRow("⌘S makes the column icons only", icon: "arrow.down.right.and.arrow.up.left",
                               detail: "The tabs stay in sight as a narrow column of icons; ⌘S again brings the titles back",
                               info: "Drag the sidebar narrower than 130 points for the same strip of icons.", isOn: $commandSIcons)
                AlborToggleRow("Loading line along the page's top", icon: "line.horizontal.3.decrease",
                               detail: "A thin line shows how far a page has loaded", isOn: $loadingLine)
                AlborSettingRow("The page as a card", icon: "rectangle.inset.filled",
                                detail: "A little room around the page, with rounded corners", trailing: { EmptyView() }) {
                    HStack(spacing: 16) {
                        AlborPreviewChoice("As a card", selected: !settings.hideWebContentBorder,
                                           action: { settings.hideWebContentBorder = false }) { AlborCardSketch(card: true) }
                        AlborPreviewChoice("Edge to edge", selected: settings.hideWebContentBorder,
                                           action: { settings.hideWebContentBorder = true }) { AlborCardSketch(card: false) }
                    }
                }
                AlborToggleRow("Keep the card in full screen", icon: "arrow.up.left.and.arrow.down.right",
                               detail: "Off, the page goes edge to edge when the window fills the screen", isOn: $cardFullScreen)
                AlborToggleRow("Show the address in the page", icon: "link",
                               detail: "The page's address in a bar over the page, to type in", isOn: $settings.topBarAddressView)
                AlborToggleRow("Fade scroll bars when scrolling stops", icon: "scroll",
                               detail: "Thin bars over the page that come up only as it scrolls, even with a mouse",
                               info: "For pages opened after the change.", isOn: $fadeScrollBars)
                AlborToggleRow("Darken pages that stay light", icon: "moon",
                               detail: "In dark mode, pages without a dark look of their own are darkened too", isOn: $darken)
                AlborToggleRow("Preview link addresses", icon: "link.badge.plus",
                               detail: "A link's address shows at the foot of the page under the pointer", isOn: $settings.showLinkStatusBar)
            }

            AlborSettingsGroup("Glass", icon: "square.on.square.dashed") {
                AlborToggleRow("Glass", icon: "square.on.square",
                               detail: "What is behind the window shows through the tabs and the frame, blurred",
                               info: "Not in full screen, where there is nothing behind the window.", isOn: $settings.themeTranslucency)
                if settings.themeTranslucency {
                    AlborSettingRow("Glass style", icon: "drop", detail: "Frosted, or the Mac's Liquid Glass") {
                        AlborSegmented([("frosted", "Frosted"), ("liquid", "Liquid")], selection: $glassStyle)
                    }
                    AlborSettingRow("Transparency", icon: "circle.dotted.circle",
                                    detail: "From the space's colour on the glass to clear glass",
                                    info: "For spaces without a style of their own; a styled space has its own Glass to Tinted slider below.") {
                        AlborEndsSlider("Tinted", "Clear", value: $glassClear)
                    }
                    AlborSettingRow("Grain", icon: "circle.grid.3x3", detail: "A still noise over the glass") {
                        AlborEndsSlider("None", "More", value: $glassGrain)
                    }
                }
            }

            AlborSpaceStyleSettings()

            AlborSettingsGroup("Tabs", icon: "textformat.size") {
                AlborSettingRow("Tab layout", icon: "rectangle.split.3x1",
                                detail: top ? "One bar across the top, then this space's tabs" : "Down the side, with your pins and folders",
                                trailing: { EmptyView() }) {
                    HStack(spacing: 18) {
                        AlborPreviewChoice("Down the side", selected: !top, action: { tabLayout = "sidebar" }) {
                            AlborWindowSketch(tabs: .side, roomier: roomier).frame(width: 150)
                        }
                        AlborPreviewChoice("Across the top", selected: top, action: { tabLayout = "top" }) {
                            AlborWindowSketch(tabs: .top, favoritesBar: favoritesBar).frame(width: 150)
                        }
                    }
                }
                if top {
                    AlborToggleRow("Shorter tab bar", icon: "arrow.up.and.down.text.horizontal",
                                   detail: "Only a few points above and below the tabs, for more of the page", isOn: $shortBar)
                    AlborSettingRow("Address width", icon: "arrow.left.and.right", detail: "Before the tabs across the top") {
                        AlborEndsSlider("Narrow", "Wide", value: $addressWidth, range: 160...420)
                    }
                }
                AlborToggleRow("Liquid Glass tab", icon: "drop.halffull",
                               detail: "The tab or pinned tile you're on under a pane of Liquid Glass that answers the pointer",
                               info: "On macOS 26 and later.", isOn: $liquidTab)
                if !top {
                    AlborToggleRow("Roomier tabs", icon: "textformat.size.larger",
                                   detail: "Taller rows and larger titles in the column", isOn: $roomier)
                }
                AlborSettingRow("Tabs show", icon: "a.square", detail: "The site's icon, or the first letter of its name") {
                    AlborSegmented([(false, "Icon"), (true, "Letter")], selection: $showLetter)
                }
                AlborToggleRow("High contrast text", icon: "textformat",
                               detail: "Tab titles in black or white, instead of soft grey", isOn: $contrast)
                AlborToggleRow("Show the address on the current tab", icon: "link.circle",
                               detail: "The site instead of the title; the title comes back under the pointer", isOn: $addressOnTab)
                AlborToggleRow("Tab numbers while ⌘ is held", icon: "number",
                               detail: "Go to a tab with ⌘1 to ⌘9", isOn: $tabNumbers)
            }

            AlborSettingsGroup("Pins and bookmarks", icon: "pin") {
                AlborToggleRow("Show counts on pins", icon: "app.badge",
                               detail: "A pinned page's unread count, from its title, as a badge on its icon", isOn: $pinCounts)
                // Albor (bookmarks spec): one switch for both layouts, the same as ⇧⌘B.
                AlborToggleRow("Show the bookmarks bar", icon: "bookmark",
                               detail: "Your bookmarks in a row under the toolbar, once this space has some (⇧⌘B)",
                               isOn: Binding(get: { !bookmarksBarHidden }, set: { bookmarksBarHidden = !$0 }))
                AlborToggleRow("Icons only on the bookmarks bar", icon: "square.grid.3x1.below.line.grid.1x2",
                               detail: "Each bookmark as its site's icon, its name on hover", isOn: $bookmarksIconsOnly)
                AlborToggleRow("Bookmarks bar only on new tabs", icon: "plus.square.on.square",
                               detail: "Hidden while a page is open, as Chrome and Edge can", isOn: $bookmarksNewTabsOnly)
                AlborToggleRow("Previews when hovering favorites", icon: "eye",
                               detail: "A favorite shows its page under the pointer", isOn: $settings.favoritePreviews)
            }

            AlborSettingsGroup("Buttons", icon: "button.horizontal.top.press") {
                AlborSettingRow("Buttons at the top", icon: "menubar.rectangle",
                                detail: "Untick any you reach with the keys: the address and tabs get the room",
                                trailing: { EmptyView() }) {
                    AlborCheckGrid(items: [
                        ("Sidebar", $sidebarButton), ("Back", $backButton), ("Forward", $forwardButton),
                        ("Reload", $reloadButton), ("Notes", $notesButton), ("Albor AI", $chatButton),
                        ("Site controls", $siteControls),
                    ])
                }
                AlborSettingRow("Buttons under the column", icon: "dock.rectangle",
                                detail: "The library, your spaces and new space; with none, the bar goes",
                                trailing: { EmptyView() }) {
                    // Albor (12 Dec 2026): no Library button any more (the Library is a page).
                    AlborCheckGrid(items: [("Spaces", $spaceIcons)])   // Albor (12 Dec 2026): no + button any more
                }
            }

            AlborSettingsGroup("Motion", icon: "wind") {
                AlborToggleRow("Reduce animations", icon: "figure.walk.motion",
                               detail: "Switching tabs, spaces and panels happens at once, without sliding or fading",
                               isOn: $reduceAnimations)
                AlborToggleRow("Save power in Low Power Mode", icon: "battery.25percent",
                               detail: "Simpler motion while your Mac is saving power", isOn: $lowPower)
            }
        }
    }
}

/// A wrapping set of checkboxes, for switching buttons on and off.
private struct AlborCheckGrid: View {
    let items: [(String, Binding<Bool>)]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)], alignment: .leading, spacing: 8) {
            ForEach(items.indices, id: \.self) { i in
                Toggle(items[i].0, isOn: items[i].1).toggleStyle(.checkbox).font(.system(size: 12.5))
            }
        }
    }
}

/// Albor (28 Nov 2026): pick a space and change its style in place: the same editor as the
/// theme pop-up, with the window drawn in that space's colour beside it.
struct AlborSpaceStyleSettings: View {
    @Environment(TabsController.self) private var tabs
    @Environment(\.nookSettings) private var nookSettings
    @State private var spaceID: UUID?

    private var spaces: [SpaceRecord] { tabs.orderedSpaces.filter { !$0.isAgent } }

    var body: some View {
        AlborSettingsGroup("Space style", icon: "paintpalette") {
            if let space = spaces.first(where: { $0.id == spaceID }) ?? spaces.first {
                AlborSettingRow("Space", icon: "square.stack", detail: "Colour, glass to tinted, grain and texture; the window changes as you go") {
                    Picker("Space", selection: Binding(get: { space.id }, set: { spaceID = $0 })) {
                        ForEach(spaces) { item in
                            Label { Text(item.name) } icon: { SpaceIcon(item.icon) }.tag(item.id)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                HStack(alignment: .top, spacing: 24) {
                    let accent = Color(hex: space.theme.map { SpaceTheme.accentColor($0.points[0]).hex } ?? space.accentHex)
                    VStack(spacing: 8) {
                        AlborWindowSketch(tabs: .side, glass: nookSettings.themeTranslucency, tint: accent)
                            .frame(width: 200)
                        Text("How \(space.name) looks").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    SpaceThemeEditor(space: space).id(space.id)
                }
                .padding(14)
            }
        }
    }
}
#endif
