// Licensed under GPL-3.0. See LICENSE.
//
//  AlborNotesStore.swift
//  Albor
//
//  The notes (owner, 23 Dec 2026): as many as you like for each space, site or page, filed in folders of
//  your own, with pin and archive, as the AI panel keeps its chats. One JSON file in Application Support.
//
//  A note is plain text plus runs that say how it looks. Lists are part of the text itself ("•", "1.", "☐",
//  "☑", then a tab; a tab before it for each level). `markdown(of:)` and `setMarkdown` are the way in and out
//  for anything that reads or writes a note from outside the editor: Ramble, and the AIs.
//

import AppKit
import Observation

// MARK: - A note

enum AlborNoteKind: String, Codable, CaseIterable { case title, heading, quote }

struct AlborNoteTraits: OptionSet, Codable, Hashable {
    let rawValue: Int
    static let bold = Self(rawValue: 1)
    static let italic = Self(rawValue: 2)
    static let underline = Self(rawValue: 4)
    static let strike = Self(rawValue: 8)
}

/// How a stretch of the note looks, in UTF-16 units. Plain body text has none.
struct AlborNoteRun: Codable, Equatable {
    var at: Int
    var count: Int
    var kind: AlborNoteKind?
    var traits: AlborNoteTraits = []
}

struct AlborNote: Codable, Identifiable, Equatable {
    var id: String
    /// What it is attached to: "site:<host>" or "page:<address>"; nil for none. Up to 24 Dec 2026 every note had one,
    /// "space:<id>" too: those are read as attached to nothing (`attached`).
    var place: String?
    var folder: String?
    /// The person's own name for it; without one it goes by its first line.
    var name: String?
    var text = ""
    var runs: [AlborNoteRun] = []
    /// What a lecture recorded into this note heard, apart from the person's own words. Nil: none was.
    var transcript: String?
    var transcriptRuns: [AlborNoteRun]?
    var created = Date()
    var updated = Date()
    var pinned = false
    var archived = false

    /// The site or page it comes back with.
    var attached: String? { place.flatMap { $0.hasPrefix("space:") ? nil : AlborNotesPlace.tidy($0) } }

    /// The person's own; where there are none, the transcript's.
    private func lines(limit: Int) -> [String] {
        let own = Self.lines(text, limit: limit)
        return own.isEmpty ? Self.lines(transcript ?? "", limit: limit) : own
    }

    /// Cards need at most a title and four lines, even for a long transcript.
    private static func lines(_ text: String, limit: Int) -> [String] {
        var result: [String] = []
        var rest = text[...]
        while !rest.isEmpty {
            let end = rest.firstIndex(where: \.isNewline) ?? rest.endIndex
            if end != rest.startIndex {
                let line = AlborNoteList.plain(String(rest[..<end])).trimmingCharacters(in: .whitespaces)
                if !line.isEmpty { result.append(line) }
            }
            guard result.count < limit, end != rest.endIndex else { break }
            rest = rest[rest.index(after: end)...]
        }
        return result
    }

    var title: String {
        guard let line = name ?? lines(limit: 1).first else { return "New note" }
        return line.prefix(61).count > 60 ? line.prefix(59).trimmingCharacters(in: .whitespaces) + "…" : line
    }

    /// What follows the title, for its card.
    var preview: String {
        let skip = name == nil ? 1 : 0
        return lines(limit: skip + 4).dropFirst(skip).joined(separator: " ")
    }

    /// A note a lecture was recorded into is never cleared away, whatever else it holds.
    var isBlank: Bool { name == nil && transcript == nil && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

struct AlborNoteFolder: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var created = Date()
    /// Its face and colour (YabProjectCircle). Folders made before 24 Dec 2026 have none.
    var emoji: String?
    var tint: String?
}

// MARK: - The store

@MainActor @Observable
final class AlborNotesStore {
    static let shared = AlborNotesStore()

    private struct File: Codable {
        var version = 1
        var notes: [AlborNote] = []
        var folders: [AlborNoteFolder] = []
        var current: [String: String] = [:]
        var last: String?
    }

    private(set) var notes: [AlborNote] = []
    private(set) var folders: [AlborNoteFolder] = []
    /// The note each site and page opens: the last one open there. And the last one open anywhere.
    private var current: [String: String] = [:]
    private var last: String?
    // One writer per store keeps atomic replacements in edit order.
    @ObservationIgnored private let writer = DispatchQueue(label: "Albor.notes.write", qos: .utility)
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    private static let directory: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "org.alborbrowser.albor", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    private static let fileURL = directory.appendingPathComponent("AlborNotes.json")
    /// One plain note for each place, up to 0.4.25. Read once and left as it was.
    private static let oldURL = directory.appendingPathComponent("notes.json")

    private init() {
        if let data = try? Data(contentsOf: Self.fileURL) {
            if let file = try? JSONDecoder().decode(File.self, from: data) {
                notes = file.notes.filter { !$0.isBlank }
                folders = file.folders
                current = file.current
                last = file.last
            } else {
                // Never write over a file that can't be read.
                let aside = "AlborNotes-unreadable-\(Int(Date().timeIntervalSince1970)).json"
                try? FileManager.default.moveItem(at: Self.fileURL, to: Self.directory.appendingPathComponent(aside))
            }
        } else if let data = try? Data(contentsOf: Self.oldURL),
                  let old = try? JSONDecoder().decode([String: String].self, from: data) {
            notes = old.map { AlborNote(id: UUID().uuidString, place: $0.key, text: $0.value) }
            save()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let store = AlborNotesStore.shared
                if store.saveTask != nil {
                    store.saveTask?.cancel()
                    store.write()
                }
                // Also drain a pending write if its debounce has already fired.
                store.writer.sync {}
            }
        }
    }

    // MARK: Reading

    func note(_ id: String?) -> AlborNote? { id.flatMap { id in notes.first { $0.id == id } } }
    func folder(_ id: String?) -> AlborNoteFolder? { id.flatMap { id in folders.first { $0.id == id } } }

    /// The notes attached to any of these places, newest first.
    func notes(attachedTo places: [String]) -> [AlborNote] {
        guard !places.isEmpty else { return [] }
        return notes.filter { note in !note.archived && !note.isBlank && note.attached.map(places.contains) == true }
            .sorted { $0.updated > $1.updated }
    }

    /// The note a site or page opens: the last one open there, else its newest.
    func current(for place: String) -> AlborNote? {
        let there = notes(attachedTo: [place])
        return there.first { $0.id == current[place] } ?? there.first
    }

    /// The last note open anywhere, else the newest.
    var lastOpen: AlborNote? {
        if let note = note(last), !note.archived { return note }
        return notes.filter { !$0.archived && !$0.isBlank }.max { $0.updated < $1.updated }
    }

    /// Pinned first, then newest first. `query` looks through names and words, in every folder.
    func list(folder: String? = nil, archived: Bool = false, query: String = "") -> [AlborNote] {
        let terms = query.lowercased().split(separator: " ")
        return notes.filter { note in
            guard note.archived == archived, !note.isBlank else { return false }
            if !terms.isEmpty {
                let words = (note.title + " " + note.text + " " + (note.transcript ?? "")).lowercased()
                return terms.allSatisfy { words.contains($0) }
            }
            return archived || note.folder == folder
        }
        .sorted { ($0.pinned ? 1 : 0, $0.updated) > ($1.pinned ? 1 : 0, $1.updated) }
    }

    /// The person's own words: what edits read and write.
    func markdown(of id: String) -> String? { note(id).map { AlborNoteMarkdown.write($0.text, $0.runs) } }

    /// The transcript too, for an AI that only reads.
    func whole(of id: String) -> String? {
        note(id).map { note in
            let own = AlborNoteMarkdown.write(note.text, note.runs)
            guard let transcript = note.transcript, !transcript.isEmpty else { return own }
            return (own.isEmpty ? "" : own + "\n\n") + "## Transcript\n" + AlborNoteMarkdown.write(transcript, note.transcriptRuns ?? [])
        }
    }

    // MARK: Writing

    @discardableResult
    func create(markdown: String = "", name: String? = nil, place: String? = nil, folder: String? = nil) -> AlborNote {
        let (text, runs) = AlborNoteMarkdown.read(markdown)
        let note = AlborNote(id: UUID().uuidString, place: place, folder: folder, name: name, text: text, runs: runs)
        notes.append(note)
        save()
        return note
    }

    func setMarkdown(_ markdown: String, of id: String) {
        let (text, runs) = AlborNoteMarkdown.read(markdown)
        change(id) { $0.text = text; $0.runs = runs; $0.updated = Date() }
    }

    func append(markdown: String, to id: String) {
        guard let old = self.markdown(of: id) else { return }
        setMarkdown(old + (old.isEmpty || old.hasSuffix("\n") ? "" : "\n") + markdown, of: id)
    }

    /// Adds a lecture's words to the end of a note's transcript, the `bold` ones bold. Its open view adds them at once
    /// (AlborNoteTextView.extend), so what is selected and the scroll stay.
    func extendTranscript(_ id: String, with words: String, bold: NSRange? = nil) {
        guard let old = note(id) else { return }
        let end = old.transcript?.utf16.count ?? 0
        change(id) {
            if let bold { $0.transcriptRuns = ($0.transcriptRuns ?? []) + [AlborNoteRun(at: end + bold.location, count: bold.length, traits: .bold)] }
            $0.transcript = ($0.transcript ?? "") + words
            $0.updated = Date()
        }
        NotificationCenter.default.post(name: Self.extended, object: id + "#transcript", userInfo: ["words": words, "bold": bold as Any])
    }
    /// An empty one as a lecture begins; none when nothing came of it.
    func setTranscript(_ id: String, _ transcript: String?) { change(id) { $0.transcript = transcript; $0.transcriptRuns = nil } }
    static let extended = Notification.Name("AlborNoteExtended")

    /// What the editor holds. The first words in an empty one make the note.
    func write(_ text: String, _ runs: [AlborNoteRun], to id: String, place: String?, folder: String?) {
        if note(id) == nil {
            guard !text.isEmpty else { return }
            notes.append(AlborNote(id: id, place: place, folder: folder))
            if let place { current[place] = id }
            last = id
        }
        change(id) {
            guard $0.text != text || $0.runs != runs else { return }
            $0.text = text; $0.runs = runs; $0.updated = Date()
        }
    }

    func rename(_ id: String, _ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        change(id) { $0.name = name.isEmpty ? nil : name }
    }

    /// A name typed over the title. On a new note it makes the note, as the first words do.
    func name(_ id: String, _ name: String, place: String?, folder: String?) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if note(id) == nil {
            guard !name.isEmpty else { return }
            notes.append(AlborNote(id: id, place: place, folder: folder))
            if let place { current[place] = id }
            last = id
        }
        rename(id, name)
    }

    func pin(_ id: String, _ on: Bool) { change(id) { $0.pinned = on } }
    func archive(_ id: String, _ on: Bool) { change(id) { $0.archived = on } }
    func move(_ id: String, toFolder folder: String?) { change(id) { $0.folder = folder } }
    func delete(_ id: String) { notes.removeAll { $0.id == id }; save() }

    /// Puts a note back as it was (Undo), even after it was deleted.
    func put(_ note: AlborNote) {
        if let at = notes.firstIndex(where: { $0.id == note.id }) { notes[at] = note } else { notes.append(note) }
        save()
    }

    /// It is the one open now: what Notes, and its site or page, open next.
    func opened(_ id: String) {
        guard let note = note(id) else { return }
        guard last != id || note.attached.map({ current[$0] != id }) == true else { return }
        last = id
        if let place = note.attached { current[place] = id }
        save()
    }

    /// To a site or a page, or to nothing (nil).
    func attach(_ id: String, to place: String?) {
        if let place { current[place] = id }
        change(id) { $0.place = place }
    }

    @discardableResult
    func createFolder(_ name: String, emoji: String? = nil, tint: String? = nil) -> AlborNoteFolder {
        let folder = AlborNoteFolder(id: UUID().uuidString, name: name, emoji: emoji, tint: tint)
        folders.append(folder)
        save()
        return folder
    }

    func renameFolder(_ id: String, _ name: String) {
        guard let at = folders.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        folders[at].name = name
        save()
    }

    func setFolderIcon(_ id: String, _ icon: String) {
        guard let at = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[at].emoji = icon
        save()
    }

    /// The folder goes; its notes stay, outside any folder.
    func deleteFolder(_ id: String) {
        folders.removeAll { $0.id == id }
        for at in notes.indices where notes[at].folder == id { notes[at].folder = nil }
        save()
    }

    // MARK: Saving

    private func change(_ id: String, _ edit: (inout AlborNote) -> Void) {
        guard let at = notes.firstIndex(where: { $0.id == id }) else { return }
        var note = notes[at]
        edit(&note)
        guard note != notes[at] else { return }
        notes[at] = note
        save()
    }

    /// Shortly after the last change.
    private func save() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            write()
        }
    }

    private func write() {
        saveTask = nil
        let snapshot = File(notes: notes, folders: folders, current: current, last: last)
        let url = Self.fileURL
        writer.async {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}

// MARK: - Lists

/// A list item's start: a tab for each level, its mark, a tab.
enum AlborNoteList: Equatable {
    case bullet, number(Int), check(Bool)

    var mark: String {
        switch self {
        case .bullet: "•"
        case .number(let n): "\(n)."
        case .check(let done): done ? "☑" : "☐"
        }
    }

    /// The same kind of list, whatever the number or the tick.
    func isLike(_ other: AlborNoteList?) -> Bool {
        switch (self, other) {
        case (.bullet, .bullet), (.number, .number), (.check, .check): true
        default: false
        }
    }

    struct Start { var level: Int; var list: AlborNoteList; var length: Int }

    static func start(of line: String) -> Start? {
        let level = line.prefix { $0 == "\t" }.count
        let rest = line.dropFirst(level)
        guard let tab = rest.firstIndex(of: "\t") else { return nil }
        let mark = String(rest[..<tab])
        let list: AlborNoteList
        switch mark {
        case "•": list = .bullet
        case "☐": list = .check(false)
        case "☑": list = .check(true)
        default:
            guard mark.hasSuffix("."), mark.count < 6, let n = Int(mark.dropLast()), n >= 0 else { return nil }
            list = .number(n)
        }
        return Start(level: level, list: list, length: level + mark.utf16.count + 1)
    }

    static func plain(_ line: String) -> String {
        guard let start = start(of: line) else { return line }
        return String(decoding: Array(line.utf16).dropFirst(start.length), as: UTF16.self)
    }
}

// MARK: - Markdown

enum AlborNoteMarkdown {
    static func read(_ markdown: String) -> (String, [AlborNoteRun]) {
        var text = "", length = 0
        var runs: [AlborNoteRun] = []
        func add(_ words: String, _ kind: AlborNoteKind?, _ traits: AlborNoteTraits) {
            guard !words.isEmpty else { return }
            let count = words.utf16.count
            if kind != nil || !traits.isEmpty {
                if let last = runs.last, last.at + last.count == length, last.kind == kind, last.traits == traits {
                    runs[runs.count - 1].count += count
                } else {
                    runs.append(AlborNoteRun(at: length, count: count, kind: kind, traits: traits))
                }
            }
            text += words
            length += count
        }
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        for (i, line) in lines.enumerated() {
            let (start, kind, rest) = head(of: line)
            add(start, kind, [])
            for (words, traits) in inline(rest) { add(words, kind, traits) }
            if i < lines.count - 1 { add("\n", kind, []) }
        }
        return (text, runs)
    }

    /// A line's list mark or kind, and what is left of it.
    private static func head(of line: String) -> (String, AlborNoteKind?, Substring) {
        if AlborNoteList.start(of: line) != nil {   // already the editor's own mark
            let tab = line.lastIndex(of: "\t")!
            return (String(line[...tab]), nil, line[line.index(after: tab)...])
        }
        let hashes = line.prefix { $0 == "#" }.count
        if (1...6).contains(hashes), line.dropFirst(hashes).hasPrefix(" ") {
            return ("", hashes == 1 ? .title : .heading, line.dropFirst(hashes + 1))
        }
        if line.hasPrefix("> ") { return ("", .quote, line.dropFirst(2)) }
        let indent = line.prefix { $0 == " " || $0 == "\t" }
        let tabs = String(repeating: "\t", count: min(6, indent.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) } / 2))
        let rest = line.dropFirst(indent.count)
        for bullet in ["- ", "* ", "+ ", "• "] where rest.hasPrefix(bullet) {
            let item = rest.dropFirst(2)
            if item.hasPrefix("[ ] ") { return (tabs + "☐\t", nil, item.dropFirst(4)) }
            if item.lowercased().hasPrefix("[x] ") { return (tabs + "☑\t", nil, item.dropFirst(4)) }
            return (tabs + "•\t", nil, item)
        }
        let digits = rest.prefix { $0.isASCII && $0.isNumber }
        if (1...4).contains(digits.count), rest.dropFirst(digits.count).hasPrefix(". ") {
            return (tabs + digits + ".\t", nil, rest.dropFirst(digits.count + 2))
        }
        return ("", nil, line[...])
    }

    private static let marks: [(open: String, close: String, trait: AlborNoteTraits)] = [
        ("**", "**", .bold), ("~~", "~~", .strike), ("<u>", "</u>", .underline), ("*", "*", .italic),
    ]

    private static func inline(_ line: Substring) -> [(String, AlborNoteTraits)] {
        var out: [(String, AlborNoteTraits)] = [], words = "", traits: AlborNoteTraits = [], rest = line
        func turn(_ trait: AlborNoteTraits) {
            if !words.isEmpty { out.append((words, traits)); words = "" }
            traits.formSymmetricDifference(trait)
        }
        scan: while let c = rest.first {
            if c == "\\", let next = rest.dropFirst().first, "\\*~<#>-.+•".contains(next) {
                words.append(next); rest = rest.dropFirst(2); continue
            }
            for mark in marks {
                if traits.contains(mark.trait), rest.hasPrefix(mark.close) {
                    turn(mark.trait); rest = rest.dropFirst(mark.close.count); continue scan
                }
                // An opening mark touches its words and has an end on the same line; "2 * 3" stays as it is.
                if !traits.contains(mark.trait), rest.hasPrefix(mark.open) {
                    let after = rest.dropFirst(mark.open.count)
                    if let next = after.first, !next.isWhitespace, after.dropFirst().range(of: mark.close) != nil {
                        turn(mark.trait); rest = after; continue scan
                    }
                }
            }
            words.append(c); rest = rest.dropFirst()
        }
        if !words.isEmpty { out.append((words, traits)) }
        return out
    }

    private static func escaped(_ words: String) -> String {
        var out = ""
        for (i, c) in words.enumerated() {
            let next = words.dropFirst(i + 1).first
            let marks = c == "*" || (c == "~" && next == "~") || (c == "<" && (next == "u" || next == "/"))
            if marks || (c == "\\" && (next == nil || "\\*~<#>-.+•".contains(next!))) { out.append("\\") }
            out.append(c)
        }
        return out
    }

    /// A line of plain words that begins the way a heading or a list item does keeps being plain words.
    private static func plainLine(_ line: String) -> String {
        guard let first = line.firstIndex(where: { $0 != " " && $0 != "\t" }) else { return line }
        let rest = line[first...], digits = rest.prefix { $0.isASCII && $0.isNumber }
        if "#>-+•".contains(rest.first!) { return line[..<first] + "\\" + rest }
        if !digits.isEmpty, rest.dropFirst(digits.count).hasPrefix(".") { return line[..<first] + digits + "\\" + rest.dropFirst(digits.count) }
        return line
    }

    static func write(_ text: String, _ runs: [AlborNoteRun]) -> String {
        let units = Array(text.utf16)
        var kinds = [AlborNoteKind?](repeating: nil, count: units.count)
        var traits = [AlborNoteTraits](repeating: [], count: units.count)
        for run in runs {
            for i in max(0, run.at)..<max(0, run.at, min(units.count, run.at + run.count)) { kinds[i] = run.kind; traits[i] = run.traits }
        }
        var out: [String] = [], from = 0
        for line in text.components(separatedBy: "\n") {
            let to = from + line.utf16.count
            defer { from = to + 1 }
            var at = from, head = ""
            if let start = AlborNoteList.start(of: line) {
                at += start.length
                head = String(repeating: "  ", count: start.level)
                switch start.list {
                case .bullet: head += "- "
                case .number(let n): head += "\(n). "
                case .check(let done): head += done ? "- [x] " : "- [ ] "
                }
            } else if from < to {
                switch kinds[from] {
                case .title: head = "# "
                case .heading: head = "## "
                case .quote: head = "> "
                case nil: break
                }
            }
            var body = ""
            while at < to {
                var end = at + 1
                while end < to, traits[end] == traits[at] { end += 1 }
                let on = marks.filter { traits[at].contains($0.trait) }
                let words = String(decoding: units[at..<end], as: UTF16.self)
                // A mark touches its words: spaces at either end stay outside it.
                let before = words.prefix { $0.isWhitespace }, inner = words.dropFirst(before.count)
                let after = String(inner.reversed().prefix { $0.isWhitespace }.reversed())
                let core = escaped(String(inner.dropLast(after.count)))
                body += before + (core.isEmpty ? "" : on.map(\.open).joined() + core + on.reversed().map(\.close).joined()) + after
                at = end
            }
            if head.isEmpty { body = plainLine(body) }
            out.append(head + body)
        }
        return out.joined(separator: "\n")
    }
}
