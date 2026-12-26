// Licensed under GPL-3.0. See LICENSE.
//
//  AlborMoreTools.swift
//  Albor
//
//  Step 10, pass 1: more tools for Your AI on Albor's tool server (screenshot, bookmarks, tidy_tabs,
//  settings). Every tool has a class (read / change / risky) and the control level decides what runs,
//  what asks first and what is refused (AlborControl). What a card says is built here from the real data,
//  never from the model's wording. Adapted from Yab (Apache-2.0): McpToolsPage.swift (screenshot),
//  AgentScreenshot.swift (refusals), McpToolsKnowing.swift (bookmarks), NativeActions.swift and
//  NativeChanges.swift (setting changes with an undo receipt).
//

import AppKit
import Foundation
import NookSettings
import NookWeb
import WebKit

/// One setting change by the AI, kept so it can be undone: until the app quits.
struct AlborSettingReceipt {
    let id: String
    let title: String
    let before: String
    let after: String
}

@MainActor
enum AlborMoreTools {
    struct Context {
        let chat: AlborClaudeChat
        let browserManager: BrowserManager
        let state: BrowserWindowState
    }

    static let names: Set<String> = Set([
        "screenshot", "bookmarks", "bookmark_add", "bookmark_update", "bookmark_move", "bookmark_folder_create",
        "bookmark_delete", "tidy_tabs", "settings_find", "setting_change", "setting_undo", AlborArtifacts.toolName,
    ]).union(AlborFileTools.names)

    /// This chat's setting changes, newest last. In memory only.
    private static var receipts: [UUID: [AlborSettingReceipt]] = [:]

    // MARK: - The list

    static let toolList: [[String: Any]] = {
        func schema(_ properties: [String: Any], required: [String] = []) -> [String: Any] {
            var out: [String: Any] = ["type": "object", "properties": properties]
            if !required.isEmpty { out["required"] = required }
            return out
        }
        func tool(_ name: String, _ title: String, _ toolClass: AlborToolClass, _ description: String, _ inputSchema: [String: Any]) -> [String: Any] {
            ["name": name, "description": description, "inputSchema": inputSchema, "annotations": toolClass.annotations(title: title)]
        }
        let str: (String) -> [String: Any] = { ["type": "string", "description": $0] }
        let tabsItems: [String: Any] = ["type": "array", "items": ["type": "integer"], "description": "Tab indexes from tabs"]
        return [
            tool("screenshot", "Screenshot", .read,
                 "Take a picture of the page in the current tab (or the tab with this index from tabs). Never of a private window, an extension or Albor page, or a page with a filled-in password or card field.",
                 schema(["tab": ["type": "integer", "description": "Optional tab index from tabs; default the current tab"]])),
            tool("bookmarks", "Bookmarks", .read,
                 "List the person's bookmarks in this space: id, type (link or folder), title, url and folder path. Give query to search, or folder to list one folder (its name, path like \"Work › Recipes\", or id).",
                 schema(["query": str("Words in the title or address"), "folder": str("A folder's name, path or id"),
                         "offset": ["type": "integer", "description": "Skip this many (default 0)"],
                         "limit": ["type": "integer", "description": "Most to return (default 50, at most 200)"]])),
            tool("bookmark_add", "Add bookmark", .change,
                 "Add a bookmark. With no url, bookmarks the current tab. Optional folder (name, path or id).",
                 schema(["url": str("http or https address; default the current tab"), "title": str("Optional title"), "folder": str("Optional folder name, path or id")])),
            tool("bookmark_update", "Edit bookmark", .change,
                 "Rename a bookmark or folder, or change a bookmark's address. Use the id from bookmarks.",
                 schema(["id": str("Bookmark id"), "title": str("New title"), "url": str("New address (links only)")], required: ["id"])),
            tool("bookmark_move", "Move bookmark", .change,
                 "Move a bookmark or folder into a folder (name, path or id), or to the top level with an empty folder.",
                 schema(["id": str("Bookmark id"), "folder": str("Destination folder; empty for the top level"),
                         "index": ["type": "integer", "description": "Position in the folder; default the end"]], required: ["id", "folder"])),
            tool("bookmark_folder_create", "Make bookmark folder", .change,
                 "Make a bookmark folder, at the top level or inside another folder.",
                 schema(["title": str("Folder name"), "folder": str("Optional parent folder name, path or id")], required: ["title"])),
            tool("bookmark_delete", "Delete bookmark", .risky,
                 "Delete a bookmark or folder. A folder with bookmarks in it needs recursive true. The person is asked first and can undo.",
                 schema(["id": str("Bookmark id"), "recursive": ["type": "boolean", "description": "Needed to delete a folder that is not empty"]], required: ["id"])),
            tool("tidy_tabs", "Tidy tabs", .risky,
                 "Reorganize the tabs of the current space in one step: put tabs in folders, rename, pin, unpin or close them. Refer to tabs by index from tabs. Favorites stay put. The person sees the plan and confirms it, and can undo.",
                 schema(["folders": ["type": "array", "description": "Folders to fill; an existing folder with the same name is reused",
                                     "items": ["type": "object", "properties": [
                                        "name": str("Folder name, short"), "tabs": tabsItems,
                                        "section": ["type": "string", "enum": ["tabs", "pinned"]]], "required": ["name", "tabs"]]],
                         "rename": ["type": "array", "items": ["type": "object", "properties": [
                            "tab": ["type": "integer"], "title": ["type": "string"]], "required": ["tab", "title"]]],
                         "pin": tabsItems, "unpin": tabsItems, "close": tabsItems])),
            tool("settings_find", "Find settings", .read,
                 "Find Albor settings for some words: up to 5, each with id, title, page, current value and the values it can take.",
                 schema(["query": str("What the person wants to change, in words")], required: ["query"])),
            tool("setting_change", "Change a setting", .risky,
                 "Change one Albor setting by its id from settings_find. The person is asked first and can undo. Settings of the AI and of privacy and security are the person's own.",
                 schema(["id": str("Setting id from settings_find"), "value": str("One of the allowed values")], required: ["id", "value"])),
            tool("setting_undo", "Undo a setting change", .change,
                 "Undo the last setting you changed in this chat, if it has not been changed since.", schema([:])),
        ] + AlborFileTools.toolList + AlborArtifacts.toolList
    }()

    // MARK: - Entry

    enum Prepared {
        case reply([String: Any])
        case plan(Plan)
    }

    struct Plan {
        let toolClass: AlborToolClass
        let words: String
        var lines: [String] = []
        let perform: () async -> Outcome
    }

    struct Outcome {
        var reply: [String: Any]
        var undo: (words: String, undo: AlborClaudeChat.Undo)?
    }

    static func call(_ name: String, _ args: [String: Any], _ ctx: Context) async -> [String: Any] {
        let prepared: Prepared
        switch name {
        case "screenshot": return await screenshot(args, ctx)
        case AlborArtifacts.toolName: return AlborArtifacts.call(args, ctx)
        case "tidy_tabs": return await tidy(args, ctx)
        case "bookmarks": prepared = bookmarks(args, ctx)
        case "bookmark_add": prepared = bookmarkAdd(args, ctx)
        case "bookmark_update": prepared = bookmarkUpdate(args, ctx)
        case "bookmark_move": prepared = bookmarkMove(args, ctx)
        case "bookmark_folder_create": prepared = bookmarkFolder(args, ctx)
        case "bookmark_delete": prepared = bookmarkDelete(args, ctx)
        case "settings_find": prepared = .reply(settingsFind(args, ctx))
        case _ where AlborFileTools.names.contains(name): prepared = await AlborFileTools.prepare(name, args, ctx)
        case "setting_change": prepared = settingChange(args, ctx)
        case "setting_undo": prepared = settingUndo(ctx)
        default: return text("Unknown tool: \(name)", error: true)
        }
        switch prepared {
        case .reply(let reply): return reply
        case .plan(let plan): return await run(plan, ctx)
        }
    }

    /// The class a gate asks about, then the ask, then the change.
    private static func run(_ plan: Plan, _ ctx: Context) async -> [String: Any] {
        switch AlborControl.gate(plan.toolClass) {
        case .refuse(let why): return text(why, error: true)
        case .ask:
            guard await ctx.chat.askApproval(action: plan.words, lines: plan.lines) else {
                return text("The person didn't allow this. Don't try it another way; ask them what to do.", error: true)
            }
        case .run: break
        }
        let outcome = await plan.perform()
        if let undo = outcome.undo { ctx.chat.offerUndo(undo.words, undo.undo) }
        return outcome.reply
    }

    // MARK: - Words

    static func text(_ string: String, error: Bool = false) -> [String: Any] {
        ["content": [["type": "text", "text": string]], "isError": error]
    }

    private static func json(_ value: Any) -> String {
        (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    /// One line, trimmed, at most `limit` characters.
    static func clip(_ string: String, _ limit: Int = 60) -> String {
        let flat = string.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return flat.count > limit ? String(flat.prefix(limit)) + "…" : flat
    }

    static func quoted(_ string: String) -> String { "\u{201C}" + clip(string) + "\u{201D}" }

    /// What a page or the person wrote, as data.
    static func untrusted(_ string: String) -> String {
        DevHandoff.pageContent(string, nonce: String(format: "%08x", UInt32.random(in: .min ... .max)))
    }

    private static func plural(_ n: Int, _ one: String, _ many: String? = nil) -> String {
        "\(n) " + (n == 1 ? one : (many ?? one + "s"))
    }

    // MARK: - Screenshot (Yab McpToolsPage.swift :266, AgentScreenshot.swift; Nook DevMCPServer.swift)

    /// Pixels the largest picture may have across, and the bytes it may take.
    private static let shotWidth: CGFloat = 1200
    private static let shotBytes = 1_500_000

    /// True when a field on the page holds a password or card number. A page that cannot be asked counts as yes.
    static let secretScript = """
    (function(){
      var q = document.querySelectorAll('input, textarea');
      for (var i = 0; i < q.length; i++) {
        var e = q[i];
        var type = (e.type || '').toLowerCase();
        var ac = (e.getAttribute('autocomplete') || '').toLowerCase();
        var name = ((e.name || '') + ' ' + (e.id || '') + ' ' + (e.getAttribute('aria-label') || '') + ' ' + (e.placeholder || '')).toLowerCase();
        var secret = type === 'password' || /cc-(number|csc|exp)/.test(ac)
          || /card.?(num|no)|cardnumber|\\bcvv\\b|\\bcvc\\b|\\bcsc\\b|security.?code/.test(name);
        if (secret && (e.value || '').length > 0) return true;
      }
      var f = document.querySelectorAll('iframe');
      for (var j = 0; j < f.length; j++) {
        var t = ((f[j].title || '') + ' ' + (f[j].name || '')).toLowerCase();
        if (/card (number|expiration|cvc|security)|cardnumber|secure card|credit card/.test(t)) return true;
      }
      return false;
    })()
    """

    private static func screenshot(_ args: [String: Any], _ ctx: Context) async -> [String: Any] {
        let tabs = ctx.browserManager.tabs
        var itemID = ctx.state.selectedItemID
        if let index = (args["tab"] as? NSNumber)?.intValue {
            let order = tabs.displayOrder(in: ctx.state)
            guard order.indices.contains(index) else { return text("No tab \(index). Use an index from tabs.", error: true) }
            itemID = order[index]
        }
        guard let itemID, let webView = ctx.browserManager.getWebView(for: itemID, in: ctx.state.id) else {
            return text("There's no page to take a picture of in that tab.", error: true)
        }
        let url = webView.url
        guard let scheme = url?.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return text("That's an Albor or extension page, not a website; no picture of it.", error: true)
        }
        let refusal = "A password or card field has something in it on this page, so no picture is taken."
        func holdsSecret() async -> Bool {
            guard let found = try? await webView.evaluateJavaScript(secretScript) else { return true }
            return (found as? Bool) ?? (found as? NSNumber)?.boolValue ?? true
        }
        guard !(await holdsSecret()) else { return text(refusal, error: true) }

        let config = WKSnapshotConfiguration()
        // snapshotWidth is in points; the image comes back at the backing scale.
        let scale = webView.window?.backingScaleFactor ?? 2
        config.snapshotWidth = NSNumber(value: min(webView.bounds.width, shotWidth / scale))
        guard let image = try? await webView.takeSnapshot(configuration: config),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return text("The picture could not be taken.", error: true)
        }
        // The page may have changed while the picture was taken: look again, and drop it if so.
        guard webView.url == url, !(await holdsSecret()) else { return text(refusal, error: true) }
        // Only the page's own viewport is sent, so a point in the picture is a point on the page (AlborPage).
        let seen = AlborPage.visible(cg, of: webView)

        var encoded: (data: Data, width: Int, height: Int)?
        search: for width in [shotWidth, 900, 640] {
            for quality in [0.7, 0.5] {
                if let out = jpeg(seen.picture, maxWidth: width, quality: quality), out.data.count <= shotBytes { encoded = out; break search }
            }
        }
        guard let encoded else { return text("The picture was too large to send.", error: true) }
        await AlborPage.of(webView).noteShot(width: encoded.width, height: encoded.height, viewSize: seen.viewSize)
        return ["content": [
            ["type": "image", "data": encoded.data.base64EncodedString(), "mimeType": "image/jpeg"],
            ["type": "text", "text": "Screenshot of the page, \(encoded.width) × \(encoded.height) pixels. For click, hover, scroll and drag, x and y are pixels of this picture from its top left."],
        ]]
    }

    nonisolated static func jpeg(_ source: CGImage, maxWidth: CGFloat, quality: Double) -> (data: Data, width: Int, height: Int)? {
        let ratio = min(1, maxWidth / CGFloat(source.width))
        let width = max(1, Int((CGFloat(source.width) * ratio).rounded()))
        let height = max(1, Int((CGFloat(source.height) * ratio).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let scaled = context.makeImage(),
              let data = NSBitmapImageRep(cgImage: scaled).representation(using: .jpeg, properties: [.compressionFactor: quality]) else { return nil }
        return (data, width, height)
    }

    // MARK: - Bookmarks (Yab McpToolsKnowing.swift :183-238)

    private static let store = AlborBookmarkStore.shared
    private static let noSpace = "There's no space open in this window."

    private static func folderPath(_ id: UUID) -> String {
        store.path(of: id).map(\.title).joined(separator: " \u{203A} ")
    }

    private static func liveFolders(_ space: UUID) -> [AlborBookmark] {
        store.records.values.filter { !$0.deleted && $0.isFolder && $0.spaceID == space }
    }

    /// A folder named by id, path ("Work › Recipes") or name. Nil id with no error means the top level.
    private static func findFolder(_ ref: String, in space: UUID) -> (id: UUID?, error: String?) {
        let ref = ref.trimmingCharacters(in: .whitespacesAndNewlines)
        if ref.isEmpty { return (nil, nil) }
        if let id = UUID(uuidString: ref), let mark = store.records[id], !mark.deleted, mark.isFolder, mark.spaceID == space { return (id, nil) }
        let parts = ref.split(whereSeparator: { "\u{203A}/>".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        func same(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }
        if parts.count > 1 {
            var parent: UUID?
            for part in parts {
                guard let next = store.children(of: parent, in: space).first(where: { $0.isFolder && same($0.title, part) }) else {
                    return (nil, "There's no bookmark folder \(quoted(ref)).")
                }
                parent = next.id
            }
            return (parent, nil)
        }
        let matches = liveFolders(space).filter { same($0.title, ref) }
        if matches.count == 1 { return (matches[0].id, nil) }
        if matches.isEmpty { return (nil, "There's no bookmark folder \(quoted(ref)).") }
        return (nil, "More than one folder is called \(quoted(ref)); use its id from bookmarks.")
    }

    private static func record(_ args: [String: Any], in space: UUID) -> (mark: AlborBookmark?, error: String?) {
        guard let raw = args["id"] as? String, let id = UUID(uuidString: raw.trimmingCharacters(in: .whitespaces)),
              let mark = store.records[id], !mark.deleted, mark.spaceID == space else {
            return (nil, "There's no bookmark with that id in this space. Use an id from bookmarks.")
        }
        return (mark, nil)
    }

    private static func line(_ mark: AlborBookmark) -> [String: Any] {
        var out: [String: Any] = ["id": mark.id.uuidString, "type": mark.isFolder ? "folder" : "link", "title": mark.title,
                                  "folder": folderPath(mark.id)]
        if let url = mark.url { out["url"] = url.absoluteString }
        return out
    }

    private static func bookmarks(_ args: [String: Any], _ ctx: Context) -> Prepared {
        guard let space = ctx.state.spaceID else { return .reply(text(noSpace, error: true)) }
        var marks: [AlborBookmark]
        if let query = (args["query"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty {
            marks = store.search(query, in: space, limit: 1000)
        } else {
            var parent: UUID?
            if let folder = args["folder"] as? String, !folder.trimmingCharacters(in: .whitespaces).isEmpty {
                let found = findFolder(folder, in: space)
                if let error = found.error { return .reply(text(error, error: true)) }
                parent = found.id
            }
            marks = []
            func walk(_ id: UUID?) {
                for child in store.children(of: id, in: space) {
                    marks.append(child)
                    if child.isFolder { walk(child.id) }
                }
            }
            walk(parent)
        }
        let offset = max((args["offset"] as? NSNumber)?.intValue ?? 0, 0)
        let limit = min(max((args["limit"] as? NSNumber)?.intValue ?? 50, 1), 200)
        let page = marks.dropFirst(offset).prefix(limit).map(line)
        let body = json(["total": marks.count, "offset": offset, "items": page] as [String: Any])
        return .reply(text(untrusted(body)))
    }

    private static func bookmarkAdd(_ args: [String: Any], _ ctx: Context) -> Prepared {
        guard let space = ctx.state.spaceID else { return .reply(text(noSpace, error: true)) }
        var address = (args["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var title = (args["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if address.isEmpty {
            guard let item = ctx.state.selectedItemID, let webView = ctx.browserManager.getWebView(for: item, in: ctx.state.id),
                  let current = webView.url else { return .reply(text("There's no page open to bookmark.", error: true)) }
            address = current.absoluteString
            if title.isEmpty { title = webView.title ?? "" }
        }
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil else {
            return .reply(text("Only http and https addresses can be bookmarked.", error: true))
        }
        var parent: UUID?
        if let folder = args["folder"] as? String, !folder.trimmingCharacters(in: .whitespaces).isEmpty {
            let found = findFolder(folder, in: space)
            if let error = found.error { return .reply(text(error, error: true)) }
            parent = found.id
        }
        if let existing = store.bookmark(for: url, in: space) {
            return .reply(text("Already bookmarked as \(quoted(existing.title)) (id \(existing.id.uuidString))."))
        }
        let name = String((title.isEmpty ? (url.host ?? address) : title).prefix(200))
        let words = "Add the bookmark \(quoted(name)) (\(url.host ?? "")) " + (parent.map { "to the folder \(quoted(store.records[$0]?.title ?? ""))" } ?? "at the top level")
        return .plan(Plan(toolClass: .change, words: words) {
            let mark = store.addLink(title: name, url: url, in: space, folder: parent)
            return Outcome(reply: text("Bookmarked \(quoted(mark.title)). id: \(mark.id.uuidString)"))
        })
    }

    private static func bookmarkUpdate(_ args: [String: Any], _ ctx: Context) -> Prepared {
        guard let space = ctx.state.spaceID else { return .reply(text(noSpace, error: true)) }
        let found = record(args, in: space)
        guard let mark = found.mark else { return .reply(text(found.error ?? "", error: true)) }
        let newTitle = (args["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200).description
        var newURL: URL?
        if let address = (args["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !address.isEmpty {
            guard !mark.isFolder else { return .reply(text("A folder has no address.", error: true)) }
            guard let url = URL(string: address), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil else {
                return .reply(text("Only http and https addresses can be bookmarked.", error: true))
            }
            newURL = url
        }
        let title = (newTitle?.isEmpty == false && newTitle != mark.title) ? newTitle : nil
        if newURL == mark.url { newURL = nil }
        guard title != nil || newURL != nil else { return .reply(text("Nothing to change.")) }
        let kind = mark.isFolder ? "bookmark folder" : "bookmark"
        var words: String
        var lines: [String] = []
        if let title, newURL == nil { words = "Rename the \(kind) \(quoted(mark.title)) to \(quoted(title))" }
        else if title == nil, let newURL { words = "Change the address of the bookmark \(quoted(mark.title)) to \(clip(newURL.absoluteString, 80))" }
        else {
            words = "Change the bookmark \(quoted(mark.title))"
            lines = ["Name: \(clip(mark.title)) \u{2192} \(clip(title ?? ""))", "Address: \(clip(mark.url?.absoluteString ?? "", 50)) \u{2192} \(clip(newURL?.absoluteString ?? "", 50))"]
        }
        let id = mark.id
        return .plan(Plan(toolClass: .change, words: words, lines: lines) {
            guard let live = store.records[id], !live.deleted else { return Outcome(reply: text("That bookmark is gone.", error: true)) }
            if let title { store.rename(id, to: title) }
            if let newURL { store.setURL(id, to: newURL) }
            return Outcome(reply: text("Changed."))
        })
    }

    private static func bookmarkMove(_ args: [String: Any], _ ctx: Context) -> Prepared {
        guard let space = ctx.state.spaceID else { return .reply(text(noSpace, error: true)) }
        let found = record(args, in: space)
        guard let mark = found.mark else { return .reply(text(found.error ?? "", error: true)) }
        let target = findFolder(args["folder"] as? String ?? "", in: space)
        if let error = target.error { return .reply(text(error, error: true)) }
        if let folder = target.id, folder == mark.id || store.path(of: folder).contains(where: { $0.id == mark.id }) {
            return .reply(text("A folder can't go inside itself.", error: true))
        }
        let index = (args["index"] as? NSNumber)?.intValue
        let id = mark.id
        let place = target.id.map { "the folder \(quoted(store.records[$0]?.title ?? ""))" } ?? "the top level"
        let words = "Move the \(mark.isFolder ? "bookmark folder" : "bookmark") \(quoted(mark.title)) to \(place)"
        return .plan(Plan(toolClass: .change, words: words) {
            guard let live = store.records[id], !live.deleted else { return Outcome(reply: text("That bookmark is gone.", error: true)) }
            store.move(id, to: target.id, in: space, at: index)
            return Outcome(reply: text("Moved."))
        })
    }

    private static func bookmarkFolder(_ args: [String: Any], _ ctx: Context) -> Prepared {
        guard let space = ctx.state.spaceID else { return .reply(text(noSpace, error: true)) }
        let title = String((args["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        guard !title.isEmpty else { return .reply(text("The folder needs a name.", error: true)) }
        var parent: UUID?
        if let folder = args["folder"] as? String, !folder.trimmingCharacters(in: .whitespaces).isEmpty {
            let found = findFolder(folder, in: space)
            if let error = found.error { return .reply(text(error, error: true)) }
            parent = found.id
        }
        let words = "Make the bookmark folder \(quoted(title))" + (parent.map { " inside \(quoted(store.records[$0]?.title ?? ""))" } ?? "")
        return .plan(Plan(toolClass: .change, words: words) {
            let mark = store.addFolder(title: title, in: space, folder: parent)
            return Outcome(reply: text("Made the folder \(quoted(mark.title)). id: \(mark.id.uuidString)"))
        })
    }

    private static func bookmarkDelete(_ args: [String: Any], _ ctx: Context) -> Prepared {
        guard let space = ctx.state.spaceID else { return .reply(text(noSpace, error: true)) }
        let found = record(args, in: space)
        guard let mark = found.mark else { return .reply(text(found.error ?? "", error: true)) }
        var words = "Delete the bookmark \(quoted(mark.title))"
        if mark.isFolder {
            let inside = store.contentCount(of: mark.id)
            if inside.links + inside.folders == 0 {
                words = "Delete the empty bookmark folder \(quoted(mark.title))"
            } else {
                guard (args["recursive"] as? Bool) == true else {
                    return .reply(text("That folder holds \(plural(inside.links, "bookmark"))" + (inside.folders > 0 ? " and \(plural(inside.folders, "folder"))" : "")
                                       + ". Call again with recursive true to delete it with everything in it.", error: true))
                }
                words = "Delete the bookmark folder \(quoted(mark.title)) and its \(plural(inside.links, "bookmark"))"
                    + (inside.folders > 0 ? " and \(plural(inside.folders, "subfolder"))" : "")
            }
        }
        let id = mark.id
        let title = mark.title
        return .plan(Plan(toolClass: .risky, words: words) {
            guard let live = store.records[id], !live.deleted else { return Outcome(reply: text("That bookmark is already gone.", error: true)) }
            let gone = store.delete(id)
            // Deleted records stay as tombstones, so putting them back is exact.
            let undo = AlborClaudeChat.Undo(
                valid: { store.records[id]?.deleted == true },
                run: { store.restore(gone); return "Put back \(quoted(title))" })
            return Outcome(reply: text("Deleted. The person can undo it from the chat."), undo: ("Deleted \(quoted(title))" + (gone.count > 1 ? " and \(gone.count - 1) inside it" : ""), undo))
        })
    }

    // MARK: - tidy_tabs (BrowserToolExecutor.reorganizeTabs)

    private static func tidy(_ args: [String: Any], _ ctx: Context) async -> [String: Any] {
        if case .refuse(let why) = AlborControl.gate(.risky) { return text(why, error: true) }
        let executor = BrowserToolExecutor(browserManager: ctx.browserManager, windowState: ctx.state)
        executor.planConfirmationHandler = { [weak executor] lines in
            switch AlborControl.gate(.risky) {
            case .run: return true
            case .refuse: return false
            case .ask: return await ctx.chat.askApproval(action: tidySummary(executor?.planCounts ?? [:]), lines: lines)
            }
        }
        var passed: [String: Any] = [:]
        for key in ["folders", "rename", "pin", "unpin", "close"] { if let value = args[key] { passed[key] = value } }
        guard let result = try? await executor.execute(AIToolCall(name: "reorganizeTabs", arguments: passed)) else {
            return text("The tabs could not be tidied.", error: true)
        }
        if let undoID = executor.lastTabUndoID, !result.isError {
            let browserManager = ctx.browserManager
            let undo = AlborClaudeChat.Undo(
                valid: { [weak browserManager] in browserManager?.tabOrganizerManager?.undoID == undoID },
                run: { [weak browserManager] in
                    guard let browserManager else { return "The tabs could not be put back." }
                    browserManager.tabOrganizerManager?.undoLastOrganization(using: browserManager.tabs)
                    return "Put your tabs back as they were"
                })
            ctx.chat.offerUndo("Tidied your tabs", undo)
        }
        // Tab titles are what pages wrote: data.
        return text(untrusted(result.content), error: result.isError)
    }

    /// "Close 12 tabs and make 3 folders", from the plan's real counts.
    private static func tidySummary(_ counts: [String: Int]) -> String {
        var parts: [String] = []
        if let n = counts["closes"], n > 0 { parts.append("close \(plural(n, "tab"))") }
        if let n = counts["newFolders"], n > 0 { parts.append("make \(plural(n, "folder"))") }
        if let n = counts["intoFolders"], n > 0 { parts.append("add tabs to \(plural(n, "existing folder"))") }
        if let n = counts["renames"], n > 0 { parts.append("rename \(plural(n, "tab"))") }
        if let n = counts["pins"], n > 0 { parts.append("pin \(plural(n, "tab"))") }
        if let n = counts["unpins"], n > 0 { parts.append("unpin \(plural(n, "tab"))") }
        guard !parts.isEmpty else { return "Tidy your tabs" }
        let joined = parts.count == 1 ? parts[0] : parts.dropLast().joined(separator: ", ") + " and " + parts[parts.count - 1]
        return joined.prefix(1).uppercased() + joined.dropFirst()
    }

    // MARK: - Settings (Yab SettingsIndex, NativeActions.swift, NativeChanges.swift)

    /// Pages whose settings are the person's own: the AI's, privacy and security.
    private static let lockedPages: Set<SettingsTabs> = [.ai, .privacy, .passwords, .adBlocker, .extensions, .developer]
    private static let lockedIDs: Set<String> = ["links.nookURLs"]
    private static let lockedWords = "The AI can't change this one; it's yours to set."

    private static func locked(_ entry: AlborSettingEntry) -> Bool {
        lockedPages.contains(entry.page) || lockedIDs.contains(entry.id)
    }

    private static func settingsFind(_ args: [String: Any], _ ctx: Context) -> [String: Any] {
        let query = (args["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return text("Say what the person wants to change.", error: true) }
        let settings = ctx.browserManager.nookSettings
        let found = AlborSettingsIndex.search(query, limit: 5)
        guard !found.isEmpty else { return text("No setting matches that.") }
        let items = found.map { entry -> [String: Any] in
            var out: [String: Any] = ["id": entry.id, "title": entry.title, "page": entry.section.name]
            if let detail = entry.detail { out["detail"] = detail }
            if locked(entry) { out["changeable"] = false; out["note"] = lockedWords }
            else if let options = AlborSettingValues.options(entry) {
                out["changeable"] = true
                out["allowed"] = options.map { $0.value }
                if let settings, let now = AlborSettingValues.current(entry, settings) { out["value"] = now }
            } else {
                out["changeable"] = false
                out["note"] = "Opens in Settings only; the person changes it there."
            }
            return out
        }
        return text(json(items))
    }

    private static func settingChange(_ args: [String: Any], _ ctx: Context) -> Prepared {
        guard let entry = AlborSettingsIndex.entry(args["id"] as? String ?? "") else {
            return .reply(text("No setting with that id. Use an id from settings_find.", error: true))
        }
        if locked(entry) { return .reply(text(lockedWords, error: true)) }
        guard let options = AlborSettingValues.options(entry) else {
            return .reply(text("\(entry.title) can't be set from here; the person changes it in Settings \u{203A} \(entry.section.name).", error: true))
        }
        guard let settings = ctx.browserManager.nookSettings, let before = AlborSettingValues.current(entry, settings) else {
            return .reply(text("That setting can't be read right now.", error: true))
        }
        guard let after = AlborSettingValues.parse(args["value"], options) else {
            return .reply(text("\(entry.title) takes: " + options.map(\.value).joined(separator: ", ") + ".", error: true))
        }
        if after == before { return .reply(text("\(entry.title) is already \(AlborSettingValues.label(options, after)).")) }
        let words = "Change \(entry.title): \(AlborSettingValues.label(options, before)) \u{2192} \(AlborSettingValues.label(options, after))"
        let receipt = AlborSettingReceipt(id: entry.id, title: entry.title, before: before, after: after)
        let chat = ctx.chat
        return .plan(Plan(toolClass: .risky, words: words) {
            guard AlborSettingValues.set(entry, settings, after), AlborSettingValues.current(entry, settings) == after else {
                return Outcome(reply: text("\(entry.title) did not change.", error: true))
            }
            receipts[chat.key, default: []].append(receipt)
            let undo = AlborClaudeChat.Undo(
                valid: { receipts[chat.key]?.last?.id == receipt.id && AlborSettingValues.current(entry, settings) == receipt.after },
                run: { undoSetting(receipt, entry, settings, chat: chat) ?? "\(entry.title) was changed since, so it stays." })
            return Outcome(reply: text("Changed \(entry.title) to \(AlborSettingValues.label(options, after))."),
                           undo: ("Changed \(entry.title): \(AlborSettingValues.label(options, before)) \u{2192} \(AlborSettingValues.label(options, after))", undo))
        })
    }

    /// Puts a receipt's setting back when it still holds the value the AI gave it. Nil when it was changed since.
    private static func undoSetting(_ receipt: AlborSettingReceipt, _ entry: AlborSettingEntry, _ settings: NookSettingsService, chat: AlborClaudeChat) -> String? {
        guard AlborSettingValues.current(entry, settings) == receipt.after, AlborSettingValues.set(entry, settings, receipt.before) else { return nil }
        receipts[chat.key]?.removeAll { $0.id == receipt.id && $0.after == receipt.after }
        let options = AlborSettingValues.options(entry) ?? []
        return "Put back \(entry.title): \(AlborSettingValues.label(options, receipt.after)) \u{2192} \(AlborSettingValues.label(options, receipt.before))"
    }

    private static func settingUndo(_ ctx: Context) -> Prepared {
        guard let receipt = receipts[ctx.chat.key]?.last, let entry = AlborSettingsIndex.entry(receipt.id) else {
            return .reply(text("There's no setting change of yours to undo in this chat."))
        }
        guard let settings = ctx.browserManager.nookSettings else { return .reply(text("Settings aren't available.", error: true)) }
        guard AlborSettingValues.current(entry, settings) == receipt.after else {
            receipts[ctx.chat.key]?.removeAll { $0.id == receipt.id && $0.after == receipt.after }
            return .reply(text("\(entry.title) was changed since, so it was left as it is."))
        }
        let options = AlborSettingValues.options(entry) ?? []
        let words = "Undo the setting change \(entry.title): \(AlborSettingValues.label(options, receipt.after)) \u{2192} \(AlborSettingValues.label(options, receipt.before))"
        let chat = ctx.chat
        return .plan(Plan(toolClass: .change, words: words) {
            let said = undoSetting(receipt, entry, settings, chat: chat)
            return Outcome(reply: text(said ?? "\(entry.title) was changed since, so it was left as it is.", error: said == nil))
        })
    }
}

// MARK: - Reading and writing a setting

/// One setting's value as a word the AI can pass back: "on"/"off", an option's value.
@MainActor
enum AlborSettingValues {
    static func options(_ entry: AlborSettingEntry) -> [(value: String, label: String)]? {
        switch entry.control {
        case .toggle, .serviceToggle: return [("on", "On"), ("off", "Off")]
        case let .choice(_, _, options), let .serviceChoice(_, _, options): return options
        case let .choiceInt(_, _, options): return options.map { (String($0.0), $0.1) }
        case let .choiceBool(_, _, options): return options.map { ($0.1.lowercased(), $0.1) }
        case .link: return nil
        }
    }

    static func current(_ entry: AlborSettingEntry, _ settings: NookSettingsService) -> String? {
        let defaults = UserDefaults.standard
        switch entry.control {
        case let .toggle(key, def, inverted):
            let stored = defaults.object(forKey: key) as? Bool ?? def
            return (stored != inverted) ? "on" : "off"
        case let .serviceToggle(path): return settings[keyPath: path] ? "on" : "off"
        case let .choice(key, def, _): return defaults.string(forKey: key) ?? def
        case let .choiceInt(key, def, _): return String(defaults.object(forKey: key) as? Int ?? def)
        case let .choiceBool(key, def, options):
            let stored = defaults.object(forKey: key) as? Bool ?? def
            return options.first { $0.0 == stored }?.1.lowercased()
        case let .serviceChoice(get, _, _): return get(settings)
        case .link: return nil
        }
    }

    @discardableResult
    static func set(_ entry: AlborSettingEntry, _ settings: NookSettingsService, _ value: String) -> Bool {
        let defaults = UserDefaults.standard
        switch entry.control {
        case let .toggle(key, _, inverted):
            guard value == "on" || value == "off" else { return false }
            defaults.set((value == "on") != inverted, forKey: key)
        case let .serviceToggle(path):
            guard value == "on" || value == "off" else { return false }
            settings[keyPath: path] = (value == "on")
        case let .choice(key, _, _): defaults.set(value, forKey: key)
        case let .choiceInt(key, _, _):
            guard let number = Int(value) else { return false }
            defaults.set(number, forKey: key)
        case let .choiceBool(key, _, options):
            guard let match = options.first(where: { $0.1.lowercased() == value }) else { return false }
            defaults.set(match.0, forKey: key)
        case let .serviceChoice(_, set, _): set(settings, value)
        case .link: return false
        }
        return true
    }

    /// The option the model's word names (its value or its label), as the option's value.
    static func parse(_ raw: Any?, _ options: [(value: String, label: String)]) -> String? {
        var word = ((raw as? String) ?? (raw as? NSNumber)?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if options.count == 2, options.first?.value == "on" {
            if ["true", "yes", "1", "enable", "enabled"].contains(word) { word = "on" }
            if ["false", "no", "0", "disable", "disabled"].contains(word) { word = "off" }
        }
        return options.first { $0.value.lowercased() == word || $0.label.lowercased() == word }?.value
    }

    static func label(_ options: [(value: String, label: String)], _ value: String) -> String {
        options.first { $0.value == value }?.label ?? value
    }
}
