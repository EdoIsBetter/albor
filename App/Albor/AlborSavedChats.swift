// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSavedChats.swift
//  Albor
//
//  Saved chats (owner, 20 Dec 2026): Albor AI's and Your AI's chats kept as one JSON file each in
//  `<Application Support>/<bundle id>/Chats/`, written a moment after each change, off the main thread.
//  Chats from private windows never come here.
//
//  Adapted from Yab (Apache-2.0): Sources/Fast/Chat.swift `Chats` (keep, save, flush, archiveOld, pin,
//  rename, remove), `Chat.title(from:)`, `Chat.stale`, `Chat.listed`, `keepingMetadata`. See THIRD_PARTY_NOTICES.md.
//

import Foundation

// MARK: - One saved chat

/// A web page the AI opened (or cited) for an answer.
struct AlborSource: Codable, Equatable {
    var url: String
    var title: String? = nil

    /// Adds the page to `list`, once per address (its #part aside). Web pages only.
    static func add(_ url: String, title: String? = nil, to list: inout [AlborSource]) {
        func page(_ url: String) -> String { String(url.prefix { $0 != "#" }) }
        guard let scheme = URL(string: url)?.scheme?.lowercased(), scheme == "http" || scheme == "https",
              !list.contains(where: { page($0.url) == page(url) }) else { return }
        list.append(AlborSource(url: url, title: title?.isEmpty == false ? title : nil))
    }

    /// Albor AI's citations as sources; nil when there are none.
    static func of(_ citations: [URLCitation]) -> [AlborSource]? {
        var list: [AlborSource] = []
        for citation in citations { add(citation.url, title: citation.title, to: &list) }
        return list.isEmpty ? nil : list
    }
}

/// One line of a Your AI chat, as written to disk (AlborChatEntry's kind as its word).
struct AlborSavedEntry: Codable, Equatable {
    var id: String
    var kind: String
    var text: String
    /// A "Remembered:" line's undo (missing in older files).
    var memory: [AlborMemoryWrite]? = nil
    /// A saved-file line's file (missing in older files).
    var path: String? = nil
    /// A question's file chips, as the panel labels them (missing in older files).
    var attached: [String]? = nil
    /// When it was said (missing in older files).
    var at: Date? = nil
    /// An answer's web pages (missing in older files).
    var sources: [AlborSource]? = nil
}

/// One message of an Albor AI chat, as written to disk. Runtime-only parts (tab undo, found tabs) stay out.
struct AlborSavedMessage: Codable, Equatable {
    var role: String
    var content: String
    var timestamp: Date
    var citations: [URLCitation] = []
    var usedWebSearch: Bool = false
    /// The turn failed: an error, not an answer (missing in older files).
    var failed: Bool? = nil
    /// A question's file chips, as the panel labels them (missing in older files).
    var attached: [String]? = nil
}

struct AlborSavedChat: Codable, Identifiable, Equatable {
    static let alborKind = "albor"
    static let yoursKind = "yours"

    var id: String
    /// "albor" (Albor AI, on this Mac) or "yours" (Your AI, on a plan).
    var kind: String
    /// Your AI: the plan the chat is on now (AlborPlan id: claude, codex, agy).
    var plan: String?
    var title: String
    /// The person's own name for it; kept across saves.
    var titleOverride: String?
    var created: Date
    var updated: Date
    var pinned = false
    var archived: Bool?
    /// Your AI's transcript.
    var entries: [AlborSavedEntry] = []
    /// Albor AI's transcript.
    var messages: [AlborSavedMessage] = []
    /// Your AI: each plan's own conversation id (Claude `session_id`, Codex thread, agy conversation),
    /// so the next message carries on there; and how many entries that conversation had seen.
    var resume: [String: String] = [:]
    var resumeAt: [String: Int] = [:]
    /// Your AI: the files the person attached to this chat (real paths), so a reopened chat can still read them.
    var files: [String]? = nil
    /// A few words for the chat, said by the model on this Mac (missing in older files).
    var shortName: String? = nil
    /// The chat's web search switch; missing is on (Albor AI: the person's own setting).
    var web: Bool? = nil
    /// The project of the AI panel it is in.
    var project: String? = nil
    /// An answer came while the chat wasn't on show, and it hasn't been opened since.
    var unread: Bool? = nil

    var isArchived: Bool { archived == true }
    var isAlbor: Bool { kind == Self.alborKind }

    /// "Albor AI", or the plan's name.
    var label: String {
        isAlbor ? "Albor AI" : (plan.flatMap { AlborPlan.of($0)?.name } ?? "Your AI")
    }

    /// A few words for a chat with no title of its own: the start of what was first asked (Yab `Chat.title(from:)`).
    static func title(from asked: String) -> String {
        let line = asked.split(whereSeparator: \.isNewline).first.map(String.init) ?? asked
        var words = line.trimmingCharacters(in: .whitespaces)
        // A file sent with no words: the chat is called by the file's name.
        if words.hasPrefix("Attached: "), let end = words.range(of: " (file id ") {
            words = String(words[..<end.lowerBound].dropFirst("Attached: ".count))
        }
        return words.count > 60 ? String(words.prefix(59)).trimmingCharacters(in: .whitespaces) + "\u{2026}" : words
    }

    /// Gone that long untouched, and neither pinned nor put away already (Yab `Chat.stale`).
    func stale(now: Date = Date(), after wait: TimeInterval) -> Bool {
        !pinned && !isArchived && now.timeIntervalSince(updated) >= wait
    }

    /// What the person did to it (pin, archive, rename) comes from the stored copy, not the live chat.
    func keepingMetadata(from old: AlborSavedChat?) -> AlborSavedChat {
        guard let old else { return self }
        var chat = self
        chat.pinned = old.pinned
        chat.archived = old.archived
        chat.titleOverride = old.titleOverride
        chat.created = old.created
        chat.shortName = old.shortName
        chat.web = old.web
        chat.project = old.project
        chat.unread = old.unread
        if let title = old.titleOverride ?? old.shortName { chat.title = title }
        return chat
    }

    /// The same words, ids and plan, whatever the metadata (to skip a save that changes nothing).
    func sameContent(as other: AlborSavedChat) -> Bool {
        kind == other.kind && plan == other.plan && entries == other.entries && messages == other.messages
            && resume == other.resume && resumeAt == other.resumeAt && files == other.files
    }

    /// The same chat for another AI: Albor AI and the plans keep a chat in their own forms. Questions, answers and errors
    /// go across; a plan's steps and its own conversation don't, so the next plan is told the words so far.
    @MainActor func moved(toPlan plan: String?) -> AlborSavedChat {
        guard isAlbor != (plan == nil) else { return self }
        var chat = self
        chat.kind = plan == nil ? Self.alborKind : Self.yoursKind
        chat.plan = plan
        chat.resume = [:]
        chat.resumeAt = [:]
        if plan == nil {
            chat.messages = entries.compactMap { entry in
                guard ["user", "answer", "error"].contains(entry.kind) else { return nil }
                let asked = entry.kind == "user"
                // The panel's own stand-in for files sent with no words (ChatAttachment.noWords).
                let words = asked && entry.attached != nil ? AlborClaudeChat.shownWords(entry.text) : entry.text
                return AlborSavedMessage(role: asked ? "user" : "assistant",
                                         content: words.isEmpty ? "Look at what I attached and tell me what matters." : words,
                                         timestamp: entry.at ?? updated,
                                         citations: (entry.sources ?? []).map { URLCitation(url: $0.url, title: $0.title, content: nil, startIndex: 0, endIndex: 0) },
                                         failed: entry.kind == "error" ? true : nil, attached: entry.attached)
            }
            chat.entries = []
        } else {
            chat.entries = messages.enumerated().map { index, message in
                AlborSavedEntry(id: "\(id)-\(index)", kind: message.role == "user" ? "user" : message.failed == true ? "error" : "answer",
                                text: message.content, attached: message.attached, at: message.timestamp, sources: AlborSource.of(message.citations))
            }
            chat.messages = []
        }
        return chat
    }

    /// Pinned first, then the newest (Yab `Chat.listed`).
    static func listed(_ chats: [AlborSavedChat]) -> [AlborSavedChat] {
        chats.sorted { $0.pinned == $1.pinned ? $0.updated > $1.updated : $0.pinned }
    }

    /// A line for the debug dump: no words of the conversation, only its shape.
    var summary: String {
        let resumes = resume.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ",")
        return "id=\(id) kind=\(kind) plan=\(plan ?? "-") title=\(title) pinned=\(pinned) archived=\(isArchived) "
            + "entries=\(isAlbor ? messages.count : entries.count) resume=[\(resumes)] updated=\(updated)"
    }
}

// MARK: - The store

/// Every saved chat, newest first. Read once from `Chats/` at launch, written a moment after each
/// change (Yab `Chats`).
@MainActor @Observable
final class AlborSavedChats {
    static let shared = AlborSavedChats()

    private(set) var all: [AlborSavedChat] = []
    private(set) var loaded = false
    @ObservationIgnored private var waiting: [String: AlborSavedChat] = [:]
    @ObservationIgnored private var writing = false
    @ObservationIgnored private var early: [String: String] = [:]
    @ObservationIgnored private var earlyWeb: [String: Bool] = [:]
    @ObservationIgnored private var earlyProject: [String: String] = [:]
    @ObservationIgnored private var isPrivateWindow: (UUID) -> Bool = { _ in true }   // until configured: nothing is written
    nonisolated private static let disk = DispatchQueue(label: "albor.chats", qos: .utility)
    @ObservationIgnored private let storage: URL

    /// Untouched this long, not pinned: put away at load. Never deleted.
    static let archiveAfter: TimeInterval = 30 * 24 * 3600

    nonisolated static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "org.alborbrowser.albor", isDirectory: true)
            .appendingPathComponent("Chats", isDirectory: true)
    }

    init(folder: URL = AlborSavedChats.folder) { storage = folder }

    /// Tells the store how to tell a private window. Call once at launch.
    func configure(isPrivate: @escaping (UUID) -> Bool) { isPrivateWindow = isPrivate }

    /// Whether this window is private; a window that can't be found counts as private (fails closed).
    func isPrivate(window: UUID) -> Bool { isPrivateWindow(window) }

    func chat(_ id: String?) -> AlborSavedChat? {
        guard let id else { return nil }
        return all.first { $0.id == id }
    }

    /// The chats on disk, read off the main thread; those untouched for a month put away.
    func load() {
        guard !loaded else { return }
        loaded = true
        let folder = storage
        Self.disk.async {
            let found = Self.read(folder)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    // Anything kept since loading began is newer than the disk.
                    var merged = self.all
                    var seen = Set(merged.map(\.id))
                    for chat in found where seen.insert(chat.id).inserted { merged.append(chat) }
                    self.all = merged.sorted { $0.updated > $1.updated }
                    self.archiveOld()
                }
            }
        }
    }

    nonisolated private static func read(_ folder: URL) -> [AlborSavedChat] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var out: [AlborSavedChat] = []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file), let chat = try? decoder.decode(AlborSavedChat.self, from: data) else { continue }
            out.append(chat)
        }
        return out.sorted { $0.updated > $1.updated }
    }

    /// A chat as it is now, first in the list, on disk a moment later. Its metadata stays the stored one;
    /// words added to a chat put away bring it back to the list.
    func keep(_ incoming: AlborSavedChat) {
        let old = chat(incoming.id)
        var chat = incoming.keepingMetadata(from: old)
        if old == nil, let name = early.removeValue(forKey: chat.id) {
            chat.shortName = name
            chat.title = name
        }
        if old == nil, let on = earlyWeb.removeValue(forKey: chat.id) { chat.web = on }
        if old == nil, let project = earlyProject.removeValue(forKey: chat.id) { chat.project = project }
        if let old, old.sameContent(as: chat) { return }
        chat.updated = Date()
        if old != nil { chat.archived = nil }
        all.removeAll { $0.id == chat.id }
        all.insert(chat, at: 0)
        save(chat)
    }

    /// Every chat gone untouched past a month, into Archived. At load; nothing is deleted.
    func archiveOld(now: Date = Date()) {
        for index in all.indices where all[index].stale(now: now, after: Self.archiveAfter) {
            all[index].archived = true
            save(all[index])
        }
    }

    func archive(_ id: String, _ on: Bool) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index].archived = on ? true : nil
        save(all[index])
    }

    func pin(_ id: String, _ on: Bool) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index].pinned = on
        save(all[index])
    }

    func rename(_ id: String, _ title: String) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index].title = title
        all[index].titleOverride = title
        save(all[index])
    }

    /// The model's short name for a chat; a name the person typed stays. One said before the chat is stored
    /// waits in memory for it (a private chat never is).
    func shorten(_ id: String, _ name: String) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { early[id] = name; return }
        guard all[index].titleOverride == nil else { return }
        all[index].title = name
        all[index].shortName = name
        save(all[index])
    }

    /// The chat's web search switch. One set before the chat is stored waits for it, as a short name does.
    func setWeb(_ id: String, _ on: Bool) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { earlyWeb[id] = on; return }
        guard all[index].web != on else { return }
        all[index].web = on
        save(all[index])
    }

    /// Into a project, or out of one (nil). One begun in a project is there before it is stored.
    func setProject(_ id: String, _ project: String?) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { earlyProject[id] = project; return }
        guard all[index].project != project else { return }
        all[index].project = project
        save(all[index])
    }

    /// Unread, or read (the panel says which: AlborHost.seen).
    func setUnread(_ id: String, _ on: Bool) {
        guard let index = all.firstIndex(where: { $0.id == id }), (all[index].unread == true) != on else { return }
        all[index].unread = on ? true : nil
        save(all[index])
    }

    func remove(_ id: String) {
        early[id] = nil
        earlyWeb[id] = nil
        earlyProject[id] = nil
        all.removeAll { $0.id == id }
        waiting[id] = nil
        AlborArtifacts.shared.forget(chat: id)
        AlborPictures.forget(chat: id)
        guard Self.safe(id) else { return }
        let file = storage.appendingPathComponent(id + ".json")
        Self.disk.async { try? FileManager.default.removeItem(at: file) }
    }

    /// One write a second at most: changes meanwhile go out together.
    private func save(_ chat: AlborSavedChat) {
        waiting[chat.id] = chat
        guard !writing else { return }
        writing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                let batch = Array(self.waiting.values)
                self.waiting = [:]
                self.writing = false
                let folder = self.storage
                Self.disk.async { Self.write(batch, to: folder) }
            }
        }
    }

    /// Writes what is waiting and returns when it is on disk (at quit).
    func flushSync() {
        let batch = Array(waiting.values)
        waiting = [:]
        let folder = storage
        Self.disk.sync { Self.write(batch, to: folder) }
    }

    /// An id that can only name a file in the folder.
    nonisolated private static func safe(_ id: String) -> Bool {
        !id.isEmpty && !id.contains("/") && !id.contains("\\") && !id.hasPrefix(".")
    }

    nonisolated private static func write(_ chats: [AlborSavedChat], to folder: URL) {
        guard !chats.isEmpty else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        for chat in chats where safe(chat.id) {
            guard let data = try? encoder.encode(chat) else { continue }
            try? data.write(to: folder.appendingPathComponent(chat.id + ".json"), options: .atomic)
        }
    }

    /// The debug dump's text.
    var dump: String {
        AlborSavedChat.listed(all).map(\.summary).joined(separator: "\n")
    }
}

// MARK: - What each panel shows

/// Whether a panel shows its chat or the list of saved chats, per window and panel.
@MainActor @Observable
final class AlborChatListState {
    private static var states: [String: AlborChatListState] = [:]
    static func of(_ window: UUID, panel: Int) -> AlborChatListState {
        let id = "\(window.uuidString)/\(panel)"
        if let state = states[id] { return state }
        let state = AlborChatListState()
        states[id] = state
        return state
    }

    /// The list is showing instead of the chat.
    var showing = false
    var showArchived = false
    /// A line under the list: why a chat didn't open.
    var note: String?
}
