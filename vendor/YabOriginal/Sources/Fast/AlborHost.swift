// Licensed under the Apache License, Version 2.0 (the Yab notice in this package applies).
//
//  AlborHost.swift
//  Albor host bridge (21 Dec 2026): when this panel runs inside Albor, Albor's own assistants answer
//  the messages typed in Yab's composer. Yab's runners stay off. Yab and Albor are two Swift modules
//  in one process that cannot import each other, so they talk through NotificationCenter with plain
//  string names, the NSWindow as `object`, and userInfo dictionaries that may hold closures.
//
//  A window can hold two panels (0 and 1), each its own Yab `Browser`: every notification that belongs to
//  one panel carries `panel: Int`, and each side handles only its own.
//
//  Yab to Albor:  "AlborPanel.send"          panel, chat, text, cli, model?, attachments, labels, event (closure)
//                 "AlborPanel.stop"          panel, chat
//                 "AlborPanel.chatChanged"   chat, action (rename|shortName|pin|archive|project|delete), value
//                 "AlborPanel.attach"        panel, files (the field's, the new one last), reply (closure taking a String?)
//                 "AlborPanel.modelsRequest" reply (closure taking [[String: Any]])
//                 "AlborPanel.tabs"          reply (closure taking [[String: Any]]: the current space's tabs, for the + menu)
//                 "AlborPanel.pickTab"       panel, tab, title, cli, files, tabs (picked), reply (closure taking a String?)
//                 "AlborPanel.icon"          host, reply (closure taking an NSImage?)
//                 "AlborPanel.open"          panel, url (a source under an answer, into a new tab)
//                 "AlborPanel.artifact"      panel, chat, artifact (its id), version, action (picture|open|reveal|save),
//                                            reply (picture only: closure taking a URL, answered at once). A document of
//                                            an online editor (id "doc-…") has picture|favicon|open|copy, favicon's reply
//                                            taking an NSImage?. DEBUG: action testDocument with address, title, picture
//                                            (Bool), reply (closure taking the artifact event, or {failed})
//                 "AlborPanel.web"           panel, reply (closure taking a Bool?: Albor AI's web search setting, nil when
//                                            it can't search). A send carries `web` (Bool) once the chat's switch is set;
//                                            .chatChanged's action "web" sets it between messages
//                 "AlborPanel.sync"          (a panel came into a window: send chats and models)
//                 "AlborPanel.site"          panel, site (a website id, or absent: back to the chat)
//                 "AlborPanel.provider"      panel, cli, site? (what the panel's picker says now)
//                 "AlborPanel.active"        panel (the person used this panel)
//                 "AlborPanel.mic"           panel, insert (closure), resize (closure), reply (closure taking an NSView?)
//                 "AlborPanel.voice"         as .mic: the voice strip under the words, its height 0 while Ramble is quiet; and
//                                            hear (closure taking a String): the words as they are heard, "" when done
//  Albor to Yab:  "AlborPanel.models"        entries: [[cli, title, ready, reason?, models]]; a row with cli "site"
//                                            is a website for the picker's Websites group (site, title)
//                 "AlborPanel.chats"         chats: [[id, title, cli, pinned, archived, created, updated, items]]; an item may carry
//                                            `buttons`, `file` and `picture`, as a note event does; an answer may carry `sources`;
//                                            a chat carries `web` when its switch was set
//                 "AlborPanel.line"          chat, id, text, buttons?: one line of a chat says something else now (Forget)
//                 "AlborPanel.debug"         panel, command, arg, reply (closure taking String)
//                 "AlborPanel.ask"           panel, cli, text, reply (closure taking a Bool: whether the panel took it)
//                 "AlborPanel.draft"         panel, text, reply (as above): words for the field, unsent
//                 "AlborPanel.openPicker"    panel (the picker, from Albor's website header)
//                 "AlborPanel.siteShown"     panel, site? (the website Albor shows there, kept while the panel was closed)
//                 "AlborPanel.stills"        (an artifact's picture was written; its cards look again)
//                 "AlborPanel.front"         (the window's front tab, its address or its title changed)
//
//  Events Albor passes to `event` (all main actor):
//    text{id,text,sources?: [{url,title?}]}  step{id,text}  note{id?,text,action?,actionTitle?,buttons?: [{title,run}],file?,picture?,failed?}
//    approval{words,detail,answer}  approvalEnd{}  done{}  error{text,view?,label?}  limit{text}
//    card{id,view,label}  (view: AnyView, a live card in the turn; on an error, one that stands under it)
//    artifact{id,text (the title),artifact,version}: a page the AI showed (AlborArtifactCard). A saved chat's
//    item of kind "artifact" carries the same text, artifact and version. A document Albor's AI typed in is one too,
//    with id "doc-…" and `service` ("Google Docs") besides.
//
//  A note with `file` (the path Albor recorded for a file it saved) is shown as that file's card
//  (ChatFileCard) with the note's buttons under it, not as its words. "Open" also stands in the card's menu.
//  A note with `picture` (Albor's own copy of a picture the AI made) is shown as that picture (AlborPictureView),
//  its buttons under it and in its menu.

import AppKit
import Foundation
import SwiftUI

/// One of Albor's open tabs, as the + menu lists it and a message carries it. Albor reads its page at sending.
struct AlborHostTab: Equatable {
    let id: UUID
    let title: String
    let address: String
    var icon: NSImage? = nil
    var front = false
    var host: String { (URL(string: address)?.host() ?? address).replacingOccurrences(of: "www.", with: "") }
    static func == (a: AlborHostTab, b: AlborHostTab) -> Bool { a.id == b.id }
}

@MainActor
enum AlborHost {
    /// True once Albor has mounted the panel in a window.
    nonisolated(unsafe) static var isOn = false
    /// Whether the panel is dark now, as its window's space makes it (set by the mount).
    static var isDark = true

    // MARK: one mounted panel

    /// What one panel keeps for itself (it is one `Browser`): the model its next new chat uses, the website
    /// shown in place of the chat, and when its shown chat last changed.
    /// Whether this panel sits flush in Albor's window, with no box of its own (Albor's "Edge to edge").
    final class Edges: ObservableObject {
        @Published var flush = false
        /// The colour the panel stands on in Albor, for what needs ground of its own over it.
        @Published var ground: NSColor?
    }

    final class Mount {
        let edges = Edges()
        weak var browser: Browser?
        let panel: Int
        var lastPick: ModelChoice?
        var site: String?
        var since = Date()
        var shownID: String?
        /// The web search switch of the chat not begun yet.
        var webNext: Bool?
        /// The tab the last suggestion put with the message: the next suggestion's takes its place.
        var ideaTab: AlborHostTab?
        weak var mic: NSView?
        var micWidth: CGFloat = 0
        /// Browser.chatFocus as the composer last answered it.
        var focusSeen = 0
        init(browser: Browser, panel: Int) { self.browser = browser; self.panel = panel }
    }
    private static var mounts: [Mount] = []
    /// The last pick of each panel index, so a panel put away and brought back starts on it.
    private static var remembered: [Int: ModelChoice] = [:]
    private static var started = false

    /// A box in a form on the shared card. See-through, so it takes the space's colour: Palette.wash's fixed grey
    /// stood out cold on a tinted card. On a plain space it comes out as that grey.
    static let well = Color(nsColor: NSColor(name: nil) { look in
        NSColor(white: 0, alpha: look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 0.22 : 0.05)
    })

    /// What a screen over the column stands on: the card's colour in Albor, else Yab's own ground.
    static func ground(of browser: Browser) -> Color { mount(of: browser)?.edges.ground.map { Color(nsColor: $0) } ?? Palette.ground }

    static func register(_ browser: Browser, panel: Int = 0) {
        Glyphs.add(AlborOrbMark.glyph, AlborOrbMark.image)
        mounts.removeAll { $0.browser == nil }
        if !mounts.contains(where: { $0.browser === browser }) {
            let mount = Mount(browser: browser, panel: panel)
            mount.lastPick = remembered[panel]
            mounts.append(mount)
            if let id = besides, panel != besidesFrom {
                besides = nil
                // Once its column is up: the saved chat it was opened for.
                DispatchQueue.main.async { showBeside(id, in: browser) }
            }
        }
        start()
    }

    static func mount(of browser: Browser) -> Mount? { mounts.first { $0.browser === browser } }

    /// Whether a composer just built takes the keyboard. With "start typing when it opens" off, only if something
    /// asked for it (New Chat bumps chatFocus) since it was last answered; opening the panel asks for nothing.
    static func takesKeys(_ browser: Browser) -> Bool {
        guard isOn, let mount = mount(of: browser) else { return true }
        let asked = browser.chatFocus != mount.focusSeen
        mount.focusSeen = browser.chatFocus
        return asked || AlborChatType.focusOnOpen
    }

    static func sawFocus(_ browser: Browser) { mount(of: browser)?.focusSeen = browser.chatFocus }

    /// The panel is closing: if the keyboard is in it, Albor gives it back to the page.
    static func returnKeys(_ browser: Browser) {
        guard isOn, let column = browser.chatColumnView, let responder = column.window?.firstResponder as? NSView else { return }
        let view = (responder as? NSTextView).flatMap { $0.isFieldEditor ? $0.delegate as? NSView : nil } ?? responder
        guard view.isDescendant(of: column) else { return }
        tell(browser, "AlborPanel.returnKeys", ["view": column])
    }
    static func panel(of browser: Browser) -> Int { mount(of: browser)?.panel ?? 0 }

    /// The model a new chat of this panel goes to when none was picked (Albor AI).
    static func lastPick(_ browser: Browser) -> ModelChoice? { mount(of: browser)?.lastPick }
    static func defaultChoice(for browser: Browser) -> ModelChoice {
        lastPick(browser) ?? ModelChoice(cli: "mac", model: nil, effort: nil)
    }

    /// A model picked in this panel's picker: kept for this panel, and a website shown gives way to the chat.
    static func picked(_ choice: ModelChoice, in browser: Browser) {
        guard let mount = mount(of: browser) else { return }
        mount.lastPick = choice
        remembered[mount.panel] = choice
        // The head's model line reads the pick through `chatChoice`, which SwiftUI doesn't watch here;
        // it does watch ModelDefaults, so a nudge there redraws the line with the new pick.
        ModelDefaults.shared.objectWillChange.send()
        browser.chatNext = nil
        leaveSite(browser)
        announce(browser)
        tell(browser, "AlborPanel.active", [:])
    }

    // MARK: windows

    static func browser(in window: NSWindow?, panel: Int = 0) -> Browser? {
        mounts.first { $0.panel == panel && $0.browser?.chatColumnView?.window === window }?.browser
    }

    /// The window a question of the panel's stands in: the one asked from, if it has a panel, else the first that has.
    static func questionWindow(_ window: NSWindow?) -> NSWindow? {
        mounts.contains { $0.browser?.chatColumnView?.window === window && window != nil } ? window : primaryWindow
    }

    /// Whether this panel draws its window's questions: the first there, so two panels don't draw one twice.
    static func drawsQuestions(_ browser: Browser) -> Bool {
        guard let window = browser.chatColumnView?.window else { return false }
        return mounts.first { $0.browser?.chatColumnView?.window === window }?.browser === browser
    }

    /// The browser showing this chat, or any one.
    private static func browser(forChat id: String) -> Browser? {
        if let browser = hosted[id]?.browser { return browser }
        let all = mounts.compactMap(\.browser)
        return all.first { $0.chatPinned == id } ?? all.first
    }

    private static var primaryWindow: NSWindow? { mounts.compactMap(\.browser).compactMap { $0.chatColumnView?.window }.first }

    /// A panel arrived in a window: ask Albor for the chats and the models.
    static func sync(_ window: NSWindow) {
        NotificationCenter.default.post(name: Notification.Name("AlborPanel.sync"), object: window)
    }

    /// A notification from this panel to Albor: its window as `object`, its index in `panel`.
    static func tell(_ browser: Browser, _ name: String, _ info: [String: Any]) {
        guard let window = browser.chatColumnView?.window else { return }
        var info = info
        info["panel"] = panel(of: browser)
        NotificationCenter.default.post(name: Notification.Name(name), object: window, userInfo: info)
    }

    /// What this panel's picker says now, for Albor's selection commands: the shown chat's plan, else the next
    /// chat's, or "site" while a website is shown.
    static func announce(_ browser: Browser) {
        guard let mount = mount(of: browser) else { return }
        var info: [String: Any] = ["cli": provider(browser)]
        if let site = mount.site { info["site"] = site }
        tell(browser, "AlborPanel.provider", info)
    }

    static func provider(_ browser: Browser) -> String {
        if mount(of: browser)?.site != nil { return "site" }
        if let id = browser.chatID,
           let cli = Agents.shared.session(id)?.cli ?? Chats.shared.chat(id)?.cli { return cli }
        return browser.chatChoice.cli ?? "mac"
    }

    // MARK: another AI in the middle of a chat

    /// The chat goes on with another AI from its next message, which carries what was said so far (AlborYabBridge.move).
    /// An Albor AI chat never left this Mac: asked once per chat before one does. `then` runs once it has changed.
    static func change(_ chat: Chat, to choice: ModelChoice, in browser: Browser, then: (() -> Void)? = nil) {
        guard let cli = choice.cli, away(cli) == nil else { return }
        let id = chat.id
        guard Agents.shared.session(id)?.state.live != true else {
            return say("Albor is still answering. Press Stop first.", in: browser)
        }
        let now = Agents.shared.session(id)?.cli ?? chat.cli
        if now == "mac", cli != "mac", chat.items.contains(where: { $0.kind == .asked }), !left.contains(id) {
            let name = AgentModels.agentName(cli)
            guard asking.insert(id).inserted else { return }   // asked already
            Task { @MainActor in
                defer { asking.remove(id) }
                guard await Questions.shared.ask(Question(
                    title: "Send this chat to \(name)?",
                    detail: "It has stayed on your Mac until now. \(name) gets the chat so far, and the files in it, with your next message.",
                    glyph: "arrow.up.forward", yes: "Continue")) else { return }
                left = Array((left + [id]).suffix(500))
                change(chat, to: choice, in: browser, then: then)
            }
            return
        }
        let session = Agents.shared.session(id) ?? makeSession(id: id, cli: now, model: chat.model, from: chat)
        session.cli = cli
        session.name = AgentModels.agentName(cli)
        session.model = choice.model
        session.effort = choice.effort
        Agents.shared.objectWillChange.send()
        Chats.shared.keep(Agents.shared.chat(of: session))
        announce(browser)
        then?()
    }

    private static var asking: Set<String> = []

    /// The Albor AI chats the person has let another AI read.
    private static var left: [String] {
        get { UserDefaults.standard.stringArray(forKey: "albor.ai.chatsSentOut") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "albor.ai.chatsSentOut") }
    }

    /// Who can go on with a chat whose plan ran out: the next plan that is ready, else Albor AI.
    static func next(after cli: String) -> String? {
        let ready = entries.filter { $0.ready && $0.cli != cli }.map(\.cli)
        return ready.first { $0 != "mac" } ?? ready.first
    }

    /// The line Albor's plans end on when they run out (AlborYourAI.ranOut), also in a chat opened again later.
    static func ranOut(_ error: String) -> Bool { error.contains(" plan has reached its limit") }

    // MARK: websites

    struct Site: Equatable {
        let id: String
        let title: String
    }
    /// Albor's website-mode sites, listed in the picker's Websites group.
    static var sites: [Site] = []

    /// The sites as picker rows: a model of the "site" plan, the id in `model`.
    static var siteModels: [AgentModel] {
        sites.map { AgentModel(cli: "site", model: $0.id, name: $0.title, about: "Opens the site in this panel, with the logins you use in Albor.", efforts: []) }
    }

    static func site(_ browser: Browser) -> String? { mount(of: browser)?.site }

    /// A website picked: Albor shows its web view in place of the chat.
    static func showSite(_ id: String, in browser: Browser) {
        guard let mount = mount(of: browser) else { return }
        mount.site = id
        browser.chatNext = nil
        tell(browser, "AlborPanel.site", ["site": id])
        announce(browser)
        tell(browser, "AlborPanel.active", [:])
    }

    /// Back to the chat from a website. Always said, whatever is known here: Albor keeps its website while the panel
    /// is closed, and the panel that opens again is a new one.
    private static func leaveSite(_ browser: Browser) {
        mount(of: browser)?.site = nil
        tell(browser, "AlborPanel.site", [:])
    }

    // MARK: the same chat in two panels

    /// Whether another panel was showing this panel's chat first: this panel then shows a note in its place.
    static func shownElsewhere(_ browser: Browser) -> Bool {
        guard let mine = mount(of: browser), let id = browser.chatID else { return false }
        return mounts.contains { other in
            guard let theirs = other.browser, other !== mine, theirs.chatID == id else { return false }
            return other.since <= mine.since
        }
    }

    /// The shown chat of a panel changed: its time is kept, and every panel looks again.
    static func shownChanged(_ browser: Browser) {
        if let mount = mount(of: browser), mount.shownID != browser.chatID {
            mount.shownID = browser.chatID
            mount.since = Date()
            if browser.chatID != nil { mount.webNext = nil }
        }
        announce(browser)
        NotificationCenter.default.post(name: Notification.Name("AlborHost.shownChanged"), object: nil)
    }

    // MARK: words from the mic

    /// Dictated words into the panel's composer, by the path every draft put in from outside takes
    /// (Browser.chatDraft): after what is there, the field focused, the cursor at the end.
    static func insert(_ text: String, in browser: Browser) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        let there = browser.chatAttach.words(for: browser.chatID)
        let joined = there.isEmpty ? words : there + (there.last?.isWhitespace == true ? "" : " ") + words
        browser.chatDraft = joined
    }

    /// Words from elsewhere in Albor put in the field, unsent, a line apart from what is there.
    static func draft(_ text: String, in browser: Browser) {
        leaveSite(browser)
        browser.chatHistory = false
        let there = browser.chatAttach.words(for: browser.chatID)
        browser.chatDraft = there.isEmpty ? text : there + "\n\n" + text
    }

    // MARK: what one hosted chat holds

    private final class Hosted {
        weak var window: NSWindow?
        weak var browser: Browser?
        let panel: Int
        var answer: (@MainActor (Bool) -> Void)? { didSet { remember = nil; canAlways = false } }
        /// Always (true) or never (false) on this site, when the question can be answered once and kept.
        var remember: (@MainActor (Bool) -> Void)?
        /// False for paying and deleting: only "never" is offered.
        var canAlways = false
        var isPrivate = false
        init(window: NSWindow?, browser: Browser, panel: Int) { self.window = window; self.browser = browser; self.panel = panel }
    }
    private static var hosted: [String: Hosted] = [:]
    struct LineButton {
        let title: String
        let run: @MainActor () -> Void
    }
    struct Line {
        var buttons: [LineButton]
    }
    /// The buttons on a chat's lines, by the line's id.
    private static var actions: [String: Line] = [:]

    static func line(for item: String) -> Line? { actions[item] }

    /// The buttons a note, a saved line or a changed one carries: `action`/`actionTitle` for one, `buttons` for more.
    private static func line(_ info: [String: Any]) -> Line? {
        var buttons = (info["buttons"] as? [[String: Any]] ?? []).compactMap { button -> LineButton? in
            guard let title = button["title"] as? String, let run = button["run"] as? @MainActor () -> Void else { return nil }
            return LineButton(title: title, run: run)
        }
        if let run = info["action"] as? @MainActor () -> Void, let title = info["actionTitle"] as? String {
            buttons.insert(LineButton(title: title, run: run), at: 0)
        }
        return buttons.isEmpty ? nil : Line(buttons: buttons)
    }

    /// A line says something else now: in the live session, whether it came from a turn ("n-") or a saved chat.
    /// The kept chat follows when Albor sends its chats again.
    private static func changeLine(_ info: [String: Any]) {
        guard let chat = info["chat"] as? String, let id = info["id"] as? String, let text = info["text"] as? String else { return }
        Lines.shared.changes += 1
        for key in [id, "n-" + id] {
            actions[key] = line(info)
            guard let session = Agents.shared.session(chat), var item = session.items.first(where: { $0.id == key }) else { continue }
            item.text = text
            session.items.put(item, at: Date())
        }
        Agents.shared.objectWillChange.send()
    }

    /// Bumped as a line's buttons change, for views that would not redraw by their item alone.
    final class Lines: ObservableObject {
        static let shared = Lines()
        @Published var changes = 0
    }

    // MARK: pictures the AI made

    /// Where a line keeps its picture's path. Not "image": those ChatItem.pictures draws again as thumbnails.
    static let madePicture = "alborPicture"

    static func madePictures(_ items: [ChatItem]) -> [String] { items.compactMap { $0.extra?[madePicture] } }

    // MARK: file cards

    /// Where a line keeps its saved file's path. Not "file": those ChatItem.files draws again under the answer.
    static let savedFile = "alborFile"

    static func files(_ items: [ChatItem]) -> [String] { items.compactMap { $0.extra?[savedFile] } }

    /// Two file cards under each other stand 12 apart, the turn's other rows 14.
    static func tuck(_ item: ChatItem, under previous: ChatItem?) -> CGFloat {
        isOn && item.extra?[savedFile] != nil && previous?.extra?[savedFile] != nil ? 12 - AlborBubble.gap : 0
    }

    /// Quick Look takes its controller from the key window's line of responders, and the chat's own anchor may sit in
    /// another panel or window. One of the host's goes into the window of the panel asked from.
    private static weak var lookAnchor: ChatQuickLookAnchor?
    private static weak var lookFrom: Browser?

    static func look(_ path: String, of files: [String], in browser: Browser) {
        guard let window = browser.chatColumnView?.window, let inner = window.contentView else { return }
        let content = inner.superview ?? inner
        let anchor = lookAnchor ?? ChatQuickLookAnchor()
        if anchor.superview !== content { content.addSubview(anchor) }
        lookAnchor = anchor
        lookFrom = browser
        ChatQuickLook.shared.anchor = anchor
        let all = files.map { URL(fileURLWithPath: $0) }
        ChatQuickLook.shared.show(all, at: files.firstIndex(of: path) ?? 0)
    }

    /// Quick Look closed: the keyboard back to the message field (a hosted panel is no window of BrowserWindows).
    static func lookEnded() { lookFrom?.chatFocus += 1 }

    /// The live views Albor hands over, by the line's id (never in ChatItem, which is compared and saved).
    private static var cards: [String: (view: AnyView, label: String)] = [:]

    static func card(for item: String) -> (view: AnyView, label: String)? { cards[item] }

    // MARK: sending

    /// The one send path: a new chat (`chat` nil) or the next turn of one. Called from the composer.
    /// `project`: a new chat starts in it. Answers whether the words went.
    @discardableResult
    static func send(chat: Chat?, text: String, attachments: [ChatAttachment], browser: Browser, retry: Bool = false,
                     edit: [String: Any]? = nil, project: String? = nil) -> Bool {
        guard let window = browser.chatColumnView?.window else { return false }
        let id = chat?.id ?? UUID().uuidString
        if Agents.shared.session(id)?.state.live == true {
            say("Albor is still answering. Press Stop first.", in: browser)
            return false
        }
        let choice = browser.chatChoice
        // The session's own: the AI may have been changed since `chat` was read (change).
        let cli = Agents.shared.session(id)?.cli ?? chat?.cli ?? choice.cli ?? "mac"
        let model = chat.map { Agents.shared.session($0.id)?.model ?? $0.model } ?? choice.model
        let files = attachments.compactMap(\.file)
        let tabs = attachments.compactMap(\.hostTab)
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty || !files.isEmpty || !tabs.isEmpty else { return false }

        let session = Agents.shared.session(id) ?? makeSession(id: id, cli: cli, model: model, from: chat)
        if chat == nil {
            session.effort = choice.effort
            session.project = Projects.shared.project(project)?.id
        }
        let labels = tabs.map { "t:" + $0.host + "|" + $0.title.split(whereSeparator: \.isNewline).joined(separator: " ") }
            + files.map { ChatAttachment.picture($0) ? "i:" + $0.path : "f:" + $0.lastPathComponent }
        let asked = ChatItem(id: UUID().uuidString, kind: .asked, detail: labels.joined(separator: "\n"),
                             text: words.isEmpty ? ChatAttachment.noWords : words, state: .done, began: Date())
        session.items.put(asked, at: Date())
        // What went with the words, for Try Again (as Agents.takeWords keeps it for Yab's runners).
        if !attachments.isEmpty { session.sent[asked.id] = attachments }
        session.asked.append(words)
        session.state = .running
        session.result = ""
        session.ended = nil
        session.permit = nil
        session.title = session.title ?? Chat.title(from: words.isEmpty ? (files.first?.lastPathComponent ?? tabs.first?.title ?? "Chat") : words)
        hosted[id] = Hosted(window: window, browser: browser, panel: panel(of: browser))
        Agents.shared.objectWillChange.send()
        Chats.shared.keep(Agents.shared.chat(of: session))
        if chat == nil {
            if let project = session.project { changed(id, "project", project) }
            browser.keepChat(id)
        }

        var shown: [[String: Any]] = []
        for url in files {
            var item: [String: Any] = ["path": url.path, "name": url.lastPathComponent]
            if ChatAttachment.picture(url), let data = try? Data(contentsOf: url), data.count < 12_000_000 { item["png"] = data }
            shown.append(item)
        }
        let event: @MainActor ([String: Any]) -> Void = { handle($0, chat: id) }
        // Albor host hook: Albor AI keeps and sends the stand-in line for files with no words, so the question stays.
        let text = words.isEmpty && cli == "mac" ? ChatAttachment.noWords : words
        var info: [String: Any] = ["panel": panel(of: browser), "chat": id, "text": text, "cli": cli, "attachments": shown, "labels": labels, "event": event]
        if !tabs.isEmpty { info["tabs"] = tabs.map { ["id": $0.id.uuidString, "title": $0.title] } }
        if let model { info["model"] = model }
        if let effort = session.effort { info["effort"] = effort }
        // What the person wrote in its project, read now: an edit counts from the next message.
        if let project = Projects.shared.project(session.project ?? chat?.project) {
            info["project"] = ["name": project.name, "instructions": project.instructions]
        }
        if retry { info["retry"] = true }
        if let edit { info["edit"] = edit }
        if chat == nil, let mount = mount(of: browser), let on = mount.webNext {
            webs[id] = on
            mount.webNext = nil
        }
        if let on = webs[id] { info["web"] = on }
        NotificationCenter.default.post(name: Notification.Name("AlborPanel.send"), object: window, userInfo: info)
        return true
    }

    /// Words for a chat from anywhere else in Yab (Try Again, an answer to a question): the same path.
    static func followUp(_ id: String, _ words: String, attachments: [ChatAttachment]) {
        guard let browser = browser(forChat: id) else { return }
        let chat = Agents.shared.session(id).map { Agents.shared.chat(of: $0) } ?? Chats.shared.chat(id)
        send(chat: chat, text: words, attachments: attachments, browser: browser)
    }

    /// Try Again: the failed message and all after it give way to the same words and attachments, sent anew.
    static func retry(_ id: String, from item: String, words: String, attachments: [ChatAttachment], browser: Browser) {
        guard browser.chatColumnView?.window != nil,
              let chat = Agents.shared.session(id).map({ Agents.shared.chat(of: $0) }) ?? Chats.shared.chat(id),
              Agents.shared.session(id)?.state.live != true,
              // Gone already (a second click): nothing is sent.
              chat.items.contains(where: { $0.id == item && $0.kind == .asked }) else { return }
        cutBack(chat: chat, from: item)
        guard let session = Agents.shared.session(id) else { return }
        session.sent[item] = nil
        // Files with no words are shown with a stand-in line, which was never sent.
        send(chat: Agents.shared.chat(of: session), text: words == ChatAttachment.noWords ? "" : words,
             attachments: attachments, browser: browser, retry: true)
    }

    /// One of your earlier messages said again in other words: the chat is cut where it stood.
    static func edit(_ id: String, from item: String, to words: String) {
        let chat = Agents.shared.session(id).map { Agents.shared.chat(of: $0) } ?? Chats.shared.chat(id)
        guard let browser = browser(forChat: id), let chat, let cut = cutBack(chat: chat, from: item) else { return }
        send(chat: Agents.shared.session(id).map { Agents.shared.chat(of: $0) } ?? chat, text: words, attachments: [], browser: browser, edit: cut)
    }

    /// What a branch's name ends in, so the list tells it from the chat it came from.
    static let branchMark = " (branch)"

    static func isPrivate(_ id: String) -> Bool { hosted[id]?.isPrivate == true }

    /// Rewind: the chat back to before one of your messages, whose words and files are in the field again.
    static func rewind(_ id: String, to item: ChatItem, in browser: Browser) {
        let session = Agents.shared.session(id), files = session?.sent[item.id] ?? []
        guard session?.state.live != true, let chat = session.map({ Agents.shared.chat(of: $0) }) ?? Chats.shared.chat(id) else { return }
        // Before the first message there is no chat: a new one, and this one stays in the list.
        guard chat.items.first(where: { $0.kind == .asked })?.id != item.id else {
            browser.newChat()
            mount(of: browser)?.webNext = webs[id]
            return again(item, files, chat: nil, in: browser)
        }
        guard let cut = cutBack(chat: chat, from: item.id), let session = Agents.shared.session(id) else { return }
        session.sent[item.id] = nil
        session.state = .done
        Agents.shared.objectWillChange.send()
        Chats.shared.keep(Agents.shared.chat(of: session))
        tell(browser, "AlborPanel.chatChanged", ["chat": id, "action": "rewind", "value": cut])
        again(item, files, chat: Agents.shared.chat(of: session), in: browser)
    }

    /// Branch: a new chat with all that came before one of your messages, and its words in the field. This one stays as it is.
    static func branch(_ id: String, at item: ChatItem, in browser: Browser) {
        let session = Agents.shared.session(id), files = session?.sent[item.id] ?? []
        guard session?.state.live != true, let chat = session.map({ Agents.shared.chat(of: $0) }) ?? Chats.shared.chat(id) else { return }
        guard chat.items.first(where: { $0.kind == .asked })?.id != item.id else {
            browser.newChat()
            mount(of: browser)?.webNext = webs[id]
            return again(item, files, chat: nil, in: browser)
        }
        let new = UUID().uuidString
        webs[new] = webs[id]
        let copy = makeSession(id: new, cli: chat.cli, model: session?.model ?? chat.model, from: chat)
        copy.effort = session?.effort
        copy.title = (chat.title.isEmpty ? "Chat" : chat.title) + branchMark
        guard var cut = cutBack(chat: Agents.shared.chat(of: copy), from: item.id) else { return }
        cut["branch"] = new
        cut["title"] = copy.title
        Agents.shared.objectWillChange.send()
        Chats.shared.keep(Agents.shared.chat(of: copy))
        tell(browser, "AlborPanel.chatChanged", ["chat": id, "action": "branch", "value": cut])
        browser.keepChat(new)
        again(item, files, chat: Agents.shared.chat(of: copy), in: browser)
    }

    /// A message's words and files back in the field.
    private static func again(_ item: ChatItem, _ files: [ChatAttachment], chat: Chat?, in browser: Browser) {
        browser.chatEditing = nil
        for file in files { browser.chatAttach.add(file, chat: chat, browser: browser) }
        // After the column has changed chats, which brings that chat's own draft.
        DispatchQueue.main.async {
            browser.chatDraft = item.text == ChatAttachment.noWords ? "" : item.text
            browser.chatFocus += 1
        }
    }

    /// Cuts the shown chat before one of your messages. Answers what was cut, for Albor to cut its own copy the same
    /// way: how many of your messages stood before it, and its words.
    @discardableResult
    static func cutBack(chat: Chat?, from item: String?) -> [String: Any]? {
        guard let chat, let item else { return nil }
        let session = Agents.shared.session(chat.id) ?? makeSession(id: chat.id, cli: chat.cli, model: chat.model, from: chat)
        guard !session.state.live, let at = session.items.firstIndex(where: { $0.id == item && $0.kind == .asked }) else { return nil }
        let cut: [String: Any] = ["turn": session.items[..<at].filter { $0.kind == .asked }.count, "words": session.items[at].text]
        session.items = Array(session.items[..<at])
        session.asked = session.items.filter { $0.kind == .asked }.map(\.text)
        session.result = session.items.last { $0.kind == .message && $0.name.isEmpty }?.text ?? ""
        return cut
    }

    /// A session standing for a chat Albor owns: live in memory only while a turn runs or the chat is shown.
    private static func makeSession(id: String, cli: String, model: String?, from chat: Chat?) -> Agents.Session {
        let session = Agents.Session(id: id, cli: cli, name: AgentModels.agentName(cli), prompt: "", state: .done)
        session.model = model
        session.origin = .field
        session.title = chat?.title
        session.project = chat?.project
        if let chat {
            session.items = chat.items
            session.asked = chat.items.filter { $0.kind == .asked }.map(\.text)
            session.result = chat.answer
        }
        Agents.shared.register(session)
        return session
    }

    // MARK: attaching

    /// A notice for the person, as one of Albor's toasts: Yab draws its own in its window's corner, which a hosted
    /// panel doesn't have, so they never showed.
    static func say(_ words: String, in browser: Browser) { tell(browser, "AlborPanel.say", ["text": words]) }

    // MARK: a second chat beside this one

    /// Whether Albor has room for a second panel: there is no other yet.
    static func canOpenSecond(in browser: Browser) -> Bool {
        guard isOn else { return false }
        var can = false
        let reply: @MainActor (Bool) -> Void = { can = $0 }
        tell(browser, "AlborPanel.second", ["reply": reply])
        return can
    }

    /// A second panel beside this one, on a new chat or on `chat`.
    static func openSecond(in browser: Browser, chat id: String? = nil) {
        besides = id
        besidesFrom = panel(of: browser)
        tell(browser, "AlborPanel.second", ["open": true])
        // Its panel may be kept from before; then it is already there to show the chat.
        guard let id, let other = Self.browser(in: browser.chatColumnView?.window, panel: 1 - besidesFrom) else { return }
        besides = nil
        showBeside(id, in: other)
    }

    /// The chat the second panel opens on, until that panel is there.
    private static var besides: String?
    private static var besidesFrom = 0

    private static func showBeside(_ id: String, in browser: Browser) {
        leaveSite(browser)
        browser.keepChat(id)
    }

    /// Redraws what depends on whether a second panel is open (Albor says when that changes).
    final class Panels: ObservableObject {
        static let shared = Panels()
    }

    /// Files refused together (one drop) make one notice, not a row of them replacing each other.
    private static var refused: [String] = []
    static func sayRefused(_ why: String, in browser: Browser) {
        refused.append(why)
        guard refused.count == 1 else { return }
        DispatchQueue.main.async {
            let all = refused
            refused = []
            guard all.count > 1 else { say(why, in: browser); return }
            var reasons: [String] = []
            for reason in all where !reasons.contains(reason) { reasons.append(reason) }
            say("\(all.count) files can't be attached. " + reasons.joined(separator: " "), in: browser)
        }
    }

    /// What the last file offered to Albor AI was refused for (yab-attach reads it).
    private static var attachRefusal: String?

    /// Why Albor AI can't take this file, or nil; nil too for the other AIs, which take files themselves.
    static func refusal(adding url: URL, chat: Chat?, browser: Browser) -> String? {
        attachRefusal = nil
        guard isOn, (chat?.cli ?? browser.chatChoice.cli ?? "mac") == "mac" else { return nil }
        let items = browser.chatAttach.items(for: chat?.id)
        let reply: @MainActor (String?) -> Void = { attachRefusal = $0 }
        tell(browser, "AlborPanel.attach", ["files": items.compactMap(\.file) + [url],
                                            "tabs": items.compactMap(\.hostTab).map(\.id.uuidString), "reply": reply])
        return attachRefusal
    }

    // MARK: Albor's tabs

    /// Site icons Albor gave, by host, for the chip on a message (Yab's own icon store is empty here).
    private static var icons: [String: NSImage?] = [:]

    static func siteIcon(_ host: String, in browser: Browser) -> NSImage? {
        guard isOn else { return nil }
        if let known = icons[host] { return known }
        var found: NSImage?
        let reply: @MainActor (NSImage?) -> Void = { found = $0 }
        tell(browser, "AlborPanel.icon", ["host": host, "reply": reply])
        icons[host] = .some(found)
        return found
    }

    /// The open tabs of the space the person is in, in sidebar order (Albor answers at once; none in a private window).
    static func tabs(in browser: Browser) -> [AlborHostTab] {
        guard isOn else { return [] }
        var rows: [[String: Any]] = []
        let reply: @MainActor ([[String: Any]]) -> Void = { rows = $0 }
        tell(browser, "AlborPanel.tabs", ["reply": reply])
        return rows.compactMap { row in
            guard let id = (row["id"] as? String).flatMap(UUID.init), let title = row["title"] as? String,
                  let address = row["address"] as? String else { return nil }
            let tab = AlborHostTab(id: id, title: title, address: address, icon: row["icon"] as? NSImage,
                                   front: row["front"] as? Bool == true)
            if let icon = tab.icon { icons[tab.host] = .some(icon) }
            return tab
        }
    }

    // MARK: web search, per chat

    /// The switches the person has set, by chat.
    private static var webs: [String: Bool] = [:]

    /// The ⋯ menu's Web search for this chat, or the next one: nil where there is no switch.
    static func web(chat: Chat?, browser: Browser) -> Bool? {
        guard isOn else { return nil }
        let cli = chat.map { Agents.shared.session($0.id)?.cli ?? $0.cli } ?? browser.chatChoice.cli ?? "mac"
        let chosen: Bool? = if let chat { webs[chat.id] } else { mount(of: browser)?.webNext }
        guard cli == "mac" else { return clis.contains(cli) ? chosen ?? true : nil }
        // Albor AI: on or off as the person's own setting until the chat says otherwise.
        var setting: Bool?
        let reply: @MainActor (Bool?) -> Void = { setting = $0 }
        tell(browser, "AlborPanel.web", ["reply": reply])
        return setting.map { chosen ?? $0 }
    }

    /// The ⋯ menu of the panel that came up last, for the test word yab-more.
    static weak var shownMore: ChatMore?

    static func setWeb(_ on: Bool, chat: Chat?, browser: Browser) {
        if let chat {
            webs[chat.id] = on
            changed(chat.id, "web", on)
        } else {
            mount(of: browser)?.webNext = on
        }
        Agents.shared.objectWillChange.send()
    }

    // MARK: an answer's sources

    struct Source: Equatable {
        let url: URL
        let title: String?
        var host: String {
            let host = url.host() ?? url.absoluteString
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
    }

    /// The sources as a ChatItem keeps them: a line each, the address, a tab, the title.
    private static func kept(sources value: Any?) -> [String: String]? {
        let lines = (value as? [[String: String]] ?? []).compactMap { row in
            row["url"].map { $0 + "\t" + (row["title"] ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        }
        return lines.isEmpty ? nil : ["sources": lines.joined(separator: "\n")]
    }

    /// A turn's sources, in order, each page once. http and https only.
    static func sources(in turn: [ChatItem]) -> [Source] {
        var found: [Source] = []
        for line in turn.compactMap({ $0.extra?["sources"] }).joined(separator: "\n").split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            guard let url = parts.first.flatMap(URL.init(string:)), ["http", "https"].contains(url.scheme?.lowercased()),
                  !found.contains(where: { $0.url == url }) else { continue }
            found.append(Source(url: url, title: parts.count > 1 ? parts[1] : nil))
        }
        return found
    }

    static func open(_ source: Source, in browser: Browser) { tell(browser, "AlborPanel.open", ["url": source.url]) }

    /// The newest answer's sources in the shown chat.
    private static func newestSources(_ browser: Browser) -> [Source] {
        let items = shownChat(browser).map { Agents.shared.session($0.id)?.items ?? $0.items } ?? []
        guard let answer = items.lastIndex(where: { $0.extra?["sources"] != nil }) else { return [] }
        return sources(in: [items[answer]])
    }

    // MARK: what an empty chat suggests

    /// Changes as the window's front tab does, so the suggestions follow it.
    final class Front: ObservableObject {
        static let shared = Front()
        @Published var changes = 0
    }

    /// Fixed rows by the kind of page in front, for the AI picked (Albor's AlborPagePrompts). Nothing is asked of
    /// any AI to write them.
    static func ideas(for tab: AlborHostTab, in browser: Browser) -> [String] {
        var words: [String] = []
        let reply: @MainActor ([String]) -> Void = { words = $0 }
        tell(browser, "AlborPanel.ideas", ["address": tab.address, "title": tab.title,
                                           "cli": browser.chatChoice.cli ?? "mac", "reply": reply])
        return words
    }

    /// The web page in front, if there is one (none in a private window).
    static func frontTab(in browser: Browser) -> AlborHostTab? { tabs(in: browser).first(where: \.front) }

    /// A click on a suggestion: its words in the field, unsent, and for a plan the page as a chip, so the person sees
    /// it goes along. Albor AI reads the open page itself.
    @discardableResult
    static func idea(_ index: Int, in browser: Browser) -> String {
        guard browser.chatID == nil, let tab = frontTab(in: browser) else { return "no suggestion" }
        let ideas = ideas(for: tab, in: browser)
        guard ideas.indices.contains(index) else { return "no suggestion" }
        let words = ideas[index], there = browser.chatAttach.words(for: browser.chatID)
        // Another suggestion picked takes the last one's place; the person's own words stay.
        if there.isEmpty || isIdea(there, in: browser) { browser.chatDraft = words } else { draft(words, in: browser) }
        let mount = mount(of: browser)
        if let last = mount?.ideaTab, last != tab, browser.chatAttach.current(chat: nil, browser: browser).contains(.hostTab(last)) {
            browser.chatAttach.remove(.hostTab(last), chat: nil, browser: browser)
        }
        mount?.ideaTab = nil
        if clis.contains(browser.chatChoice.cli ?? "mac"),
           !browser.chatAttach.current(chat: nil, browser: browser).contains(.hostTab(tab)) {
            mount?.ideaTab = tab
            pick(tab, chat: nil, browser: browser)
        }
        return "idea \(words)"
    }

    /// Whether the field's words are a suggestion, of this page or another: those give way to the next one picked.
    private static func isIdea(_ words: String, in browser: Browser) -> Bool {
        var yes = false
        let reply: @MainActor (Bool) -> Void = { yes = $0 }
        tell(browser, "AlborPanel.isIdea", ["words": words, "reply": reply])
        return yes
    }

    /// A click on a tab's row: off the field if it is there, else added once Albor says it can be read.
    static func pick(_ tab: AlborHostTab, chat: Chat?, browser: Browser, done: (@MainActor (String) -> Void)? = nil) {
        let item = ChatAttachment.hostTab(tab)
        if browser.chatAttach.current(chat: chat, browser: browser).contains(item) {
            browser.chatAttach.remove(item, chat: chat, browser: browser)
            done?("removed")
            return
        }
        let there = browser.chatAttach.items(for: chat?.id)
        let reply: @MainActor (String?) -> Void = { [weak browser] why in
            guard let browser else { return }
            if let why { say(why, in: browser) } else { browser.chatAttach.add(item, chat: chat, browser: browser) }
            done?(why ?? "added")
        }
        tell(browser, "AlborPanel.pickTab", ["tab": tab.id.uuidString, "title": tab.title,
                                             "cli": chat?.cli ?? browser.chatChoice.cli ?? "mac",
                                             "files": there.compactMap(\.file),
                                             "tabs": there.compactMap(\.hostTab).map(\.id.uuidString), "reply": reply])
    }

    // MARK: events from Albor

    private static func handle(_ event: [String: Any], chat id: String) {
        guard let session = Agents.shared.session(id), let type = event["type"] as? String else { return }
        let text = event["text"] as? String ?? ""
        switch type {
        case "text":
            guard let key = event["id"] as? String else { return }
            var item = ChatItem(id: "t-" + key, kind: .message, text: text, state: .running)
            item.extra = kept(sources: event["sources"])
            session.items.put(item, at: Date())
            session.result = text
        case "step":
            guard let key = event["id"] as? String else { return }
            session.items.put(ChatItem(id: "s-" + key, kind: .message, name: "status", text: text, state: .done), at: Date())
            session.now = text
        case "note":
            let key = "n-" + (event["id"] as? String ?? UUID().uuidString)
            var item = ChatItem(id: key, kind: .message, name: "note", text: text, state: .done)
            if event["failed"] as? Bool == true { item.extra = ["failed": "1"] }
            if let file = event["file"] as? String { item.extra = [savedFile: file] }
            if let picture = event["picture"] as? String { item.extra = [madePicture: picture] }
            actions[key] = line(event)
            session.items.put(item, at: Date())
        case "card":
            guard let key = event["id"] as? String, let view = event["view"] as? AnyView else { return }
            let label = event["label"] as? String ?? ""
            cards["c-" + key] = (view, label)
            session.items.put(ChatItem(id: "c-" + key, kind: .message, name: "note", text: label, state: .done), at: Date())
        case "artifact":
            guard let key = event["id"] as? String, let item = artifactItem("a-" + key, event) else { return }
            session.items.put(item, at: Date())
        case "approval":
            guard let answer = event["answer"] as? @MainActor (Bool) -> Void else { return }
            let detail = (event["detail"] as? [String] ?? []).joined(separator: "\n")
            hosted[id]?.answer = answer
            hosted[id]?.remember = event["remember"] as? @MainActor (Bool) -> Void
            hosted[id]?.canAlways = event["always"] as? Bool ?? false
            session.permit = AgentPermit(kind: .native(label: event["words"] as? String ?? "Allow this?", operation: UUID().uuidString),
                                         session: id, detail: detail)
            session.state = .waiting
        case "private":
            hosted[id]?.isPrivate = true
        case "approvalEnd":
            hosted[id]?.answer = nil
            session.permit = nil
            if session.state == .waiting { session.state = .running }
        case "done":
            finish(session, .done)
        case "error", "limit":
            if !text.isEmpty {
                let key = "e-" + UUID().uuidString
                if let view = event["view"] as? AnyView { cards[key] = (view, event["label"] as? String ?? "") }
                session.items.put(ChatItem(id: key, kind: .message, name: "error", text: text, state: .done), at: Date())
            }
            finish(session, .done)
        default:
            break
        }
        Agents.shared.objectWillChange.send()
    }

    // MARK: artifacts

    /// A page Albor's AI showed, as the step ArtifactRef reads, so ArtifactCard.placement stands one card
    /// for it in the turn of its newest version.
    private static func artifactItem(_ id: String, _ info: [String: Any]) -> ChatItem? {
        guard let artifact = info["artifact"] as? String, let version = info["version"] as? Int else { return nil }
        let title = info["text"] as? String ?? ""
        var item = ChatItem(id: id, kind: .tool, name: "Artifact", text: title, state: .done)
        item.extra = ["artifact": "albor:" + artifact, "artifactID": artifact, "artifactSeq": String(version), "title": title]
        // A document of an online editor: its service rides in `icon`, which Albor's card has no other use for.
        if let service = info["service"] as? String { item.extra?["icon"] = service }
        return item
    }

    private static func artifactInfo(_ action: String, _ ref: ArtifactRef, chat: String) -> [String: Any] {
        ["action": action, "chat": chat, "artifact": ref.id ?? "", "version": ref.seq]
    }

    /// Open, Show in Finder or Save a Copy… on a card: Albor does it.
    static func artifact(_ action: String, _ ref: ArtifactRef, chat: String, in browser: Browser) {
        tell(browser, "AlborPanel.artifact", artifactInfo(action, ref, chat: chat))
    }

    static func picture(_ ref: ArtifactRef, chat: String, in browser: Browser) -> URL? {
        var found: URL?
        let reply: @MainActor (URL) -> Void = { found = $0 }
        var info = artifactInfo("picture", ref, chat: chat)
        info["reply"] = reply
        tell(browser, "AlborPanel.artifact", info)
        return found
    }

    static func favicon(_ ref: ArtifactRef, chat: String, in browser: Browser) -> NSImage? {
        var found: NSImage?
        let reply: @MainActor (NSImage?) -> Void = { found = $0 }
        var info = artifactInfo("favicon", ref, chat: chat)
        info["reply"] = reply
        tell(browser, "AlborPanel.artifact", info)
        return found
    }

    /// yab-doc:<address>|<title>[|none]: a document's card on the shown chat's last turn (test; a DEBUG Albor answers).
    private static func testDocument(_ arg: String, browser: Browser) -> String {
        let parts = arg.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard let chat = shownChat(browser) else { return "no chat" }
        var said = "Albor didn't answer"
        let reply: @MainActor ([String: Any]) -> Void = { event in
            if let why = event["failed"] as? String { said = why; return }
            said = "document card added"
            handle(event, chat: chat.id)
        }
        tell(browser, "AlborPanel.artifact", ["action": "testDocument", "chat": chat.id, "artifact": "", "version": 0, "reply": reply,
                                              "address": parts.first ?? "", "title": parts.count > 1 ? parts[1] : "",
                                              "picture": parts.count < 3 || parts[2] != "none"])
        return said
    }

    /// Bumped as Albor writes a picture.
    final class Stills: ObservableObject {
        static let shared = Stills()
        @Published var changes = 0
    }

    /// The shown chat's cards, newest last.
    private static func artifacts(_ browser: Browser) -> [ArtifactRef] {
        guard let chat = shownChat(browser) else { return [] }
        let placed = ArtifactCard.placement(ChatTranscript.turns(for: chat, live: Agents.shared.session(chat.id)?.state.live == true))
        return placed.keys.sorted().flatMap { placed[$0] ?? [] }
    }

    private static func finish(_ session: Agents.Session, _ state: Agents.State) {
        let now = Date()
        for index in session.items.indices where session.items[index].state == .running {
            session.items[index].state = .done
            session.items[index].ended = now
        }
        if state == .done {
            session.result = session.items.last { $0.kind == .message && $0.name.isEmpty }?.text ?? session.result
        }
        session.state = state
        session.ended = now
        session.permit = nil
        hosted[session.id]?.answer = nil
        Agents.shared.objectWillChange.send()
        Chats.shared.keep(Agents.shared.chat(of: session))
        // An answer nobody was looking at waits as unread.
        if state == .done, hosted[session.id]?.isPrivate != true, !mounts.contains(where: { $0.browser.map(onShow) == session.id }) {
            Chats.shared.alborUnread(session.id, true)
        }
    }

    /// The chat a panel has in front of the person: none while it shows its list, or is put away.
    private static func onShow(_ browser: Browser) -> String? {
        browser.chatOpen && !browser.chatHistory && browser.chatColumnView?.window != nil ? browser.chatID : nil
    }

    /// The panel shows something else now: the chat in it is read.
    static func seen(_ browser: Browser) {
        guard isOn, let id = onShow(browser) else { return }
        Chats.shared.alborUnread(id, false)
    }

    /// How many panels a window has.
    static func panels(in window: NSWindow) -> [Browser] { mounts.compactMap(\.browser).filter { $0.chatColumnView?.window === window } }

    // MARK: Stop and approvals (hooks in Agents)

    /// Stop on a chat Albor answers: Albor stops its assistant; the chat finishes here at once.
    static func stop(_ id: String) -> Bool {
        guard let hostedChat = hosted[id], let session = Agents.shared.session(id), session.state.live else { return false }
        NotificationCenter.default.post(name: Notification.Name("AlborPanel.stop"), object: hostedChat.window,
                                        userInfo: ["panel": hostedChat.panel, "chat": id])
        session.items.put(ChatItem(id: UUID().uuidString, kind: .message, name: ChatItem.stopped, text: "", state: .done), at: Date())
        finish(session, .stopped)
        return true
    }

    /// The yes button's words: a question about a document names it above, so the button says only what happens.
    nonisolated static func yes(_ label: String) -> String {
        [("Type in ", "Type"), ("Replace everything in ", "Replace Everything"), ("Press keys in ", "Press Keys"), ("Create a new ", "Create")]
            .first { label.hasPrefix($0.0) }?.1 ?? label
    }

    /// The permit card's Allow and Not Now on a chat Albor answers.
    static func answer(chat id: String, yes: Bool) -> Bool {
        guard let hostedChat = hosted[id], let session = Agents.shared.session(id), session.permit != nil else { return false }
        let answer = hostedChat.answer
        hostedChat.answer = nil
        session.permit = nil
        if session.state == .waiting { session.state = .running }
        Agents.shared.objectWillChange.send()
        answer?(yes)
        return true
    }

    /// Whether the waiting question can be kept for its site: nil when it can't, else whether "always" may be offered.
    static func mayRemember(chat id: String) -> Bool? {
        guard let chat = hosted[id], chat.remember != nil else { return nil }
        return chat.canAlways
    }

    /// "Always on This Site" and "Never on This Site": Albor keeps the rule and answers this question with it.
    static func remember(chat id: String, always: Bool) {
        guard let hostedChat = hosted[id], let session = Agents.shared.session(id), session.permit != nil,
              let remember = hostedChat.remember, !always || hostedChat.canAlways else { return }
        hostedChat.answer = nil
        session.permit = nil
        if session.state == .waiting { session.state = .running }
        Agents.shared.objectWillChange.send()
        remember(always)
    }

    // MARK: the picker

    struct Entry {
        let cli: String
        let title: String
        let ready: Bool
        let reason: String?
        /// Not ready, and connecting it in Settings would help.
        var connect = false
    }
    static var entries: [Entry] = []

    /// The plans the picker lists after Albor AI: Albor's runners.
    static let clis = ["claude", "codex", "gemini"]

    /// Why a plan can't be picked now, or nil when it can (the picker shows it in the models' place).
    static func away(_ cli: String) -> String? {
        if cli == "site" { return nil }
        guard let entry = entries.first(where: { $0.cli == cli }) else { return "Checking your plans…" }
        return entry.ready ? nil : (entry.reason ?? "Not available now.")
    }

    /// Whether the picker offers "Connect" beside a plan's reason.
    static func canConnect(_ cli: String) -> Bool { entries.first { $0.cli == cli }?.connect == true }

    /// Asks Albor for the current entries (it answers at once, before this returns).
    static func refreshModels(in browser: Browser) {
        guard let window = browser.chatColumnView?.window else { return }
        let reply: @MainActor ([[String: Any]]) -> Void = { applyModels($0) }
        NotificationCenter.default.post(name: Notification.Name("AlborPanel.modelsRequest"), object: window, userInfo: ["reply": reply])
    }

    private static func applyModels(_ rows: [[String: Any]]) {
        sites = rows.compactMap { row in
            guard row["cli"] as? String == "site", let id = row["site"] as? String else { return nil }
            return Site(id: id, title: row["title"] as? String ?? id)
        }
        entries = rows.compactMap { row in
            guard let cli = row["cli"] as? String, cli != "site" else { return nil }
            return Entry(cli: cli, title: row["title"] as? String ?? cli, ready: row["ready"] as? Bool ?? false,
                         reason: row["reason"] as? String, connect: row["connect"] as? Bool == true)
        }
        Agents.shared.objectWillChange.send()
    }

    // MARK: chats

    /// Albor's saved chats become the history; chats kept for a private window stay while they are open.
    private static func applyChats(_ rows: [[String: Any]]) {
        var chats: [Chat] = []
        for row in rows {
            guard let id = row["id"] as? String else { continue }
            let created = Date(timeIntervalSince1970: row["created"] as? Double ?? Date().timeIntervalSince1970)
            let updated = Date(timeIntervalSince1970: row["updated"] as? Double ?? created.timeIntervalSince1970)
            var items: [ChatItem] = []
            for entry in row["items"] as? [[String: Any]] ?? [] {
                guard let itemID = entry["id"] as? String, let kind = entry["kind"] as? String else { continue }
                let text = entry["text"] as? String ?? ""
                let at = (entry["at"] as? Double).map { Date(timeIntervalSince1970: $0) }
                switch kind {
                case "user":
                    // The file chips, and the stand-in line `send` shows for files with no words.
                    let labels = entry["attached"] as? [String] ?? []
                    var asked = ChatItem(id: itemID, kind: .asked, detail: labels.joined(separator: "\n"),
                                         text: text.isEmpty && !labels.isEmpty ? ChatAttachment.noWords : text, state: .done, began: at ?? updated)
                    if at == nil { asked.extra = ["untimed": "1"] }   // an older chat: when it was said isn't known
                    items.append(asked)
                case "answer":
                    var answer = ChatItem(id: itemID, kind: .message, text: text, state: .done, began: at ?? updated)
                    answer.extra = kept(sources: entry["sources"])
                    items.append(answer)
                case "step": items.append(ChatItem(id: itemID, kind: .message, name: "status", text: text, state: .done))
                case "artifact": if let item = artifactItem(itemID, entry) { items.append(item) }
                case "error": items.append(ChatItem(id: itemID, kind: .message, name: "error", text: text, state: .done))
                default:
                    var note = ChatItem(id: itemID, kind: .message, name: "note", text: text, state: .done)
                    if let file = entry["file"] as? String { note.extra = [savedFile: file] }
                    if let picture = entry["picture"] as? String { note.extra = [madePicture: picture] }
                    items.append(note)
                }
                if kind != "user", kind != "answer" { actions[itemID] = line(entry) }
            }
            var chat = Chat(id: id, title: row["title"] as? String ?? "Chat", began: .field, cli: row["cli"] as? String ?? "mac",
                            items: items, state: "done",
                            answer: items.last { $0.kind == .message && $0.name.isEmpty }?.text ?? "",
                            started: created, updated: updated)
            chat.pinned = row["pinned"] as? Bool ?? false
            chat.archived = row["archived"] as? Bool == true ? true : nil
            webs[id] = row["web"] as? Bool
            chat.project = row["project"] as? String
            if row["unread"] as? Bool == true { chat.unread = true; chat.unreadOverride = true }
            chats.append(chat)
        }
        let live = Set(Agents.shared.sessions.filter { $0.state.live }.map(\.id))
        let privateOpen = Set(hosted.filter { $0.value.isPrivate }.keys)
        Chats.shared.alborReplace(chats, keeping: live.union(privateOpen))
    }

    /// Yab's own history actions go to Albor's store (the hooks in Chats).
    static func changed(_ id: String, _ action: String, _ value: Any? = nil) {
        guard isOn else { return }
        var info: [String: Any] = ["chat": id, "action": action]
        if let value { info["value"] = value }
        NotificationCenter.default.post(name: Notification.Name("AlborPanel.chatChanged"), object: primaryWindow, userInfo: info)
    }

    /// Marks a chat as one of a private window, so Yab keeps it in memory only while the panel lives.
    static func markPrivate(_ id: String) { hosted[id]?.isPrivate = true }

    // MARK: notifications from Albor

    private static func start() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        center.addObserver(forName: Notification.Name("AlborPanel.models"), object: nil, queue: .main) { note in
            let rows = note.userInfo?["entries"] as? [[String: Any]] ?? []
            MainActor.assumeIsolated { applyModels(rows) }
        }
        center.addObserver(forName: Notification.Name("AlborPanel.stills"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Stills.shared.changes += 1 }
        }
        center.addObserver(forName: Notification.Name("AlborPanel.front"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Front.shared.changes += 1 }
        }
        center.addObserver(forName: Notification.Name("AlborPanel.layout"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Panels.shared.objectWillChange.send() }
        }
        center.addObserver(forName: Notification.Name("AlborPanel.chats"), object: nil, queue: .main) { note in
            let rows = note.userInfo?["chats"] as? [[String: Any]] ?? []
            MainActor.assumeIsolated { applyChats(rows) }
        }
        center.addObserver(forName: Notification.Name("AlborPanel.line"), object: nil, queue: .main) { note in
            let info = note.userInfo as? [String: Any] ?? [:]
            MainActor.assumeIsolated { changeLine(info) }
        }
        center.addObserver(forName: Notification.Name("AlborPanel.debug"), object: nil, queue: .main) { note in
            guard let command = note.userInfo?["command"] as? String,
                  let reply = note.userInfo?["reply"] as? @MainActor (String) -> Void else { return }
            let arg = note.userInfo?["arg"] as? String ?? ""
            let panel = note.userInfo?["panel"] as? Int ?? 0
            let window = note.object as? NSWindow
            MainActor.assumeIsolated {
                guard let browser = browser(in: window, panel: panel) else { reply("no panel \(panel)"); return }
                // yab-tab:<words>: picks the first tab with them in its title or address, as a click on its row.
                if command == "tab" {
                    guard let tab = tabs(in: browser).first(where: {
                        $0.title.localizedCaseInsensitiveContains(arg) || $0.address.localizedCaseInsensitiveContains(arg)
                    }) else { reply("no such tab"); return }
                    pick(tab, chat: shownChat(browser), browser: browser, done: reply)
                    return
                }
                reply(debug(command, arg, browser: browser))
            }
        }
        // A new chat begun by Albor ("Continue in chat" on a selection's result): the same path as New Chat, a pick
        // and Send. What is in the field stays there.
        center.addObserver(forName: Notification.Name("AlborPanel.ask"), object: nil, queue: .main) { note in
            guard let text = note.userInfo?["text"] as? String, let cli = note.userInfo?["cli"] as? String,
                  let reply = note.userInfo?["reply"] as? @MainActor (Bool) -> Void else { return }
            let panel = note.userInfo?["panel"] as? Int ?? 0
            let window = note.object as? NSWindow
            MainActor.assumeIsolated {
                guard let window, let browser = browser(in: window, panel: panel) else { return }
                reply(true)
                browser.newChat()
                browser.chatHistory = false
                picked(ModelChoice(cli: cli, model: nil, effort: nil), in: browser)
                send(chat: nil, text: text, attachments: [], browser: browser)
            }
        }
        center.addObserver(forName: Notification.Name("AlborPanel.draft"), object: nil, queue: .main) { note in
            guard let text = note.userInfo?["text"] as? String,
                  let reply = note.userInfo?["reply"] as? @MainActor (Bool) -> Void else { return }
            let panel = note.userInfo?["panel"] as? Int ?? 0
            let window = note.object as? NSWindow
            MainActor.assumeIsolated {
                guard let window, let browser = browser(in: window, panel: panel) else { return }
                reply(true)
                draft(text, in: browser)
            }
        }
        center.addObserver(forName: Notification.Name("AlborPanel.siteShown"), object: nil, queue: .main) { note in
            let panel = note.userInfo?["panel"] as? Int ?? 0
            let site = note.userInfo?["site"] as? String
            let window = note.object as? NSWindow
            MainActor.assumeIsolated {
                guard let browser = browser(in: window, panel: panel), let mount = mount(of: browser), mount.site != site else { return }
                mount.site = site
                announce(browser)
            }
        }
        center.addObserver(forName: Notification.Name("AlborPanel.openPicker"), object: nil, queue: .main) { note in
            let panel = note.userInfo?["panel"] as? Int ?? 0
            let window = note.object as? NSWindow
            MainActor.assumeIsolated {
                guard let browser = browser(in: window, panel: panel) else { return }
                ChatModelLine.choose(browser: browser, chat: nil)
            }
        }
    }

    // MARK: debug commands (the same paths as real clicks)

    /// The chat the panel shows now, if any.
    private static func shownChat(_ browser: Browser) -> Chat? {
        guard let id = browser.chatPinned else { return nil }
        return Agents.shared.session(id).map { Agents.shared.chat(of: $0) } ?? Chats.shared.chat(id)
    }

    private static func debug(_ command: String, _ arg: String, browser: Browser) -> String {
        switch command {
        case "pick":
            let parts = arg.split(separator: ":", maxSplits: 1).map(String.init)
            picked(ModelChoice(cli: parts.first, model: parts.count > 1 ? parts[1] : nil, effort: nil), in: browser)
            return "picked \(parts.first ?? "")"
        case "change":
            // yab-change:<mac|claude|codex|gemini>: the shown chat goes on with another AI, as a pick in its picker;
            // with "|retry" its last message is sent again there, as "Continue with …" does; alone it opens the picker.
            guard let chat = shownChat(browser) else { return "no chat" }
            guard !arg.isEmpty else { ChatModelLine.choose(browser: browser, chat: chat); return "picker" }
            let parts = arg.split(separator: "|").map(String.init)
            change(chat, to: ModelChoice(cli: parts[0], model: nil, effort: nil), in: browser, then: parts.count < 2 ? nil : {
                guard let last = chat.items.last(where: { $0.kind == .asked }) else { return }
                retry(chat.id, from: last.id, words: last.text, attachments: [], browser: browser)
            })
            return "change \(arg)"
        case "limit":
            // yab-limit: the shown chat's last turn ends as when a plan runs out (looks only; nothing is sent).
            guard let id = browser.chatPinned, let session = Agents.shared.session(id) else { return "no session" }
            handle(["type": "limit", "text": "Your \(AlborErrorText.agent(session.cli)) plan has reached its limit until 17:00."], chat: id)
            return "limit"
        case "project":
            // yab-project:<name>: that project's screen, made if there is none; yab-project:send|<words> types in its field.
            // yab-project:tell|<words>: the instructions of the project on show.
            if arg.hasPrefix("tell|") {
                guard var project = Projects.shared.project(browser.chatProject) else { return "no project" }
                project.instructions = String(arg.dropFirst(5))
                Projects.shared.update(project)
                return "told"
            }
            // yab-project:about: the card of the project on show.
            if arg == "about" { browser.chatProjectInfo = true; return "about" }
            if arg.hasPrefix("send|") {
                NotificationCenter.default.post(name: ChatProjectScreen.debugSend, object: String(arg.dropFirst(5)))
                return "sent"
            }
            let project = Projects.shared.listed.first { $0.name == arg } ?? Projects.shared.add(name: arg, pinned: true)
            browser.openProject(project.id)
            return "chats in it: " + Chats.shared.of(project: project.id).map(\.title).joined(separator: " | ")
        case "permit":
            // yab-permit:<short|long|type>: a made-up approval on the shown chat (looks only; nothing is sent to any AI).
            guard let chat = shownChat(browser) else { return "no chat" }
            let session = madeUpSession(chat, in: browser)
            let long = arg == "long"
            let answer: @MainActor (Bool) -> Void = { allow in
                handle(["type": "note", "text": allow ? "Made-up question allowed" : "Made-up question not allowed"], chat: chat.id)
                handle(["type": "done"], chat: chat.id)
            }
            var event: [String: Any] = ["type": "approval", "answer": answer,
                                        "words": arg == "type" ? "Type in \u{201C}Trip plan\u{201D} (Google Docs)" : long ? "Click \u{201C}Place the order and start a yearly subscription that renews by itself until you cancel it in your account settings\u{201D}" : "Click \u{201C}Place order\u{201D}",
                                        "detail": arg == "type" ? [(1...60).map { "Day \($0): a made-up line of a long text that was asked for, long enough to wrap in the card." }.joined(separator: "\n")] : long ? (1...25).map { "Line \($0) of 25: a made-up detail about what would happen on this page" } : ["On example.com", "Total $12.00"]]
            if long {
                event["always"] = true
                event["remember"] = { @MainActor (always: Bool) -> Void in answer(always) } as @MainActor (Bool) -> Void
            }
            handle(event, chat: chat.id)
            return "permit \(session.items.count)"
        case "notes":
            // yab-notes: made-up lines with 1, 2 and 3 buttons on the shown chat; a press says so on the line.
            guard let chat = shownChat(browser) else { return "no chat" }
            _ = madeUpSession(chat, in: browser)
            for (number, titles) in [["Undo"], ["Open", "Show in Finder"], ["Forget", "Memory settings", "Show in Finder"]].enumerated() {
                let id = "made-up-\(number)"
                let text = ["Reorganized your tabs", "made-up-report.pdf (12 KB)", "Remembered: a made-up fact, long enough that the buttons go under it"][number]
                let buttons: [[String: Any]] = titles.map { title in
                    let run: @MainActor () -> Void = { handle(["type": "note", "id": id, "text": "Pressed \(title)"], chat: chat.id) }
                    return ["title": title, "run": run]
                }
                handle(["type": "note", "id": id, "text": text, "buttons": buttons], chat: chat.id)
            }
            return "notes"
        case "files":
            // yab-files:<path>|<path>: made-up file lines with those paths on the shown chat (nothing is sent to any AI).
            guard let chat = shownChat(browser) else { return "no chat" }
            let paths = arg.split(separator: "|").map(String.init)
            guard !paths.isEmpty, paths.allSatisfy({ $0.hasPrefix("/") }) else { return "full paths" }
            _ = madeUpSession(chat, in: browser)
            for path in paths {
                let url = URL(fileURLWithPath: path)
                var buttons: [[String: Any]] = [["title": "Show in Finder", "run": { @MainActor () -> Void in
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } as @MainActor () -> Void]]
                // As AlborFileTools.opens: never a kind that could open an app.
                if ["txt", "md", "csv", "json", "html", "pdf", "png"].contains(url.pathExtension.lowercased()) {
                    buttons.insert(["title": "Open", "run": { @MainActor () -> Void in _ = NSWorkspace.shared.open(url) } as @MainActor () -> Void], at: 0)
                }
                handle(["type": "note", "id": "made-up-file-" + url.lastPathComponent, "text": url.lastPathComponent,
                        "file": path, "buttons": buttons], chat: chat.id)
            }
            return "files \(paths.count)"
        case "picture":
            // yab-picture:<path>: a made-up picture line with that file on the shown chat's last turn. Its Save
            // only changes the button; nothing is written or sent.
            guard let chat = shownChat(browser) else { return "no chat" }
            guard arg.hasPrefix("/") else { return "a full path" }
            _ = madeUpSession(chat, in: browser)
            let url = URL(fileURLWithPath: arg)
            let key = "made-up-picture-" + url.lastPathComponent
            func buttons(saved: Bool) -> [[String: Any]] {
                let first: @MainActor () -> Void = saved ? { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    : { changeLine(["chat": chat.id, "id": key, "text": "Picture", "buttons": buttons(saved: true)]) }
                let copy: @MainActor () -> Void = {
                    guard let image = NSImage(contentsOf: url) else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.writeObjects([image])
                }
                return [["title": saved ? "Show in Finder" : "Save", "run": first], ["title": "Copy", "run": copy]]
            }
            handle(["type": "note", "id": key, "text": "Picture", "picture": arg, "buttons": buttons(saved: false)], chat: chat.id)
            return "picture"
        case "look":
            // yab-look:<n>: a click on the newest nth file card (from 1).
            let items = shownChat(browser)?.items ?? []
            let cards = items.indices.filter { items[$0].extra?[savedFile] != nil }
            guard let n = Int(arg), n >= 1, n <= cards.count else { return "no such card (\(cards.count))" }
            let at = cards[cards.count - n]
            guard let path = items[at].extra?[savedFile] else { return "no such card" }
            let start = items[..<at].lastIndex { $0.kind == .asked } ?? 0
            let end = items[at...].firstIndex { $0.kind == .asked } ?? items.count
            look(path, of: files(Array(items[start..<end])), in: browser)
            return "look " + URL(fileURLWithPath: path).lastPathComponent
        case "idea":
            // yab-idea:<1-3>: a click on that suggestion of an empty chat.
            return idea((Int(arg) ?? 0) - 1, in: browser)
        case "doc":
            return testDocument(arg, browser: browser)
        case "artifact":
            // yab-artifact:<open|n>: a click on the newest card, or the nth newest (from 1).
            let cards = artifacts(browser)
            let n = arg == "open" ? 1 : Int(arg) ?? 0
            guard let chat = shownChat(browser), n >= 1, n <= cards.count else { return "no such artifact (\(cards.count))" }
            let ref = cards[cards.count - n]
            artifact("open", ref, chat: chat.id, in: browser)
            return "artifact \(ref.title)"
        case "source":
            // yab-source:<n>: a click on the newest answer's nth source (from 1).
            let list = newestSources(browser)
            guard let n = Int(arg), list.indices.contains(n - 1) else { return "no such source (\(list.count))" }
            open(list[n - 1], in: browser)
            return "source \(list[n - 1].host)"
        case "more":
            // yab-more: opens or closes the ⋯ menu of the panel that came up last.
            guard let more = shownMore else { return "no menu" }
            more.open.toggle()
            return "menu \(more.open ? "open" : "closed")"
        case "web":
            // yab-web:<on|off>: the ⋯ menu's Web search of the shown chat, or the next one.
            let chat = shownChat(browser)
            guard arg == "on" || arg == "off" else { return "on or off" }
            guard web(chat: chat, browser: browser) != nil else { return "no web search switch" }
            setWeb(arg == "on", chat: chat, browser: browser)
            return "web search \(arg)"
        case "site":
            // The same path as a click on a row of the picker's Websites group.
            guard let found = sites.first(where: { $0.id == arg }) else {
                return "no such site (" + sites.map(\.id).joined(separator: ", ") + ")"
            }
            showSite(found.id, in: browser)
            return "site \(found.id)"
        case "set":
            // yab-set:<key>|<number>: an AI setting (albor.ai.<key>) changed inside the app, as its switch does; no number clears it.
            let parts = arg.split(separator: "|", maxSplits: 1).map(String.init)
            guard let key = parts.first, !key.isEmpty else { return "no key" }
            if parts.count > 1, let value = Double(parts[1]) { UserDefaults.standard.set(value, forKey: "albor.ai." + key) }
            else { UserDefaults.standard.removeObject(forKey: "albor.ai." + key) }
            return "set \(arg)"
        case "esc":
            // The Escape key, handed to the panel's window as a real press is (a button's shortcut first).
            guard let window = browser.chatColumnView?.window else { return "no window" }
            for kind in [NSEvent.EventType.keyDown, .keyUp] {
                if let event = NSEvent.keyEvent(with: kind, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                                                charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) {
                    if kind == .keyUp || !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
                }
            }
            return "esc"
        case "key":
            // yab-key:<code>[,shift][,post]: that key handed to the panel's window, as yab-esc does with Escape; post,
            // through the app's queue as the keyboard's own, so what watches keys sees it.
            let parts = arg.split(separator: ",")
            guard let window = browser.chatColumnView?.window, let code = parts.first.flatMap({ UInt16($0) }) else { return "no window" }
            let words = [36: "\r", 53: "\u{1b}", 125: "\u{F701}", 126: "\u{F700}"][Int(code)] ?? ""
            if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: parts.contains("shift") ? .shift : [],
                                            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                            characters: words, charactersIgnoringModifiers: words, isARepeat: false, keyCode: code) {
                if parts.contains("post") { NSApp.postEvent(event, atStart: false) }
                else if !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
            }
            return "key"
        case "click":
            // yab-click:<x>,<y>: a real mouse click at that point of the panel's window, from its top left.
            let at = arg.split(separator: ",").compactMap { Double($0) }
            guard at.count == 2, let window = browser.chatColumnView?.window, let height = window.contentView?.bounds.height else { return "no window" }
            for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let event = NSEvent.mouseEvent(with: kind, location: NSPoint(x: at[0], y: height - at[1]), modifierFlags: [],
                                                  timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                  context: nil, eventNumber: 0, clickCount: 1, pressure: kind == .leftMouseDown ? 1 : 0) {
                    NSApp.postEvent(event, atStart: false)
                }
            }
            return "clicked"
        case "info":
            AlborOrbForce.shared.toggleInfo(for: browser)
            return "info toggled"
        case "orb":
            // yab-orb:<idle|think|step|ask|stuck|auto>: forces the header orb's state (auto: as the chat is).
            return AlborOrbForce.shared.set(arg, for: browser)
        case "insert":
            insert(arg, in: browser)
            return "inserted"
        case "send":
            // With what is in the field, as the Send button does.
            let chat = shownChat(browser)
            let items = browser.chatAttach.items(for: chat?.id)
            browser.chatAttach.menu = false
            browser.chatAttach.clear(for: chat?.id)
            send(chat: chat, text: arg, attachments: items, browser: browser)
            return "sent"
        case "edit":
            // yab-edit:<n>|<words>: your nth message (from 0) said again in these words.
            let parts = arg.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2, let n = Int(parts[0]), let chat = shownChat(browser) else { return "no chat" }
            let asked = chat.items.filter { $0.kind == .asked }
            guard asked.indices.contains(n) else { return "no such message" }
            edit(chat.id, from: asked[n].id, to: parts[1])
            return "edited"
        case "rewind", "branch":
            // yab-rewind:<n>, yab-branch:<n>: the buttons under your nth message (from 0).
            guard let n = Int(arg), let chat = shownChat(browser) else { return "no chat" }
            let asked = chat.items.filter { $0.kind == .asked }
            guard asked.indices.contains(n) else { return "no such message" }
            if command == "rewind" { rewind(chat.id, to: asked[n], in: browser) } else { branch(chat.id, at: asked[n], in: browser) }
            return command
        case "file":
            // yab-file:<absolute path>|<words>: `send` with that file attached.
            let parts = arg.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard let path = parts.first, FileManager.default.fileExists(atPath: path) else { return "no such file" }
            send(chat: shownChat(browser), text: parts.count > 1 ? parts[1] : "",
                 attachments: [.file(URL(fileURLWithPath: path))], browser: browser)
            return "sent"
        case "attach":
            // yab-attach:<absolute path>[|<path>…]: the files into the field, as a person attaching them.
            let paths = arg.split(separator: "|").map(String.init)
            guard !paths.isEmpty, paths.allSatisfy({ $0.hasPrefix("/") && FileManager.default.fileExists(atPath: $0) }) else { return "no such file" }
            attachRefusal = nil
            browser.chatAttach.add(files: paths.map { URL(fileURLWithPath: $0) }, chat: shownChat(browser), browser: browser)
            return attachRefusal ?? "attached"
        case "menu":
            // yab-menu[:<search>]: opens the + menu and gives the rows it shows.
            browser.chatAttach.menuSearch = arg
            browser.chatAttach.menu = true
            return ChatAddMenu.found(arg, chat: shownChat(browser), browser: browser).joined(separator: "\n")
        case "second":
            // The same path as the head's button; with a chat's id, as the button on its card.
            guard canOpenSecond(in: browser) else { return "not offered" }
            openSecond(in: browser, chat: arg.isEmpty ? nil : arg)
            return "opened"
        case "stop":
            guard let id = browser.chatPinned else { return "no chat" }
            return Agents.shared.stop(id) ? "stopped" : "not running"
        case "allow", "deny":
            guard let id = browser.chatPinned, let permit = Agents.shared.session(id)?.permit else { return "no permit" }
            Agents.shared.answer(chat: id, yes: command == "allow", key: permit.key)
            return command
        case "new":
            browser.newChat()
            browser.chatNext = nil
            return "new"
        case "open":
            guard Chats.shared.chat(arg) != nil || Agents.shared.session(arg) != nil else { return "no such chat" }
            browser.keepChat(arg)
            return "opened"
        case "question":
            // yab-question:<rename|archive|delete>: asks it of the shown chat, as its menu does.
            guard let chat = shownChat(browser) else { return "no chat" }
            switch arg {
            case "rename": ChatQuestions.rename(chat)
            case "archive": ChatQuestions.archive(chat) {
                if browser.chatPinned == chat.id { browser.chatPinned = nil }
                Chats.shared.archive(chat.id, true)
            }
            case "delete": ChatQuestions.delete(chat) { browser.deleteChat(chat.id) }
            default: return Questions.shared.current?.title ?? "none"
            }
            return "asked"
        case "answer":
            // yab-answer:<yes|no|=new name>: a press of the card's button, or words typed in its field.
            if arg.hasPrefix("=") { Questions.shared.current?.field?.text = String(arg.dropFirst()); return "typed" }
            Questions.shared.answer(arg == "yes")
            return "answered"
        case "upload":
            browser.chatAttach.pick(chat: shownChat(browser), browser: browser)
            return "upload"
        case "close":
            // The same path as the head's X.
            browser.moveChat(open: false)
            return "closed"
        case "list":
            browser.chatHistory = true
            return "list"
        case "action":
            // Presses the first button on the last line that has one; yab-action:<title>, the last button so named.
            guard let chat = shownChat(browser) else { return "no button" }
            for item in chat.items.reversed() {
                guard let button = actions[item.id]?.buttons.first(where: { arg.isEmpty || $0.title == arg }) else { continue }
                button.run()
                return "pressed " + button.title
            }
            return "no button"
        default:
            return dump(browser)
        }
    }

    /// The shown chat's session, made and hosted as a send would, for the made-up lines of the test words.
    private static func madeUpSession(_ chat: Chat, in browser: Browser) -> Agents.Session {
        let session = Agents.shared.session(chat.id) ?? makeSession(id: chat.id, cli: chat.cli, model: chat.model, from: chat)
        if hosted[chat.id] == nil { hosted[chat.id] = Hosted(window: browser.chatColumnView?.window, browser: browser, panel: panel(of: browser)) }
        return session
    }

    private static func buttonWords(_ item: String) -> String {
        guard let line = actions[item] else { return "" }
        return " [button: " + line.buttons.map(\.title).joined(separator: " | ") + "]"
    }

    /// A file card's line in the dump: the file's name, never its folder.
    private static func fileWords(_ item: ChatItem) -> String {
        item.extra?[savedFile].map { " [file: \(URL(fileURLWithPath: $0).lastPathComponent)]" } ?? ""
    }

    private static func dump(_ browser: Browser) -> String {
        let choice = browser.chatChoice
        let slot = mount(of: browser)
        var out = ["panel: \(slot?.panel ?? 0)"]
        out.append("website: " + (slot?.site ?? "-"))
        out.append("mic slot: " + (slot?.mic?.window != nil && (slot?.micWidth ?? 0) > 0 ? "present (width \(Int(slot?.micWidth ?? 0)))" : "absent"))
        out.append("draft: " + browser.chatAttach.words(for: browser.chatID).replacingOccurrences(of: "\n", with: " / "))
        out.append("elsewhere: \(shownElsewhere(browser) ? "yes (note shown)" : "no")")
        let holder = browser.chatColumnView?.window?.firstResponder
        let inside = (holder as? NSView).map { view in browser.chatColumnView.map { view.isDescendant(of: $0) } ?? false } ?? false
        out.append("keyboard: \(inside ? "chat" : holder.map { String(describing: type(of: $0)) } ?? "-")")
        out.append("picker: cli=\(choice.cli ?? "-") model=\(choice.model ?? "-")")
        let entry = entries.map { "\($0.cli)=\($0.ready ? "ready" : "off")" }.joined(separator: " ")
        out.append("entries: " + entry)
        let id = browser.chatPinned
        let front = browser.chatID == nil ? frontTab(in: browser) : nil
        out.append("ideas: " + (front.map { ideas(for: $0, in: browser).joined(separator: " | ") } ?? "-"))
        out.append("tab chips: " + browser.chatAttach.items(for: browser.chatID).compactMap(\.hostTab).map(\.host).joined(separator: " "))
        out.append("shown: \(id ?? "(new chat)")")
        out.append("web search: " + (web(chat: shownChat(browser), browser: browser).map { $0 ? "on" : "off" } ?? "-"))
        // Never an address's query.
        out.append("sources: " + newestSources(browser).map { $0.host + $0.url.path() }.joined(separator: " | "))
        if let id, let session = Agents.shared.session(id) {
            out.append("session: state=\(session.state.rawValue) cli=\(session.cli) items=\(session.items.count)")
            out.append("permit: " + (session.permit.map { $0.question + (($0.detail.isEmpty) ? "" : " | " + $0.detail.replacingOccurrences(of: "\n", with: " / ")) } ?? "-"))
            out.append("transcript:")
            for item in session.items {
                let label = item.name.isEmpty ? item.kind.rawValue : item.kind.rawValue + "/" + item.name
                out.append("  [\(label) \(item.state.rawValue)] " + String(item.text.prefix(200)).replacingOccurrences(of: "\n", with: " ") + fileWords(item) + buttonWords(item.id))
            }
        } else if let id, let chat = Chats.shared.chat(id) {
            out.append("session: none (kept chat, cli=\(chat.cli), items=\(chat.items.count))")
            for item in chat.items {
                let label = item.name.isEmpty ? item.kind.rawValue : item.kind.rawValue + "/" + item.name
                out.append("  [\(label)] " + String(item.text.prefix(200)).replacingOccurrences(of: "\n", with: " ") + fileWords(item) + buttonWords(item.id))
            }
        }
        // Count and pixel sizes only: nothing of a picture.
        let made = shownChat(browser).map { madePictures(Agents.shared.session($0.id)?.items ?? $0.items) } ?? []
        out.append("pictures: \(made.count) " + made.map { AlborPictureView.pixels($0).map { "\(Int($0.width))x\(Int($0.height))" } ?? "gone" }.joined(separator: " "))
        let cards = artifacts(browser), isDocument = { (ref: ArtifactRef) in ref.id?.hasPrefix("doc-") == true }
        out.append("artifacts: " + cards.filter { !isDocument($0) }.map { "\($0.title) (version \($0.seq))" }.joined(separator: " | "))
        out.append("documents: " + cards.filter(isDocument).map { "\($0.title) (\($0.icon ?? "-"))" }.joined(separator: " | "))
        out.append("history:")
        for chat in Chats.shared.all { out.append("  \(chat.id) | \(chat.title) | \(chat.cli)\(chat.pinned ? " | pinned" : "")\(chat.archived == true ? " | archived" : "")") }
        return out.joined(separator: "\n")
    }
}

/// Draws nothing: lets Albor's tutorial find the field, by its identifier, with its corner.
struct AlborFieldMark: NSViewRepresentable {
    let radius: CGFloat
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.identifier = NSUserInterfaceItemIdentifier("albor.ask-box")
        view.wantsLayer = true
        view.setAccessibilityElement(false)
        return view
    }
    func updateNSView(_ view: NSView, context: Context) { view.layer?.cornerRadius = radius }
}
