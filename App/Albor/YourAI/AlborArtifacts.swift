// Licensed under GPL-3.0. See LICENSE.
//
//  AlborArtifacts.swift
//  Albor
//
//  Artifacts: a page, chart or small app the AI made with `show_page`. Kept in Albor's own folder,
//  Application Support/<bundle id>/Artifacts/<chat>/<id>/v<n>.html (with v<n>.png, its picture, and
//  meta.json). Every path is built from ids Albor checks; the model never names a file. The page is
//  untrusted: it is shown only by AlborArtifactPage. The stored file has the policy written in front,
//  so a copy opened elsewhere still loads nothing from the network.
//
//  Private windows have no Your AI and its tools refuse them, so nothing of one is ever written.
//

import AppKit
import Foundation
import NookTabsCore
import NookWeb
import Observation
import UniformTypeIdentifiers

/// One artifact of one chat. An id is only meaningful inside its chat: a branch has its own copy.
struct AlborArtifactKey: Hashable {
    let chat: String
    let id: String

    init?(chat: String, id: String) {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")
        guard !chat.isEmpty, chat.count <= 64, chat.allSatisfy(allowed.contains),
              id.hasPrefix("art-"), id.count == 16, id.allSatisfy(allowed.contains) else { return nil }
        self.chat = chat
        self.id = id
    }
}

@MainActor @Observable
final class AlborArtifacts {
    static let shared = AlborArtifacts()

    static let limit = 5 << 20

    struct Version: Codable { var n: Int; var title: String; var libraries: [String]? }
    struct Meta: Codable { var versions: [Version] }

    /// Bumped on every new version, picture or removal: open tabs look again.
    private(set) var changes = 0

    nonisolated static var root: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "org.alborbrowser.albor", isDirectory: true)
            .appendingPathComponent("Artifacts", isDirectory: true)
    }

    private func folder(_ key: AlborArtifactKey) -> URL {
        Self.root.appendingPathComponent(key.chat, isDirectory: true).appendingPathComponent(key.id, isDirectory: true)
    }

    func file(_ key: AlborArtifactKey, _ version: Int) -> URL { folder(key).appendingPathComponent("v\(version).html") }
    func picture(_ key: AlborArtifactKey, _ version: Int) -> URL { folder(key).appendingPathComponent("v\(version).png") }

    func meta(_ key: AlborArtifactKey) -> Meta? {
        guard let data = try? Data(contentsOf: folder(key).appendingPathComponent("meta.json")),
              let meta = try? JSONDecoder().decode(Meta.self, from: data), !meta.versions.isEmpty else { return nil }
        return meta
    }

    /// A version as a whole document, its libraries written in: what a tab shows and Save a Copy… writes.
    func document(_ key: AlborArtifactKey, _ version: Int) -> Data? {
        guard let page = try? Data(contentsOf: file(key, version)) else { return nil }
        let libraries = meta(key)?.versions.first { $0.n == version }?.libraries ?? []
        return AlborArtifactLibrary.inline(libraries, into: page)
    }

    /// The newest version still there.
    func latest(_ key: AlborArtifactKey) -> Version? { meta(key)?.versions.last }

    private func write(_ meta: Meta, _ key: AlborArtifactKey) -> Bool {
        guard let data = try? JSONEncoder().encode(meta) else { return false }
        return (try? data.write(to: folder(key).appendingPathComponent("meta.json"), options: .atomic)) != nil
    }

    /// The next version of `key`, or the first of a new artifact. Its number, or nil when it couldn't be written.
    /// Nil `libraries` keeps the earlier version's.
    func add(_ key: AlborArtifactKey, title: String, html: String, libraries: [String]?) -> Int? {
        var meta = meta(key) ?? Meta(versions: [])
        let n = (meta.versions.last?.n ?? 0) + 1
        do {
            try FileManager.default.createDirectory(at: folder(key), withIntermediateDirectories: true)
            try Data((AlborArtifactPage.preamble + html).utf8).write(to: file(key, n), options: .atomic)
        } catch { return nil }
        meta.versions.append(Version(n: n, title: title, libraries: libraries ?? meta.versions.last?.libraries))
        guard write(meta, key) else { return nil }
        changes += 1
        AlborArtifactStills.shared.take(key, version: n)
        return n
    }

    /// A picture was written: the chat's cards look again.
    func pictured() {
        changes += 1
        NotificationCenter.default.post(name: Notification.Name("AlborPanel.stills"), object: nil)
    }

    /// The chat is gone.
    func forget(chat: String) {
        AlborDocuments.shared.forget(chat: chat)
        guard let key = AlborArtifactKey(chat: chat, id: "art-000000000000") else { return }
        try? FileManager.default.removeItem(at: folder(key).deletingLastPathComponent())
        changes += 1
    }

    /// A chat branched: the new one gets its own copy, so both keep working and change apart.
    func branch(from chat: String, to new: String) {
        AlborDocuments.shared.branch(from: chat, to: new)
        guard let a = AlborArtifactKey(chat: chat, id: "art-000000000000"), let b = AlborArtifactKey(chat: new, id: a.id) else { return }
        let from = folder(a).deletingLastPathComponent(), to = folder(b).deletingLastPathComponent()
        guard FileManager.default.fileExists(atPath: from.path), !FileManager.default.fileExists(atPath: to.path) else { return }
        try? FileManager.default.copyItem(at: from, to: to)
    }

    /// Lines left the chat (rewind, edit, try again): the versions they made go, so what is opened is
    /// the version still in the chat.
    func trim(chat: String, removed: [AlborChatEntry], kept: [AlborChatEntry]) {
        AlborDocuments.shared.trim(chat: chat, removed: removed, kept: kept)
        let gone = Set(removed.compactMap { Self.reference($0)?.id })
        guard !gone.isEmpty else { return }
        for id in gone {
            guard let key = AlborArtifactKey(chat: chat, id: id), var meta = meta(key) else { continue }
            let newest = kept.compactMap { Self.reference($0) }.filter { $0.id == id }.map(\.version).max() ?? 0
            if newest == 0 {
                try? FileManager.default.removeItem(at: folder(key))
                continue
            }
            for version in meta.versions where version.n > newest {
                try? FileManager.default.removeItem(at: file(key, version.n))
                try? FileManager.default.removeItem(at: picture(key, version.n))
            }
            meta.versions.removeAll { $0.n > newest }
            _ = write(meta, key)
        }
        changes += 1
    }

    /// An artifact line keeps "<id>/<version>" in its path.
    nonisolated static func reference(_ entry: AlborChatEntry) -> (id: String, version: Int)? {
        entry.kind == .artifact ? reference(entry.path) : nil
    }

    nonisolated static func reference(_ path: String?) -> (id: String, version: Int)? {
        let parts = (path ?? "").split(separator: "/").map(String.init)
        guard parts.count == 2, let version = Int(parts[1]) else { return nil }
        return (parts[0], version)
    }

    // MARK: - The tool

    static let toolName = "show_page"

    static let toolList: [[String: Any]] = [[
        "name": toolName,
        "description": "Show the person a page you made: a chart, diagram, table to look at, small app, mock-up or any visual or interactive thing. It appears as a card under your answer and opens as a tab. Give one self-contained HTML document with all CSS and JavaScript inline (SVG and canvas are fine; images and fonts only as data: URLs). It runs offline in a sandbox: no CDNs or other network requests, no external files, no eval, no iframes, no form submission, no localStorage or cookies (keep state in JavaScript variables). No library can be loaded except the built-in ones you list in libraries, which are written into the page for you: chart = Chart.js 4 (global Chart), mermaid = Mermaid 13 (global mermaid; <pre class=\"mermaid\"> draws on load), katex = KaTeX (globals katex and renderMathInElement), preact = Preact with htm (global htmPreact: html, render, useState…). List only those you use. Make the page adapt to light and dark with prefers-color-scheme. Make it fit any width, narrow or wide. To change a page you showed, call again with its id and the whole new document: it becomes the next version. Up to 5 MB. For a file the person wants to keep or take elsewhere, use save_file instead.",
        "inputSchema": ["type": "object", "properties": [
            "title": ["type": "string", "description": "Short name of the page"],
            "html": ["type": "string", "description": "The whole HTML document"],
            "libraries": ["type": "array", "items": ["type": "string", "enum": AlborArtifactLibrary.allCases.map(\.rawValue)] as [String: Any],
                          "description": "Built-in libraries the page uses. Left out on a change: the same as before"] as [String: Any],
            "id": ["type": "string", "description": "Only to change a page already shown: the id show_page returned"],
        ], "required": ["title", "html"]] as [String: Any],
        "annotations": AlborToolClass.change.annotations(title: "Show page"),
    ]]

    /// No approval: it writes only into Albor's own folder, under ids Albor made.
    static func call(_ args: [String: Any], _ ctx: AlborMoreTools.Context) -> [String: Any] {
        func no(_ why: String) -> [String: Any] { AlborMoreTools.text(why, error: true) }
        guard !ctx.state.isIncognito, !ctx.chat.isPrivate else { return no("This is a private window; pages aren't made here.") }
        let title = AlborMoreTools.clip(args["title"] as? String ?? "", 80)
        let html = args["html"] as? String ?? ""
        guard !title.isEmpty else { return no("show_page needs a title.") }
        guard !html.isEmpty else { return no("show_page needs the page's html.") }
        guard html.utf8.count <= limit else { return no("That page is over 5 MB.") }
        var libraries: [String]?
        if let asked = args["libraries"], !(asked is NSNull) {
            guard let names = asked as? [String], names.allSatisfy({ AlborArtifactLibrary(rawValue: $0) != nil }) else {
                return no("libraries is a list of: " + AlborArtifactLibrary.allCases.map(\.rawValue).joined(separator: ", ") + ".")
            }
            libraries = names
        }
        let given = (args["id"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        let id = given.isEmpty ? "art-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").suffix(12).lowercased() : given
        guard let key = AlborArtifactKey(chat: ctx.chat.savedID, id: id), given.isEmpty || shared.meta(key) != nil else {
            return no("No page with that id in this chat. Leave id out to make a new one.")
        }
        guard let version = shared.add(key, title: title, html: html, libraries: libraries) else { return no("The page could not be kept.") }
        ctx.chat.artifactShown(id: key.id, version: version, title: title)
        AlborArtifactTab.retitle(key, title, ctx.browserManager)
        return AlborMoreTools.text("Shown: \(AlborMoreTools.quoted(title)), id \(key.id), version \(version). The person has a card in the chat that opens it. To change it, call show_page again with this id.")
    }

    // MARK: - The card's doings (from the panel)

    /// The card's Open, Show in Finder and Save a Copy…, for the version it shows.
    func perform(_ action: String, _ key: AlborArtifactKey, version: Int, window: NSWindow?,
                 state: BrowserWindowState, browserManager: BrowserManager) {
        let file = file(key, version)
        switch action {
        case "open":
            AlborArtifactTab.open(key, in: state, browserManager: browserManager)
        case "reveal":
            guard FileManager.default.fileExists(atPath: file.path) else { return }
            NSWorkspace.shared.activateFileViewerSelecting([file])
        case "save":
            guard let window, let data = document(key, version) else { return }
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.html]
            let title = meta(key)?.versions.first { $0.n == version }?.title ?? "Page"
            let name = title.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: " ."))
            panel.nameFieldStringValue = (name.isEmpty ? "Page" : name) + ".html"
            panel.beginSheetModal(for: window) { response in
                if response == .OK, let url = panel.url { try? data.write(to: url, options: .atomic) }
            }
        default:
            break
        }
    }
}
