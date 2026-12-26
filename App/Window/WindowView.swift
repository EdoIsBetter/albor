// Licensed under GPL-3.0. See LICENSE.
//
//  WindowView.swift
//  Nook
//
//  Created by Maciek Bagiński on 30/07/2025.
//  Updated by Aether Aurelia on 15/11/2025.
//

import AppKit
import SwiftUI
import Speech
import AVFoundation
import NookDesign
import NookTabsCore
import NookWeb
import NookUI
import NookSettings
import WebKit

/// Main window view that orchestrates the browser UI layout
struct WindowView: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(CommandPalette.self) private var commandPalette
    @Environment(WindowRegistry.self) private var windowRegistry
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(AIService.self) private var aiService
    @Environment(TabOrganizerManager.self) private var tabOrganizerManager
    @Environment(\.nookSettings) var nookSettings
    @Environment(\.openSettings) private var openSettings
    @StateObject private var hoverSidebarManager = HoverSidebarManager()
    @Environment(\.colorScheme) var colorScheme
    /// Albor: Settings › Appearance › Tabs (down the side, or across the top) and the favorites bar.
    @AppStorage(AlborTabLayout.key) private var tabLayout = AlborTabLayout.sidebar.rawValue
    @AppStorage(AlborTabLayout.favoritesBarKey) private var showFavoritesBar = true
    private var topTabs: Bool { (tabsMoveTo ?? (tabLayout == AlborTabLayout.top.rawValue)) && !pageFS }
    /// Where the tabs are while they change over (`AlborTabLayout.move`), in one motion.
    private var tabsMoveTo: Bool? { AlborWindowUI.of(windowState.id).tabsOnTopNow }
    /// Albor (top-tabs plan): ⌘S hides the row of tabs, and the window's top edge brings it out as a
    /// card. Only in the window in front: every window's hover manager follows that one.
    private var rowHidden: Bool { AlborWindowUI.of(windowState.id).rowHidden }
    private var rowShown: Bool { topTabs && !rowHidden }
    private var rowCardOut: Bool {
        topTabs && rowHidden && hoverSidebarManager.isOverlayVisible && windowRegistry.activeWindow?.id == windowState.id
    }
    /// Which side the sidebar is on. Without one, the AI panel is always on the right.
    private var sidebarPosition: SidebarPosition { topTabs ? .left : nookSettings.sidebarPosition }
    /// Albor: a page's own full screen in the window: the page alone fills it.
    private var pageFS: Bool { AlborWindowUI.of(windowState.id).pageFullScreen }
    /// Albor: Settings › Appearance › The page as a card (Nook's "hide border", inverted), and
    /// whether the card stays in full screen.
    @AppStorage(AlborPrefs.Key.pageCardFullScreen) private var cardInFullScreen = true
    @AppStorage(AlborPrefs.Key.bookmarksBarAbovePage) private var bookmarksAbovePage = false
    @AppStorage(AlborPrefs.Key.bookmarksNewTabsOnly) private var bookmarksNewTabsOnly = true
    @AppStorage(AlborBookmarksBar.hiddenKey) private var bookmarksBarHidden = false

    /// The favorites (bookmarks) bar: with tabs across the top its own switch, down the side the
    /// "above the page" one; only with favorites to show, and only on a new tab if asked.
    /// Albor (bookmarks spec): the bar shows in both layouts once the space has bookmarks, unless
    /// hidden (⇧⌘B or Settings).
    private func showsBookmarksBar(topTabs: Bool) -> Bool {
        guard !bookmarksBarHidden, let space = windowState.bookmarkSpaceID,
              !AlborBookmarkStore.shared.children(of: nil, in: space).isEmpty else { return false }
        if bookmarksNewTabsOnly {
            let url = browserManager.tabs.selectedSession(in: windowState)?.url
            return url == nil || AlborNewTab.isNewTab(url)
        }
        return true
    }

    /// Whether the window buttons show when the library isn't moving them.
    private var lightsAtRest: Bool {
        topTabs ? !rowHidden || rowCardOut : nookSettings.sidebarPosition == .right
            || windowState.isSidebarVisible || hoverSidebarManager.isOverlayVisible
    }

    /// The window buttons' well sits on the toolbar: sidebar closed (and no card out), library shut.
    /// With tabs across the top they sit bare on the backdrop, as in the sidebar.
    private var trayOnBar: Bool {
        !windowState.isSidebarMenuVisible
            && !topTabs && sidebarPosition == .left && !windowState.isSidebarVisible && !hoverSidebarManager.isOverlayVisible
    }

    private var lightsOnToolbar: Bool { AlborLayout.lightsOnToolbar(in: windowState, settings: nookSettings) }

    /// On the toolbar's colour: on the bar itself, or over the AI column that takes it edge to edge.
    private var lightsOnBarColour: Bool {
        lightsOnToolbar || (!pageIsCard && !topTabs && sidebarPosition == .right && windowState.isSidebarAIChatVisible)
    }

    private var pageIsCard: Bool {
        // `cardInFullScreen` is read here so a change redraws the window.
        _ = cardInFullScreen
        return AlborLayout.pageIsCard(in: windowState.id, settings: nookSettings)
    }

    var body: some View {
        ZStack {
            WindowBackground()
                .contextMenu {
                    Button("Space Settings...") {
                        browserManager.openSettings(tab: .spaces)
                    }
                    .disabled(windowState.spaceID.flatMap { tabs.space($0) } == nil)
                }

            // The library sits on the window background; the browser slides off it, as in Arc.
            // In its own view, so a swipe re-renders the push and not this whole window.
            // The window buttons sit in the sidebar's header, so they come and go with it, and
            // with the library while it is out (the container knows how far that is).
            // Albor (4 Dec 2026): the window buttons live on the sidebar. With it hidden they hide
            // too and come back with the hover card; with tabs across the top, or the sidebar on
            // the right, they stay.
            LibraryPushContainer(lightsVisible: lightsAtRest) {
                SidebarWebViewStack()
            }
            .environmentObject(browserManager)
            .environment(windowState)

            // Hover-reveal Sidebar overlay (slides in over web content). Not with tabs on top.
            if !topTabs && !pageFS {
                SidebarHoverOverlayView()
                    .environmentObject(hoverSidebarManager)
                    .environment(windowState)
            }

            // Albor: the window buttons' well, fixed at the window's corner over sidebar, card and toolbar.
            AlborWindowButtonTray(
                visible: lightsAtRest && !pageFS,
                inCard: topTabs ? rowCardOut : sidebarPosition == .left && !windowState.isSidebarVisible && hoverSidebarManager.isOverlayVisible,
                // On the toolbar: sidebar closed (and no card out), library shut.
                onBar: trayOnBar,
                // Albor (owner, 12 Dec 2026, after Zen): the sidebar toggle beside the lights while docked open.
                sidebarButton: !topTabs && nookSettings.sidebarPosition == .left && windowState.isSidebarVisible
                    && !windowState.isSidebarMenuVisible,
                ownsTop: topTabs,
                lift: AlborLayout.lineLift(in: windowState.id, settings: nookSettings),
                toggleSidebar: { browserManager.toggleSidebar(for: windowState) }
            )
            // Over the sidebar, card or library it takes the space theme's forced light or dark, as they do.
            .spaceThemeAppearance(trayOnBar || lightsOnBarColour ? nil : spaceTheme)
            .offset(y: rowCardOut ? AlborLayout.menuBarDrop(in: windowState.window) : 0)
            .transformEnvironment(\.colorScheme) { if lightsOnBarColour { $0 = AlborWindowUI.of(windowState.id).toolbarDark ? .dark : .light } }
            #if DEBUG
            Color.clear
                .allowsHitTesting(false)
                .onReceive(NotificationCenter.default.publisher(for: .alborDebugCommand)) { note in
                    switch note.object as? String {
                    case let word? where word.hasPrefix("nav-"): AlborNavProbe.run(word, browserManager, windowState)
                    case "sidebar-show": if !windowState.isSidebarVisible { browserManager.toggleSidebar(for: windowState) }
                    case "sidebar-hide": if windowState.isSidebarVisible { browserManager.toggleSidebar(for: windowState) }
                    case "overlay-show": hoverSidebarManager.isOverlayVisible = true
                    case "fullscreen": windowState.window?.toggleFullScreen(nil)
                    case "page-edge": nookSettings.hideWebContentBorder = true
                    case "page-card": nookSettings.hideWebContentBorder = false
                    case "swipe-half", "swipe-quarter":
                        let ids = tabs.orderedSpaces.map(\.id)
                        if let i = ids.firstIndex(where: { $0 == windowState.spaceID }), ids.count > 1 {
                            let progress = note.object as? String == "swipe-half" ? 0.5 : 0.25
                            AlborSwipeCenter.update(window: windowState.id, swipe: SpaceSwipe(from: ids[i], to: ids[(i + 1) % ids.count], progress: progress))
                        }
                    case "look-editor": ZigzagLookDebug.show()
                    case "ramble-demo": AlborRamble.shared.debugDemo()
                    case "look-editor-real":
                        if let id = windowState.spaceID, let space = tabs.space(id) { ZigzagLookDebug.showReal(space: space, tabs: tabs) }
                    case "look-drag": ZigzagLookDebug.dragWheel()
                    case "grain-test": ZigzagLookDebug.grainTest()
                    case let word? where word.hasPrefix("look-grain:"):
                        // Sets this space's theme grain (and overlay name after a colon, e.g. look-grain:1:grain).
                        let parts = word.dropFirst(11).split(separator: ":").map(String.init)
                        if let g = Double(parts.first ?? ""), let id = windowState.spaceID, var theme = tabs.space(id)?.theme {
                            theme.grain = g
                            if parts.count > 1, let o = SpaceTheme.Overlay(rawValue: parts[1]) { theme.overlay = o }
                            if parts.count > 2 { theme.liquidGlass = parts[2] == "1" }
                            if parts.count > 3, let i = Double(parts[3]) { theme.intensity = i }
                            tabs.setTheme(theme, forSpace: id)
                        }
                    case let word? where word.hasPrefix("look-click:"):
                        if let n = Int(word.dropFirst(11)) { ZigzagLookDebug.click(n) }
                    case let word? where word.hasPrefix("look-pick:"):
                        if let n = Int(word.dropFirst(10)) { ZigzagLookDebug.pick(n) }
                    case let word? where word.hasPrefix("look-preset:"):
                        // Applies preset n to this window's space through the store, as the editor does.
                        if let n = Int(word.dropFirst(12)), let theme = ZigzagLookDebug.preset(n), let id = windowState.spaceID {
                            tabs.setTheme(theme, forSpace: id)
                        }
                    case "new-tab": AlborNewTab.open(in: windowState, tabs: tabs)
                    case "palette": windowState.commandPalette?.open()
                    case "about": AlborAbout.show()
                    case "address": windowState.commandPalette?.openFromAddressField(tabs.selectedSession(in: windowState)?.url)
                    case "notes-open": AlborWindowUI.of(windowState.id).notesOpen = true
                    case "notes-close": AlborWindowUI.of(windowState.id).notesOpen = false
                    case "swipe-end": AlborSwipeCenter.update(window: windowState.id, swipe: nil)
                    case "space-next":
                        let ids = tabs.orderedSpaces.map(\.id)
                        if let i = ids.firstIndex(where: { $0 == windowState.spaceID }), !ids.isEmpty {
                            tabs.setSpace(ids[(i + 1) % ids.count], in: windowState)
                        }
                    case let word? where word.hasPrefix("library"):
                        switch word {
                        case "library-downloads": windowState.sidebarMenuSelectedTab = .downloads
                        case "library-spaces": windowState.sidebarMenuSelectedTab = .spaces
                        case "library-archive": windowState.sidebarMenuSelectedTab = .archive
                        case "library-panel":   // Albor: beside the page, with the AI panel
                            AlborWindowUI.of(windowState.id).notesOpen = false
                            AlborWindowUI.of(windowState.id).libraryPanel = .history; return
                        case "library-history": windowState.sidebarMenuSelectedTab = .history
                        case "library-bookmarks": windowState.sidebarMenuSelectedTab = .bookmarks
                        case "library-close": LibraryMotion.close(windowState); return
                        default: break
                        }
                        LibraryMotion.present(windowState)
                    case "settings": browserManager.openSettings(tab: .general)
                    case let word? where word.hasPrefix("settings:"):
                        if let tab = SettingsTabs(rawValue: String(word.dropFirst(9))) { browserManager.openSettings(tab: tab) }
                    case "js-probe":
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        if let session = tabs.selectedSession(in: windowState),
                           let web = browserManager.webViewCoordinator?.getWebView(for: session.itemID, in: windowState.id) {
                            let scripts = web.configuration.userContentController.userScripts.map { String($0.source.prefix(40)) }
                            web.evaluateJavaScript("JSON.stringify([matchMedia('(prefers-color-scheme: dark)').matches, getComputedStyle(document.body).backgroundColor])") { result, error in
                                let text = "js=\(result ?? error ?? "nil")\nscripts=\(scripts.filter { $0.contains("Albor") }.count)"
                                try? text.write(toFile: dir + "/probe.txt", atomically: true, encoding: .utf8)
                            }
                        }
                    case "bookmark":   // as ⌘D: save the page and open the card
                        NotificationCenter.default.post(name: .alborBookmarkPage, object: windowState.id)
                    case "bookmark-delete":   // Albor: removes the selected page's bookmark (test clean-up)
                        if let url = tabs.selectedSession(in: windowState)?.url,
                           let mark = AlborBookmarkStore.shared.bookmark(for: url, in: windowState.bookmarkSpaceID) {
                            AlborWindowUI.of(windowState.id).bookmarkCardID = nil
                            AlborBookmarkStore.shared.delete(mark.id)
                        }
                    case "lock": AlborSiteInfo.toggle(browserManager, windowState)   // Albor: the lock's panel
                    case "lock-all": AlborSiteInfo.open(browserManager, windowState, all: true)
                    case "lock-clear-copies": AlborSiteInfo(browserManager, windowState)?.clearSavedCopies()
                    case "lock-dump":
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        try? AlborSiteInfo.dump(browserManager, windowState)
                            .write(toFile: dir + "/lock.txt", atomically: true, encoding: .utf8)
                    case "close-tab": tabs.closeSelected(in: windowState)   // Albor: as ⌘W (test)
                    case "reopen-tab": tabs.reopenLastClosed(in: windowState)   // Albor: as ⇧⌘T (test)
                    case "app-menu": AlborWindowUI.of(windowState.id).appMenuOpen.toggle()   // Albor: the ⋯ panel
                    case "site-menu":   // Albor: toggles the site menu (ExtensionLibraryOverlay)
                        windowState.isExtensionLibraryVisible.toggle()
                    case "chrome-probe":
                        // What Albor can read in Chrome's folder (the Chrome import's inputs).
                        let root = AlborChromeImport.root
                        var lines: [String] = []
                        for name in ["Local State", "Default/Bookmarks", "Default/History"] {
                            let url = root.appendingPathComponent(name)
                            do { let d = try Data(contentsOf: url); lines.append("\(name): read \(d.count) bytes") }
                            catch { lines.append("\(name): \((error as NSError).domain) \((error as NSError).code) \(((error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError)?.code ?? 0)") }
                        }
                        let profiles = AlborChromium.profiles(root)
                        lines.append("profiles: " + profiles.map { "\($0.directory)=\($0.name)" }.joined(separator: ", "))
                        for profile in profiles { lines.append("\(profile.directory) bookmarks: \(AlborChromium.bookmarks(profile, root: root).count)") }
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        try? lines.joined(separator: "\n").write(toFile: dir + "/chrome-probe.txt", atomically: true, encoding: .utf8)
                    case let word? where word.hasPrefix("pref:"):
                        // pref:key=value, set inside the app (an outside `defaults write` sends no change notice).
                        let pair = word.dropFirst(5).split(separator: "=", maxSplits: 1).map(String.init)
                        if pair.count == 2 { UserDefaults.standard.set(pair[1], forKey: pair[0]) }
                    case let word? where word.hasPrefix("js:"):
                        if let session = tabs.selectedSession(in: windowState),
                           let web = browserManager.webViewCoordinator?.getWebView(for: session.itemID, in: windowState.id) {
                            web.evaluateJavaScript(String(word.dropFirst(3))) { result, error in
                                let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                                try? "\(result ?? error ?? "nil")".write(toFile: dir + "/js-result.txt", atomically: true, encoding: .utf8)
                            }
                        }
                    case "pw-save": AlborFormsState.shared.save()
                    case "pw-fill":
                        if let first = AlborFormsState.shared.picker?.logins.first { AlborFormsState.shared.fill(first) }
                    case let word? where word.hasPrefix("sidebar-width:"):
                        if let w = Double(word.dropFirst(14)) { browserManager.updateSidebarWidth(CGFloat(w), for: windowState) }
                    case "sync-now": AlborFolderSync.shared.syncNow()
                    case let word? where word.hasPrefix("window-width:"):   // Albor: try to make the window this wide
                        if let w = Double(word.dropFirst(13)), let window = windowState.window {
                            var f = window.frame; f.size.width = w; window.setFrame(f, display: true)
                            let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                            let text = "asked=\(w) got=\(window.frame.width) minSize=\(window.minSize) contentMin=\(window.contentMinSize) fitting=\(window.contentView?.fittingSize ?? .zero) screen=\(window.screen?.visibleFrame.width ?? 0)"
                            try? text.write(toFile: dir + "/window.txt", atomically: true, encoding: .utf8)
                        }
                    case "scroll-bottom":   // Albor: test, scrolls wide native scroll views (Settings) to the end
                        func walk(_ v: NSView) {
                            if v is WKWebView { return }
                            if let sv = v as? NSScrollView, sv.frame.width > 500, let doc = sv.documentView {
                                let y = doc.isFlipped ? max(0, doc.frame.height - sv.contentView.bounds.height) : 0
                                sv.contentView.scroll(to: NSPoint(x: 0, y: y)); sv.reflectScrolledClipView(sv.contentView)
                            }
                            v.subviews.forEach(walk)
                        }
                        if let root = windowState.window?.contentView { walk(root) }
                    case "ramble-permission":   // Albor: shows Ramble's permission toast only when macOS has refused
                        let status = SFSpeechRecognizer.authorizationStatus()
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        try? "speech=\(status.rawValue) mic=\(AVCaptureDevice.authorizationStatus(for: .audio).rawValue)".write(toFile: dir + "/ramble.txt", atomically: true, encoding: .utf8)
                        // Only the toast: never starts listening or asks macOS.
                        AlborRamble.askPermission("Speech Recognition", pane: "Privacy_SpeechRecognition")
                    case "ramble-ask":   // Albor: asks macOS for Speech Recognition and writes what came back
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        NSApp.activate(ignoringOtherApps: true)
                        SFSpeechRecognizer.requestAuthorization { status in
                            try? "asked speech=\(status.rawValue) at=\(Date())".write(toFile: dir + "/ramble-ask.txt", atomically: true, encoding: .utf8)
                        }
                    case "fs-state":   // Albor: whether the page's full screen fills the window
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        let text = "pageFullScreen=\(AlborWindowUI.of(windowState.id).pageFullScreen) windowFullScreen=\(windowState.window?.styleMask.contains(.fullScreen) ?? false) windows=\(NSApp.windows.filter(\.isVisible).count)"
                        try? text.write(toFile: dir + "/fs-state.txt", atomically: true, encoding: .utf8)
                    case let word? where word.hasPrefix("html-test:"):   // loads build/<name> into the selected page
                        if let session = tabs.selectedSession(in: windowState),
                           let web = browserManager.webViewCoordinator?.getWebView(for: session.itemID, in: windowState.id),
                           let html = try? String(contentsOfFile: NSHomeDirectory() + "/albor/build/" + word.dropFirst(10), encoding: .utf8) {
                            web.loadHTMLString(html, baseURL: URL(string: "https://example.com/"))
                        }
                    case "web-focus":   // gives the selected page the keyboard, as a click would
                        if let session = tabs.selectedSession(in: windowState),
                           let web = browserManager.webViewCoordinator?.getWebView(for: session.itemID, in: windowState.id) {
                            web.window?.makeFirstResponder(web)
                        }
                    case let word? where word.hasPrefix("type:"):
                        // Types into whatever has the window's focus, as from the keyboard (test).
                        for letter in word.dropFirst(5) {
                            if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: windowState.window?.windowNumber ?? 0, context: nil, characters: String(letter),
                                                        charactersIgnoringModifiers: String(letter), isARepeat: false, keyCode: 0) {
                                windowState.window?.sendEvent(e)
                            }
                        }
                    case let word? where word.hasPrefix("key:"):
                        // Posts a real key press with ⌘ (key:z) or ⇧⌘ (key:Z) into the window's event queue.
                        let key = String(word.dropFirst(4))
                        let flags: NSEvent.ModifierFlags = key == key.lowercased() ? [.command] : [.command, .shift]
                        for type in [NSEvent.EventType.keyDown, .keyUp] {
                            if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: windowState.window?.windowNumber ?? 0, context: nil,
                                                        characters: key.lowercased(), charactersIgnoringModifiers: key.lowercased(),
                                                        isARepeat: false, keyCode: key.lowercased() == "z" ? 6 : 0) {
                                NSApp.postEvent(e, atStart: false)
                            }
                        }
                    case "first-responder":
                        // Where typing goes now: the window's first responder and whether the window is key.
                        let r = windowState.window?.firstResponder
                        let text = "\(r.map { String(describing: type(of: $0)) } ?? "nil") key=\(windowState.window?.isKeyWindow ?? false)"
                        try? text.write(to: URL(fileURLWithPath: NSHomeDirectory() + "/albor/build/first-responder.txt"), atomically: true, encoding: .utf8)
                    case let word? where word.hasPrefix("import:"):
                        // import:<browser>: everything it holds, as the import window brings it (test).
                        Task {
                            guard let source = AlborFirstSource(rawValue: String(word.dropFirst(7))) else { return }
                            let move = AlborMove()
                            await move.look(at: source, for: browserManager)
                            _ = await move.bring(into: browserManager)
                            let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                            var text = move.summary
                            if ProcessInfo.processInfo.environment["ALBOR_TEST_KEY"] != nil {   // which space each cookie is in
                                await move.bringSignIns(into: browserManager)
                                text += "\n\(move.passwordLine ?? "")"
                                for space in tabs.orderedSpaces {
                                    let all = await tabs.profile(forSpace: space.id)?.dataStore.httpCookieStore.allCookies() ?? []
                                    text += "\n\(space.name): " + all.map { $0.domain + " " + $0.name }.sorted().joined(separator: ", ")
                                }
                            }
                            try? text.write(toFile: dir + "/import.txt", atomically: true, encoding: .utf8)
                        }
                    case "import-window":
                        browserManager.dialogManager.showDialog(BrowserImportDialog(onCancel: { browserManager.dialogManager.closeDialog() }))
                    case let word? where word.hasPrefix("palette-text:"):
                        windowState.commandPalette?.openFromAddressField(nil, prefill: String(word.dropFirst(13)))
                    case "ai-chat": browserManager.toggleAISidebar(for: windowState)
                    case "ai-fail-next": AIService.debugFailNext = true   // Albor: test, the next Albor AI message fails
                    case "ai-pause-late": AIService.debugPauseLate = true   // Albor: test, it waits 20 s after its tools ran
                    case "ai-fail-late": AIService.debugFailLate = true   // Albor: test, it fails after its tools ran
                    case let word? where word.hasPrefix("claude-ask:"):
                        // Albor: sends a message to this window's Claude chat (Your AI test).
                        let text = String(word.dropFirst(11))
                        Task { await AlborClaudeChats.of(windowState.id).send(text) }
                    case let word? where word.hasPrefix("private-albor-ask:"):   // Albor: test, private windows only
                        if windowState.isIncognito { let text = String(word.dropFirst(18)); Task { await aiService.sendMessage(text, windowState: windowState) } }
                    case let word? where word.hasPrefix("private-claude-ask:"):   // Albor: test, private windows only
                        if windowState.isIncognito { let text = String(word.dropFirst(19)); Task { await AlborClaudeChats.of(windowState.id).send(text) } }
                    case let word? where word.hasPrefix("albor-ask:"):
                        // Albor: sends a message to Albor AI (on-device) in this window.
                        let text = String(word.dropFirst(10))
                        Task { await aiService.sendMessage(text, windowState: windowState) }
                    case "albor-dump":
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        let text = "loading=\(aiService.isLoading)\n" + aiService.messages.map {
                            "[\($0.role)] \($0.content)" + ($0.settingIDs.isEmpty ? "" : "\n  settings: \($0.settingIDs)")
                                + ($0.foundTabs.isEmpty ? "" : "\n  tabs: " + $0.foundTabs.map { "\($0.title) [\($0.spaceName ?? "history")]" }.joined(separator: "; "))
                        }.joined(separator: "\n")
                        try? text.write(toFile: dir + "/albor-ai.txt", atomically: true, encoding: .utf8)
                    case "web-dump":
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        try? AlborWebPanels.describe().write(toFile: dir + "/web.txt", atomically: true, encoding: .utf8)
                        AlborWebPanels.snapshot(to: dir)
                    case "chats-dump":   // Albor: the saved chats, one line each: titles and ids, no transcripts
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        let store = AlborSavedChats.shared
                        let text = "loaded=\(store.loaded) count=\(store.all.count) private=\(windowState.isIncognito)\n" + store.dump
                        try? text.write(toFile: dir + "/chats.txt", atomically: true, encoding: .utf8)
                    case "memory-dump":   // Albor: memory's flag, files and the exact words the two AIs would get
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        let sizes = AlborMemory.files().map { path in
                            "\(path) \((try? Data(contentsOf: AlborMemory.folder.appendingPathComponent(path)).count) ?? 0) bytes"
                        }.joined(separator: "\n")
                        let text = "enabled=\(AlborMemory.enabled) private=\(windowState.isIncognito) entries=\(UserDefaults.standard.integer(forKey: AlborMemory.entriesKey))\n\nFILES\n\(sizes)\n\nYOUR AI BRIEF\n\(AlborMemory.enabled ? AlborMemory.brief() : "(none: memory is off)")\n\nALBOR AI NOTE\n\(AlborMemory.alborAINote() ?? "(none)")\n"
                        try? text.write(toFile: dir + "/memory.txt", atomically: true, encoding: .utf8)
                    case let word? where word.hasPrefix("memory-write:"):   // Albor: memory-write:<file>|<text>, the same path as the remember tool (test)
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        let parts = String(word.dropFirst(13)).split(separator: "|", maxSplits: 1).map(String.init)
                        var said = "usage: memory-write:<file>|<text>"
                        if parts.count == 2 {
                            switch AlborMemory.remember(file: parts[0], text: parts[1], replacing: nil) {
                            case .kept(let shown, let writes):
                                AlborClaudeChats.of(windowState.id).remembered(shown, writes)
                                said = "kept"
                            case .same: said = "already remembered"
                            case .failed(let why): said = "refused: " + why
                            }
                        }
                        try? said.write(toFile: dir + "/memory-write.txt", atomically: true, encoding: .utf8)
                    case let word? where word.hasPrefix("tool:"):   // Albor: tool:<name>|<json args>, the tool server's own call path for panel 0's chat (test)
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        let parts = String(word.dropFirst(5)).split(separator: "|", maxSplits: 1).map(String.init)
                        let args = parts.count > 1 ? (parts[1].data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]) : [:]
                        let chat = AlborClaudeChats.of(windowState.id)
                        // Albor: a page shown with no question asked would be in no saved chat (test).
                        if [AlborArtifacts.toolName, "type"].contains(parts.first), !chat.entries.contains(where: { $0.kind == .user }) {
                            chat.put(UUID().uuidString, .user, "Artifact test")
                        }
                        Task {
                            var result = await AlborToolServer.shared.callForTesting(parts.first ?? "", args, chatKey: chat.key)
                            // Pictures are reported by size, never written out.
                            if let content = result["content"] as? [[String: Any]] {
                                result["content"] = content.map { item -> [String: Any] in
                                    var item = item
                                    if let data = item["data"] as? String { item["data"] = "<base64 \(data.count) chars>" }
                                    return item
                                }
                            }
                            if [AlborArtifacts.toolName, "type"].contains(parts.first) { result["chat"] = chat.savedID }   // for yab-open:<id>
                            let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
                            try? (data.flatMap { String(data: $0, encoding: .utf8) } ?? "(no result)").write(toFile: dir + "/tool.txt", atomically: true, encoding: .utf8)
                        }
                    case let word? where word.hasPrefix("chats-open:"):   // Albor: opens a saved chat in panel 0 (test)
                        if let chat = AlborSavedChats.shared.chat(String(word.dropFirst(11))) {
                            if chat.isAlbor { aiService.open(chat); UserDefaults.standard.set("albor", forKey: AlborAISource.key) }
                            else {
                                AlborClaudeChats.of(windowState.id).open(chat)
                                UserDefaults.standard.set(chat.plan ?? AlborPlan.claude.id, forKey: AlborAISource.planKey)
                                UserDefaults.standard.set("yours", forKey: AlborAISource.key)
                            }
                        }
                    case "private-window": _ = browserManager.createIncognitoWindow()   // Albor: test
                    case "close-normal-windows": if !windowState.isIncognito { windowState.window?.close() }   // Albor: test
                    case let word? where word.hasPrefix("attach:"):   // Albor: attaches a file to panel 0's Your AI chat as if dropped (test)
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        let chat = AlborClaudeChats.of(windowState.id)
                        let said = chat.attach([URL(fileURLWithPath: String(word.dropFirst(7)))])
                        let pending = chat.attachments.map { AlborFileTools.name(of: $0) + " id=" + AlborFileTools.id(of: $0) }
                        try? ("pending=\(pending)\n" + said.joined(separator: "\n")).write(toFile: dir + "/attach.txt", atomically: true, encoding: .utf8)
                    case let word? where word.hasPrefix("select-cmd:"):   // Albor: select-cmd:<command id>|<text or @field> (test)
                        if browserManager.windowRegistry?.activeWindow?.id == windowState.id { AlborSelectionDebug.run(String(word.dropFirst(11)), window: windowState, browser: browserManager) }
                    case "select-menu":   // Albor: writes the Albor AI submenu's titles (test)
                        if browserManager.windowRegistry?.activeWindow?.id == windowState.id { AlborSelectionDebug.menu(window: windowState) }
                    case "select-undo":   // Albor: presses Undo on the selection command's receipt (test)
                        if browserManager.windowRegistry?.activeWindow?.id == windowState.id { AlborSelectionDebug.undo(window: windowState) }
                    case "select-continue":   // Albor: presses Continue in chat on the selection command's card (test)
                        if browserManager.windowRegistry?.activeWindow?.id == windowState.id { AlborSelectionDebug.continueInChat(window: windowState) }
                    case "undo-last":   // Albor: presses Undo on panel 0's last undo line (test)
                        let chat = AlborClaudeChats.of(windowState.id)
                        if let last = chat.entries.last(where: { $0.kind == .undo }) { chat.undo(last.id) }
                    case "memory-forget-last":   // Albor: presses Forget on panel 0's last "Remembered" line (test)
                        let chat = AlborClaudeChats.of(windowState.id)
                        if let last = chat.entries.last(where: { $0.kind == .memory }) { chat.forget(last.id) }
                    case "chats-new":   // Albor: New Chat in panel 0's Your AI and in Albor AI (test)
                        AlborClaudeChats.of(windowState.id).clear(); aiService.newChat()
                    case let word? where word.hasPrefix("yab-") || word.hasPrefix("yab2-"):   // Albor: yab-pick:<cli>[:<model>], yab-site:<site id>, yab-send:<text>, yab-file:<path>|<words>, yab-attach:<path>, yab-insert:<text>, yab-mic, yab-stop, yab-allow, yab-deny, yab-new, yab-open:<id>, yab-dump, yab-action (the Yab panel, test); yab2-… is the same for the second panel (yab-dump → yab.txt, yab2-dump → yab2.txt)
                        let second = word.hasPrefix("yab2-")
                        let rest = String(word.dropFirst(second ? 5 : 4))
                        let parts = rest.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
                        windowState.isSidebarAIChatVisible = true
                        if !AlborPanelLayout.of(windowState.id).panels.contains(second ? 1 : 0) { AlborPanelLayout.of(windowState.id).second = true }
                        AlborYabBridge.debug(window: windowState.window, command: parts.first ?? "dump", arg: parts.count > 1 ? parts[1] : "", panel: second ? 1 : 0)
                    case "chats-list":   // Albor: shows the saved chats in panel 0
                        windowState.isSidebarAIChatVisible = true
                        AlborChatListState.of(windowState.id, panel: 0).showing = true
                    case let word? where word.hasPrefix("chat-draft:"):   // Albor: words for the chat box, as Look It Up leaves them (test)
                        browserManager.showChatDraft(String(word.dropFirst(11)), in: windowState)
                    case "panel-2": AlborPanelLayout.of(windowState.id).second.toggle()
                    case let word? where word.hasPrefix("claude2-ask:"):
                        let text = String(word.dropFirst(12))
                        Task { await AlborClaudeChats.of(windowState.id, panel: 1).send(text) }
                    case "claude-ranout": AlborClaudeChats.of(windowState.id).ranOut(until: Date().addingTimeInterval(3 * 3600))
                    case "claude-allow": AlborClaudeChats.of(windowState.id).answer(true)
                    case "claude-deny": AlborClaudeChats.of(windowState.id).answer(false)
                    case "claude-dump":
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        let chat = AlborClaudeChats.of(windowState.id)
                        let text = "working=\(chat.working) limit=\(chat.limitHit) approval=\(chat.approval.map { $0.action + " on " + $0.site } ?? "-") offer=\(chat.offer?.to.name ?? "-") plan=\(chat.plan)\n" + chat.entries.map { "[\($0.kind)] \($0.text)" }.joined(separator: "\n")
                        try? text.write(toFile: dir + "/claude.txt", atomically: true, encoding: .utf8)
                    case "intro": if let window = windowState.window { AlborIntro.present(over: window) }
                    case "view-probe":
                        // Thin views near the window buttons, to find stray lines.
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        var lines: [String] = []
                        let windowHeight = windowState.window?.frame.height ?? 0
                        func walk(_ v: NSView, _ depth: Int) {
                            let f = v.convert(v.bounds, to: nil)
                            let top = windowHeight - f.maxY
                            if (f.width <= 3 || f.height <= 3), f.minX < 260, top < 80, !v.isHidden, v.alphaValue > 0 {
                                lines.append("\(String(repeating: " ", count: depth))\(type(of: v)) x=\(Int(f.minX)) top=\(Int(top)) w=\(f.width) h=\(f.height)")
                            }
                            v.subviews.forEach { walk($0, depth + 1) }
                        }
                        if let root = windowState.window?.contentView?.superview { walk(root, 0) }
                        try? lines.joined(separator: "\n").write(toFile: dir + "/view-probe.txt", atomically: true, encoding: .utf8)
                    case let word? where word.hasPrefix("click:") || word == "key-esc":
                        // A real AppKit click at page point x,y (CSS px) in the selected tab, or Esc,
                        // sent through the window so the page gets a user gesture.
                        guard let window = windowState.window,
                              let web = window.firstResponder as? WKWebView ?? tabs.selectedSession(in: windowState).flatMap({ browserManager.webViewCoordinator?.getWebView(for: $0.itemID, in: windowState.id) })
                        else { break }
                        let now = ProcessInfo.processInfo.systemUptime
                        if word == "key-esc" {
                            for type in [NSEvent.EventType.keyDown, .keyUp] {
                                if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: now, windowNumber: window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) { window.sendEvent(e) }
                            }
                            break
                        }
                        let xy = word.dropFirst(6).split(separator: ",").compactMap { Double($0) }
                        guard xy.count == 2 else { break }
                        let point = web.convert(NSPoint(x: xy[0], y: xy[1]), to: nil)
                        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                            if let e = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: now, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) { window.sendEvent(e) }
                        }
                    case "fs-probe":
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        var lines: [String] = ["styleMask fullScreen=\(windowState.window?.styleMask.contains(.fullScreen) ?? false)"]
                        func walk(_ v: NSView, _ depth: Int) {
                            guard depth < 4 || v is WKWebView || v.subviews.contains(where: { $0 is WKWebView }) else { return }
                            lines.append("\(String(repeating: " ", count: depth))\(type(of: v)) \(NSStringFromRect(v.frame)) hidden=\(v.isHidden) a=\(v.alphaValue) layer=\(v.layer.map { "\($0.zPosition)" } ?? "-")")
                            v.subviews.forEach { walk($0, depth + 1) }
                        }
                        if let root = windowState.window?.contentView?.superview { walk(root, 0) }
                        try? lines.joined(separator: "\n").write(toFile: dir + "/fs-probe.txt", atomically: true, encoding: .utf8)
                    case "intro-stills": AlborIntro.renderStills([0.8, 1.6, 2.6, 3.6, 4.6, 6.5, 9.5, 12.6])
                    case "close-test-tabs":
                        // Closes tabs on the local test server (127.0.0.1) in this window's space.
                        if let space = windowState.spaceID {
                            tabs.items(inSpace: space).filter { (tabs.session(for: $0.id)?.url ?? $0.url)?.host == "127.0.0.1" }
                                .forEach { tabs.remove($0.id) }
                        }
                    case "palette-close": windowState.commandPalette?.close()
                    case "export-test":
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        try? AlborExportSpaces.html(tabs).write(toFile: dir + "/spaces.html", atomically: true, encoding: .utf8)
                    case let word? where word.hasPrefix("tab-card:"):   // Albor: AlborTabCard, n-th tab of the space
                        let n = Int(word.dropFirst(9)) ?? 0
                        let items = windowState.spaceID.map { tabs.items(inSpace: $0) } ?? []
                        if items.indices.contains(n) {
                            AlborTabCard.shared.debugShow(items[n].id, placement: topTabs ? .below : .trailing, in: windowState)
                        } else { AlborTabCard.shared.dismiss() }
                    case "tab-card-split":   // Albor: the card's split list, as its button opens it (test)
                        AlborTabCard.shared.held = true
                        NotificationCenter.default.post(name: AlborTabCardView.splitProbe, object: nil)
                    case let word? where word.hasPrefix("tab-card-pick:"):   // Albor: tab-card-pick:<card's tab>,<picked tab, or - for a new page> (test)
                        let picks = word.dropFirst(14).split(separator: ",").map { Int($0) }
                        let items = windowState.spaceID.map { tabs.items(inSpace: $0) } ?? []
                        if picks.count == 2, let tab = picks[0], items.indices.contains(tab) {
                            let pick = picks[1].flatMap { items.indices.contains($0) ? items[$0].id : nil }
                            browserManager.splitManager.add(pick, beside: items[tab].id, in: windowState)
                        }
                    case let word? where word.hasPrefix("tooltip:"):   // Albor: AlborHelp, by its text
                        NotificationCenter.default.post(name: .alborDebugTooltip, object: String(word.dropFirst(8)).replacingOccurrences(of: "_", with: " "))
                    case let word? where word.hasPrefix("toast:"):   // Albor: AlborToastDebug
                        AlborToastDebug.run(String(word.dropFirst(6)), browserManager: browserManager, window: windowState)
                    case "url":
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        try? (tabs.selectedSession(in: windowState)?.url.absoluteString ?? "none")
                            .write(toFile: dir + "/url.txt", atomically: true, encoding: .utf8)
                    case let word? where word.hasPrefix("close-url:"):
                        // Closes every tab, in every space, whose address contains the text.
                        let part = String(word.dropFirst(10))
                        for space in tabs.switchableSpaces(for: windowState) {
                            tabs.items(inSpace: space.id)
                                .filter { ((tabs.session(for: $0.id)?.url ?? $0.url)?.absoluteString ?? "").contains(part) }
                                .forEach { tabs.remove($0.id) }
                        }
                    case let word? where word.hasPrefix("space-named:"):
                        let name = String(word.dropFirst(12))
                        if let space = tabs.switchableSpaces(for: windowState).first(where: { $0.name == name }) {
                            tabs.setSpace(space.id, in: windowState)
                        }
                    case let word? where word.hasPrefix("row-"): AlborRowProbe.run(word, browserManager, windowState)
                    case "tab-list":
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        let lines = tabs.switchableSpaces(for: windowState).flatMap { space in
                            tabs.items(inSpace: space.id).map { "\(space.name)\t\((tabs.session(for: $0.id)?.url ?? $0.url)?.absoluteString ?? "-")" }
                        }
                        try? ("space: " + (tabs.switchableSpaces(for: windowState).first { $0.id == windowState.spaceID }?.name ?? "?")
                              + "\n" + lines.joined(separator: "\n")).write(toFile: dir + "/tabs.txt", atomically: true, encoding: .utf8)
                    case "new-space": windowState.spaceDraftTheme = .randomPreset()
                    case "new-space-close": windowState.spaceDraftTheme = nil
                    case let word? where word.hasPrefix("ai-cursor:"):   // Albor: the AI's cursor on the open page (test)
                        if let page = tabs.selectedSession(in: windowState)?.activeWebView { AlborAICursor.debug(word, on: page) }
                    case let word? where word.hasPrefix("size:"):   // Albor: size:900x600, for small-window pictures (test)
                        let sides = word.dropFirst(5).split(separator: "x").compactMap { Double($0) }
                        if sides.count == 2 { windowState.window?.setContentSize(NSSize(width: sides[0], height: sides[1])) }
                    case let word? where word.hasPrefix("appearance:"):
                        // appearance:<system|light|dark>, as picking it in Settings does.
                        if let mode = AppearanceMode(rawValue: String(word.dropFirst(11))) { nookSettings.appearanceMode = mode }
                    case let word? where word.hasPrefix("space-mode:"):
                        // space-mode:<auto|light|dark|restore>: saves the current space's theme with that mode
                        // (Debug data only); restore puts back the theme it had before the first change.
                        if let spaceID = windowState.spaceID, let current = tabs.space(spaceID)?.theme {
                            let word = String(word.dropFirst(11))
                            if word == "restore" {
                                if let original = AlborDebugSpaceMode.original[spaceID] { tabs.setTheme(original, forSpace: spaceID) }
                                AlborDebugSpaceMode.original[spaceID] = nil
                            } else if let mode = SpaceTheme.Mode(rawValue: word) {
                                if AlborDebugSpaceMode.original[spaceID] == nil { AlborDebugSpaceMode.original[spaceID] = current }
                                var theme = current
                                theme.mode = mode
                                tabs.setTheme(theme, forSpace: spaceID)
                            }
                        }
                    case "appearance-probe":
                        // Every view under the window buttons, with the appearance it was given and the one it uses.
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        let window = windowState.window
                        let name: (NSAppearance?) -> String = { $0?.name.rawValue.replacingOccurrences(of: "NSAppearanceName", with: "") ?? "-" }
                        var lines = ["app=\(name(NSApp.appearance)) appEff=\(name(NSApp.effectiveAppearance)) window=\(name(window?.appearance)) windowEff=\(name(window?.effectiveAppearance))"]
                        let windowHeight = window?.frame.height ?? 0
                        func walk(_ v: NSView, _ depth: Int) {
                            let f = v.convert(v.bounds, to: nil)
                            let top = windowHeight - f.maxY
                            if f.minX < 120, top < 60, !v.isHidden {
                                var extra = ""
                                if let e = v as? NSVisualEffectView { extra = " material=\(e.material.rawValue) blending=\(e.blendingMode.rawValue)" }
                                lines.append("\(String(repeating: " ", count: depth))\(type(of: v)) x=\(Int(f.minX)) top=\(Int(top)) w=\(Int(f.width)) h=\(Int(f.height)) set=\(name(v.appearance)) eff=\(name(v.effectiveAppearance))\(extra)")
                            }
                            v.subviews.forEach { walk($0, depth + 1) }
                        }
                        if let root = window?.contentView?.superview { walk(root, 0) }
                        try? lines.joined(separator: "\n").write(toFile: dir + "/appearance-probe.txt", atomically: true, encoding: .utf8)
                    case let word? where word.hasPrefix("texture:"):
                        // texture:<grain|sand|denim|tweed>, at full grain, as a draft on the current space.
                        if let overlay = SpaceTheme.Overlay(rawValue: String(word.dropFirst(8))) {
                            var theme = windowState.spaceDraftTheme ?? tabs.space(windowState.spaceID ?? UUID())?.theme ?? .randomPreset()
                            theme.grain = 1
                            theme.overlay = overlay
                            windowState.spaceDraftTheme = theme
                            // Render the chrome fill on its own, once the texture has had time to load.
                            let wasReady = FilmGrain.isReady(overlay)
                            Task { @MainActor in
                                var made = true
                                for o in SpaceTheme.Overlay.allCases { made = await FilmGrain.prepare(o) && made }
                                _ = (wasReady, made)
                                let view = HStack(alignment: .top, spacing: 0) {
                                    SpaceChromeBackground(theme: theme, accent: .blue, isActive: true, blursBehind: false)
                                        .frame(width: 300, height: 200)
                                    SpaceThemePanel(theme: .constant(theme))
                                        .background(Color(white: 0.16))
                                }
                                .environment(\.colorScheme, .dark)
                                let renderer = ImageRenderer(content: view)
                                renderer.scale = 2
                                let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                                if let cg = renderer.cgImage {
                                    try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?
                                        .write(to: URL(fileURLWithPath: dir + "/texture-\(overlay.rawValue).png"))
                                }
                            }
                        }
                    case "icon-sheet":
                        // Every icon at 6 moments of its hover animation, 4× size, into the snapshot folder.
                        let times = [0.0, 0.1, 0.2, 0.35, 0.6, 1.2]
                        let sheet = VStack(alignment: .leading, spacing: 6) {
                            ForEach(AlborIconName.allCases, id: \.self) { name in
                                HStack(spacing: 14) {
                                    Text(name.rawValue).font(.system(size: 11)).frame(width: 90, alignment: .leading)
                                    ForEach(times, id: \.self) { t in AlborIcon.still(name, at: t, size: 48) }
                                    Divider().frame(height: 40)
                                    AlborIcon.still(name, at: -1, size: 48, filled: true)
                                }
                            }
                        }
                        .padding(16).foregroundStyle(Color.black).background(Color.white)
                        let renderer = ImageRenderer(content: sheet)
                        renderer.scale = 1
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        let out = URL(fileURLWithPath: dir).appendingPathComponent("icon-sheet.png")
                        if let cg = renderer.cgImage {
                            let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
                            do { try png?.write(to: out) } catch { try? "\(error)".write(to: out.appendingPathExtension("err"), atomically: true, encoding: .utf8) }
                        } else {
                            try? "renderer returned no image".write(to: out.appendingPathExtension("err"), atomically: true, encoding: .utf8)
                        }
                    case let word? where word.hasPrefix("translate-card:"):   // Albor: holds the card at a download, 0...1, or "failed"
                        let value = String(word.dropFirst(15))
                        tabs.selectedSession(in: windowState)?.debugHoldTranslation(Double(value).map { .downloading($0) } ?? .failed(.broken))
                    case "translate-press":   // Albor: a click on the address field's translate button
                        if let session = tabs.selectedSession(in: windowState) { AlborTranslateCardOverlay.press(session, AlborWindowUI.of(windowState.id)) }
                    case let word? where word.hasPrefix("translate-into:"):   // Albor: the card's language menu
                        tabs.selectedSession(in: windowState)?.translate(into: Locale.Language(identifier: String(word.dropFirst(15))))
                    case let word? where word.hasPrefix("translate-always:"):   // Albor: "fr>en" on, "fr" off
                        let codes = word.dropFirst(17).split(separator: ">").map(String.init)
                        if codes.count == 2 { AlborTranslateRules.shared.setAlways(Locale.Language(identifier: codes[0]), into: Locale.Language(identifier: codes[1])) }
                        else if let code = codes.first { AlborTranslateRules.shared.removeAlways(code) }
                    case "translate-never-site":
                        if let session = tabs.selectedSession(in: windowState) { AlborTranslateRules.shared.setNever(site: session.url); session.stopOfferingTranslation() }
                    case let word? where word.hasPrefix("translate-ask-site:"):
                        AlborTranslateRules.shared.removeNever(site: String(word.dropFirst(19)))
                    case "translate-settings": AlborSettingsTab.open(in: windowState, tabs: tabs, page: .general, pane: .translation)
                    case "translate-dump":
                        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
                        let page = tabs.selectedSession(in: windowState)
                        let rules = AlborTranslateRules.shared
                        let text = "url=\(page?.url.absoluteString ?? "")\nphase=\(page.map { "\($0.translationPhase)" } ?? "")\ntranslated=\(page?.isTranslated ?? false) silent=\(page?.translationIsSilent ?? false)\nforeign=\(page?.foreignLanguage?.minimalIdentifier ?? "-") offer=\(page?.translationOffer?.minimalIdentifier ?? "-") target=\(page?.translationTarget.minimalIdentifier ?? "-")\ncard=\(AlborWindowUI.of(windowState.id).translateCardOpen)\nalways=\(rules.always) neverSites=\(rules.neverSites)\n"
                        try? text.write(toFile: dir + "/translate.txt", atomically: true, encoding: .utf8)
                    case "translate":   // Albor: as the Translate Page menu item (toggles)
                        tabs.selectedSession(in: windowState)?.toggleTranslation()
                    case let word? where word.hasPrefix("open:"):
                        if let url = URL(string: String(word.dropFirst(5))) {
                            _ = tabs.open(url: url, in: windowState, placement: .newTab)
                        }
                    default: break
                    }
                }
            #endif

            CommandPaletteView()
            DialogView()
            // Albor: "Save password?" and the account list under a sign-in field.
            AlborPasswordOverlays()
            // Albor (owner, 12 Dec 2026, after Dia): "restart to update", once each launch.
            AlborUpdatePromptOverlay()

            // Peek overlay for external link previews
            PeekOverlayView()

            // Find bar - always rendered (24/7), visibility controlled via opacity
            FindBarView(findManager: browserManager.findManager)
                .zIndex(10000)

        }
        .overlay(alignment: .bottomTrailing) {
            if !pageFS && !AlborWindowUI.of(windowState.id).fullScreen {
                WindowResizeGrip()
                    .frame(width: WindowResizeGrip.size, height: WindowResizeGrip.size)
            }
        }
        // Albor: the first-use lessons and the first days' tips.
        .overlay { AlborCoachLayer() }
        // Albor brand v2: the space's colour, for soft controls and the main action everywhere below.
        .environment(\.alborSpaceTint, alborSpaceTint)
        .environment(\.alborSpaceAccent, alborSpaceAccent)
        // Albor: the space colour is the accent everywhere in the window (owner, 6 Dec 2026), for
        // Color.accentColor, SwiftUI controls, and (through AlborAccent) panels outside the window.
        // Owner, 12 Dec 2026: as an accent (lines, rings, icons, controls) it's lightened or darkened
        // only as far as it needs to show (a black space vanished in dark mode); fills keep the
        // true colour through alborSpaceTint.
        .tint(alborSpaceInk)
        .accentColor(alborSpaceInk)
        .onAppear {
            AlborAccent.shared.color = alborSpaceInk
            AlborPageFullScreen.start(registry: windowRegistry)
            // Ramble: the model that tidies what is said, and the hold-to-talk key.
            AlborRamble.shared.ai = browserManager.aiService
            AlborRamble.installHoldKey()
            // Lectures: who writes the summary, and one a crash cut off.
            AlborLectures.shared.ai = browserManager.aiService
            AlborLectures.shared.open()
            AlborCalls.shared.open(browserManager, windowRegistry)
        }
        .onChange(of: alborSpaceInk) { _, ink in AlborAccent.shared.color = ink }

        .overlayPreferenceValue(DownloadsButtonAnchorKey.self) { anchor in
            DownloadFlightOverlay(target: anchor)
                .zIndex(8000)
        }
        // In-window, not a panel; see ExtensionLibraryOverlay.
        .overlayPreferenceValue(ExtensionLibraryAnchorKey.self) { anchor in
            ExtensionLibraryOverlay(anchor: anchor)
                .zIndex(9000)
        }
        // Albor: the ⌘D bookmark card, hung off the star like the site menu.
        .overlayPreferenceValue(AlborBookmarkAnchorKey.self) { anchor in
            AlborBookmarkCardOverlay(anchor: anchor)
                .zIndex(9000)
        }
        // Albor: the lock's panel, hung off the lock in the address field.
        .overlayPreferenceValue(AlborSiteLockAnchorKey.self) { anchor in
            AlborSiteInfoOverlay(anchor: anchor)
                .zIndex(9000)
        }
        // Albor: the translate card, hung off the button in the address field.
        .overlayPreferenceValue(AlborTranslateAnchorKey.self) { anchor in
            AlborTranslateCardOverlay(anchor: anchor)
                .zIndex(9000)
        }
        // Albor: the application menu, hung off the ⋯ button.
        .overlayPreferenceValue(AlborAppMenuAnchorKey.self) { anchor in
            AlborAppMenuOverlay(anchor: anchor)
                .zIndex(9000)
        }
        .overlay { BoostOverlay().zIndex(9500) }
        // Control-Tab's card of recent tabs.
        .overlay {
            TabSwitcherOverlay()
                .environment(windowState)
                .environment(tabs)
                .animation(NookDesign.Motion.quick, value: windowState.tabSwitcher == nil)
                .zIndex(9700)
        }
        // A download opened in place, in the window that is in front.
        .overlay {
            if let download = browserManager.downloadManager.previewing,
               windowRegistry.activeWindowId == windowState.id {
                DownloadPreviewOverlay(downloads: browserManager.downloadManager, download: download)
                    .zIndex(9600)
            }
        }

        // Albor: the card beside a tab the pointer rests on.
        .overlayPreferenceValue(AlborTabCardAnchorKey.self) { anchor in
            AlborTabCardOverlay(anchor: anchor)
                .zIndex(7000)
        }
        .overlayPreferenceValue(FavoritePreviewAnchorKey.self) { anchor in
            FavoritePreviewOverlay(anchor: anchor)
                .zIndex(7000)
        }
        // Albor: toasts moved to the top centre of the page (AlborToastStack, in PageCard).
        .modifier(AlborToastWatchers())
        .modifier(AlborNotesPlaceWatcher())
        // Zoom control popup - separate from system toasts
        .overlay(alignment: .topTrailing) {
            if browserManager.shouldShowZoomPopup {
                ZoomPopupView(
                    zoomManager: browserManager.zoomManager,
                    onZoomIn: { browserManager.zoomInCurrentTab() },
                    onZoomOut: { browserManager.zoomOutCurrentTab() },
                    onZoomReset: { browserManager.resetZoomCurrentTab() },
                    onDismiss: { browserManager.shouldShowZoomPopup = false }
                )
                .transition(.scale(scale: 0.0, anchor: .top))
                .animation(NookDesign.Motion.spring, value: browserManager.shouldShowZoomPopup)
                .onTapGesture {
                    browserManager.shouldShowZoomPopup = false
                }
                .padding(10)
            }
        }
        // Lifecycle management
        .onAppear {
            browserManager.openSettingsAction = openSettings
            hoverSidebarManager.attach(browserManager: browserManager)
            hoverSidebarManager.windowRegistry = windowRegistry
            hoverSidebarManager.nookSettings = nookSettings
            hoverSidebarManager.start()
            applyAccent(spaceAccentHex)
        }
        .onDisappear {
            hoverSidebarManager.stop()
        }
        // Handle shortcut conflict notifications
        .onReceive(NotificationCenter.default.publisher(for: .shortcutConflictDetected)) { notification in
            if let conflictInfo = notification.userInfo?["conflictInfo"] as? ShortcutConflictInfo,
               conflictInfo.windowId == windowState.id {
                windowState.shortcutConflictInfo = conflictInfo
                windowState.isShowingShortcutConflictToast = true
                
                // Auto-dismiss after 1.5 seconds (slightly longer than the 1s timeout)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    if windowState.shortcutConflictInfo?.timestamp == conflictInfo.timestamp {
                        windowState.isShowingShortcutConflictToast = false
                    }
                }
            }
        }
        // Handle shortcut conflict dismissal
        .onReceive(NotificationCenter.default.publisher(for: .shortcutConflictDismissed)) { notification in
            if let windowId = notification.userInfo?["windowId"] as? UUID,
               windowId == windowState.id {
                windowState.isShowingShortcutConflictToast = false
            }
        }
        // The app-wide accent follows the active window's space.
        // Keep the shared accent available to controls outside this window.
        .onChange(of: spaceAccentHex) { _, hex in applyAccent(hex) }
        .onChange(of: windowRegistry.activeWindowId) { _, _ in applyAccent(spaceAccentHex) }
        // Handle organize tabs notification from keyboard shortcut manager
        .onReceive(NotificationCenter.default.publisher(for: .organizeTabsRequested)) { _ in
            guard windowRegistry.activeWindow?.id == windowState.id,
                  let spaceID = windowState.spaceID else { return }
            Task {
                await tabOrganizerManager.organizeTabs(in: spaceID, using: tabs)
            }
        }
        .environmentObject(browserManager)
        .environmentObject(browserManager.gradientColorManager)
        .environmentObject(browserManager.splitManager)
        .environmentObject(hoverSidebarManager)
        .preferredColorScheme(resolvedColorScheme)
        .environment(\.nookUsesDefaultSpaceTheme, spaceTheme == nil)
    }

    /// Accent of the space this window shows; nil for private windows, which keep their own look.
    private var spaceAccentHex: String? {
        guard !windowState.isIncognito, let spaceID = windowState.spaceID else { return nil }
        return tabs.space(spaceID)?.accentHex
    }

    /// The space's Edit Theme Color theme. Private windows and the Agent space never take one.
    private var spaceTheme: SpaceTheme? {
        guard !windowState.isIncognito else { return nil }
        if let draft = windowState.spaceDraftTheme { return draft }
        guard !showsAgentSpace, let spaceID = windowState.spaceID else { return nil }
        return tabs.space(spaceID)?.theme
    }

    private func applyAccent(_ hex: String?) {
        guard let hex, windowRegistry.activeWindowId == windowState.id else { return }
        browserManager.gradientColorManager.setImmediate(SpaceGradient.accent(hex: hex))
    }

    private var resolvedColorScheme: ColorScheme? {
        switch nookSettings.appearanceMode {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil  // Follow system appearance
        }
    }

    private var showsAgentSpace: Bool {
        windowState.spaceID != nil && windowState.spaceID == tabs.agentSpaceID
    }

    // MARK: - Layout Components

    /// The current space's colour: its theme's first colour, else its accent; nil for a private
    /// window (the neutral grey).
    /// The space colour made readable for accents (WCAG 3:1 for graphics).
    private var alborSpaceInk: Color? {
        alborSpaceTint.map { NookDesign.Surface.readable($0, minimum: 3) }
    }

    private var alborSpaceTint: Color? {
        guard !windowState.isIncognito, let id = windowState.spaceID, let space = tabs.space(id) else { return nil }
        if let theme = windowState.spaceDraftTheme ?? space.theme,
           let first = theme.resolve(systemDark: colorScheme == .dark, dimmed: false).stops.first {
            return Color(.sRGB, red: first.r, green: first.g, blue: first.b)
        }
        return SpaceGradient.accent(hex: space.accentHex).primaryColor
    }

    /// The current space's main-action colour: its theme's first colour, else its accent, deepened
    /// in light mode (`SpaceTheme.alborActionColor`); nil for a private window (the neutral grey).
    private var alborSpaceAccent: Color? {
        guard !windowState.isIncognito, let id = windowState.spaceID, let space = tabs.space(id) else { return nil }
        return space.alborKeyPoint(draft: windowState.spaceDraftTheme).map { .alborAction($0) }
    }

    @ViewBuilder
    private func WindowBackground() -> some View {
        let isActive = windowRegistry.activeWindowId == windowState.id

        // Albor: follows a space swipe under the fingers instead of switching once it settles.
        AlborSpaceBackground(tabs: tabs, isActive: isActive)
            .animation(NookDesign.Motion.standard, value: windowState.spaceID)
            .animation(NookDesign.Motion.standard, value: windowState.spaceDraftTheme == nil)
            // Private windows tint all chrome so they are never mistaken for a regular window.
            .overlay(windowState.isIncognito ? NookDesign.Surface.privateTint : Color.clear)
            // So is the Agent space, with its fixed gradient.
            .overlay(Rectangle().fill(NookDesign.Surface.agentGradient).opacity(showsAgentSpace && windowState.spaceDraftTheme == nil ? NookDesign.Surface.agentChromeOpacity : 0))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .backgroundDraggable()
            .environment(windowState)
            .animation(NookDesign.Motion.standard, value: isActive)
    }

    @ViewBuilder
    private func SidebarWebViewStack() -> some View {
        let aiVisible = windowState.isSidebarAIChatVisible
        let aiAppearsOnTrailingEdge = sidebarPosition == .left
        let sidebarVisible = windowState.isSidebarVisible && !topTabs
        let sidebarOnRight = sidebarPosition == .right
        let sidebarOnLeft = sidebarPosition == .left
        let bordered = pageIsCard

        VStack(spacing: 0) {
            // Albor (top-tabs plan): the tabs on the window's backdrop, over the page and the panels beside it
            // (owner, 23 Dec 2026: all the way across). They take the space's light or dark, as the sidebar does.
            if rowShown {
                topTabsRow(inCard: false)
                    .padding(.horizontal, NookDesign.Chrome.pageInset)
                    .transition(tabsMoveTo == nil ? .move(edge: .top).combined(with: .opacity) : AlborTabLayout.changeOver(.top))
                    .zIndex(3001)
            }

            HStack(spacing: 0) {
                if pageFS {
                    WebContent()
                } else if aiAppearsOnTrailingEdge {
                    SpacesSidebar()
                        .zIndex(10)
                    WebContent().alborSpot("page")
                    // Side by side, or one over the other where the window has no room for both.
                    let panels = AlborPanelLayout.of(windowState.id).stacks(settings: nookSettings)
                        ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
                    panels {
                        AlborSideColumn()
                        if aiVisible {
                            AISidebar().alborSpot("ai")
                        }
                    }
                    .zIndex(11)
                } else {
                    if aiVisible {
                        AISidebar(top: topTabs ? 0 : AlborLayout.lightsBand).alborSpot("ai")   // the window buttons are above it
                    }
                    WebContent().alborSpot("page")
                    AlborSideColumn()
                    SpacesSidebar()
                        .zIndex(10)
                }
            }
            // Apply padding similar to regular sidebar: remove padding when sidebar/AI is visible on that side
            // When sidebar is on left, AI appears on right (trailing); when sidebar is on right, AI appears on left (leading)
            .padding(.trailing, !bordered || (sidebarVisible && sidebarOnRight) || (aiVisible && sidebarOnLeft) ? 0 : NookDesign.Chrome.pageInset)
            .padding(.leading, !bordered || (sidebarVisible && sidebarOnLeft) || (aiVisible && sidebarOnRight) ? 0 : NookDesign.Chrome.pageInset)
            // Albor (owner, 15 Dec 2026): the pointer at the right edge brings up extensions, Notes and Ask Albor.
            .overlay(alignment: .trailing) {
                if !windowState.isIncognito && !pageFS {
                    AlborEdgeChip()
                        .alborSpot("chip")
                        .environmentObject(browserManager)
                        .environment(windowState)
                        .padding(.trailing, bordered ? NookDesign.Chrome.pageInset : 0)
                }
            }
        }
        // Albor: what the panels beside the page share out between them and it.
        .onChange(of: windowState.window, initial: true) { _, window in
            AlborPanelLayout.of(windowState.id).windowWidth = window?.contentLayoutRect.width
            AlborPanelLayout.of(windowState.id).windowHeight = window?.contentView?.bounds.height
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResizeNotification, object: windowState.window)) { notice in
            guard let window = notice.object as? NSWindow, window === windowState.window else { return }
            AlborPanelLayout.of(windowState.id).windowWidth = window.contentLayoutRect.width
            AlborPanelLayout.of(windowState.id).windowHeight = window.contentView?.bounds.height
        }
        .onChange(of: windowState.isSidebarVisible && !topTabs ? windowState.sidebarWidth : 0, initial: true) { _, rail in
            AlborPanelLayout.of(windowState.id).tabRail = rail
        }
        .onChange(of: windowState.isSidebarAIChatVisible, initial: true) { _, open in
            AlborPanelLayout.of(windowState.id).aiOpen = open
        }
        // Albor: hidden, the row comes out over the toolbar, on the sidebar's own floating card.
        .overlay(alignment: .top) {
            if rowCardOut {
                topTabsRow(inCard: true)
                    .modifier(AlborFloatingCard(overBar: true))
                    .padding(.horizontal, NookDesign.Chrome.pageInset)
                    .padding(.top, NookDesign.Chrome.pageInset + AlborLayout.menuBarDrop(in: windowState.window))
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }

    /// Albor: the notes column beside the page (spacing plan §5), like the AI panel.
    private var showsNewTab: Bool {
        !windowState.isIncognito
            && {
                let session = browserManager.tabs.selectedSession(in: windowState)
                return session == nil || AlborNewTab.isNewTab(session?.url)
            }()
    }

    @ViewBuilder
    private func AlborSideColumn() -> some View {
        let ui = AlborWindowUI.of(windowState.id)
        let stacked = AlborPanelLayout.of(windowState.id).stacks(settings: nookSettings)
        if ui.notesOpen || ui.libraryPanel != nil {
            Group {
                if ui.notesOpen {
                    AlborNotesPanel()
                } else if let section = ui.libraryPanel {
                    AlborLibrarySidePanel(section: section)
                        .zIndex(11)
                }
            }
                .onChange(of: ui.notesOpen) { _, open in if open { ui.libraryPanel = nil } }
                .onChange(of: windowState.isSidebarAIChatVisible) { _, open in if open { ui.libraryPanel = nil } }
                .onChange(of: windowState.isHistoryPageVisible) { _, open in if open { ui.libraryPanel = nil } }
                .environmentObject(browserManager)
                .environment(windowState)
                // Over the AI panel edge to edge: that one's own side margin. Over two of them, what they leave.
                .padding(.horizontal, stacked && !pageIsCard ? 4 : 0)
                .frame(height: stacked ? AlborPanelLayout.of(windowState.id).heightOverTwo : nil)
                .modifier(AlborSidePanelGround(flush: !pageIsCard, top: rowShown ? NookDesign.Chrome.pageInset : 0, pageEdge: .leading, windowID: windowState.id, theme: spaceTheme,
                                               joined: stacked ? .bottom : windowState.isSidebarAIChatVisible && nookSettings.sidebarPosition == .left ? .trailing : []))
                .padding(.leading, pageIsCard ? AlborNotesMetrics.gap : 0)
                .padding(.trailing, pageIsCard && stacked ? AlborNotesMetrics.gap : 0)
                // Owner, 23 Dec 2026: the sidebar's and the AI panel's own width line. On the panel's own card,
                // not the page across the gap (owner, 24 Dec 2026).
                .overlay(alignment: .leading) {
                    if ui.notesOpen && !stacked {
                        AlborWidthLine(grip: 12, lineX: (pageIsCard ? AlborNotesMetrics.gap : 0) + 0.75, width: Binding(get: { ui.fittedNotesWidth(in: .of(windowState.id), settings: nookSettings, card: pageIsCard) }, set: { ui.notesWidth = $0 }),
                                       widths: AlborNotesMetrics.widths, growsLeft: true, normal: AlborNotesMetrics.defaultWidth)
                            .padding(.vertical, pageIsCard ? NookDesign.Chrome.pageInset : 0)
                    }
                }
                .transition(.move(edge: .trailing).combined(with: .opacity))
                .zIndex(11)
        }
    }

    @ViewBuilder
    private func SpacesSidebar() -> some View {
        if windowState.isSidebarVisible && !topTabs {
            SpacesSideBarView()
                .alborSpot("sidebar")
                .environment(\.nookBaseColorScheme, systemColorScheme)
                // Albor: icons only when the sidebar is the narrow strip.
                .environment(\.alborCompactSidebar, windowState.sidebarWidth <= SidebarWidth.compact)
                .spaceThemeAppearance(spaceTheme)
                // Becomes its column in the library as the library comes out, as in Arc.
                .modifier(LibraryFade())
                .scrollIndicators(windowState.isSidebarResizeHovered ? .hidden : .automatic)
                .frame(width: windowState.sidebarWidth)
                // Albor (owner, 12 Dec 2026, Dia's spacing): the column runs to the window's edge and
                // to the page; its content's own inset (`Spacing.sidebarInset`, 6) is the gap on both.
                .overlay(alignment: nookSettings.sidebarPosition == .left ? .trailing : .leading) {
                    // The expanded address panel extends across this edge. Suspend the
                    // native resize target so it cannot paint or steal clicks over the panel.
                    if !windowState.isAddressEditing {
                        SidebarResizeView()
                            .frame(maxHeight: .infinity)
                            .environmentObject(browserManager)
                            .environment(windowState)
                    }
                }
                .environmentObject(browserManager)
                .environment(windowState)
                .environment(commandPalette)
                .environmentObject(browserManager.gradientColorManager)
                .transition(tabsMoveTo == nil ? .opacity
                            : AlborTabLayout.changeOver(nookSettings.sidebarPosition == .left ? .leading : .trailing))
        }
    }

    private func topTabsRow(inCard: Bool) -> some View {
        AlborTopTabsRow(inCard: inCard)
            .environmentObject(browserManager)
            .environment(windowState)
            .environment(\.nookBaseColorScheme, systemColorScheme)
            .spaceThemeAppearance(spaceTheme)
    }

    @ViewBuilder
    private func WebContent() -> some View {
        let cornerRadius = pageIsCard ? NookDesign.Radius.card : 0
        let hasTopBar = !pageFS && (nookSettings.topBarAddressView || topTabs)
        let bordered = pageIsCard
        // The gap under the tabs, which the loading line runs in. Edge to edge with no tabs above, the
        // toolbar fills it instead (owner, 23 Dec 2026: "fix the edge to edge setting").
        let gapAbove = bordered || rowShown
        // Albor: in split view each page is a card with its own toolbar (AlborSplitView).
        let split = pageFS ? nil : windowState.shownSplit
        let splitInset = AlborSplitMetrics.inset(split, in: windowState.id, settings: nookSettings)
        // Albor: the page's card, less the place kept free for a tab dragged over it (AlborSplitRoom).
        let card = AlborRoomedCard(AlborSplitFlight.of(windowState.id).room, radius: cornerRadius)

        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                if gapAbove {
                    WebsiteLoadingIndicator()
                        .zIndex(3000)
                }

                if hasTopBar {
                    // Albor (spacing plan §9): toolbar, bookmarks bar and page as one card, or as one
                    // piece without its corners and shadow edge to edge.
                    VStack(spacing: 0) {
                        if let split {
                            SplitTop(split, topInset: gapAbove ? 0 : AlborLayout.toolbarTop)
                        } else {
                            TopBarView(inCard: true, showsBookmarks: showsBookmarksBar(topTabs: false), covered: rowCardOut,
                                       radius: cornerRadius, topInset: gapAbove ? 0 : AlborLayout.toolbarTop)
                                .environmentObject(browserManager)
                                .environment(windowState)
                                .alborSplitRoom(windowState.id)
                                .zIndex(2500)
                        }
                        PageCard(cornerRadius: cornerRadius - splitInset, hasTopBar: true, underToolbar: true)
                            .alborSplitRoom(windowState.id)
                            .padding([.horizontal, .bottom], splitInset)
                    }
                    .modifier(SplitCardEdges(split: split))
                    .nookWebPageShadow(in: card, enabled: bordered && split == nil)
                    .modifier(SplitTabDrops(split: split, enabled: !pageFS && !(showsNewTab && AlborWelcome.shared.isActive)))
                } else {
                    VStack(spacing: 0) {
                        if let split { SplitTop(split, topInset: gapAbove ? 0 : AlborLayout.toolbarTop) }
                        PageCard(cornerRadius: cornerRadius - splitInset, hasTopBar: hasTopBar, underToolbar: split != nil)
                            .alborSplitRoom(windowState.id)
                            .padding([.horizontal, .bottom], splitInset)
                    }
                        .modifier(SplitCardEdges(split: split))
                        // The loading indicator sits in the window's top inset, outside the frame
                        // whose edges cast the shadow.
                        .nookWebPageShadow(in: card, enabled: bordered && split == nil)
                        .modifier(SplitTabDrops(split: split, enabled: !pageFS && !(showsNewTab && AlborWelcome.shared.isActive)))
                }
            }

            // No inset to sit in, so it floats over the page's top edge.
            if !gapAbove {
                WebsiteLoadingIndicator()
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            if aiService.isExecutingTools {
                ToolExecutionGlowView()
                    .transition(.opacity.animation(NookDesign.Motion.standard))
                    .allowsHitTesting(false)
            }
        }
        // Albor: toasts, half over the toolbar and half over the page.
        .overlayPreferenceValue(AlborToastAnchor.self) { page in
            GeometryReader { proxy in
                if let page {
                    AlborToastLayer(page: proxy[page], hasToolbar: hasTopBar || split != nil, split: split)
                }
            }
        }
        .padding(.bottom, bordered ? NookDesign.Chrome.pageInset : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Split view: the row on the backdrop, then the panes' toolbars, which the pages follow directly.
    @ViewBuilder
    private func SplitTop(_ split: SplitRecord, topInset: CGFloat) -> some View {
        AlborSplitHeader(split: split, covered: rowCardOut, topInset: topInset)
            .spaceThemeAppearance(spaceTheme)
            .environmentObject(browserManager)
            .environment(windowState)
            .zIndex(2500)
        AlborSplitToolbars(split: split, showsBookmarks: showsBookmarksBar(topTabs: false), covered: rowCardOut)
            .alborSplitRoom(windowState.id)
            .padding(.horizontal, AlborSplitMetrics.inset(split, in: windowState.id, settings: nookSettings))
            .environmentObject(browserManager)
            .environment(windowState)
            .zIndex(2500)
    }

    /// The page itself: the developer bar, the web view and its overlays (new tab, Settings, Ask).
    /// Under the toolbar in the one-card layout its top corners are square.
    @ViewBuilder
    private func PageCard(cornerRadius: CGFloat, hasTopBar: Bool, underToolbar: Bool) -> some View {
        let pageShape = underToolbar
            ? AnyShape(UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: cornerRadius,
                                              bottomTrailingRadius: cornerRadius, topTrailingRadius: 0, style: .continuous))
            : AnyShape(NookDesign.Radius.shape(cornerRadius))
        let split = pageFS ? nil : windowState.shownSplit
        VStack(spacing: 0) {

        // Developer Mode on this site: Arc's address and tools bar over the page.
        if split == nil, browserManager.showsDeveloperBar(in: windowState),
           let session = browserManager.tabs.selectedSession(in: windowState) {
            DeveloperBar(session: session)
                .environmentObject(browserManager)
                .environment(windowState)
                .clipShape(UnevenRoundedRectangle(
                    topLeadingRadius: hasTopBar ? 0 : cornerRadius, bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0, topTrailingRadius: hasTopBar ? 0 : cornerRadius, style: .continuous))
                .zIndex(2400)
        }

        WebsiteView()
            // Albor: hidden under the new tab page, so its own fill can't fringe the card's edge.
            // Also under Settings: a white blank page showed at its rounded corners.
            // Albor (12 Dec 2026): the Library page lives inside WebsiteView, so it stays shown over both.
            .opacity(split == nil && (showsNewTab || AlborSettingsTab.isSettings(browserManager.tabs.selectedSession(in: windowState)?.url) || AlborArtifactTab.isArtifact(browserManager.tabs.selectedSession(in: windowState)?.url)) && !windowState.isHistoryPageVisible ? 0 : 1)
            .zIndex(2000)
            // Albor: the new tab page fills the card (plan §5c): with no tab, or after New Tab / ⌘T.
            .overlay {
                if split == nil, showsNewTab, !windowState.isHistoryPageVisible {
                    // Albor: the welcome takes its place until finished or skipped.
                    Group {
                        #if DEBUG
                        if AlborWelcome.shared.isActive { AlborWelcomePage() } else { AlborNewTabPage() }
                        #else
                        if AlborWelcome.shared.isActive { AlborWelcomePage() } else { AlborNewTabPage() }
                        #endif
                    }
                        .environmentObject(browserManager)
                        .environment(windowState)
                        .clipShape(pageShape)
                }
            }
            .alborWelcomeCommands()   // Albor: DEBUG only
            #if DEBUG
            .overlay {
                if split == nil, AlborCoachGalleryPage.isList(browserManager.tabs.selectedSession(in: windowState)?.url) {
                    AlborCoachGalleryPage().environment(windowState).clipShape(pageShape)
                }
            }
            #endif
            // Albor: an artifact, in a web view of its own over its tab's blank page.
            .overlay {
                if split == nil, let session = browserManager.tabs.selectedSession(in: windowState),
                   AlborArtifactTab.isArtifact(session.url), !windowState.isHistoryPageVisible {
                    AlborArtifactTabPage(itemID: session.itemID, url: session.url)
                        .id(session.itemID)
                        .environmentObject(browserManager)
                        .environment(windowState)
                        .clipShape(pageShape)
                }
            }
            // Albor: Settings, as a page in its own tab.
            .overlay {
                if split == nil, AlborSettingsTab.isSettings(browserManager.tabs.selectedSession(in: windowState)?.url), !windowState.isHistoryPageVisible {
                    AlborSettingsPage()
                        .environmentObject(browserManager)
                        .environmentObject(browserManager.gradientColorManager)
                        .environment(windowState)
                        .clipShape(pageShape)
                }
            }
            .overlay {
                if let split, !windowState.isHistoryPageVisible {
                    AlborSplitOwnPages(split: split)
                        .environmentObject(browserManager)
                        .environment(windowState)
                }
            }
            .overlay(alignment: .topTrailing) {
                if windowState.isPortraitCaptureVisible,
                   let session = browserManager.tabs.selectedSession(in: windowState) {
                    PortraitCaptureView(session: session)
                        .environmentObject(browserManager)
                        .environment(windowState)
                        .padding(NookDesign.Spacing.md)
                        .transition(.scale(scale: 0.92, anchor: .topTrailing).combined(with: .opacity))
                        .zIndex(2600)
                }
            }
        }
        // Albor: the toasts lie over this page's top edge (WebContent).
        .anchorPreference(key: AlborToastAnchor.self, value: .bounds) { $0 }
        .environment(\.alborPageUnderToolbar, underToolbar)
        .environment(\.alborPageRadius, cornerRadius)
    }

    @ViewBuilder
    private func AISidebar(top: CGFloat = 0) -> some View {
        let handleAlignment: Alignment = nookSettings.sidebarPosition == .left ? .leading : .trailing
        
        let layout = AlborPanelLayout.of(windowState.id)
        let showingAI = !nookSettings.developerModeEnabled || (windowState.devPanelTab == .agent && nookSettings.showAIAssistant)
        let width = showingAI
            ? Binding(get: { layout.primaryWidth }, set: { layout.primaryWidth = $0 })
            : Binding(get: { windowState.aiSidebarWidth }, set: { windowState.aiSidebarWidth = $0 })
        // Keep room for the web page and the tab rail, even at the minimum window size.
        let minimum = AlborAIColumn.widths.lowerBound
        // Notes or the library may be open too: they take their part first.
        let ui = AlborWindowUI.of(windowState.id)
        let beside = ui.notesOpen || ui.libraryPanel != nil
        let onRight = handleAlignment == .leading
        let stacked = beside && layout.stacks(settings: nookSettings)
        let column = beside && !stacked ? ui.fittedNotesWidth(in: layout, settings: nookSettings, card: pageIsCard) + (pageIsCard ? AlborNotesMetrics.gap : 0) : 0
        // The card's ends stand 2 further in than the panel's own 4, on the page's 6 pt gap.
        let endLeading: CGFloat = pageIsCard && !(onRight && beside && !stacked) ? 2 : 0
        let endTrailing: CGFloat = pageIsCard ? 2 : 0
        let room = layout.room(taken: column + endLeading + endTrailing)
        let primary = showingAI ? min(width.wrappedValue, room) : width.wrappedValue
        let second = showingAI && layout.second ? layout.secondWidth + 1 : 0
        let stack = primary + second > room && second > 0
        let fittedWidth = Binding(get: { primary }, set: { width.wrappedValue = $0 })
        let bounds = showingAI ? minimum...min(room, AlborAIColumn.widths.upperBound) : 260...520
        DevPanelColumn(stackAIPanels: stack)
            .frame(width: primary + (stack ? 0 : second))
            .padding(.top, top)
            .padding(.leading, endLeading)
            .padding(.trailing, endTrailing)
            .modifier(AlborSidePanelGround(flush: !pageIsCard, top: rowShown ? NookDesign.Chrome.pageInset : 0, pageEdge: handleAlignment, windowID: windowState.id, theme: spaceTheme,
                                           // Notes and the library stand between the page and an AI column on the right.
                                           joined: stacked ? .top : onRight && beside ? .leading : [],
                                           line: stacked ? .top : onRight && beside ? .leading : nil, cardTop: top, sides: NookDesign.Chrome.pageInset))
            .overlay(alignment: handleAlignment) {
                // On the card's own edge (owner, 24 Dec 2026); beside notes or the library, on the line between the two.
                AISidebarResizeView(width: fittedWidth, widths: bounds,
                                    cardInset: pageIsCard && !(onRight && beside && !stacked) ? NookDesign.Chrome.pageInset : 0)
                    .frame(maxHeight: .infinity)
                    .padding(.top, pageIsCard && !stacked ? top + NookDesign.Chrome.pageInset : 0)
                    .padding(.bottom, pageIsCard ? NookDesign.Chrome.pageInset : 0)
                    .environmentObject(browserManager)
                    .environment(windowState)
            }
            .transition(
                .move(edge: nookSettings.sidebarPosition == .left ? .trailing : .leading)
                .combined(with: .opacity)
            )
            .environmentObject(browserManager)
            .environment(windowState)
            .environment(nookSettings)
    }

    private func websiteColumnClipShape(cornerRadius: CGFloat, hasTopBar: Bool) -> AnyShape {
        if hasTopBar {
            return AnyShape(UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: cornerRadius,
                bottomTrailingRadius: cornerRadius,
                topTrailingRadius: 0,
                style: .continuous
            ))
        } else {
            return AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}

/// Albor: each pane's shadow, round its toolbar and its page together.
private struct SplitCardEdges: ViewModifier {
    let split: SplitRecord?

    func body(content: Content) -> some View {
        content
            .background { if let split { AlborSplitCards(split: split).alborSplitRoom(windowState.id).padding(.top, top).padding([.horizontal, .bottom], inset) } }
            .background { if let split { AlborSplitTint(split: split) } }
            .overlayPreferenceValue(AlborSplitThumbnailAnchors.self) { thumbnails in
                if let split { AlborSplitFlights(split: split, top: top, inset: inset, thumbnails: thumbnails) }
            }
    }

    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var nookSettings

    private var inset: CGFloat { AlborSplitMetrics.inset(split, in: windowState.id, settings: nookSettings) }

    private var top: CGFloat { splitCardsTop(in: windowState.id, settings: nookSettings) }
}

/// The cards start under the row.
@MainActor private func splitCardsTop(in window: UUID, settings: NookSettingsService) -> CGFloat {
    let gap = AlborLayout.pageIsCard(in: window, settings: settings)
        || (AlborTabLayout.isTop && !AlborWindowUI.of(window).rowHidden) ? 0 : AlborLayout.toolbarTop
    return TopBarMetrics.height + gap + AlborSplitMetrics.headerFoot
}

/// Albor: a tab dragged over the page joins it in split view.
private struct SplitTabDrops: ViewModifier {
    let split: SplitRecord?
    let enabled: Bool
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var nookSettings

    func body(content: Content) -> some View {
        content.alborTakesTabs(browser: browserManager, window: windowState,
                               top: split == nil ? 0 : splitCardsTop(in: windowState.id, settings: nookSettings),
                               inset: AlborSplitMetrics.inset(split, in: windowState.id, settings: nookSettings),
                               radius: AlborSplitMetrics.radius(split, in: windowState.id, settings: nookSettings), enabled: enabled)
    }
}

struct TrafficLights: NSViewRepresentable, Animatable {
    let visible: Bool
    /// Fades them with whatever they belong to at the moment (the sidebar, then the library).
    var alpha: CGFloat = 1

    /// So the library's spring fades them frame by frame instead of jumping at the end.
    var animatableData: CGFloat {
        get { alpha }
        set { alpha = newValue }
    }

    func makeNSView(context: Context) -> TrafficLightsView { TrafficLightsView() }
    func updateNSView(_ view: TrafficLightsView, context: Context) {
        view.visible = visible
        view.alpha = alpha
    }
}

/// The only code that shows or hides the window buttons. Leaving full screen paints a frame with
/// them at the bare inset before the toolbar is back, so they stay hidden until the exit ends.
final class TrafficLightsView: NSView {
    var visible = true {
        didSet { if visible != oldValue { apply() } }
    }
    var alpha: CGFloat = 1 {
        didSet {
            guard alpha != oldValue else { return }
            for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window?.standardWindowButton(type)?.alphaValue = alpha
            }
        }
    }
    private var exitingFullScreen = false
    private var observers: [any NSObjectProtocol] = []

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        guard let window else { return }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSWindow.willExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setExiting(true) }
            },
            center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setExiting(false) }
            },
        ]
        apply()
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    private func setExiting(_ exiting: Bool) {
        exitingFullScreen = exiting
        apply()
    }

    private func apply() {
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window?.standardWindowButton(type)?.isHidden = !visible || exitingFullScreen
            window?.standardWindowButton(type)?.alphaValue = alpha
        }
    }
}

#if DEBUG
/// The themes `space-mode:` replaced, so `space-mode:restore` can put them back.
@MainActor enum AlborDebugSpaceMode {
    static var original: [UUID: SpaceTheme] = [:]
}
#endif
