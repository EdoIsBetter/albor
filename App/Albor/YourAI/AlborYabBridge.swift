// Licensed under GPL-3.0. See LICENSE.
//
//  AlborYabBridge.swift
//  Albor
//
//  The Albor side of the host bridge to the original Yab chat panel (21 Dec 2026). Yab's panel
//  (vendor/YabOriginal, YF/AlborHost.swift) keeps its own views; Albor's assistants answer in it:
//  Albor AI (AIService) in Yab's "on this Mac" slot, Your AI (AlborClaudeChat and its runners) for
//  Claude, ChatGPT and Gemini. The two modules cannot import each other, so they talk through
//  NotificationCenter, the window as `object`, and userInfo dictionaries that may hold closures.
//  Everything the old Albor composer did (tools, approvals, control levels, memory, saved chats,
//  private windows) stays in the engines this file calls, unchanged.
//
//  A window holds one or two panels (0 and 1), each its own Yab Browser; the notifications that belong to one
//  carry `panel`, and this bridge (one per window) routes them: Your AI uses AlborClaudeChats.of(window, panel:),
//  Albor AI (one conversation per window) takes turns, and a website picked shows in AlborPanelSite.
//
//  Yab to Albor:  AlborPanel.send, .stop, .chatChanged, .modelsRequest, .tabs, .pickTab, .icon, .attach, .sync, .site,
//  .provider, .active, .mic
//  Albor to Yab:  AlborPanel.models (rows with cli "site" are the picker's Websites), .chats, .debug, .openPicker, .siteShown
//  Events given to a send's `event` closure: text, step, note, approval, approvalEnd, private, done,
//  card, artifact, error, limit (see AlborHost.swift in Yab). A note with `picture` is a picture ChatGPT made.
//

import AlborYabPanel
import AppKit
import Foundation
import NookDesign
import NookSettings
import NookWeb
import Observation
import SwiftUI

@MainActor
final class AlborYabBridge {
    private static var bridges: [ObjectIdentifier: AlborYabBridge] = [:]

    /// Starts the bridge for a window, once. Called by the panel's view.
    static func attach(window: NSWindow, windowState: BrowserWindowState, browserManager: BrowserManager, aiService: AIService) {
        if let existing = bridges[ObjectIdentifier(window)] { existing.pushAll(); return }
        bridges[ObjectIdentifier(window)] = AlborYabBridge(window: window, windowState: windowState, browserManager: browserManager, aiService: aiService)
    }

    /// The bridge of a window, for the debug commands.
    static func of(_ window: NSWindow?) -> AlborYabBridge? { window.flatMap { bridges[ObjectIdentifier($0)] } }

    /// Asks `text` in a new chat of the window's AI panel (the one last used, when two are open), with Albor AI or
    /// with `plan`. The panel may only be on its way in, so it is asked until it takes it.
    static func ask(_ text: String, plan: String?, in windowState: BrowserWindowState) {
        tell("AlborPanel.ask", ["cli": plan.map(yabCli) ?? "mac", "text": text], in: windowState)
    }

    /// Puts `text` in the chat box of the same panel, unsent (Look It Up, the element picker).
    static func draft(_ text: String, in windowState: BrowserWindowState) {
        tell("AlborPanel.draft", ["text": text], in: windowState)
    }

    private static func tell(_ name: String, _ info: [String: Any], in windowState: BrowserWindowState) {
        Task { @MainActor in
            for _ in 0..<50 {
                let layout = AlborPanelLayout.of(windowState.id)
                if let window = windowState.window, of(window) != nil {
                    var taken = false
                    let reply: @MainActor (Bool) -> Void = { taken = $0 }
                    var info = info
                    info["panel"] = layout.activePanel ?? layout.panels[0]
                    info["reply"] = reply
                    NotificationCenter.default.post(name: Notification.Name(name), object: window, userInfo: info)
                    if taken { return }
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
            AlborToastCenter.shared.post(AlborToast(key: "ai-panel", windowID: windowState.id, leading: .icon(.chat),
                                                    title: "The chat couldn't open. Try again.", detail: nil, duration: 6))
        }
    }

    private weak var window: NSWindow?
    private weak var windowState: BrowserWindowState?
    private weak var browserManager: BrowserManager?
    private let aiService: AIService
    private var tokens: [NSObjectProtocol] = []
    private var push: Task<Void, Never>?

    /// One turn in flight, by chat id.
    private final class Run {
        var cancelled = false
        /// Albor AI's answer being made, for Stop to end.
        var work: Task<Void, Never>?
        let cli: String
        let panel: Int
        /// The model and effort picked, in the vendor's words; nil is its default.
        var model: String?
        var effort: String?
        /// The chat's web search switch; nil when it was never set.
        var web: Bool?
        /// What the person wrote in the project the chat is in.
        var project: AlborProjectBrief?
        /// An earlier message this one replaces: how many questions stood before it, and its old words.
        var edited: (turn: Int, words: String)?
        init(cli: String, panel: Int) { self.cli = cli; self.panel = panel }
    }
    private var runs: [String: Run] = [:]
    /// Albor AI is one conversation per window: while one panel's turn runs, the other's waits its turn.
    private var alborAIBusy = false
    /// The size of each picked tab's text when it was picked, for the limit on what is added after it.
    private var tabSizes: [String: Int] = [:]
    /// What each panel's mic button inserts through (its composer's draft), for the debug command.
    private var inserts: [Int: @MainActor (String) -> Void] = [:]

    private init(window: NSWindow, windowState: BrowserWindowState, browserManager: BrowserManager, aiService: AIService) {
        self.window = window
        self.windowState = windowState
        self.browserManager = browserManager
        self.aiService = aiService
        let center = NotificationCenter.default
        func watch(_ name: String, _ handle: @escaping @MainActor (AlborYabBridge, Notification) -> Void) {
            tokens.append(center.addObserver(forName: Notification.Name(name), object: window, queue: .main) { [weak self] note in
                MainActor.assumeIsolated { if let self { handle(self, note) } }
            })
        }
        watch("AlborPanel.send") { $0.received($1) }
        watch("AlborPanel.stop") { $0.stopped($1) }
        watch("AlborPanel.returnKeys") { $0.returnKeys($1) }
        watch("AlborPanel.chatChanged") { $0.changed($1) }
        watch("AlborPanel.modelsRequest") { bridge, note in
            guard let reply = note.userInfo?["reply"] as? @MainActor ([[String: Any]]) -> Void else { return }
            reply(bridge.modelRows())
            bridge.lookAtPlans()
        }
        // A file about to be attached while Albor AI is picked: why it can't be, or nil.
        watch("AlborPanel.attach") { bridge, note in
            guard let files = note.userInfo?["files"] as? [URL], let url = files.last,
                  let reply = note.userInfo?["reply"] as? @MainActor (String?) -> Void else { return }
            let tabs = (note.userInfo?["tabs"] as? [String] ?? []).reduce(0) { $0 + (bridge.tabSizes[$1] ?? 0) }
            reply(bridge.isPrivate ? AlborAIFiles.privateWindow : AlborAIFiles.refusal(adding: url, to: Array(files.dropLast()), tabs: tabs))
        }
        // The + menu's tabs, one of them picked, and a site's icon for the chip on a message.
        watch("AlborPanel.tabs") { bridge, note in
            guard let reply = note.userInfo?["reply"] as? @MainActor ([[String: Any]]) -> Void else { return }
            reply(bridge.tabRows())
        }
        // Albor AI's web search as the person's setting has it, or nil when its provider can't search at all.
        watch("AlborPanel.web") { bridge, note in
            guard let reply = note.userInfo?["reply"] as? @MainActor (Bool?) -> Void else { return }
            let ai = bridge.aiService
            reply(ai.hasApiKey && ai.canSearchWeb ? ai.configService.generationConfig.webSearchEnabled : nil)
        }
        // A source under an answer, clicked.
        watch("AlborPanel.open") { bridge, note in
            guard let url = note.userInfo?["url"] as? URL, ["http", "https"].contains(url.scheme?.lowercased()),
                  let windowState = bridge.windowState, let browserManager = bridge.browserManager else { return }
            _ = browserManager.tabs.open(url: url, in: windowState, placement: .newTab)
        }
        watch("AlborPanel.artifact") { $0.artifact($1) }
        watch("AlborPanel.ideas") { _, note in
            guard let info = note.userInfo, let address = info["address"] as? String, let title = info["title"] as? String,
                  let reply = info["reply"] as? @MainActor ([String]) -> Void else { return }
            reply(AlborPagePrompts.words(address: address, title: title, plan: info["cli"] as? String != "mac"))
        }
        watch("AlborPanel.isIdea") { _, note in
            guard let words = note.userInfo?["words"] as? String, let reply = note.userInfo?["reply"] as? @MainActor (Bool) -> Void else { return }
            reply(AlborPagePrompts.all.contains(words))
        }
        watch("AlborPanel.pickTab") { bridge, note in bridge.tabPicked(note) }
        watch("AlborPanel.icon") { _, note in
            guard let host = note.userInfo?["host"] as? String,
                  let reply = note.userInfo?["reply"] as? @MainActor (NSImage?) -> Void else { return }
            let icons = FaviconCache.shared
            reply([host, "www." + host].lazy.compactMap { icons.image(for: $0) ?? icons.imageFromDiskSync(for: $0) }.first)
        }
        // "Open Another Panel" in the ⋯ menu: whether it can, or do it.
        watch("AlborPanel.second") { bridge, note in
            guard let windowState = bridge.windowState else { return }
            let layout = AlborPanelLayout.of(windowState.id)
            (note.userInfo?["reply"] as? @MainActor (Bool) -> Void)?(!layout.second)
            guard note.userInfo?["open"] as? Bool == true, !layout.second else { return }
            withAnimation(YabPanelMotion.panel(open: true)) { layout.second = true }
        }
        // A notice from the panel: its first sentence, the rest under it.
        watch("AlborPanel.say") { bridge, note in
            guard let text = note.userInfo?["text"] as? String, !text.isEmpty else { return }
            let parts = text.split(separator: ". ", maxSplits: 1).map(String.init)
            AlborToastCenter.shared.post(AlborToast(
                key: "ai-panel", windowID: bridge.windowState?.id, leading: .icon(.chat),
                title: parts.count > 1 ? parts[0] + "." : text, detail: parts.count > 1 ? parts[1] : nil,
                wraps: parts.count > 1 && parts[1].count > 55, duration: 6))
        }
        watch("AlborPanel.sync") { bridge, _ in bridge.pushAll() }
        watch("AlborPanel.site") { bridge, note in bridge.siteChanged(note) }
        watch("AlborPanel.provider") { bridge, note in bridge.providerChanged(note) }
        watch("AlborPanel.active") { bridge, note in
            guard let panel = note.userInfo?["panel"] as? Int, let windowState = bridge.windowState else { return }
            let layout = AlborPanelLayout.of(windowState.id)
            if layout.activePanel != panel { layout.activePanel = panel }
        }
        watch("AlborPanel.mic") { bridge, note in bridge.micRequested(note) }
        watch("AlborPanel.voice") { bridge, note in bridge.voiceRequested(note) }
        tokens.append(center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.detach() }
        })
        trackChats()
        trackFront()
        lookAtPlans()
        pushAll()
    }

    private func detach() {
        for token in tokens { NotificationCenter.default.removeObserver(token) }
        tokens = []
        if let window { Self.bridges[ObjectIdentifier(window)] = nil }
    }

    // MARK: Picker entries

    private var isPrivate: Bool { windowState?.isIncognito ?? true }

    private static func yabCli(_ plan: String) -> String { plan == AlborPlan.gemini.cli ? "gemini" : plan }
    static func planID(_ cli: String) -> String { cli == "gemini" ? AlborPlan.gemini.cli : cli }
    /// The plan a Yab picker choice stands for, or nil for Albor AI ("mac"), a website ("site") or anything else.
    static func plan(forCli cli: String) -> AlborPlan? { AlborPlan.of(planID(cli)) }

    /// Albor AI and the three plans, each ready or with Albor's reason.
    private func modelRows() -> [[String: Any]] {
        var rows: [[String: Any]] = []
        let ai = aiService.hasApiKey
        var mac: [String: Any] = ["cli": "mac", "title": "Albor AI", "ready": ai, "models": [[String: Any]]()]
        if !ai { mac["reason"] = "Albor AI isn't set up. Turn it on in Settings \u{203A} AI." }
        rows.append(mac)
        let ready = Set(AlborYourAI.shared.readyPlans.map(\.id))
        for plan in AlborPlan.all {
            var row: [String: Any] = ["cli": Self.yabCli(plan.cli), "title": plan.name, "models": [[String: Any]]()]
            if isPrivate {
                row["ready"] = false
                row["reason"] = "Your AI isn't available in a private window."
            } else if ready.contains(plan.id) {
                row["ready"] = true
            } else {
                row["ready"] = false
                let why = Self.unready(plan)
                row["reason"] = why.row
                row["connect"] = why.connect   // the picker's "Connect" beside the reason
            }
            rows.append(row)
        }
        // The websites of Albor's website mode, for the picker's Websites group (a private window uses its own store).
        for site in AlborWebSite.all {
            rows.append(["cli": "site", "site": site.id, "title": site == .custom ? "Other website\u{2026}" : site.name,
                         "ready": true, "models": [[String: Any]]()])
        }
        return rows
    }

    /// Why a plan can't answer, by its state: the picker row's words, the chat error's, and whether the connect
    /// card goes with the error (it has the steps).
    private static func unready(_ plan: AlborPlan) -> (row: String, error: String, card: Bool, connect: Bool) {
        let off = "\(plan.name) isn't available in Albor yet."
        let said = reason(plan, off: off)
        // Albor has this plan's chat off: connecting can't help, whatever its sign-in says.
        guard plan.ready else { return (said.row, off + " Pick another AI above.", false, false) }
        // Connecting helps a tool that is missing or signed out, not one being looked at or set up.
        let connect = switch AlborYourAI.shared.state(plan) {
        case .notInstalled, .signedOut, .signInFailed, .installFailed: true
        default: false
        }
        return (said.row, said.error, said.card, connect)
    }

    private static func reason(_ plan: AlborPlan, off: String) -> (row: String, error: String, card: Bool) {
        switch AlborYourAI.shared.state(plan) {
        case .ready:
            return (off, off, false)
        case .notInstalled:
            return ("\(plan.tool) isn't on this Mac. Connect it in Settings \u{203A} AI.", "\(plan.tool) isn't on this Mac yet.", true)
        case .signedOut:
            return ("Sign in to \(plan.name) in Settings \u{203A} AI.", "You're signed out of \(plan.name).", true)
        case .signInFailed:
            return ("Sign in to \(plan.name) in Settings \u{203A} AI.", "Signing in to \(plan.name) didn't finish.", true)
        case .installFailed:
            return ("\(plan.tool) couldn't be installed. See Settings \u{203A} AI.", "\(plan.tool) couldn't be installed.", true)
        case .installing, .signingIn:
            return ("Checking \(plan.name)\u{2026}", "\(plan.name) is still being set up.", true)
        case .unknown, .looking:
            return ("Checking \(plan.name)\u{2026}", "Still checking \(plan.name). Try again in a moment.", false)
        }
    }

    private func pushModels() {
        NotificationCenter.default.post(name: Notification.Name("AlborPanel.models"), object: window, userInfo: ["entries": modelRows()])
    }

    /// Asks each plan's tool who is signed in (once), then tells the panel.
    private func lookAtPlans() {
        Task { @MainActor in
            for plan in AlborPlan.all {
                if case .unknown = AlborYourAI.shared.state(plan) { await AlborYourAI.shared.look(plan) }
            }
            pushModels()
        }
    }

    // MARK: The front tab

    /// Says when the window's front tab, its address or its title changes, for the empty chat's suggestions.
    private func trackFront() {
        withObservationTracking {
            guard let id = windowState?.selectedItemID, let tabs = browserManager?.tabs else { return }
            _ = tabs.session(for: id)?.url ?? tabs.item(id)?.url
            _ = tabTitle(id)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.window.map({ Self.of($0) === self }) == true else { return }
                NotificationCenter.default.post(name: Notification.Name("AlborPanel.front"), object: self.window)
                self.trackFront()
            }
        }
    }

    // MARK: Saved chats

    private func trackChats() {
        withObservationTracking { _ = AlborSavedChats.shared.all } onChange: { [weak self] in
            Task { @MainActor in
                self?.scheduleChats()
                self?.trackChats()
            }
        }
    }

    private func scheduleChats() {
        push?.cancel()
        push = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.pushChats()
        }
    }

    func pushAll() {
        pushModels()
        pushChats()
        pushSites()
    }

    /// The website each panel shows (AlborPanelSite keeps it while the panel is closed), so the panel's picker
    /// marks it and knows to leave it.
    private func pushSites() {
        guard let window, let windowState else { return }
        for panel in 0...1 {
            var info: [String: Any] = ["panel": panel]
            if let site = AlborPanelSite.of(windowState.id, panel: panel).site { info["site"] = site.id }
            NotificationCenter.default.post(name: Notification.Name("AlborPanel.siteShown"), object: window, userInfo: info)
        }
    }

    private func pushChats() {
        AlborSavedChats.shared.load()
        let rows = AlborSavedChats.shared.all.map { chat -> [String: Any] in
            var items: [[String: Any]] = []
            if chat.isAlbor {
                for (index, message) in chat.messages.enumerated() {
                    let kind = message.role == "user" ? "user" : message.failed == true ? "error" : "answer"
                    var item: [String: Any] = ["id": "\(chat.id)-\(index)", "kind": kind, "text": message.content,
                                               "at": message.timestamp.timeIntervalSince1970]
                    if let sources = AlborSource.of(message.citations) { item["sources"] = Self.rows(sources) }
                    if let attached = message.attached { item["attached"] = attached }
                    items.append(item)
                }
            } else {
                items = chat.entries.map { entry in
                    var item: [String: Any] = ["id": entry.id, "kind": entry.kind, "text": entry.text]
                    if let at = entry.at { item["at"] = at.timeIntervalSince1970 }
                    if let sources = entry.sources { item["sources"] = Self.rows(sources) }
                    item.merge(Self.artifactRow(kind: entry.kind, path: entry.path, chat: chat.id)) { _, new in new }
                    item.merge(lineButtons(kind: entry.kind, text: entry.text, path: entry.path, memory: entry.memory != nil,
                                           entry: entry.id, chat: chat.id)) { _, new in new }
                    if let attached = entry.attached {
                        item["attached"] = attached
                        item["text"] = AlborClaudeChat.shownWords(entry.text)   // the chips name the files
                    }
                    return item
                }
            }
            var row: [String: Any] = ["id": chat.id, "title": chat.title, "cli": chat.isAlbor ? "mac" : Self.yabCli(chat.plan ?? AlborPlan.claude.id),
                    "pinned": chat.pinned, "archived": chat.isArchived,
                    "created": chat.created.timeIntervalSince1970, "updated": chat.updated.timeIntervalSince1970, "items": items]
            if let web = chat.web { row["web"] = web }
            if let project = chat.project { row["project"] = project }
            if chat.unread == true { row["unread"] = true }
            return row
        }
        NotificationCenter.default.post(name: Notification.Name("AlborPanel.chats"), object: window, userInfo: ["chats": rows])
    }

    /// An answer's web pages, as the panel takes them.
    private static func rows(_ sources: [AlborSource]) -> [[String: String]] {
        sources.map { source in
            var row = ["url": source.url]
            if let title = source.title { row["title"] = title }
            return row
        }
    }

    // MARK: Artifacts

    /// What an artifact line carries besides its title (the text).
    private static func artifactRow(kind: String, path: String?, chat: String) -> [String: Any] {
        guard kind == AlborChatEntry.Kind.artifact.rawValue, let found = AlborArtifacts.reference(path) else { return [:] }
        var row: [String: Any] = ["artifact": found.id, "version": found.version]
        // A document of an online editor (AlborDocuments): the card says which one.
        if AlborDocuments.isDocument(found.id) { row["service"] = AlborDocuments.shared.service(chat: chat, id: found.id) }
        return row
    }

    /// The card's picture (answered at once) or one of its doings.
    private func artifact(_ note: Notification) {
        guard let info = note.userInfo, let action = info["action"] as? String, let chat = info["chat"] as? String,
              let id = info["artifact"] as? String, let version = info["version"] as? Int, !isPrivate else { return }
        #if DEBUG
        if action == "testDocument" { testDocument(info, chat: chat); return }
        #endif
        if AlborDocuments.isDocument(id), let windowState, let browserManager {
            AlborDocuments.shared.perform(info, action: action, chat: chat, id: id, version: version, state: windowState, browserManager: browserManager)
            return
        }
        guard let key = AlborArtifactKey(chat: chat, id: id), !isPrivate, let windowState, let browserManager else { return }
        if action == "picture" {
            (info["reply"] as? @MainActor (URL) -> Void)?(AlborArtifacts.shared.picture(key, version))
            return
        }
        AlborArtifacts.shared.perform(action, key, version: version, window: window, state: windowState, browserManager: browserManager)
    }

    #if DEBUG
    /// yab-doc (AlborHost's debug): a document's card on the shown chat's last turn, with a made-up picture or none.
    private func testDocument(_ info: [AnyHashable: Any], chat id: String) {
        _ = AlborEditors.selfCheck
        let reply = info["reply"] as? @MainActor ([String: Any]) -> Void
        guard let address = (info["address"] as? String).flatMap({ URL(string: $0) }), let document = AlborEditors.document(address) else {
            reply?(["failed": "not a document of an editor"]); return
        }
        var held = AlborClaudeChats.holding(id).first
        if held == nil, let saved = AlborSavedChats.shared.chat(id), !saved.isAlbor, let windowState {
            let spare = AlborClaudeChat(window: windowState.id)
            spare.open(saved)
            held = spare
        }
        guard let chat = held, !chat.working, let made = AlborDocuments.shared.add(document, chat: id) else {
            reply?(["failed": "no saved chat of Your AI to put it on"]); return
        }
        let title = AlborEditors.title(info["title"] as? String ?? "", service: document.service)
        let entry = UUID().uuidString
        chat.put(entry, .artifact, title)
        chat.setPath("\(made.id)/\(made.version)", of: entry)
        if info["picture"] as? Bool == true, let png = AlborDocuments.madeUpPicture() {
            AlborDocuments.shared.keep(png, chat: id, id: made.id, version: made.version)
        }
        var event = Self.artifactRow(kind: AlborChatEntry.Kind.artifact.rawValue, path: "\(made.id)/\(made.version)", chat: id)
        event.merge(["type": "artifact", "id": entry, "text": title]) { _, new in new }
        reply?(event)
    }
    #endif

    // MARK: Buttons on a chat's lines

    /// The buttons one of Your AI's lines has, live or opened again, as a note event takes them. Undo is not here:
    /// what undoes a change is kept only while Albor runs.
    private func lineButtons(kind: String, text: String, path: String?, memory: Bool, entry: String, chat: String) -> [String: Any] {
        func button(_ title: String, _ run: @escaping @MainActor () -> Void) -> [String: Any] { ["title": title, "run": run] }
        let settings = button("Memory settings") { [weak browserManager, weak windowState] in
            guard let browserManager else { return }
            AlborSettingsTab.open(in: browserManager.windowRegistry?.activeWindow ?? windowState,
                                  tabs: browserManager.tabs, page: .ai, pane: .memory)
        }
        switch kind {
        case "file":
            let path = path ?? ""
            guard !path.isEmpty else { return [:] }
            var buttons = [button("Show in Finder") { AlborFileTools.showInFinder(path) }]
            if AlborFileTools.opens(path) { buttons.insert(button("Open") { AlborFileTools.open(path) }, at: 0) }
            // `file`: the panel shows the line as the file's card. Only ever the path Albor recorded for this entry.
            return ["buttons": buttons, "file": path]
        case "picture":
            guard let name = path, let file = AlborPictures.file(chat, name) else { return [:] }
            let saved = AlborPictures.saved(chat, name)
            let first = saved.map { found in
                button("Show in Finder") {
                    // Gone since: the line offers Save again.
                    if FileManager.default.fileExists(atPath: found) { AlborFileTools.showInFinder(found) }
                    else { Self.redraw(picture: entry, name, in: chat) }
                }
            } ?? button("Save") { Self.save(picture: entry, name, in: chat) }
            // `picture`: the panel shows the line as the picture itself. Only ever Albor's own copy.
            return ["buttons": [first, button("Copy") { AlborPictures.copy(chat, name) }], "picture": file.path]
        case "memory" where memory:
            return ["buttons": [button("Forget") { Self.forget(entry, in: chat) }, settings]]
        case "memoryNotice":
            return ["buttons": [settings]]
        case "note" where text.hasPrefix(AlborClaudeChat.forgotten) || text == AlborClaudeChat.notForgotten:
            return ["buttons": [settings]]
        default:
            return [:]
        }
    }

    /// Save under a picture.
    private static func save(picture entry: String, _ name: String, in chat: String) {
        let question = AlborSavedChats.shared.chat(chat)?.entries.first { $0.kind == "user" }?.text ?? ""
        if !AlborPictures.save(chat, name, question: question) {
            AlborToastCenter.shared.post(AlborToast(key: "ai-panel", windowID: nil, leading: .icon(.chat),
                                                    title: "The picture couldn't be saved.", detail: nil, duration: 6))
        }
        redraw(picture: entry, name, in: chat)
    }

    /// The picture's buttons changed: every window showing the line takes them.
    private static func redraw(picture entry: String, _ name: String, in chat: String) {
        for bridge in bridges.values {
            var info: [String: Any] = ["chat": chat, "id": entry, "text": "Picture"]
            info.merge(bridge.lineButtons(kind: "picture", text: "Picture", path: name, memory: false, entry: entry, chat: chat)) { _, new in new }
            NotificationCenter.default.post(name: Notification.Name("AlborPanel.line"), object: bridge.window, userInfo: info)
        }
    }

    /// Forget on a "Remembered:" line, in the chat that holds it live (either panel), else in the saved one, and
    /// the line says what came of it.
    private static func forget(_ entry: String, in id: String) {
        var held = AlborClaudeChats.holding(id).max { $0.entries.count < $1.entries.count }
        // The spare stands for an ordinary window: a window the store doesn't know counts as private, and nothing is saved.
        if held == nil, let saved = AlborSavedChats.shared.chat(id), !saved.isAlbor,
           let window = bridges.values.first(where: { !$0.isPrivate })?.windowState {
            let spare = AlborClaudeChat(window: window.id)
            spare.open(saved)
            held = spare
        }
        guard let held else { return }
        held.forget(entry)   // saves
        guard let now = held.entries.first(where: { $0.id == entry }), now.kind == .note else { return }
        // The window that shows the line takes its new words; its "Memory settings" comes with the chats.
        for bridge in bridges.values {
            var info: [String: Any] = ["chat": id, "id": entry, "text": now.text]
            info.merge(bridge.lineButtons(kind: "note", text: now.text, path: nil, memory: false, entry: entry, chat: id)) { _, new in new }
            NotificationCenter.default.post(name: Notification.Name("AlborPanel.line"), object: bridge.window, userInfo: info)
        }
    }

    /// Rename, pin, archive and delete done in Yab's history.
    private func changed(_ note: Notification) {
        guard let id = note.userInfo?["chat"] as? String, let action = note.userInfo?["action"] as? String else { return }
        let store = AlborSavedChats.shared
        let value = note.userInfo?["value"]
        switch action {
        case "rename": if let title = value as? String { store.rename(id, title) }
        case "shortName": if let name = value as? String { store.shorten(id, name) }
        case "pin": if let on = value as? Bool { store.pin(id, on) }
        case "archive": if let on = value as? Bool { store.archive(id, on) }
        case "delete": store.remove(id)
        case "web": if let on = value as? Bool, !isPrivate { store.setWeb(id, on) }
        case "project": if !isPrivate { store.setProject(id, value as? String) }
        case "unread": if let on = value as? Bool, !isPrivate { store.setUnread(id, on) }
        case "rewind", "branch":
            guard let cut = value as? [String: Any], let turn = cut["turn"] as? Int, let words = cut["words"] as? String else { return }
            cutSaved(id, turn: turn, words: words, branch: cut["branch"] as? String, title: cut["title"] as? String)
        default: break
        }
    }

    /// Rewind and Branch under one of your messages: the chat, or a copy of it named `branch`, cut before that message.
    private func cutSaved(_ id: String, turn: Int, words: String, branch: String?, title: String?) {
        guard let windowState else { return }
        if branch == nil {
            // The live object, when it holds the chat: its next save has the cut.
            if aiService.chatID == id { aiService.rewind(turn: turn, words: words); return }
            for panel in 0...1 {
                let chat = AlborClaudeChats.of(windowState.id, panel: panel)
                if chat.savedID == id { chat.rewind(turn: turn, words: words); return }
            }
        }
        let store = AlborSavedChats.shared
        guard !isPrivate, var saved = store.chat(id) else { return }
        if let branch {
            saved.id = branch
            saved.titleOverride = title
            saved.title = title ?? saved.title
            saved.shortName = nil
            saved.created = Date()
            saved.pinned = false
            saved.archived = nil
            saved.resume = [:]
            saved.resumeAt = [:]
            store.keep(saved)
            AlborArtifacts.shared.branch(from: id, to: branch)
            AlborPictures.branch(from: id, to: branch)
        }
        if saved.isAlbor {
            let ai = AIService(configService: aiService.configService)
            ai.open(saved)
            ai.rewind(turn: turn, words: words)
        } else {
            let chat = AlborClaudeChat(window: windowState.id)
            chat.open(saved)
            chat.rewind(turn: turn, words: words)
        }
    }

    // MARK: The keyboard

    /// The panel is closing with the keyboard in it (`view`): the page gets it back, unless it has since gone elsewhere.
    private func returnKeys(_ note: Notification) {
        guard let panel = note.userInfo?["view"] as? NSView else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window, let windowState = self.windowState, let browserManager = self.browserManager,
                  let session = browserManager.tabs.selectedSession(in: windowState),
                  let web = browserManager.getWebView(for: session.itemID, in: windowState.id), web.window === window else { return }
            if let responder = window.firstResponder as? NSView {
                let view = (responder as? NSTextView).flatMap { $0.isFieldEditor ? $0.delegate as? NSView : nil } ?? responder
                guard view.window == nil || view.isDescendant(of: panel) else { return }
            }
            window.makeFirstResponder(web)
        }
    }

    // MARK: Sending

    private typealias Event = @MainActor ([String: Any]) -> Void

    private func received(_ note: Notification) {
        guard let info = note.userInfo, let id = info["chat"] as? String, let text = info["text"] as? String,
              let cli = info["cli"] as? String, let event = info["event"] as? Event else { return }
        let attachments = info["attachments"] as? [[String: Any]] ?? []
        let panel = info["panel"] as? Int ?? 0
        let attached = (info["labels"] as? [String]).flatMap { $0.isEmpty ? nil : $0 }
        let retry = info["retry"] as? Bool == true
        if isPrivate { event(["type": "private"]) }
        guard runs[id] == nil else { event(["type": "error", "text": "This chat is still answering."]); return }
        let run = Run(cli: cli, panel: panel)
        if let edit = info["edit"] as? [String: Any], let turn = edit["turn"] as? Int, let words = edit["words"] as? String {
            run.edited = (turn, words)
        }
        run.web = info["web"] as? Bool
        run.project = AlborProjectBrief(info["project"])
        if let web = run.web, !isPrivate { AlborSavedChats.shared.setWeb(id, web) }
        runs[id] = run
        let emit: Event = { [weak run] message in
            guard run?.cancelled == false else { return }
            event(message)
        }
        let tabs = info["tabs"] as? [[String: String]] ?? []
        // VoiceOver: Albor AI's answer begins and ends here, once each, also when stopped or failed (Your AI's
        // engine says its own).
        let alborAI = cli == "mac"
        if alborAI { AlborAIAccess.announce("Albor AI is working") }
        Task { @MainActor in
            defer { if alborAI { AlborAIAccess.announce("Albor AI is done") } }
            // Picked tabs are read now, each into a text file that goes like an attached one.
            var attachments = attachments
            var titles: [String: String] = [:]
            var unread: String?
            for tab in tabs {
                guard !run.cancelled, unread == nil else { break }
                guard let itemID = tab["id"].flatMap(UUID.init) else { continue }
                let title = tab["title"] ?? "This tab"
                let result = await self.readTab(itemID, title: title, sending: true)
                guard !run.cancelled else { break }
                switch result {
                case .refused(let why): unread = why
                case .text(let words):
                    // Too long for Albor AI is said by the files' own check.
                    // The AI sees the file's name too, so that keeps the title back when Settings does.
                    let name = AlborTabText.sendsPageInfo ? title : titles.isEmpty ? "Web page" : "Web page \(titles.count + 1)"
                    guard let file = AlborTabText.write(words, title: name) else { unread = "Albor can't read \(title)."; continue }
                    titles[file.path] = name
                    attachments.append(["path": file.path, "name": file.lastPathComponent])
                }
            }
            // For an error that comes before the message reaches an assistant.
            let all = attachments
            let keep: Keep = { [weak self] reason in
                self?.keepFailed(reason, id: id, cli: cli, text: text, attachments: all,
                                 attached: attached, panel: panel, retry: retry, edited: run.edited)
            }
            // Another AI than the one this chat was with: its saved form changes before anything is added to it.
            let moved = run.cancelled ? true : await self.move(id, to: cli)
            if run.cancelled {}
            else if !moved { emit(["type": "error", "text": "Albor AI is still finishing. Try again in a moment."]) }
            else if let unread {
                keep(unread)
                emit(["type": "error", "text": unread])
            }
            else if cli == "mac" { await self.runAlborAI(id, text, all, emit, event, run, titles: titles, attached: attached, retry: retry, keep: keep) }
            else {
                run.model = info["model"] as? String
                run.effort = info["effort"] as? String
                await self.runYourAI(id, cli, text, all, emit, event, run, panel: panel, attached: attached, retry: retry, keep: keep)
            }
            // Stopped and asked again meanwhile: that newer run stays.
            if self.runs[id] === run { self.runs[id] = nil }
        }
    }

    /// The chat goes on with `cli`: from Albor AI's form to a plan's or back (AlborSavedChat.moved). Between two plans
    /// nothing changes here, AlborClaudeChat.use carries the words over. False while Albor AI still holds it.
    private func move(_ id: String, to cli: String) async -> Bool {
        guard !isPrivate, let windowState else { return true }
        // What holds the chat live lets go of it first, or its next save would put the old form back.
        if cli == "mac" {
            for panel in 0...1 {
                let chat = AlborClaudeChats.of(windowState.id, panel: panel)
                if chat.savedID == id { chat.clear() }   // saves it
            }
        } else if aiService.chatID == id {
            for _ in 0..<50 where aiService.isLoading { try? await Task.sleep(for: .milliseconds(100)) }
            guard !aiService.isLoading else { return false }
            aiService.newChat()   // saves it
        }
        guard let saved = AlborSavedChats.shared.chat(id), saved.isAlbor != (cli == "mac") else { return true }
        AlborSavedChats.shared.keep(saved.moved(toPlan: cli == "mac" ? nil : Self.planID(cli)))
        return true
    }

    private func stopped(_ note: Notification) {
        guard let id = note.userInfo?["chat"] as? String, let run = runs[id] else { return }
        run.cancelled = true
        run.work?.cancel()
        runs[id] = nil
        if run.cli != "mac", let windowState {
            let chat = AlborClaudeChats.of(windowState.id, panel: run.panel)
            if chat.savedID == id { chat.stop() }
        }
    }

    // MARK: Tabs

    /// The open tabs of the current space in sidebar order, as the `tabs` tool lists them, less those with no web
    /// page. None in a private window.
    private func tabRows() -> [[String: Any]] {
        guard !isPrivate, let windowState, let tabs = browserManager?.tabs else { return [] }
        var seen = Set<UUID>()
        return tabs.displayOrder(in: windowState).compactMap { id -> [String: Any]? in
            let session = tabs.session(for: id)
            guard seen.insert(id).inserted, let url = session?.url ?? tabs.item(id)?.url,
                  url.scheme == "http" || url.scheme == "https" else { return nil }
            var row: [String: Any] = ["id": id.uuidString, "title": tabTitle(id) ?? url.host ?? url.absoluteString,
                                      "address": url.absoluteString, "front": id == windowState.selectedItemID]
            let icon = (session?.hasFavicon == true ? session?.faviconBitmap : nil)
                ?? FaviconCache.shared.image(forPage: url) ?? FaviconCache.shared.imageFromDiskSync(forPage: url)
            if let icon { row["icon"] = icon }
            return row
        }
    }

    private func tabTitle(_ id: UUID) -> String? {
        guard let tabs = browserManager?.tabs else { return nil }
        let custom = tabs.item(id)?.customTitle
        let title = custom?.isEmpty == false ? custom : tabs.session(for: id)?.title ?? tabs.item(id)?.displayTitle
        return title?.isEmpty == false ? title : nil
    }

    private func readTab(_ id: UUID, title: String, sending: Bool = false) async -> AlborTabText.Read {
        guard let tabs = browserManager?.tabs else { return .refused("Albor can't read \(title).") }
        return await AlborTabText.read(id, title: title, tabs: tabs, isPrivate: isPrivate, sending: sending)
    }

    /// A tab picked in the + menu: why it can't go with the message, or nil.
    private func tabPicked(_ note: Notification) {
        guard let info = note.userInfo, let tab = info["tab"] as? String, let id = UUID(uuidString: tab),
              let title = info["title"] as? String, let cli = info["cli"] as? String,
              let reply = info["reply"] as? @MainActor (String?) -> Void else { return }
        let files = info["files"] as? [URL] ?? []
        let others = info["tabs"] as? [String] ?? []
        Task { @MainActor in
            switch await self.readTab(id, title: title) {
            case .refused(let why): reply(why)
            case .text(let words):
                let size = AppleIntelligenceProvider.estimatedTokens(words)
                let before = others.reduce(0) { $0 + (self.tabSizes[$1] ?? 0) }
                let why = cli == "mac" ? AlborAIFiles.refusal(tab: size, named: title, to: files, tabs: before) : nil
                if why == nil { self.tabSizes[tab] = size }
                reply(why)
            }
        }
    }

    // MARK: Early errors

    private typealias Keep = @MainActor (String) -> Void

    /// Saves a question and the error it got before reaching an assistant. The chat goes into the live object
    /// when that holds it (so its next save has the turn), else into a spare one opened from the store.
    private func keepFailed(_ reason: String, id: String, cli: String, text: String, attachments: [[String: Any]],
                            attached: [String]?, panel: Int, retry: Bool, edited: (turn: Int, words: String)?) {
        guard !isPrivate, let windowState else { return }
        let saved = AlborSavedChats.shared.chat(id)
        if cli == "mac" {
            var ai = aiService
            if ai.chatID != id {
                ai = AIService(configService: aiService.configService)
                if let saved, saved.isAlbor { ai.open(saved) } else { ai.newChat(id: id) }
            }
            if retry { ai.dropFailedTurn(text) }
            if let edited { ai.cutBack(turn: edited.turn, words: edited.words) }
            ai.keepFailed(text, attached: attached, reason: reason)
        } else {
            var chat = AlborClaudeChats.of(windowState.id, panel: panel)
            if chat.savedID != id {
                chat = AlborClaudeChat(window: windowState.id)
                if let saved, !saved.isAlbor { chat.open(saved) } else { chat.begin(id: id) }
            }
            if retry { chat.dropFailedTurn(text) }
            if let edited { chat.cutBack(turn: edited.turn, words: edited.words) }
            chat.keepFailed(text, files: Self.files(attachments), attached: attached, reason: reason, newPlan: Self.planID(cli))
        }
    }

    // MARK: Albor AI (on this Mac)

    /// `late` still reaches the chat after Stop, for the Undo of what was already done.
    private func runAlborAI(_ id: String, _ text: String, _ attachments: [[String: Any]], _ event: @escaping Event,
                            _ late: @escaping Event, _ run: Run,
                            titles: [String: String], attached: [String]?, retry: Bool, keep: Keep) async {
        guard let windowState else { return }
        guard aiService.hasApiKey else {
            let reason = "Albor AI isn't set up. Turn it on in Settings \u{203A} AI."
            keep(reason)
            event(["type": "error", "text": reason]); return
        }
        // Attached files are read first: one that can't be taken ends the turn, and nothing goes to the model.
        var files: [AlborAIFiles.File] = []
        let urls = attachments.compactMap { ($0["path"] as? String).map { URL(fileURLWithPath: $0) } }
        if !urls.isEmpty {
            switch isPrivate ? .refused(AlborAIFiles.privateWindow) : AlborAIFiles.read(urls, names: titles) {
            case .files(let read): files = read
            case .refused(let reason):
                keep(reason)
                event(["type": "error", "text": reason]); return
            }
        }
        // One conversation per window: the other panel's turn finishes first, then this one starts.
        // A turn just stopped takes a moment to end; only a real wait is worth a line.
        for _ in 0..<10 where aiService.isLoading || alborAIBusy { try? await Task.sleep(for: .milliseconds(100)) }
        guard !run.cancelled else { return }
        if aiService.isLoading || alborAIBusy {
            event(["type": "step", "id": "wait", "text": "Waiting for Albor AI in the other panel"])
            var waited = 0
            while (aiService.isLoading || alborAIBusy), !run.cancelled, waited < 3_000 {
                try? await Task.sleep(for: .milliseconds(100))
                waited += 1
            }
            guard !run.cancelled else { return }
            guard !aiService.isLoading, !alborAIBusy else {
                let reason = "Albor AI is still answering another chat. Try again in a moment."
                keep(reason)
                event(["type": "error", "text": reason]); return
            }
        }
        alborAIBusy = true
        defer { alborAIBusy = false }
        if aiService.chatID != id {
            if let saved = AlborSavedChats.shared.chat(id), saved.isAlbor { _ = aiService.open(saved) }
            else { aiService.newChat(id: id) }
        }
        // Try Again: the failed turn goes before the same words are sent again.
        if retry { aiService.dropFailedTurn(text) }
        if let edited = run.edited { aiService.cutBack(turn: edited.turn, words: edited.words) }
        let before = aiService.messages.count
        let answerID = UUID().uuidString
        var finished = false
        run.work = Task { @MainActor in
            aiService.webSearch = run.web
            aiService.project = run.project
            defer { aiService.webSearch = nil; aiService.project = nil }
            await aiService.sendMessage(text, windowState: windowState, attached: attached, files: files)
            finished = true
        }
        var lastStream = "", lastTool: String?
        while !finished, !run.cancelled {
            try? await Task.sleep(for: .milliseconds(100))
            if !aiService.streamingText.isEmpty, aiService.streamingText != lastStream {
                lastStream = aiService.streamingText
                event(["type": "text", "id": answerID, "text": lastStream])
            }
            if let tool = aiService.currentToolName {
                let words = aiService.currentStepWords ?? "Using \(tool)"
                if words != lastTool {
                    lastTool = words
                    event(["type": "step", "id": "tool-" + words + "-" + String(aiService.messages.count), "text": words])
                }
            }
        }
        func offerTabUndo(_ undoID: UUID?) {
            guard let undoID, let browserManager, browserManager.tabOrganizerManager?.undoID == undoID else { return }
            let action: @MainActor () -> Void = { [weak browserManager] in
                guard let browserManager, let organizer = browserManager.tabOrganizerManager, organizer.undoID == undoID else { return }
                organizer.undoLastOrganization(using: browserManager.tabs)
                late(["type": "note", "id": answerID + "-undo", "text": "Tab changes undone"])
            }
            late(["type": "note", "id": answerID + "-undo", "text": "Reorganized your tabs", "action": action, "actionTitle": "Undo tab changes"])
        }
        /// One line with Undo for each change to the notes.
        func offerNoteUndos() {
            for undoID in aiService.noteUndoIDs {
                guard let words = AlborNoteTools.undoWords(undoID) else { continue }
                let id = answerID + "-note-" + undoID
                let action: @MainActor () -> Void = { late(["type": "note", "id": id, "text": AlborNoteTools.undo(undoID)]) }
                late(["type": "note", "id": id, "text": words, "action": action, "actionTitle": "Undo"])
            }
        }
        if run.cancelled {
            // Stopped: a tool under way still ends, and what it did to the tabs can be undone.
            for _ in 0..<50 where !finished { try? await Task.sleep(for: .milliseconds(100)) }
            offerTabUndo(aiService.browserToolExecutor?.lastTabUndoID)
            offerNoteUndos()
            return
        }
        // What the turn made: the reply, with the cards it carries.
        guard aiService.messages.count > before + 1, let reply = aiService.messages.last, reply.role == .assistant else {
            event(["type": "done"]); return
        }
        if reply.failed {
            offerTabUndo(reply.tabUndoID)
            offerNoteUndos()
            event(["type": "error", "text": reply.content]); return
        }
        var answer: [String: Any] = ["type": "text", "id": answerID, "text": reply.content]
        if let sources = AlborSource.of(reply.citations) { answer["sources"] = Self.rows(sources) }
        event(answer)
        offerTabUndo(reply.tabUndoID)
        offerNoteUndos()
        for settingID in reply.settingIDs {
            guard let entry = AlborSettingsIndex.entry(settingID) else { continue }
            event(["type": "card", "id": answerID + "-set-" + settingID, "view": chatCard(.setting(settingID)),
                   "label": "Setting: \(entry.title) (\(entry.section.name))"])
        }
        for tab in reply.foundTabs {
            let action: @MainActor () -> Void = { [weak self] in self?.go(to: tab) }
            event(["type": "note", "id": answerID + "-tab-" + tab.id.uuidString, "text": "Tab: \(tab.title)", "action": action, "actionTitle": "Go to Tab"])
        }
        event(["type": "done"])
    }

    /// A live card for the panel's chat (AlborChatCard), with what its views read from this window.
    private func chatCard(_ kind: AlborChatCard.Kind, top: CGFloat = 0) -> AnyView {
        AnyView(AlborChatCard(kind: kind, top: top, windowState: windowState, tabs: browserManager?.tabs,
                              settings: browserManager?.nookSettings))
    }

    /// A found tab: select it, or open it from history.
    private func go(to tab: AlborFoundTab) {
        guard let windowState, let browserManager else { return }
        if let itemID = tab.itemID, let space = tab.spaceID, space == windowState.spaceID {
            browserManager.tabs.select(itemID, in: windowState)
        } else if let url = tab.url {
            _ = browserManager.tabs.open(url: url, in: windowState, placement: .newTab)
        }
    }

    // MARK: Your AI (Claude, ChatGPT, Gemini)

    private func runYourAI(_ id: String, _ cli: String, _ text: String, _ attachments: [[String: Any]],
                           _ event: @escaping Event, _ late: @escaping Event, _ run: Run, panel: Int, attached: [String]?, retry: Bool, keep: Keep) async {
        guard let windowState else { return }
        let planID = Self.planID(cli)
        guard !windowState.isIncognito else {
            event(["type": "error", "text": "Your AI isn't available in a private window. Albor AI is."]); return
        }
        guard let plan = AlborPlan.of(planID), AlborYourAI.shared.readyPlans.contains(plan) else {
            let why = AlborPlan.of(planID).map(Self.unready)
            let reason = why?.error ?? "That plan isn't ready. Connect it in Settings \u{203A} AI."
            var message: [String: Any] = ["type": "error", "text": reason]
            if let plan = AlborPlan.of(planID), why?.card == true {
                // 14 pt under the orb's row, where the panel puts it.
                message["view"] = chatCard(.connect(plan), top: 14)
                message["label"] = "Connect \(plan.name)"
            }
            keep(reason)
            event(message); return
        }
        let chat = AlborClaudeChats.of(windowState.id, panel: panel)
        if chat.working, chat.savedID != id {
            let reason = "Your AI is answering another chat in this panel. Wait or stop it first."
            keep(reason)
            event(["type": "error", "text": reason]); return
        }
        if chat.savedID != id {
            if let saved = AlborSavedChats.shared.chat(id), !saved.isAlbor { chat.open(saved) } else { chat.begin(id: id) }
        }
        // Try Again: the failed turn goes before the same words are sent again (and before a plan switch carries
        // the conversation over).
        if retry { chat.dropFailedTurn(text) }
        if let edited = run.edited { chat.cutBack(turn: edited.turn, words: edited.words) }
        chat.use(plan.id)
        chat.pick(model: run.model, effort: run.effort)
        chat.web = run.web ?? true
        chat.project = run.project

        // Files the person attached: the same refusals as before (private places, keys, folders).
        let urls = Self.files(attachments)
        if !urls.isEmpty { chat.attach(urls) }

        let baseline = Set(chat.entries.map { $0.id })
        var seen: [String: String] = [:]
        var approval: UUID?
        var errors: [String] = []

        func emit(_ entry: AlborChatEntry) {
            let signature = entry.kind.rawValue + "|" + entry.text + "|\(entry.sources?.count ?? 0)"
            guard seen[entry.id] != signature else { return }
            seen[entry.id] = signature
            switch entry.kind {
            case .user: break
            case .answer:
                var message: [String: Any] = ["type": "text", "id": entry.id, "text": entry.text]
                if let sources = entry.sources { message["sources"] = Self.rows(sources) }
                event(message)
            case .step:
                if entry.text != "Remembering" { event(["type": "step", "id": entry.id, "text": entry.text]) }
            case .error: errors.append(entry.text)
            case .note, .memoryNotice, .memory:
                var message: [String: Any] = ["type": "note", "id": entry.id, "text": entry.text]
                message.merge(lineButtons(kind: entry.kind.rawValue, text: entry.text, path: nil, memory: entry.memory != nil,
                                          entry: entry.id, chat: id)) { _, new in new }
                late(message)
            case .undo:
                var message: [String: Any] = ["type": "note", "id": entry.id, "text": entry.text]
                if chat.canUndo(entry.id) {
                    message["action"] = { @MainActor () -> Void in
                        chat.undo(entry.id)
                        if let now = chat.entries.first(where: { $0.id == entry.id }) { emit(now) }
                    } as @MainActor () -> Void
                    message["actionTitle"] = "Undo"
                }
                late(message)
            case .artifact:
                var message: [String: Any] = ["type": "artifact", "id": entry.id, "text": entry.text]
                message.merge(Self.artifactRow(kind: entry.kind.rawValue, path: entry.path, chat: id)) { _, new in new }
                event(message)
            case .file, .picture:
                var message: [String: Any] = ["type": "note", "id": entry.id, "text": entry.text]
                message.merge(lineButtons(kind: entry.kind.rawValue, text: entry.text, path: entry.path, memory: false,
                                          entry: entry.id, chat: id)) { _, new in new }
                event(message)
            }
        }

        func pump() {
            for entry in chat.entries where !baseline.contains(entry.id) { emit(entry) }
            if let waiting = chat.approval {
                if waiting.id != approval {
                    approval = waiting.id
                    let answer: @MainActor (Bool) -> Void = { allow in
                        if chat.approval?.id == waiting.id { chat.answer(allow) }
                    }
                    let detail = (waiting.site.isEmpty ? [] : ["On \(waiting.site)"]) + waiting.lines
                        + (waiting.text.isEmpty ? [] : [waiting.text])
                    var asked: [String: Any] = ["type": "approval", "words": waiting.action, "detail": detail, "answer": answer]
                    if let choice = waiting.choice {
                        asked["always"] = choice.canAlways
                        asked["remember"] = { @MainActor (always: Bool) -> Void in
                            if chat.approval?.id == waiting.id { chat.answer(always ? .always : .never) }
                        } as @MainActor (Bool) -> Void
                    }
                    event(asked)
                }
            } else if approval != nil {
                approval = nil
                event(["type": "approvalEnd"])
            }
        }

        var sendReturned = false, started = false
        Task { @MainActor in
            await chat.send(text, attached: attached)
            sendReturned = true
        }
        while !run.cancelled {
            try? await Task.sleep(for: .milliseconds(100))
            pump()
            if chat.working { started = true }
            if !chat.working, chat.approval == nil, started || sendReturned { break }
        }
        guard !run.cancelled else {
            // Stopped: what it had already done can still be undone, and the documents it typed in have their cards.
            for entry in chat.entries where (entry.kind == .undo || entry.kind == .artifact) && !baseline.contains(entry.id) { emit(entry) }
            return
        }
        pump()
        if chat.limitHit { event(["type": "limit", "text": errors.last ?? "Your plan has reached its limit."]) }
        else if let last = errors.last { event(["type": "error", "text": last]) }
        else { event(["type": "done"]) }
    }

    /// The files that came with a message; a picture's bytes are written out to a file of their own.
    private static func files(_ attachments: [[String: Any]]) -> [URL] {
        var urls: [URL] = []
        for item in attachments {
            if let data = item["png"] as? Data {
                let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("albor-yab", isDirectory: true)
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let name = (item["name"] as? String).map { ($0 as NSString).deletingPathExtension } ?? "Screenshot"
                let file = folder.appendingPathComponent(name + "-" + String(UUID().uuidString.prefix(6)) + ".png")
                if (try? data.write(to: file)) != nil { urls.append(file); continue }
            }
            if let path = item["path"] as? String { urls.append(URL(fileURLWithPath: path)) }
        }
        return urls
    }

    // MARK: Websites, provider, mic

    /// A website picked in a panel's picker (shown in place of the chat), or none: back to the chat.
    private func siteChanged(_ note: Notification) {
        guard let panel = note.userInfo?["panel"] as? Int, let windowState else { return }
        let site = (note.userInfo?["site"] as? String).flatMap(AlborWebSite.of)
        AlborPanelSite.of(windowState.id, panel: panel).site = site
    }

    /// What a panel's picker says now (the shown chat's plan, the next chat's, "site"), for the selection commands.
    private func providerChanged(_ note: Notification) {
        guard let panel = note.userInfo?["panel"] as? Int, let cli = note.userInfo?["cli"] as? String, let windowState else { return }
        AlborPanelLayout.of(windowState.id).providers[panel] = cli
    }

    /// Yab's composer asks for Ramble's button, to stand just left of Send: Albor's own AlborMicButton in Yab's
    /// quiet round look, reporting its size so the slot is as wide as it is (nothing while Ramble is off).
    private func micRequested(_ note: Notification) {
        guard let info = note.userInfo, let panel = info["panel"] as? Int,
              let insert = info["insert"] as? @MainActor (String) -> Void,
              let resize = info["resize"] as? @MainActor (CGSize) -> Void,
              let reply = info["reply"] as? @MainActor (NSView?) -> Void else { return }
        inserts[panel] = insert
        let root = AlborMicButton(surface: .ask, color: .secondary, insert: { words in MainActor.assumeIsolated { insert(words) } }, yab: true, voiceBelow: true, panel: panel)
            .fixedSize()
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { size in resize(size) }
            .rambleSurface(.ask)
            .environment(windowState) // Ramble shows only in the window being talked to.
        let view = NSHostingView(rootView: root)
        view.safeAreaRegions = []
        reply(view)
        resize(view.fittingSize)
    }

    /// And for the voice strip under its words, full width as under the search fields.
    private func voiceRequested(_ note: Notification) {
        guard let info = note.userInfo, let panel = info["panel"] as? Int,
              let resize = info["resize"] as? @MainActor (CGSize) -> Void,
              let hear = info["hear"] as? @MainActor (String) -> Void,
              let reply = info["reply"] as? @MainActor (NSView?) -> Void else { return }
        let view = NSHostingView(rootView: AlborPanelVoice(panel: panel, resize: resize, hear: hear).environment(windowState))
        view.safeAreaRegions = []
        view.sizingOptions = [] // The slot sizes it.
        reply(view)
    }

    /// The panel in use in a window, for the hold-to-talk key when two are open.
    static func panelInUse(in window: NSWindow?) -> Int {
        guard let windowState = of(window)?.windowState else { return 0 }
        let layout = AlborPanelLayout.of(windowState.id)
        return layout.activePanel ?? layout.panels.first ?? 0
    }

    // MARK: Debug (yab-* and yab2-* commands in WindowView)

    /// Runs a debug command through the panel's own paths and writes what it says to $ALBOR_SNAPSHOT_DIR/yab.txt
    /// (the dump) or yab-cmd.txt; for the second panel yab2.txt and yab2-cmd.txt.
    static func debug(window: NSWindow?, command: String, arg: String, panel: Int = 0) {
        guard let window else { return }
        let suffix = panel == 0 ? "" : String(panel + 1)
        let reply: @MainActor (String) -> Void = { text in
            let directory = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] ?? NSTemporaryDirectory()
            try? text.write(toFile: directory + "/yab\(suffix)" + (command == "dump" ? ".txt" : "-cmd.txt"), atomically: true, encoding: .utf8)
        }
        if command == "mic" {
            guard let bridge = of(window) else { reply("no bridge"); return }
            bridge.pressMic(panel: panel, reply: reply)
            return
        }
        NotificationCenter.default.post(name: Notification.Name("AlborPanel.debug"), object: window,
                                        userInfo: ["panel": panel, "command": command, "arg": arg, "reply": reply])
    }

    /// The mic pressed as a click on it would: Ramble's toggle with the panel's own insert. Reports whether it
    /// started or why not, then puts it away again (no speech is needed or kept).
    private func pressMic(panel: Int, reply: @escaping @MainActor (String) -> Void) {
        guard let insert = inserts[panel] else { reply("no mic slot in panel \(panel) (the AI panel hasn’t requested it)"); return }
        guard AlborRamble.enabled else { reply("Ramble is off (Settings), so the mic button is hidden"); return }
        let ramble = AlborRamble.shared
        guard ramble.phase == .idle else { reply("Ramble is busy (\(ramble.phase))"); return }
        ramble.toggle(surface: .ask, panel: panel, insert: { words in MainActor.assumeIsolated { insert(words) } })
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1_000))
            let phase = ramble.phase
            let note = ramble.note
            ramble.cancel()
            switch phase {
            case .listening: reply("started: listening (cancelled by the test)")
            case .preparing: reply("started: preparing, probably waiting on a permission (cancelled by the test)")
            default: reply("did not start" + (note.map { ": " + $0 } ?? ""))
            }
        }
    }
}
