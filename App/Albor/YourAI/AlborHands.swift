// Licensed under GPL-3.0. See LICENSE.
//
//  AlborHands.swift
//  Albor
//
//  The page tools as Claude, ChatGPT and models with a key get them (Albor AI on this Mac keeps its own):
//  their words, and what ties AlborPage to the app: the question about a press (AlborClickTarget), the AI's
//  cursor, Stop, Look It Up's guarded tabs. The tools follow Yab's (Apache-2.0, McpToolsPage.swift).
//

import Foundation
import NookWeb
import WebKit

@MainActor
enum AlborHands {

    // MARK: - Words

    /// Said to the model with its other instructions.
    static let brief = " To act on a page, call page_elements first and act by ref. Every action answers with what changed, so don't read the page again to check. For drawn pages (canvas apps, maps, a spreadsheet's grid), take a screenshot and click or drag by x and y."

    static let mapWords = "A map of the current page: every button, link, field and menu with a short ref (e12, or f1e3 inside a frame) that stays while the page lasts. Take it first and act by ref. Lines on screen are kept first when the page is too long."
    static let clickWords = "Click on the current page by ref from page_elements (or by visible text, a CSS selector, or x and y in pixels of the latest screenshot). A real click. Answers with what changed. If something covers the target it says what, and nothing is clicked. The person is asked first for anything that commits them, such as paying or sending."
    static let typeWords = "Replace what is in a field on the current page, found by ref or by its label, placeholder or name. submit presses Return (the person may be asked). To write in a document, use write."
    static let hoverWords = "Rest the pointer on an element (by ref, or x and y of the latest screenshot), to open menus and tooltips that show on hover. Answers with what appeared."
    static let scrollWords = "Scroll the page, or the list that holds ref (or the point x, y). dy is in pixels, positive down (default 600); dx positive right."
    static let dragWords = "Drag with a real pointer: from ref (or x, y) to to_ref (or to_x, to_y, or dx, dy pixels away). x and y are pixels of the latest screenshot; dx and dy are page pixels. The person is asked first if either end is a risky control."
    static let chooseWords = "Choose an option of a menu or list: a <select> by value or words, or the page's own list or menu (ref is what opens it)."
    static let waitWords = "Wait until the page shows some text, until some text is gone, or until the address contains something; with none of these, until it has loaded. At most 20 seconds. Answers with what changed."

    private static func string(_ words: String) -> [String: Any] { ["type": "string", "description": words] }
    private static func number(_ words: String) -> [String: Any] { ["type": "number", "description": words] }
    private static let ref = string("Ref from page_elements, such as e12")

    static let mapProperties: [String: Any] = [
        "filter": string("Only lines containing this"),
        "limit": ["type": "integer", "description": "Most lines to return"],
    ]

    /// `points`: the model sees screenshots, so it can name a point.
    static func clickProperties(points: Bool) -> [String: Any] {
        var out: [String: Any] = [
            "ref": ref, "element": string("What the ref is, in the control's own words; nothing is pressed if it is something else"),
            "text": string("Visible text of the button, link or input"), "selector": string("CSS selector"),
            "double": ["type": "boolean", "description": "Double click"],
        ]
        if points { out["x"] = number("Across, in pixels of the latest screenshot"); out["y"] = number("Down, in pixels of the latest screenshot") }
        return out
    }
    static let typeProperties: [String: Any] = [
        "ref": ref, "label": string("The field's label, placeholder or name"), "text": string("The text to type"),
        "submit": ["type": "boolean", "description": "Press Return afterwards"],
    ]
    static func hoverProperties(points: Bool) -> [String: Any] {
        points ? ["ref": ref, "x": number("Across, in screenshot pixels"), "y": number("Down, in screenshot pixels")] : ["ref": ref]
    }
    static func scrollProperties(points: Bool) -> [String: Any] {
        hoverProperties(points: points).merging(["dy": number("Pixels down (negative up), default 600"), "dx": number("Pixels right")]) { $1 }
    }
    static func dragProperties(points: Bool) -> [String: Any] {
        var out: [String: Any] = ["ref": ref, "to_ref": string("Ref to let go on"), "dx": number("Or this many page pixels right"), "dy": number("Or this many page pixels down")]
        if points {
            out["x"] = number("From, across, in screenshot pixels"); out["y"] = number("From, down, in screenshot pixels")
            out["to_x"] = number("To, across, in screenshot pixels"); out["to_y"] = number("To, down, in screenshot pixels")
        }
        return out
    }
    static let chooseProperties: [String: Any] = ["ref": ref, "value": string("The option, by its words or value")]
    static let waitProperties: [String: Any] = [
        "text": string("Until the page shows this"), "gone": string("Until this text is gone"),
        "url": string("Until the address contains this"), "seconds": number("Longest wait, default 10, at most 20"),
    ]

    // MARK: - For models with a key (their names are BrowserToolExecutor's)

    static let definitions: [AIToolDefinition] = {
        func tool(_ name: String, _ words: String, _ properties: [String: Any], _ required: [String] = []) -> AIToolDefinition {
            var parameters: [String: Any] = ["type": "object", "properties": properties]
            if !required.isEmpty { parameters["required"] = required }
            return AIToolDefinition(name: name, description: words, parameters: parameters)
        }
        return [
            tool("getInteractiveElements", mapWords.replacingOccurrences(of: "page_elements", with: "getInteractiveElements"), mapProperties),
            tool("clickElement", "Click on the current page by ref from getInteractiveElements, or by visible text or CSS selector. Always give element with a ref. Answers with what changed; if something covers the target it says what, and nothing is clicked.",
                 clickProperties(points: false)),
            tool("fillField", "Replace what is in a field, found by ref or by its label. submit presses Return (the person may be asked).", typeProperties, ["text"]),
            tool("hoverElement", "Rest the pointer on an element, to open menus and tooltips that show on hover.", hoverProperties(points: false), ["ref"]),
            tool("scrollPage", "Scroll the page, or the list that holds ref. dy positive is down (default 600).", scrollProperties(points: false)),
            tool("dragElement", "Drag from ref to to_ref, or by dx and dy pixels.", dragProperties(points: false), ["ref"]),
            tool("chooseOption", chooseWords, chooseProperties, ["ref", "value"]),
            tool("waitForPage", waitWords, waitProperties),
        ]
    }()

    static let newNames = ["hoverElement", "scrollPage", "dragElement", "chooseOption", "waitForPage"]
    static let names = Set(definitions.map(\.name))

    /// The name Your AI's tools go by, which the step lines are written for (AlborBrief.step).
    static func stepName(_ name: String) -> String {
        ["getInteractiveElements": "page_elements", "clickElement": "click", "fillField": "type", "hoverElement": "hover",
         "scrollPage": "scroll", "dragElement": "drag", "chooseOption": "choose", "waitForPage": "wait"][name] ?? name
    }

    /// The tools a model with a key is offered: the newer words in place of the older ones, and the new tools.
    static func offered(_ older: [AIToolDefinition], enabled: Set<String>) -> [AIToolDefinition] {
        older.map { tool in definitions.first { $0.name == tool.name } ?? tool }
            + definitions.filter { newNames.contains($0.name) && enabled.contains($0.name) }
    }

    // MARK: - Running one

    struct Host {
        var webView: WKWebView
        var browserManager: BrowserManager
        var windowState: BrowserWindowState
        var cursorName: String?
        /// Claude and ChatGPT: Albor's question about a press. Nil for a model with a key.
        var approval: ((AlborClickTarget) async -> AlborClickAnswer)?
        /// Claude and ChatGPT: a yes or no of the chat's, for what isn't a button.
        var ask: ((_ action: String, _ lines: [String]) async -> Bool)?
        /// A model with a key: the panel's own approval dialog, and whether it asks before each change.
        var confirm: ((_ name: String, _ args: [String: Any]) async -> Bool)?
        var asksEachChange = false
        /// Ends a turn: Stop, or a newer message.
        var stopped: @MainActor () -> String? = { nil }
    }

    static func run(_ name: String, _ args: [String: Any], _ host: Host) async -> (words: String, error: Bool) {
        let webView = host.webView, state = host.windowState
        if state.isIncognito { return ("This is a private window; the assistant doesn't act here.", true) }
        watchFileDialogs()
        let page = AlborPage.of(webView)
        let guarded = host.browserManager.tabs.session(for: webView)?.guardsCommits == true
        let selected = state.selectedItemID
        let keyModel = host.approval == nil

        var env = AlborPageEnv(payment: BrowserToolExecutor.paymentScript)
        env.knownEditor = webView.url.flatMap(AlborEditors.document) != nil
        env.guarded = guarded
        env.stop = { state.selectedItemID != selected ? "The person switched tabs, so it stopped." : host.stopped() }
        if let cursorName = host.cursorName {
            env.cursor = { await AlborAICursor.press($0, on: webView, name: cursorName,
                                                      accent: AlborAICursor.accent(state, host.browserManager.tabs)) }
        }
        env.fence = { keyModel ? $0 : AlborMoreTools.untrusted($0) }
        env.mayFill = { GuardedTools.refusal(tool: "fillField", label: $0, guarded: guarded) }
        env.ask = { action, lines in
            if guarded { return false }
            if let ask = host.ask { return await ask(action, lines) }
            return await host.confirm?("clickElement", ["1 what": action, "2 note": lines.joined(separator: ". ")]) ?? false
        }
        env.approve = { found in
            if guarded, let refusal = GuardedTools.refusal(tool: "clickElement", label: found.label.isEmpty ? nil : found.label, guarded: true) {
                return AlborVerdict(refusal: refusal)
            }
            let target = AlborClickTarget(label: found.label, text: found.text, site: AlborSiteRules.site(webView.url),
                                          amount: found.amount, cardForm: found.cardForm, sendsForm: found.sendsForm,
                                          link: found.link, language: found.language, sample: found.sample)
            if let approval = host.approval {
                let answer = await approval(target)
                return AlborVerdict(refusal: answer.refusal, undo: { AlborSiteRules.shared.takeBack(answer.paid) })
            }
            // A model with a key: the person's rules, as before; the panel has asked already about click and type.
            if let never = target.never { return AlborVerdict(refusal: never) }
            // Dragging and choosing are not in the panel's list of changes, so they are asked about here.
            if name == "dragElement" || name == "chooseOption",
               host.asksEachChange || AlborRisk.isRisky(found.label) {
                let what = (name == "dragElement" ? "Drag " : "Choose ") + "“\(found.label.isEmpty ? "an unnamed control" : String(found.label.prefix(80)))”"
                guard await host.confirm?(name, ["1 what": what]) == true else {
                    return AlborVerdict(refusal: "The person didn't allow this. Don't try it another way; ask them what to do.")
                }
            }
            return AlborVerdict()
        }

        func text(_ key: String) -> String? { (args[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        func number(_ key: String) -> Double? { (args[key] as? NSNumber)?.doubleValue ?? (args[key] as? String).flatMap(Double.init) }
        func flag(_ key: String) -> Bool { (args[key] as? NSNumber)?.boolValue ?? (args[key] as? String == "true") }
        func aim(_ ref: String = "ref", _ x: String = "x", _ y: String = "y") -> AlborAim? {
            if let ref = text(ref) { return .ref(ref) }
            if !keyModel, let px = number(x), let py = number(y) { return .pixel(px, py) }
            return nil
        }

        let result: AlborActResult
        switch name {
        case "getInteractiveElements":
            result = await page.map(filter: text("filter") ?? "", limit: number("limit").map { max(1, Int(min($0, 6000))) } ?? .max, env: env)
        case "clickElement":
            let element = text("element")
            // The panel's dialog shows the call as it is: a bare ref would tell the person nothing.
            if keyModel, host.asksEachChange, text("ref") != nil, element == nil {
                return ("Say in element what \(text("ref")!) is, in the control's own words.", true)
            }
            guard let target = aim() ?? text("selector").map(AlborAim.selector) ?? text("text").map(AlborAim.text) else {
                return ("Give a ref (from page_elements), visible text, a selector, or x and y of a screenshot.", true)
            }
            result = await page.click(target, double: flag("double"), expected: element, env: env)
        case "fillField":
            guard let words = args["text"] as? String, let target = text("ref").map(AlborAim.ref) ?? text("label").map(AlborAim.field) else {
                return ("Provide the field's 'ref' or 'label' and the 'text' to type", true)
            }
            result = await page.type(target, text: words, submit: flag("submit"), env: env)
        case "hoverElement":
            guard let target = aim() else { return ("Give a ref, or x and y of a screenshot.", true) }
            result = await page.hover(target, env: env)
        case "scrollPage":
            result = await page.scroll(aim(), dy: number("dy") ?? (number("dx") == nil ? 600 : 0), dx: number("dx") ?? 0, env: env)
        case "dragElement":
            guard let from = aim() else { return ("Say what to drag: a ref, or x and y of a screenshot.", true) }
            let to = aim("to_ref", "to_x", "to_y")
            let dx = keyModel || to == nil ? number("dx") : nil, dy = keyModel || to == nil ? number("dy") : nil
            guard to != nil || dx != nil || dy != nil else { return ("Say where to let go: to_ref, to_x and to_y, or dx and dy.", true) }
            result = await page.drag(from, to: to, dx: dx ?? 0, dy: dy ?? 0, env: env)
        case "chooseOption":
            guard let target = text("ref").map(AlborAim.ref), let value = text("value") else { return ("Give the ref of the menu and the value.", true) }
            result = await page.choose(target, value: value, env: env)
        case "waitForPage":
            result = await page.wait(text: text("text"), gone: text("gone"), url: text("url"), seconds: number("seconds") ?? 10, env: env)
        default:
            return ("Unknown tool: \(name)", true)
        }
        return (result.words, result.error)
    }

    /// While an AI is pressing, a page that opens a file dialog gets none: uploading is the person's.
    private static func watchFileDialogs() {
        PageSession.declinesOpenPanel = { AlborPage.isPressing($0) }
    }
}
