// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSelectionMenu.swift
//  Albor
//
//  The "Albor AI" submenu on a page's right-click menu, when words are selected. The page is asked for the
//  selection while the menu opens (a short script in its own content world); the submenu joins the menu when
//  the answer comes. Adapted from Yab (Apache-2.0): ChromiumPage+ContextMenu.swift (the menu of commands on
//  a selection) and SelectionCommands.swift `menuTitle`. See THIRD_PARTY_NOTICES.md.
//

import AlborYabPanel
import AppKit
import NookWeb
import NookDesign
import SwiftUI
import WebKit

@MainActor
enum AlborSelectionMenu {
    /// Reads the selection from the page. Nil when nothing is selected, or in a password field (`secret`).
    static func read(from webView: WKWebView, _ done: @escaping @MainActor (AlborSelectionSnapshot?) -> Void) {
        webView.evaluateJavaScript(AlborSelectionScript.read, in: nil, in: AlborSelectionRun.world) { result in
            MainActor.assumeIsolated {
                if case .success(let value) = result { done(AlborSelectionSnapshot(value)) } else { done(nil) }
            }
        }
    }

    /// The submenu for a selection, or nil when the selection is in a password field.
    static func item(for snapshot: AlborSelectionSnapshot, webView: FocusableWKWebView) -> NSMenuItem? {
        guard let actions = actions(for: snapshot, webView: webView) else { return nil }
        return actions.fullMenu
    }

    private static let copy = NSUserInterfaceItemIdentifier("WKMenuItemIdentifierCopy")
    private static let search = NSUserInterfaceItemIdentifier("WKMenuItemIdentifierSearchWeb")
    private static let editingSymbols: [NSUserInterfaceItemIdentifier: String] = [
        .init("WKMenuItemIdentifierCut"): "scissors",
        .init("WKMenuItemIdentifierPaste"): "clipboard",
        .init("WKMenuItemIdentifierSelectAll"): "rectangle.dashed"
    ]
    private static let editActionSymbols: [Selector: String] = [
        NSSelectorFromString("cut:"): "scissors",
        NSSelectorFromString("copy:"): "doc.on.doc",
        NSSelectorFromString("paste:"): "clipboard",
        NSSelectorFromString("selectAll:"): "rectangle.dashed"
    ]

    /// Ignore mixed link and image menus, even if the script message has not reached the view yet.
    static func isTextMenu(_ menu: NSMenu) -> Bool {
        let identifiers = Set(menu.items.compactMap(\.identifier))
        let mixed: Set<NSUserInterfaceItemIdentifier> = [
            .init("WKMenuItemIdentifierCopyLink"), .webKitCopyImage, .init("WKMenuItemIdentifierCopyMediaLink")
        ]
        return identifiers.contains(copy) && identifiers.isDisjoint(with: mixed)
    }

    static func compact(_ menu: NSMenu, for snapshot: AlborSelectionSnapshot, webView: FocusableWKWebView) -> Bool {
        guard let actions = actions(for: snapshot, webView: webView) else { return false }
        let nativeItems = menu.items
        let primary = nativeItems.filter { item in
            guard let symbol = primarySymbol(for: item, editable: snapshot.editable) else { return false }
            if item.image == nil { item.image = menuSymbol(symbol) }
            return true
        }
        let primaryIDs = Set(primary.map(ObjectIdentifier.init))

        // Keep the original action targets, enabled states and any native submenus.
        var moreItems: [NSMenuItem] = []
        for item in nativeItems where !primaryIDs.contains(ObjectIdentifier(item)) {
            if item.isSeparatorItem && (moreItems.last?.isSeparatorItem ?? true) { continue }
            moreItems.append(item)
        }
        if moreItems.last?.isSeparatorItem == true { moreItems.removeLast() }

        menu.removeAllItems()
        let aiSection = actions.shortcuts + [actions.fullMenu]
        menu.items = primary.isEmpty ? aiSection : primary + [.separator()] + aiSection
        if !moreItems.isEmpty {
            menu.addItem(.separator())
            menu.addItem(submenu("More", symbol: "ellipsis", items: moreItems, autoenablesItems: menu.autoenablesItems))
        }
        return true
    }

    private static func primarySymbol(for item: NSMenuItem, editable: Bool) -> String? {
        if item.identifier == copy { return "doc.on.doc" }
        if !editable && item.identifier == search { return "magnifyingglass" }
        guard editable else { return nil }
        if let id = item.identifier, let symbol = editingSymbols[id] { return symbol }
        if let action = item.action, let symbol = editActionSymbols[action] { return symbol }
        // WebKit does not always publish an identifier for its Cut action.
        if item.tag == 13 && item.action == NSSelectorFromString("forwardContextMenuAction:") { return "scissors" }
        return nil
    }

    private static func menuSymbol(_ name: String) -> NSImage? {
        // Albor AI's symbol is the logo itself (owner, 24 Dec 2026).
        if name == "AlborMark" {
            let mark = NSImage(named: name)?.copy() as? NSImage
            mark?.size = NSSize(width: 16, height: 16)
            mark?.isTemplate = true
            return mark
        }
        let configuration = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
    }

    private static func actions(for snapshot: AlborSelectionSnapshot, webView: FocusableWKWebView)
        -> (shortcuts: [NSMenuItem], fullMenu: NSMenuItem)? {
        guard !snapshot.secret,
              let session = webView.owningSession,
              let browser = session.controller?.sessionDelegate as? BrowserManager,
              let window = session.controller?.window(for: session) else { return nil }

        let enabled = AlborSelectionStore.load().filter(\.enabled)
        let isPrivate = session.isPrivate
        func makeItem(_ command: AlborSelectionCommand) -> NSMenuItem {
            let item = HandlerMenuItem(title: command.menuTitle) { [weak webView] _ in
                guard let webView, let session = webView.owningSession else { return }
                AlborSelectionRun.of(window.id).start(command, snapshot: snapshot, webView: webView, session: session,
                                                      window: window, browser: browser)
            }
            item.isEnabled = !(isPrivate && command.executor == AlborSelectionCommand.agent)
            return item
        }

        let preferred: [(id: String, symbol: String)] = snapshot.editable
            ? [("improve", "pencil.line"), ("fix", "text.badge.checkmark")]
            : [("translate", "character.bubble"), ("summarize", "text.alignleft")]
        let shortcuts = preferred.compactMap { shortcut -> NSMenuItem? in
            guard let command = enabled.first(where: { $0.id == shortcut.id &&
                !(isPrivate && $0.executor == AlborSelectionCommand.agent) }) else { return nil }
            let item = makeItem(command)
            item.image = menuSymbol(shortcut.symbol)
            return item
        }
        var all = enabled.map(makeItem)
        if !all.isEmpty { all.append(.separator()) }
        all.append(HandlerMenuItem(title: "Edit Commands\u{2026}") { _ in editCommands(browser: browser, window: window) })
        return (shortcuts, submenu("Albor AI", symbol: "AlborMark", items: all, autoenablesItems: false))
    }

    private static func submenu(_ title: String, symbol: String, items: [NSMenuItem], autoenablesItems: Bool) -> NSMenuItem {
        let menu = NSMenu(title: title)
        menu.autoenablesItems = autoenablesItems
        menu.items = items
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        parent.image = menuSymbol(symbol)
        parent.submenu = menu
        return parent
    }

    /// Settings › AI, where the section is.
    static func editCommands(browser: BrowserManager, window: BrowserWindowState) {
        AlborSettingsTab.open(in: window, tabs: browser.tabs, page: .ai)
    }

    /// What the submenu would list now (for the `select-menu` debug command).
    static func titles(isPrivate: Bool) -> [String] {
        var lines: [String] = []
        for command in AlborSelectionStore.load() where command.enabled {
            let off = isPrivate && command.executor == AlborSelectionCommand.agent
            lines.append(command.menuTitle + (off ? " (disabled)" : ""))
        }
        if !lines.isEmpty { lines.append("-") }
        lines.append("Edit Commands\u{2026}")
        return lines
    }
}

extension BrowserManager {
    /// Shows the AI panel in `window`, as the toolbar button does. Nothing is sent.
    func showChatPanel(in window: BrowserWindowState) {
        guard nookSettings?.showAIAssistant == true else { return }
        withAnimation(YabPanelMotion.panel(open: true)) {
            window.devPanelTab = .agent
            window.isSidebarAIChatVisible = true
            window.isSidebarMenuVisible = false
        }
    }
}

#if DEBUG
/// The DEBUG commands (`select-cmd:<id>|<text>`, `select-menu`, `select-undo`, `select-continue`): they write to
/// `$ALBOR_SNAPSHOT_DIR/select.txt`.
@MainActor
enum AlborSelectionDebug {
    private static func write(_ text: String) {
        let dir = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
        try? text.write(toFile: dir + "/select.txt", atomically: true, encoding: .utf8)
    }

    static func menu(window: BrowserWindowState) {
        write(AlborSelectionMenu.titles(isPrivate: window.isIncognito).joined(separator: "\n") + "\n")
    }

    static func undo(window: BrowserWindowState) {
        AlborSelectionRun.of(window.id).undo()
        settle(window: window, waitFor: [.receipt, .failed, .closed], pause: 0.8)
    }

    static func continueInChat(window: BrowserWindowState) {
        let run = AlborSelectionRun.of(window.id)
        let before = run.dump
        run.continueInChat()
        write("pressed continue in chat\nbefore: \(before)\npanel visible=\(window.isSidebarAIChatVisible) source=\(UserDefaults.standard.string(forKey: AlborAISource.key(0)) ?? "-")\n")
    }

    /// Runs command `id` on `text` as if it were selected outside a text box, or on the focused field's own selection
    /// when `text` is "@field"; then writes the card's final state.
    static func run(_ spec: String, window: BrowserWindowState, browser: BrowserManager) {
        let parts = spec.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, let command = AlborSelectionStore.load().first(where: { $0.id == parts[0] }),
              let session = browser.tabs.selectedSession(in: window),
              let webView = browser.getWebView(for: session.itemID, in: window.id) else {
            write("select-cmd: needs <command id>|<text>, and a page in the window's active tab\n")
            return
        }
        if parts[1] == "@field" {
            AlborSelectionMenu.read(from: webView) { snapshot in
                guard let snapshot, !snapshot.secret else { write("select-cmd: no selection in the page's focused field\n"); return }
                AlborSelectionRun.of(window.id).start(command, snapshot: snapshot, webView: webView, session: session, window: window, browser: browser)
                settle(window: window, waitFor: [.result, .failed, .receipt, .closed], pause: 0)
            }
        } else {
            AlborSelectionRun.of(window.id).start(command, snapshot: AlborSelectionSnapshot(debugText: parts[1]), webView: webView,
                                                  session: session, window: window, browser: browser)
            settle(window: window, waitFor: [.result, .failed, .receipt, .closed], pause: 0)
        }
    }

    /// Waits for the run to leave "running" (up to 150 s), then writes the state.
    private static func settle(window: BrowserWindowState, waitFor: Set<AlborSelectionRun.Stage>, pause: Double) {
        Task { @MainActor in
            let run = AlborSelectionRun.of(window.id)
            try? await Task.sleep(for: .seconds(0.3 + pause))
            for _ in 0..<1500 where run.stage == .running { try? await Task.sleep(for: .milliseconds(100)) }
            write(run.dump + "\n")
        }
    }
}
#endif
