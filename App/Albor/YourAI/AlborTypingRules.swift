// Licensed under GPL-3.0. See LICENSE.
//
//  AlborTypingRules.swift
//  Albor
//
//  The parts of the `write` tool that need no page: which keys there are, which addresses make a new
//  document, which pages are sign-in pages. Foundation only, so it can be checked on its own
//  (scripts/albor/check-typing). Key codes and names after Yab's AgentKeys.swift (Apache-2.0).
//

import Foundation

/// One key going into a page.
struct AlborStroke: Equatable {
    var code: UInt16
    var characters: String
    var command = false
    var shift = false
    /// Arrows and their kin carry the function-key flags a keyboard gives them.
    var functionKey = false
    /// For a ⌘ key: WebKit's editing command, run when the page leaves the key alone (the menu never sees it).
    var edit: String?
    /// Typed words, as opposed to a key pressed.
    var isText = false

    var isReturn: Bool { code == 36 }
    var isTab: Bool { code == 48 }
}

enum AlborTypingRules {
    /// The most one call types.
    static let mostCharacters = 20_000
    static let mostKeys = 200

    private static func fn(_ value: Int) -> String { String(UnicodeScalar(value)!) }

    private static let named: [String: (code: UInt16, characters: String, function: Bool)] = [
        "return": (36, "\r", false), "enter": (36, "\r", false), "tab": (48, "\t", false), "escape": (53, "\u{1b}", false),
        "backspace": (51, "\u{7f}", false), "delete": (117, fn(0xF728), true),
        "up": (126, fn(0xF700), true), "down": (125, fn(0xF701), true), "left": (123, fn(0xF702), true), "right": (124, fn(0xF703), true),
        "home": (115, fn(0xF729), true), "end": (119, fn(0xF72B), true), "pageup": (116, fn(0xF72C), true), "pagedown": (121, fn(0xF72D), true),
    ]

    /// The only ⌘ keys there are: nothing that prints, saves, closes, quits, opens or touches the clipboard.
    private static let commandLetters: [String: (code: UInt16, edit: String)] = [
        "a": (0, "SelectAll"), "b": (11, "ToggleBold"), "i": (34, "ToggleItalic"), "u": (32, "ToggleUnderline"), "z": (6, "Undo"),
    ]

    private static let commandMoves: [String: String] = [
        "home": "MoveToBeginningOfDocument", "up": "MoveToBeginningOfDocument", "end": "MoveToEndOfDocument",
        "down": "MoveToEndOfDocument", "left": "MoveToBeginningOfLine", "right": "MoveToEndOfLine",
    ]

    static let keyList = "Return, Tab, Escape, Backspace, Delete, Up, Down, Left, Right, Home, End, PageUp, PageDown, "
        + "each also with Shift; Cmd+A, Cmd+B, Cmd+I, Cmd+U, Cmd+Z, and Cmd with Home, End or an arrow, each also with Shift"

    /// "Return", "Shift+End", "Cmd+b". Nil for anything not in the list.
    static func key(_ name: String) -> AlborStroke? {
        var parts = name.lowercased().replacingOccurrences(of: " ", with: "").split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        guard let last = parts.popLast(), !last.isEmpty else { return nil }
        var command = false, shift = false
        for part in parts {
            switch part {
            case "cmd", "command", "meta": command = true
            case "shift": shift = true
            default: return nil
            }
        }
        let word = last.hasPrefix("arrow") ? String(last.dropFirst(5)) : last
        if command {
            if let letter = commandLetters[word] {
                return AlborStroke(code: letter.code, characters: word, command: true, shift: shift,
                                   edit: word == "z" && shift ? "Redo" : letter.edit)
            }
            guard let move = commandMoves[word], let n = named[word] else { return nil }
            return AlborStroke(code: n.code, characters: n.characters, command: true, shift: shift, functionKey: true,
                               edit: shift ? move + "AndModifySelection" : move)
        }
        guard let n = named[word] else { return nil }
        return AlborStroke(code: n.code, characters: n.characters, shift: shift, functionKey: n.function)
    }

    /// The keys a US keyboard has, so `event.code` and `keyCode` are right for them.
    private static let codes: [Character: UInt16] = {
        var out: [Character: UInt16] = [:]
        let rows: [(String, [UInt16])] = [
            ("abcdefghijklmnopqrstuvwxyz", [0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6]),
            ("0123456789", [29, 18, 19, 20, 21, 23, 22, 26, 28, 25]),
            (" -=[];',./\\`", [49, 27, 24, 33, 30, 41, 39, 43, 47, 44, 42, 50]),
        ]
        for (characters, values) in rows { for (c, v) in zip(characters, values) { out[c] = v } }
        return out
    }()

    /// A key code no keyboard has, for characters without a key of their own (é, “, emoji).
    private static let noKey: UInt16 = 0xFF

    /// `text` as keys: a new line is Return, a tab is Tab. Other control characters and the private-use
    /// ones AppKit reads as arrows and function keys are left out, so words can't press keys.
    static func strokes(_ text: String) -> [AlborStroke] {
        let plain = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{2028}", with: "\n").replacingOccurrences(of: "\u{2029}", with: "\n")
        return plain.compactMap { character in
            if character == "\n" { return key("return") }
            if character == "\t" { return key("tab") }
            let scalars = character.unicodeScalars.filter { $0.properties.generalCategory != .control && !(0xF700...0xF8FF).contains($0.value) }
            guard !scalars.isEmpty else { return nil }
            let kept = String(String.UnicodeScalarView(scalars))
            let lower = Character(kept.prefix(1).lowercased())
            let code = kept.count == 1 ? codes[lower] : nil
            return AlborStroke(code: code ?? noKey, characters: kept, shift: code != nil && kept != kept.lowercased(), isText: true)
        }
    }

    /// The service an address makes a new document in, when opening it does that. By exact list.
    static func creates(_ url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              var host = url.host?.lowercased() else { return nil }
        while host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let shortcuts = ["docs.new": "Google Docs", "doc.new": "Google Docs", "documents.new": "Google Docs",
                         "sheets.new": "Google Sheets", "sheet.new": "Google Sheets", "spreadsheet.new": "Google Sheets",
                         "slides.new": "Google Slides", "slide.new": "Google Slides", "deck.new": "Google Slides",
                         "presentation.new": "Google Slides", "word.new": "Word", "excel.new": "Excel",
                         "powerpoint.new": "PowerPoint", "ppt.new": "PowerPoint", "notion.new": "Notion", "page.new": "Notion",
                         "forms.new": "Google Forms", "form.new": "Google Forms"]
        if let service = shortcuts[host] { return service }
        guard host == "docs.google.com" else { return nil }
        var path = url.pathComponents.filter { $0 != "/" }.map { $0.lowercased() }
        if path.count > 2, path[1] == "u" { path.removeSubrange(1...2) }
        let kinds = ["document": "Google Docs", "spreadsheets": "Google Sheets", "presentation": "Google Slides", "forms": "Google Forms"]
        guard path.count >= 2, path[1] == "create" else { return nil }
        return kinds[path[0]]
    }

    /// Sign-in pages: nothing is typed there.
    static func signsIn(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        if ["accounts.google.com", "login.microsoftonline.com", "login.live.com", "login.microsoft.com", "appleid.apple.com",
            "idmsa.apple.com", "account.apple.com"].contains(host) { return true }
        if ["login.", "signin.", "auth.", "sso."].contains(where: host.hasPrefix) { return true }
        let words: Set<String> = ["login", "log-in", "signin", "sign-in", "sign_in", "signup", "sign-up", "oauth", "authorize"]
        return url.pathComponents.contains { words.contains($0.lowercased()) }
    }
}
