// Licensed under GPL-3.0. See LICENSE.
//
//  AlborAppMenu.swift
//  Albor
//
//  Owner, 15 Dec 2026: an application menu button at the toolbar's right end (after Opera and
//  Zigzag), drawn as a panel: an icon, the name and the shortcut on every row, a Zoom row with
//  its controls. Every row runs the real menu-bar command, so the two can never disagree.

import AlborYabPanel
import SwiftUI
import AppKit
import NookDesign
import NookUI
import NookWeb

struct AlborAppMenuButton: View {
    let color: Color
    var buttonScheme: ColorScheme? = nil
    @Environment(\.colorScheme) private var windowScheme
    @Environment(BrowserWindowState.self) private var windowState

    var body: some View {
        let ui = AlborWindowUI.of(windowState.id)
        Button { ui.appMenuOpen ? AlborAppMenuOverlay.close(ui) : (ui.appMenuOpen = true) } label: {
            Label { Text("Application Menu") } icon: { AlborIcon(.more) }
                .labelStyle(.iconOnly)
        }
        .foregroundStyle(color)
        .buttonStyle(NookIconButtonStyleAlbor(on: ui.appMenuOpen, radius: TopBarMetrics.buttonRadius, side: TopBarMetrics.control))
        // Only the toolbar button follows the page color. The panel follows the window.
        .environment(\.colorScheme, buttonScheme ?? windowScheme)
        .alborHelp("Application menu")
        .anchorPreference(key: AlborAppMenuAnchorKey.self, value: .bounds) { $0 }
    }
}

/// Where the button sits, so the panel can hang off it.
struct AlborAppMenuAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>?
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

/// The menu in the window, as the other toolbar panels (owner, 25 Dec 2026). A system popover ran its arrow into
/// its own rounded corner here, with the button at the window's edge.
struct AlborAppMenuOverlay: View {
    let anchor: Anchor<CGRect>?

    @Environment(BrowserWindowState.self) private var windowState
    @State private var appeared = false

    private var ui: AlborWindowUI { AlborWindowUI.of(windowState.id) }

    var body: some View {
        GeometryReader { proxy in
            if ui.appMenuOpen, let anchor {
                let place = AlborPanelMetrics.place(under: proxy[anchor], in: proxy.size)
                ZStack(alignment: .topLeading) {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { close() }

                    // In a short window the rows scroll.
                    ViewThatFits(in: .vertical) {
                        AlborAppMenuPanel(close: close)
                        ScrollView { AlborAppMenuPanel(close: close) }
                    }
                    .frame(width: AlborPanelMetrics.width)
                    .alborPanelSurface(arrowX: place.arrowX)
                    .scaleEffect(appeared ? 1 : 0.88, anchor: place.growth)
                    .opacity(appeared ? 1 : 0)
                    .onAppear {
                        withAnimation(NookDesign.Motion.panel) { appeared = true }
                    }
                    .onDisappear { appeared = false }
                    .frame(height: max(0, proxy.size.height - place.origin.y - AlborPanelMetrics.inset), alignment: .top)
                    .offset(x: place.origin.x, y: place.origin.y)

                    // Escape, even while the page has the keyboard.
                    Button("Close", action: close)
                        .keyboardShortcut(.cancelAction)
                        .opacity(0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .transition(.opacity)
                .onExitCommand { close() }
            }
        }
        .ignoresSafeArea()
        .onChange(of: windowState.selectedItemID) { _, _ in close() }
        // One toolbar panel at a time.
        .onChange(of: ui.appMenuOpen) { _, open in
            guard open else { return }
            ui.bookmarkCardID = nil
            ui.siteInfoHost = nil
            windowState.isExtensionLibraryVisible = false
        }
        .onChange(of: ui.bookmarkCardID) { _, id in if id != nil { ui.appMenuOpen = false } }
        .onChange(of: windowState.isExtensionLibraryVisible) { _, shown in if shown { ui.appMenuOpen = false } }
    }

    private func close() { Self.close(ui) }

    static func close(_ ui: AlborWindowUI) {
        guard ui.appMenuOpen else { return }
        withAnimation(NookDesign.Motion.panelOut) { ui.appMenuOpen = false }
    }
}

private struct AlborAppMenuPanel: View {
    let close: () -> Void
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    var body: some View {
        VStack(spacing: 2) {
            row("New Tab", .plus, command: "New Tab")
            row("New Window", .window, command: "New Window")
            row("New Private Window", .eyeOff, command: "New Incognito Window")
            row("Reopen Closed Tab", .undo, command: "Reopen Closed Tab")
            divider
            row("History", .clock, "⌘Y") { library(.history) }
            row("Bookmarks", .bookmark) { library(.bookmarks) }
            row("Downloads", .download) { library(.downloads) }
            row("Passwords", .key) { browserManager.openSettings(tab: .passwords) }
            row("Extensions", .ext) { browserManager.openSettings(tab: .extensions) }
            divider
            row("Print…", .printer, command: "Print…")
            row("Find in Page", .search, command: "Find in Page")
            row("Copy Link", .link, command: "Copy Link")
            row("Open Command Bar", .command, command: "Open Command Bar")
            divider
            zoomRow
            divider
            row("Settings…", .gear, command: "Settings…") { browserManager.openSettings(tab: SettingsNavigation.shared.currentSettingsTab) }
            row("About Albor", .sparkle) { AlborAbout.show() }
        }
        .padding(8)
        .frame(width: 300)
    }

    private var divider: some View {
        Rectangle().fill(NookDesign.Surface.hairline)
            .frame(height: NookDesign.Size.hairlineWidth)
            .padding(.vertical, 4)
            .padding(.horizontal, 6)
    }

    /// Zoom out, the level and zoom in, then full screen, as in the reference.
    private var zoomRow: some View {
        HStack(spacing: 4) {
            Text("Zoom")
                .font(NookDesign.Font.body)
                .padding(.leading, 36)   // with the row's 6, on the other labels' 42
            Spacer(minLength: 0)
            zoomButton(.zoomOut, "Zoom Out") { press("Zoom Out") }
            Text("\(browserManager.zoomManager.currentZoomPercentage)%")
                .font(NookDesign.Font.body)
                .monospacedDigit()
                .frame(width: 48)
            zoomButton(.zoomIn, "Zoom In") { press("Zoom In") }
            Rectangle().fill(NookDesign.Surface.hairline).frame(width: NookDesign.Size.hairlineWidth, height: 20)
                .padding(.horizontal, 4)
            zoomButton(.expand, "Enter Full Screen") { close(); NSApp.keyWindow?.toggleFullScreen(nil) }
        }
        .frame(height: 34)
        .padding(.horizontal, 6)
    }

    private func zoomButton(_ icon: AlborIconName, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label { Text(label) } icon: { AlborIcon(icon, animated: false) }
                .labelStyle(.iconOnly)
        }
        .buttonStyle(NookIconButtonStyleAlbor(radius: 10))
        .alborHelp(label)
    }

    /// A row that is a menu-bar command: it presses that item, and shows its shortcut.
    private func row(_ title: String, _ icon: AlborIconName, command: String,
                     action: (() -> Void)? = nil) -> some View {
        row(title, icon, Self.shortcut(of: command), action: action ?? { press(command) })
    }

    private func row(_ title: String, _ icon: AlborIconName, _ shortcut: String? = nil,
                     action: @escaping () -> Void) -> some View {
        AppMenuRow(title: title, icon: icon, shortcut: shortcut) {
            close()
            // After the panel has gone, so a command that opens a window or a sheet isn't swallowed by it.
            DispatchQueue.main.async(execute: action)
        }
    }

    /// The shortcut the menu bar shows for a command, as ⌃⌥⇧⌘ and the key.
    private static func shortcut(of title: String) -> String? {
        guard let main = NSApp.mainMenu, let item = find(title, in: main), !item.keyEquivalent.isEmpty else { return nil }
        let m = item.keyEquivalentModifierMask
        var out = ""
        if m.contains(.control) { out += "⌃" }
        if m.contains(.option) { out += "⌥" }
        if m.contains(.shift) { out += "⇧" }
        if m.contains(.command) { out += "⌘" }
        return out + item.keyEquivalent.uppercased()
    }

    private func library(_ section: AlborLibrarySection) {
        let ui = AlborWindowUI.of(windowState.id)
        withAnimation(YabPanelMotion.panel(open: true)) {
            windowState.isHistoryPageVisible = false
            windowState.isSidebarAIChatVisible = false
            ui.notesOpen = false
            ui.libraryPanel = section
        }
    }

    /// Presses a command in the menu bar by its title, wherever it sits. Zoom keeps the panel up.
    private func press(_ title: String) {
        guard let main = NSApp.mainMenu, let item = Self.find(title, in: main), let menu = item.menu else { return }
        menu.performActionForItem(at: menu.index(of: item))
    }

    private static func find(_ title: String, in menu: NSMenu) -> NSMenuItem? {
        for item in menu.items {
            if item.title == title { return item }
            if let sub = item.submenu, let found = find(title, in: sub) { return found }
        }
        return nil
    }
}

/// One row: the brand icon (animating on hover, as the sidebar's rows do), the name, the shortcut.
private struct AppMenuRow: View {
    let title: String
    let icon: AlborIconName
    let shortcut: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                AlborIcon(icon)
                    .environment(\.alborIconHover, hovering)
                    .frame(width: 20, height: 20)
                Text(title)
                    .font(NookDesign.Font.body)
                Spacer(minLength: 8)
                if let shortcut {
                    Text(shortcut)
                        .font(NookDesign.Font.body)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .contentShape(NookDesign.Radius.shape(10))
            .background(hovering ? NookDesign.Surface.fill : .clear, in: NookDesign.Radius.shape(10))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(NookDesign.Motion.hover(hovering), value: hovering)
    }
}

enum AlborLibrarySection: String {
    case history = "History"
    case bookmarks = "Bookmarks"
    case downloads = "Downloads"

    var tab: NookWeb.SidebarMenuTab {
        switch self {
        case .history: .history
        case .bookmarks: .bookmarks
        case .downloads: .downloads
        }
    }
}

struct AlborLibrarySidePanel: View {
    let section: AlborLibrarySection
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var nookSettings
    @Environment(\.alborFlushPanels) private var flush
    /// Edge to edge the header moves up with the toolbar's line; the list keeps its place.
    private var lift: CGFloat { AlborLayout.lineLift(in: windowState.id, settings: nookSettings) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(section.rawValue).font(NookDesign.Font.label)
                Spacer()
                Button {
                    withAnimation(NookDesign.Motion.standard) {
                        windowState.sidebarMenuSelectedTab = section.tab
                        windowState.isHistoryPageVisible = true
                        AlborWindowUI.of(windowState.id).libraryPanel = nil
                    }
                } label: { Label { Text("Open in Library") } icon: { AlborIcon(.expand) } }
                .nookIconButtons()
                .help("Open " + section.rawValue + " in Library")
                Button(action: close) {
                    Label { Text("Close " + section.rawValue) } icon: { AlborIcon(.close) }
                }
                .nookIconButtons()
            }
            .padding(.leading, flush ? AlborNotesMetrics.textInset : AlborNotesMetrics.side)   // on the card, over the rows' own start
            .padding(.trailing, flush ? AlborNotesMetrics.inset : AlborNotesMetrics.sideButtons)
            .frame(height: AlborNotesMetrics.header)
            .padding(.bottom, lift)
            Group {
                switch section {
                case .history: SidebarMenuHistoryTab(floatingHeader: false)
                case .bookmarks: SidebarMenuBookmarksTab(floatingHeader: false, onOpen: close)
                case .downloads: SidebarMenuDownloadsTab(floatingHeader: false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
        }
        // Albor (owner, 16 Dec 2026): as Notes and Ask Albor, on the card they share (24 Dec 2026)
        // and the same column width, so switching between them doesn't move the page.
        .padding(.top, AlborLayout.toolbarTop - lift)
        .padding(.bottom, flush ? 0 : NookDesign.Chrome.pageInset)   // the shared card's foot
        .frame(width: AlborWindowUI.of(windowState.id).fittedNotesWidth(in: .of(windowState.id), settings: nookSettings, card: !flush))
    }

    private func close() {
        withAnimation(YabPanelMotion.panel(open: false)) { AlborWindowUI.of(windowState.id).libraryPanel = nil }
    }
}
