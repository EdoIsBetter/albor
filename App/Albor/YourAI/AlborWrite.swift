// Licensed under GPL-3.0. See LICENSE.
//
//  AlborWrite.swift
//  Albor
//
//  The `write` tool, for every AI that acts on tabs (Your AI through AlborToolServer, a model with a key
//  through BrowserToolExecutor; never Albor AI on this Mac): what it refuses, what its card says, when it
//  asks, and what it tells the AI afterwards. The typing itself is AlborTyping.
//

import Foundation
import NookWeb
import WebKit

@MainActor
enum AlborWrite {
    nonisolated static let name = "write"
    nonisolated static let words = "Type into the current tab at its cursor with real key presses: documents in online editors "
        + "(Google Docs, Sheets, Slides, Word, Excel, PowerPoint, Notion) and editable areas of other pages. Open or find the "
        + "document first. A new line is Return and a tab is Tab, so in a spreadsheet or table Tab moves to the next cell and "
        + "Return to the next row. keys are pressed before the text. Albor asks the person itself, so don't ask them first, "
        + "and send long text in as few calls as you can."

    nonisolated static var properties: [String: Any] {
        ["text": ["type": "string", "description": "What to type"],
         "keys": ["type": "array", "items": ["type": "string"], "description": "Keys to press first, in order: \(AlborTypingRules.keyList)"],
         "replace": ["type": "boolean", "description": "Select everything first, so the text takes the place of what is there"]]
    }

    /// What the approval card says.
    struct Question {
        /// "Type in “Trip plan” (Google Docs)".
        let action: String
        let lines: [String]
        /// The whole text, shown in the card, which scrolls.
        let text: String
    }

    struct Result {
        let words: String
        var error = false
        /// A document that was typed in, for its card.
        var touch: AlborDocumentTouch?
    }

    /// `granted` and `grant`: the documents already allowed in this answer. `stop`: words ending it between
    /// pieces (Stop was pressed).
    static func run(_ args: [String: Any], browserManager: BrowserManager, state: BrowserWindowState, cursorName: String?,
                    granted: (String) -> Bool, grant: (String) -> Void, ask: (Question) async -> Bool,
                    stop: @MainActor () -> String?) async -> Result {
        func fail(_ words: String) -> Result { Result(words: words, error: true) }
        if state.isIncognito { return fail("This is a private window; the assistant doesn't act here.") }
        let text = args["text"] as? String ?? ""
        let names = (args["keys"] as? [Any])?.map { "\($0)" } ?? (args["keys"] as? String).map { [$0] } ?? []
        let replace = (args["replace"] as? NSNumber)?.boolValue ?? false
        var keys: [AlborStroke] = []
        for key in names {
            guard let stroke = AlborTypingRules.key(key) else { return fail("“\(key.prefix(40))” isn't a key write presses. It has: \(AlborTypingRules.keyList).") }
            keys.append(stroke)
        }
        guard text.count <= AlborTypingRules.mostCharacters, keys.count <= AlborTypingRules.mostKeys else {
            return fail("Too long for one call: at most \(AlborTypingRules.mostCharacters) characters and \(AlborTypingRules.mostKeys) keys.")
        }
        let typed = AlborTypingRules.strokes(text)
        guard !keys.isEmpty || !typed.isEmpty else { return fail("Nothing to type: give text or keys.") }
        let selectAll = AlborTypingRules.key("cmd+a")!
        let strokes = (replace ? [selectAll] : []) + keys + typed

        let tabs = browserManager.tabs
        guard let item = state.selectedItemID, let webView = browserManager.getWebView(for: item, in: state.id),
              let url = webView.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            return fail("There's no web page in the current tab to type in.")
        }
        guard webView.window != nil, !webView.isHiddenOrHasHiddenAncestor else {
            return fail("The tab isn't the one showing in its window, so nothing was typed. Switch to it first.")
        }
        if AlborTypingRules.signsIn(url) { return fail("This is a sign-in page: nothing is typed there.") }
        // Refused before anyone is asked.
        let page = await AlborTyping.look(webView)
        if let why = page.refusal { return fail(why) }

        let document = AlborEditors.document(url)
        let identity = document?.identity ?? url.absoluteString
        let title = document.map { AlborEditors.title(webView.title ?? "", service: $0.service) }
            ?? AlborMoreTools.clip(webView.title ?? "", 60)
        let place = document?.service ?? url.host ?? "this page"
        let wipes = replace || keys.contains { $0.edit == selectAll.edit }
        if document == nil || !granted(identity) || (wipes && !granted("replace " + identity)) {
            let verb = wipes ? "Replace everything in" : typed.isEmpty ? "Press keys in" : "Type in"
            var lines: [String] = []
            if !names.isEmpty { lines.append("Keys first: " + AlborMoreTools.clip(names.joined(separator: ", "), 200)) }
            if wipes { lines.append("Selects everything first") }
            if document == nil, strokes.contains(where: \.isReturn) { lines.append("Return may send this") }
            let action = "\(verb) \(title.isEmpty ? "this page" : "“\(title)”") (\(place))"
            guard await ask(Question(action: action, lines: lines, text: text)) else {
                return fail("The person didn't allow this. Nothing was typed. Don't try it another way; ask them what to do.")
            }
        }

        /// Still the same tab, showing the same document.
        func moved() -> String? {
            if Task.isCancelled { return "Stopped." }
            if let why = stop() { return why }
            guard state.selectedItemID == item else { return "The person is on another tab now, so it stopped." }
            let now = webView.url.map { AlborEditors.document($0)?.identity ?? $0.absoluteString }
            // A page that isn't a known editor may change its own address as it is typed in (a search box).
            if document == nil ? webView.url?.host != url.host || webView.url?.path != url.path : now != identity {
                return "The page changed, so it stopped."
            }
            return nil
        }
        // A Google document draws its text on a canvas: its export, before and after, can say it arrived.
        let words = typed.map(\.characters).joined()
        let checks = document?.service == "Google Docs" && !words.isEmpty
        let started = Date()
        let before = checks ? await AlborDocumentText.read(webView, within: 1.5) : nil
        let looked = Date().timeIntervalSince(started)
        if let why = moved() { return fail(why + " Nothing was typed.") }
        if document != nil {
            grant(identity)
            if wipes { grant("replace " + identity) }
        }

        if let cursorName {
            var spot = page.spot
            // A hidden field is where the editor listens, not where the words appear.
            if page.hidden || spot == nil, let rect = await AlborTyping.documentRect(webView) {
                let scale = webView.pageZoom * webView.magnification
                spot = CGPoint(x: rect.midX / scale, y: rect.midY / scale)
            }
            if let spot {
                await AlborAICursor.press(spot, on: webView, name: cursorName, accent: AlborAICursor.accent(state, tabs))
            }
        }

        let report = await AlborTyping.type(strokes, into: webView, editor: document != nil, stop: moved)
        let changes = !typed.isEmpty || keys.contains { $0.isReturn || $0.isTab || $0.code == 51 || $0.code == 117 || ($0.edit != nil && !$0.functionKey && $0.edit != selectAll.edit) }
        var touch: AlborDocumentTouch?
        if let document, report.sent > 0, changes, report.verdict != .nothing {
            touch = AlborDocumentTouch(document: document, title: title, webView: webView)
        }
        if let why = report.stopped {
            return report.sent == 0 ? fail(why) : Result(words: "Stopped after \(report.sent) of \(strokes.count) keys: \(why) Look at the page before going on.", error: true, touch: touch)
        }
        switch report.verdict {
        case .checked: return Result(words: "Typed, and the text is in the field.", touch: touch)
        case .nothing: return fail("Nothing took the text: the field didn't change. Click into the document and try again.")
        case .unchecked:
            if let before {
                // The export may be a few seconds behind: about 3 seconds in all are spent on it.
                let until = Date().addingTimeInterval(max(1, 3 - looked))
                while until.timeIntervalSinceNow > 0.2, moved() == nil {
                    if let after = await AlborDocumentText.read(webView, within: until.timeIntervalSinceNow),
                       AlborDocumentRules.typed(words, before: before, after: after, replaced: wipes) {
                        return Result(words: "Typed, and the text is in the document.", touch: touch)
                    }
                    try? await Task.sleep(for: .milliseconds(500))
                }
            }
            return Result(words: (typed.isEmpty ? "Keys pressed" : "Typed") + "; couldn't check what the page holds now. Look (screenshot or read_page) before saying it is there.", touch: touch)
        }
    }
}
