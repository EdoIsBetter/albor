// Licensed under GPL-3.0. See LICENSE.
//
//  BrowserToolExecutor.swift
//  Nook
//
//  Executes browser tool calls using BrowserManager and WebView APIs
//

import Foundation
import OSLog
import WebKit
import NookTabsCore
import NookWeb

@MainActor
class BrowserToolExecutor {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nook", category: "BrowserToolExecutor")

    weak var browserManager: BrowserManager?
    weak var windowState: BrowserWindowState?
    /// DevMCP's Agent space: tools act on its tabs instead of what the window shows.
    let agentSpace: UUID?

    init(browserManager: BrowserManager? = nil, windowState: BrowserWindowState? = nil, agentSpace: UUID? = nil) {
        self.browserManager = browserManager
        self.windowState = windowState
        self.agentSpace = agentSpace
    }

    // MARK: - Tool Definitions

    func availableToolDefinitions(enabledTools: Set<String>) -> [AIToolDefinition] {
        let tools = BrowserTools.allTools.filter { enabledTools.contains($0.name) }
        guard hasKeyModel else { return tools }
        // Albor: a model with a key gets the page tools by ref (AlborHands), and `write`.
        return AlborHands.offered(tools, enabled: enabledTools) + (enabledTools.contains(AlborWrite.name) ? [BrowserTools.write] : [])
    }

    /// Albor: the AI panel's model is one the person added with a key, not Albor AI on this Mac.
    private var hasKeyModel: Bool {
        guard let type = browserManager?.aiConfigService?.activeProviderType else { return false }
        return type != .appleIntelligence
    }

    /// Albor: the documents `write` was allowed in for the message being answered.
    private var writeGrants: (message: String, ids: Set<String>) = ("", [])

    private var message: String {
        browserManager?.aiService?.messages.last { $0.role == .user }.map { "\($0.id)" } ?? ""
    }

    /// Albor: `write` for a model with a key; its card is the chat's own approval dialog.
    private func executeWrite(_ args: [String: Any], browserManager: BrowserManager, windowState: BrowserWindowState) async -> (String, Bool) {
        guard hasKeyModel, agentSpace == nil, let confirm = confirmationHandler else { return ("write isn't available here.", true) }
        let asked = message
        if writeGrants.message != asked { writeGrants = (asked, []) }
        let done = await AlborWrite.run(
            args, browserManager: browserManager, state: windowState, cursorName: cursorName,
            granted: { writeGrants.ids.contains($0) },
            grant: { writeGrants.ids.insert($0) },
            ask: { question in
                var shown: [String: Any] = ["1 what": question.action]
                if !question.lines.isEmpty { shown["2 note"] = question.lines.joined(separator: ". ") }
                if !question.text.isEmpty { shown["3 text"] = question.text }
                return await confirm(AlborWrite.name, shown)
            },
            stop: { self.message == asked ? nil : "Stopped." })
        return (done.words, done.error)
    }

    /// Albor: opening this address makes a document in the person's account: ask, unless every opening is
    /// asked about already.
    private func mayCreate(_ url: URL) async -> Bool {
        guard let confirm = confirmationHandler, let service = AlborTypingRules.creates(url),
              browserManager?.aiConfigService?.browserToolsConfig.executionMode == .auto else { return true }
        return await confirm("createTab", ["creates": "A new \(service) document in your account", "url": url.absoluteString])
    }

    /// Callback for requesting user confirmation before executing dangerous tools.
    /// Set by AIService to route through the standard approval UI.
    var confirmationHandler: ((_ toolName: String, _ args: [String: Any]) async -> Bool)?

    /// Albor: shows the person a tab reorganisation, one line per change, and returns whether to
    /// apply it. Set by AIService.
    var planConfirmationHandler: ((_ lines: [String]) async -> Bool)?
    /// Albor: the undo id of the last reorganisation applied, for the reply's Undo button.
    var lastTabUndoID: UUID?
    /// Albor (Your AI): what the plan about to be confirmed does, counted from the real data, so the approval
    /// card can say it exactly (closes, newFolders, intoFolders, renames, pins, unpins).
    var planCounts: [String: Int] = [:]
    /// Albor: settings and tabs found for the last reply, shown as cards under it.
    var lastSettingIDs: [String] = []
    var lastFoundTabs: [AlborFoundTab] = []
    /// Albor (Your AI): whether this click may happen: the person's rules, the payment limit, or their answer.
    /// Set for Claude's tools; nil for Albor AI, which keeps its own asking.
    var approvalHandler: ((_ target: AlborClickTarget) async -> AlborClickAnswer)?
    /// Albor: the name on the cursor shown where this AI clicks and types; nil shows none (outside AIs).
    var cursorName: String?
    /// Albor (Your AI): a yes or no of the chat's, and the words that end its turn (AlborHands).
    var askHandler: ((_ action: String, _ lines: [String]) async -> Bool)?
    var stopCheck: (@MainActor () -> String?)?

    /// Albor: Claude, ChatGPT and models with a key drive the page by ref and point (AlborHands); Albor AI
    /// on this Mac, DevMCP and everything else keep the tools below.
    private func handles(_ tool: String) -> Bool {
        AlborHands.names.contains(tool) && agentSpace == nil && (approvalHandler != nil || (hasKeyModel && confirmationHandler != nil))
    }

    private func executeHands(_ tool: String, _ args: [String: Any], webView: WKWebView, browserManager: BrowserManager,
                              windowState: BrowserWindowState) async -> (words: String, error: Bool) {
        var host = AlborHands.Host(webView: webView, browserManager: browserManager, windowState: windowState, cursorName: cursorName,
                                   approval: approvalHandler, ask: askHandler)
        if let stopCheck { host.stopped = stopCheck }
        if approvalHandler == nil {
            let asked = message
            host.confirm = confirmationHandler
            host.asksEachChange = browserManager.aiConfigService?.browserToolsConfig.executionMode == .askBeforeExecuting
            host.stopped = { [weak self] in self?.message == asked ? nil : "Stopped." }
            browserManager.aiService?.currentStepWords = AlborBrief.step(AlborHands.stepName(tool), args)
        }
        return await AlborHands.run(tool, args, host)
    }

    // MARK: - Execute Tool Call

    func execute(_ toolCall: AIToolCall) async throws -> AIToolResult {
        guard let browserManager = browserManager,
              let windowState = windowState else {
            return AIToolResult(toolCallId: toolCall.id, toolName: toolCall.name, content: "Browser not available", isError: true)
        }

        // On a tab Look It Up opened to act on, no script runs at all, asked or not.
        if toolCall.name == "executeJavaScript", let webView = getWebView(browserManager: browserManager, windowState: windowState),
           let refusal = GuardedTools.refusal(tool: toolCall.name, label: nil, guarded: isGuarded(webView, browserManager)) {
            return AIToolResult(toolCallId: toolCall.id, toolName: toolCall.name, content: refusal, isError: true)
        }

        // SECURITY: executeJavaScript ALWAYS requires user confirmation regardless of execution mode,
        // because it can run arbitrary code on the current page.
        if toolCall.name == "executeJavaScript" {
            if let handler = confirmationHandler {
                let approved = await handler(toolCall.name, toolCall.arguments)
                if !approved {
                    Self.log.warning("User denied executeJavaScript execution")
                    return AIToolResult(toolCallId: toolCall.id, toolName: toolCall.name, content: "User denied execution of executeJavaScript.", isError: true)
                }
            } else {
                Self.log.error("executeJavaScript called without a confirmation handler — denying by default")
                return AIToolResult(toolCallId: toolCall.id, toolName: toolCall.name, content: "executeJavaScript requires user confirmation but no confirmation handler is available.", isError: true)
            }
        }

        let result: String

        if toolCall.name == AlborWrite.name {
            let (words, error) = await executeWrite(toolCall.arguments, browserManager: browserManager, windowState: windowState)
            return AIToolResult(toolCallId: toolCall.id, toolName: toolCall.name, content: words, isError: error)
        }
        if handles(toolCall.name) {
            guard let webView = getWebView(browserManager: browserManager, windowState: windowState) else {
                return AIToolResult(toolCallId: toolCall.id, toolName: toolCall.name, content: "No active tab", isError: true)
            }
            let done = await executeHands(toolCall.name, toolCall.arguments, webView: webView, browserManager: browserManager, windowState: windowState)
            return AIToolResult(toolCallId: toolCall.id, toolName: toolCall.name, content: done.words, isError: done.error)
        }
        if AlborHands.newNames.contains(toolCall.name) {
            return AIToolResult(toolCallId: toolCall.id, toolName: toolCall.name, content: "\(toolCall.name) isn't available here.", isError: true)
        }
        if ["navigateToURL", "createTab"].contains(toolCall.name), let url = (toolCall.arguments["url"] as? String).flatMap(webURL),
           !(await mayCreate(url)) {
            return AIToolResult(toolCallId: toolCall.id, toolName: toolCall.name, content: "The person didn't allow this, so nothing was created.", isError: true)
        }

        switch toolCall.name {
        case "navigateToURL":
            result = try await executeNavigateToURL(toolCall.arguments, browserManager: browserManager, windowState: windowState)
        case "readPageContent":
            result = try await executeReadPageContent(toolCall.arguments, browserManager: browserManager, windowState: windowState)
        case "clickElement":
            result = try await executeClickElement(toolCall.arguments, browserManager: browserManager, windowState: windowState)
        case "fillField":
            result = try await executeFillField(toolCall.arguments, browserManager: browserManager, windowState: windowState)
        case "getInteractiveElements":
            result = try await executeGetInteractiveElements(toolCall.arguments, browserManager: browserManager, windowState: windowState)
        case "extractStructuredData":
            result = try await executeExtractStructuredData(toolCall.arguments, browserManager: browserManager, windowState: windowState)
        case "summarizePage":
            result = try await executeSummarizePage(browserManager: browserManager, windowState: windowState)
        case "searchInPage":
            result = try await executeSearchInPage(toolCall.arguments, browserManager: browserManager, windowState: windowState)
        case "getTabList":
            result = executeGetTabList(browserManager: browserManager, windowState: windowState)
        case "switchTab":
            result = try executeSwitchTab(toolCall.arguments, browserManager: browserManager, windowState: windowState)
        case "createTab":
            result = try executeCreateTab(toolCall.arguments, browserManager: browserManager, windowState: windowState)
        case "reorganizeTabs":
            result = await executeReorganizeTabs(toolCall.arguments, browserManager: browserManager, windowState: windowState)
        case "organizeTabs":
            result = await executeOrganizeTabs(toolCall.arguments, browserManager: browserManager, windowState: windowState)
        case "findSettings":
            result = alborFindSettings(toolCall.arguments)
        case "findTabs":
            result = await alborFindTabs(toolCall.arguments, browserManager: browserManager, windowState: windowState)
        case "findEmails":
            result = await alborFindEmails(toolCall.arguments, browserManager: browserManager, windowState: windowState)
        case "getSelectedText":
            result = try await executeGetSelectedText(browserManager: browserManager, windowState: windowState)
        case "executeJavaScript":
            result = try await executeJavaScript(toolCall.arguments, browserManager: browserManager, windowState: windowState)
        default:
            return AIToolResult(toolCallId: toolCall.id, toolName: toolCall.name, content: "Unknown tool: \(toolCall.name)", isError: true)
        }

        return AIToolResult(toolCallId: toolCall.id, toolName: toolCall.name, content: result)
    }

    // MARK: - Tool Implementations

    private func tabTitle(_ itemID: UUID, in tabs: TabsController) -> String {
        if let custom = tabs.item(itemID)?.customTitle, !custom.isEmpty { return custom }
        return tabs.session(for: itemID)?.title ?? tabs.item(itemID)?.displayTitle ?? ""
    }

    private func getWebView(browserManager: BrowserManager, windowState: BrowserWindowState) -> WKWebView? {
        if agentSpace != nil { return (try? browserManager.agentWebView()) ?? nil }
        guard let itemID = windowState.selectedItemID else { return nil }
        return browserManager.getWebView(for: itemID, in: windowState.id)
    }

    private func tabOrder(_ tabs: TabsController, _ windowState: BrowserWindowState) -> [UUID] {
        agentSpace.map(tabs.displayOrder(inSpace:)) ?? tabs.displayOrder(in: windowState)
    }

    /// A new selected tab: in the Agent space when there is one, without showing it. Opened
    /// while the tools' tab is guarded, it is guarded too.
    @discardableResult
    private func openTab(_ url: URL, _ tabs: TabsController, _ windowState: BrowserWindowState) -> UUID? {
        let from = agentSpace != nil ? tabs.agentItem : windowState.selectedItemID
        let opened = tabs.open(url: url, in: windowState, placement: .newTab, parent: agentSpace.map { .tabs(spaceID: $0) })
        if let opened, let from, tabs.session(for: from)?.guardsCommits == true { tabs.markGuarded(opened) }
        return opened
    }

    /// JSON-encodes a string for interpolation into a script. `JSONSerialization` raises an
    /// ObjC `NSInvalidArgumentException` for a bare string at the top level unless
    /// `.fragmentsAllowed` is set, and neither `try` nor `try?` catches an ObjC exception:
    /// it unwinds through the Swift async frames, leaves the main thread's executor tracking
    /// pointing at a dead stack frame, and the next `MainActor.assumeIsolated` anywhere in the
    /// app segfaults in `swift_getObjectType`.
    private func jsLiteral(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]),
              let literal = String(data: data, encoding: .utf8) else { return "\"\"" }
        return literal
    }

    /// Only web URLs. A file: URL would load with read access to its directory, and the
    /// read tools never prompt, so a page could have a local file read and sent elsewhere.
    private func webURL(_ string: String) -> URL? {
        guard let url = URL(string: string),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return url
    }

    private func executeNavigateToURL(_ args: [String: Any], browserManager: BrowserManager, windowState: BrowserWindowState) async throws -> String {
        guard let urlString = args["url"] as? String,
              let url = webURL(urlString) else {
            return "Invalid URL: only http and https URLs are allowed"
        }

        let newTab = args["newTab"] as? Bool ?? false
        let tabs = browserManager.tabs
        if agentSpace != nil {
            if !newTab, let id = tabs.agentItem, let session = tabs.ensureSession(for: id) {
                tabs.select(id, in: windowState)
                session.load(url)
            } else {
                openTab(url, tabs, windowState)
            }
            return "Navigated to \(urlString)\(newTab ? " in new tab" : "")"
        }

        guard (newTab ? openTab(url, tabs, windowState) : tabs.open(url: url, in: windowState, placement: .replaceCurrent)) != nil else {
            return "No active tab"
        }

        return "Navigated to \(urlString)\(newTab ? " in new tab" : "")"
    }

    private func executeReadPageContent(_ args: [String: Any], browserManager: BrowserManager, windowState: BrowserWindowState) async throws -> String {
        guard let webView = getWebView(browserManager: browserManager, windowState: windowState) else {
            return "No active tab"
        }

        let maxLength = args["maxLength"] as? Int ?? 8000
        let selector = args["selector"] as? String

        let script: String
        if let selector = selector {
            let selectorJSON = jsLiteral(selector)
            script = """
            (function() {
                const el = document.querySelector(\(selectorJSON));
                if (!el) return { error: 'Element not found' };
                return {
                    title: document.title,
                    url: window.location.href,
                    content: el.innerText.substring(0, \(maxLength))
                };
            })();
            """
        } else {
            script = """
            (function() {
                const clone = document.body.cloneNode(true);
                clone.querySelectorAll('script, style, noscript').forEach(el => el.remove());
                let text = clone.innerText || clone.textContent || '';
                text = text.replace(/\\s+/g, ' ').trim();
                if (text.length > \(maxLength)) text = text.substring(0, \(maxLength)) + '...';
                return { title: document.title, url: window.location.href, content: text };
            })();
            """
        }

        let result = try await webView.evaluateJavaScript(script)
        if let dict = result as? [String: Any] {
            if let error = dict["error"] as? String {
                return "Error: \(error)"
            }
            let title = dict["title"] as? String ?? ""
            let url = dict["url"] as? String ?? ""
            var content = dict["content"] as? String ?? ""
            // Albor: a Google document's text isn't in the page.
            if selector == nil { content = await AlborDocumentText.words(webView, page: content, most: maxLength).text }
            return "Title: \(title)\nURL: \(url)\n\n\(content)"
        }

        return "Failed to read page content"
    }

    /// Whether a tool's page is one Look It Up opened to act on (`PageSession.guardsCommits`).
    private func isGuarded(_ webView: WKWebView, _ browserManager: BrowserManager) -> Bool {
        browserManager.tabs.session(for: webView)?.guardsCommits == true
    }

    /// What a click or fill script does: names its target, brings it into view and says where it is, or acts on it.
    private enum Pass: String { case look, point, act }

    /// Runs a click or fill script. It first only names its target; it acts on a later pass, when what it named may
    /// be pressed and is still the same.
    private func act(_ tool: String, in webView: WKWebView, guarded: Bool, script: (_ pass: Pass, _ expected: String?) -> String) async throws -> String {
        var expected: String?
        var paid = 0.0
        let page = webView.url
        // Albor: named first also for a rule of the person's (never on this site); secrets are never typed by Your AI.
        if !guarded, approvalHandler != nil || cursorName != nil {
            let found = try await webView.evaluateJavaScript(script(.look, nil)) as? [String: Any]
            if let message = found?["message"] as? String { return message }
            if approvalHandler != nil, found?["secret"] as? Bool == true {
                return "Left for the person: passwords and card numbers are filled by Albor, never by an assistant."
            }
            let label = found?["label"] as? String ?? ""
            if tool == "clickElement" {
                let target = AlborClickTarget(label: label, text: found?["text"] as? String ?? "", site: AlborSiteRules.site(page),
                                              amount: found?["amount"] as? String ?? "", cardForm: found?["cardForm"] as? Bool ?? false,
                                              sendsForm: found?["sendsForm"] as? Bool ?? false, link: found?["link"] as? Bool ?? false,
                                              language: found?["language"] as? String ?? "", sample: found?["sample"] as? String ?? "")
                if let approvalHandler {
                    let answer = await approvalHandler(target)
                    if let refusal = answer.refusal { return refusal }
                    paid = answer.paid
                } else if let never = target.never {
                    return never
                }
            }
            expected = found?["same"] as? String ?? label
        } else if guarded {
            let found = try await webView.evaluateJavaScript(script(.look, nil)) as? [String: Any]
            if let message = found?["message"] as? String { return message }
            let label = found?["secret"] as? Bool == true ? nil : found?["label"] as? String
            if let refusal = GuardedTools.refusal(tool: tool, label: label, guarded: true) { return refusal }
            expected = found?["same"] as? String ?? label
        }
        func changed() -> String {
            AlborSiteRules.shared.takeBack(paid)
            return (guarded ? GuardedTools.refusal(tool: tool, label: nil, guarded: true) : nil) ?? "The page changed before acting. Look at it again."
        }
        do {
            // Albor: the cursor goes there first, and the click lands as it presses.
            if let cursorName, let windowState, let browserManager,
               let spot = try await webView.evaluateJavaScript(script(.point, expected)) as? [String: Any],
               let x = spot["x"] as? Double, let y = spot["y"] as? Double {
                await AlborAICursor.press(CGPoint(x: x, y: y), on: webView, name: cursorName,
                                          accent: AlborAICursor.accent(windowState, browserManager.tabs))
            }
            // The person may have moved on while they were asked.
            if AlborSiteRules.site(webView.url) != AlborSiteRules.site(page) { return changed() }
            let done = try await webView.evaluateJavaScript(script(.act, expected)) as? [String: Any]
            if done?["changed"] as? Bool == true { return changed() }
            if done?["clicked"] as? Bool != true { AlborSiteRules.shared.takeBack(paid) }
            return done?["message"] as? String ?? "Done"
        } catch {
            // Not taken back: the click may have gone through as the page left.
            throw error
        }
    }

    /// The middle of the element's first visible box, inside the window.
    private static let spotScript = """
    el => {
        const box = [...el.getClientRects()].find(r => r.width > 0 && r.height > 0) || el.getBoundingClientRect();
        const within = (v, max) => Math.min(Math.max(v, 0), max);
        return { x: within(box.left + box.width / 2, window.innerWidth), y: within(box.top + box.height / 2, window.innerHeight) };
    }
    """

    /// What pressing `owner` would pay, after Yab's AgentPermit (Apache-2.0): the amount on the button, else the one
    /// total named in its dialog, form or page. Whole amounts only; anything unclear or named twice is left empty, and asks.
    static let paymentScript = #"""
    const payment = owner => {
        const words = node => (node.innerText || node.value || '').trim();
        const text = words(owner).replace(/\s+/g, ' ').slice(0, 200);
        const number = "\\d(?:[\\d.,'’ \\u00a0\\u202f]*\\d)?";
        const money = '(?:(?:[A-Z]{1,3}|Mex)?\\s?[$€£]\\s?' + number + '|' + number + '\\s?[€£$])';
        const whole = new RegExp('^' + money + '$');
        const onButton = new RegExp('^(?:[\\p{L} ]*? )?(' + money + ')$', 'u');
        const tidy = value => value.replace(/\s/g, '');
        const form = owner.closest('form');
        const submits = owner.matches('button:not([type=button]):not([type=reset]), input[type=submit], input[type=image]');
        const cardForm = !!form && submits && !!form.querySelector('[autocomplete^="cc-"], iframe[src*="stripe.com"], iframe[src*="adyen"], iframe[src*="braintree"]');
        const sendsForm = !!form && submits && (form.method === 'post' || !!form.querySelector('textarea, input[type=email], input[type=password], input[type=tel]'));
        let amount = '';
        if (/[$€£]/.test(text)) {
            const found = text.match(onButton);
            return { text: text, amount: found ? tidy(found[1]) : '', cardForm: cardForm, sendsForm: sendsForm };
        }
        const label = /(order total|grand total|total due|amount due|total to pay|you pay|estimated total|totaalbedrag|totaal te betalen|te betalen|gesamtsumme|gesamtbetrag|total à payer|montant total|importe total|totale ordine|^\s*(?:total|totaal|gesamt|totale)(?![\p{L}\p{N}]))/iu;
        for (const scope of [owner.closest('[role=dialog], dialog'), form, owner.closest('main, aside'), document.body]) {
            if (!scope) continue;
            const lines = (scope.innerText || '').split('\n');
            const totals = new Set();
            let named = false, unclear = false;
            lines.forEach((line, i) => {
                if (!label.test(line)) return;
                named = true;
                const here = line.replace(label, ' ').replace(/^[\s:]+/, '').trim();
                let below = i + 1;
                while (below < lines.length && !lines[below].trim()) below++;
                const value = (here || lines[below] || '').trim();
                if (whole.test(value)) totals.add(tidy(value)); else unclear = true;
            });
            if (named) { if (!unclear && totals.size === 1) amount = [...totals][0]; break; }
        }
        return { text: text, amount: amount, cardForm: cardForm, sendsForm: sendsForm };
    };
    """#

    private func executeClickElement(_ args: [String: Any], browserManager: BrowserManager, windowState: BrowserWindowState) async throws -> String {
        guard let webView = getWebView(browserManager: browserManager, windowState: windowState) else {
            return "No active tab"
        }
        // Support clicking by CSS selector OR by visible text
        let selector = (args["selector"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let text = (args["text"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        guard selector != nil || text != nil else {
            return "Provide either 'selector' (CSS) or 'text' (visible text) to identify the element"
        }
        return try await act("clickElement", in: webView, guarded: isGuarded(webView, browserManager)) { pass, expected in
            """
            (function() {
                const sel = \(selector.map(jsLiteral) ?? "null");
                const query = \(text.map { jsLiteral($0.lowercased()) } ?? "null");
                const expected = \(expected.map(jsLiteral) ?? "null");
                let el = null;
                if (sel !== null) {
                    el = document.querySelector(sel);
                    if (!el) return { message: 'Element not found: ' + sel };
                } else {
                    const candidates = document.querySelectorAll('a, button, input[type="submit"], input[type="button"], [role="button"], [onclick], [tabindex]');
                    let bestScore = Infinity;
                    for (const candidate of candidates) {
                        if (candidate.getClientRects().length === 0 && candidate.style.display !== 'contents') continue;
                        const label = (candidate.textContent || candidate.value || candidate.getAttribute('aria-label') || candidate.getAttribute('title') || '').trim();
                        const lower = label.toLowerCase();
                        if (lower === query) {
                            el = candidate;
                            break;
                        }
                        if (lower.includes(query) && label.length < bestScore) {
                            el = candidate;
                            bestScore = label.length;
                        }
                    }
                    if (!el) return { message: 'No clickable element found matching: ' + query };
                }
                // Everything the control could be called by, and the control it sits in: a click on
                // the amount inside a Pay button presses Pay.
                const owner = el.closest('a, button, input, select, label, [role="button"], [role="link"], [onclick]') || el;
                const label = [owner, el].flatMap(part => [part.getAttribute('aria-label'), part.textContent, part.value, part.getAttribute('title')])
                    .filter(part => typeof part === 'string' && part.trim()).join(' ').replace(/\\s+/g, ' ').trim().slice(0, 600);
                \(Self.paymentScript)
                const pass = '\(pass.rawValue)';
                const pay = payment(owner);
                const same = label + '\\n' + pay.amount;
                if (pass === 'look') return { label: label, same: same, text: pay.text, amount: pay.amount, cardForm: pay.cardForm,
                    sendsForm: pay.sendsForm, link: owner.matches('a[href]:not([role=button]):not([onclick])') && /^https?:$/.test(owner.protocol) && owner.getAttribute('href').trim()[0] !== '#',
                    language: (owner.closest('[lang]') || document.documentElement).getAttribute('lang') || '',
                    sample: (document.body.innerText || '').slice(0, 1500) };
                if (expected !== null && same !== expected) return { changed: true };
                el.scrollIntoView({block: 'center', behavior: 'instant'});
                if (pass === 'point') return (\(Self.spotScript))(el);
                el.click();
                return { clicked: true, message: (sel !== null ? 'Clicked element: ' : 'Clicked: ') + (el.textContent || el.value || '').substring(0, 100).trim() };
            })();
            """
        }
    }

    /// Types into the field whose label, placeholder or name holds `label`: the shortest match.
    private func executeFillField(_ args: [String: Any], browserManager: BrowserManager, windowState: BrowserWindowState) async throws -> String {
        guard let webView = getWebView(browserManager: browserManager, windowState: windowState) else {
            return "No active tab"
        }
        guard let label = args["label"] as? String, !label.isEmpty, let text = args["text"] as? String else {
            return "Provide the field's 'label' and the 'text' to type"
        }
        // In a known editor the editable areas are the document itself: `write`'s, which asks.
        let areas = webView.url.flatMap(AlborEditors.document) == nil
            ? ", [contenteditable=\"\"], [contenteditable=\"true\"], [contenteditable=\"plaintext-only\"]" : ""
        return try await act("fillField", in: webView, guarded: isGuarded(webView, browserManager)) { pass, expected in
            """
            (function() {
                const query = \(jsLiteral(label.lowercased()));
                const text = \(jsLiteral(text));
                const expected = \(expected.map(jsLiteral) ?? "null");
                const nameOf = field => [field.getAttribute('aria-label'), field.labels && field.labels[0] && field.labels[0].innerText,
                                         field.getAttribute('placeholder'), field.getAttribute('name'),
                                         ...(field.isContentEditable ? [field.getAttribute('aria-placeholder'), field.getAttribute('data-placeholder'),
                                             (document.getElementById(field.getAttribute('aria-labelledby') || '') || {}).textContent] : [])]
                    .filter(part => typeof part === 'string' && part.trim()).join(' ').replace(/\\s+/g, ' ').trim().slice(0, 300);
                let el = null;
                let bestScore = Infinity;
                for (const field of document.querySelectorAll('input, textarea, select\(areas)')) {
                    if (['hidden', 'submit', 'button', 'reset', 'image', 'checkbox', 'radio', 'file'].includes(field.type)) continue;
                    if (field.disabled || field.readOnly || field.getClientRects().length === 0) continue;
                    const name = nameOf(field);
                    if (name.toLowerCase().includes(query) && name.length < bestScore) {
                        el = field;
                        bestScore = name.length;
                    }
                }
                if (!el) return { message: 'No field found matching: ' + query };
                const name = nameOf(el);
                const secret = el.type === 'password' || /cc-|password|one-time-code/.test(el.getAttribute('autocomplete') || '');
                const pass = '\(pass.rawValue)';
                if (pass === 'look') return { label: name, secret: secret };
                if (expected !== null && name !== expected) return { changed: true };
                el.scrollIntoView({block: 'center', behavior: 'instant'});
                if (pass === 'point') return (\(Self.spotScript))(el);
                el.focus();
                if (el.tagName === 'SELECT') {
                    const wanted = text.trim().toLowerCase();
                    const option = [...el.options].find(o => o.text.trim().toLowerCase() === wanted || o.value.toLowerCase() === wanted);
                    if (!option) return { message: 'No option matching: ' + text };
                    el.value = option.value;
                } else if (el.isContentEditable) {
                    const was = el.innerText;
                    getSelection().selectAllChildren(el);
                    document.execCommand(text ? 'insertText' : 'delete', false, text);
                    if (el.innerText === was && was.trim() !== text.trim()) return { message: 'The text did not go into: ' + name.substring(0, 100) };
                    return { message: 'Filled: ' + name.substring(0, 100) };
                } else {
                    // A framework watches the element's own setter, so the prototype's is called.
                    const proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
                    Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, text);
                }
                el.dispatchEvent(new Event('input', {bubbles: true}));
                el.dispatchEvent(new Event('change', {bubbles: true}));
                return { message: 'Filled: ' + name.substring(0, 100) };
            })();
            """
        }
    }

    private func executeGetInteractiveElements(_ args: [String: Any], browserManager: BrowserManager, windowState: BrowserWindowState) async throws -> String {
        guard let webView = getWebView(browserManager: browserManager, windowState: windowState) else {
            return "No active tab"
        }

        let filter = args["filter"] as? String ?? ""
        let limit = args["limit"] as? Int ?? 50
        let filterJSON = jsLiteral(filter)

        let script = InteractiveElementsScript.source(filterJSON: filterJSON, limit: limit)

        let result = try await webView.evaluateJavaScript(script)
        if let jsonString = result as? String {
            return jsonString
        }
        return "[]"
    }

    private func executeExtractStructuredData(_ args: [String: Any], browserManager: BrowserManager, windowState: BrowserWindowState) async throws -> String {
        guard let type = args["type"] as? String else {
            return "Missing type parameter"
        }

        guard let webView = getWebView(browserManager: browserManager, windowState: windowState) else {
            return "No active tab"
        }

        let script: String
        switch type {
        case "schema_org":
            script = """
            (function() {
                const scripts = document.querySelectorAll('script[type="application/ld+json"]');
                const data = [];
                scripts.forEach(s => { try { data.push(JSON.parse(s.textContent)); } catch(e) {} });
                return JSON.stringify(data, null, 2);
            })();
            """
        case "open_graph":
            script = """
            (function() {
                const og = {};
                document.querySelectorAll('meta[property^="og:"]').forEach(m => {
                    og[m.getAttribute('property')] = m.getAttribute('content');
                });
                return JSON.stringify(og, null, 2);
            })();
            """
        case "meta":
            script = """
            (function() {
                const meta = {};
                document.querySelectorAll('meta[name], meta[property]').forEach(m => {
                    const key = m.getAttribute('name') || m.getAttribute('property');
                    meta[key] = m.getAttribute('content');
                });
                return JSON.stringify(meta, null, 2);
            })();
            """
        case "custom":
            guard let selectors = args["selectors"] as? [String] else {
                return "Missing selectors for custom extraction"
            }
            let selectorsJSON = (try? String(data: JSONSerialization.data(withJSONObject: selectors), encoding: .utf8)) ?? "[]"
            script = """
            (function() {
                const selectors = \(selectorsJSON);
                const results = {};
                selectors.forEach(s => {
                    const els = document.querySelectorAll(s);
                    results[s] = Array.from(els).map(e => e.innerText.trim()).filter(t => t);
                });
                return JSON.stringify(results, null, 2);
            })();
            """
        default:
            return "Unknown extraction type: \(type)"
        }

        let result = try await webView.evaluateJavaScript(script)
        return result as? String ?? "No data found"
    }

    private func executeSummarizePage(browserManager: BrowserManager, windowState: BrowserWindowState) async throws -> String {
        guard let webView = getWebView(browserManager: browserManager, windowState: windowState) else {
            return "No active tab"
        }

        let script = """
        (function() {
            const clone = document.body.cloneNode(true);
            clone.querySelectorAll('script, style, noscript, nav, footer, header').forEach(el => el.remove());
            let text = clone.innerText || clone.textContent || '';
            text = text.replace(/\\s+/g, ' ').trim();
            if (text.length > 16000) text = text.substring(0, 16000) + '...';
            return { title: document.title, url: window.location.href, content: text, length: text.length };
        })();
        """

        let result = try await webView.evaluateJavaScript(script)
        if let dict = result as? [String: Any] {
            let title = dict["title"] as? String ?? ""
            let url = dict["url"] as? String ?? ""
            var content = dict["content"] as? String ?? ""
            content = await AlborDocumentText.words(webView, page: content, most: 16_000).text   // Albor: Google documents
            return "Title: \(title)\nURL: \(url)\n\n\(content)"
        }

        return "Failed to read page"
    }

    private func executeSearchInPage(_ args: [String: Any], browserManager: BrowserManager, windowState: BrowserWindowState) async throws -> String {
        guard let query = args["query"] as? String else {
            return "Missing query parameter"
        }

        guard let webView = getWebView(browserManager: browserManager, windowState: windowState) else {
            return "No active tab"
        }

        // The query goes in as an argument. Interpolating it meant JSON-encoding a
        // bare String, which JSONSerialization rejects as an invalid top-level type
        // by raising an ObjC exception rather than returning an error.
        let script = """
        const text = given || document.body.innerText;
        const needle = query.toLowerCase();
        const hay = text.toLowerCase();
        const matches = [];
        let idx = needle ? hay.indexOf(needle) : -1;
        while (idx !== -1 && matches.length < 10) {
            const start = Math.max(0, idx - 50);
            const end = Math.min(text.length, idx + needle.length + 50);
            matches.push({ index: idx, context: text.substring(start, end) });
            idx = hay.indexOf(needle, idx + needle.length);
        }
        return JSON.stringify({ count: matches.length, matches: matches });
        """

        // Albor: a Google document's text isn't in the page, so it is searched in its export.
        let isDocument = webView.url.flatMap(AlborDocumentRules.export) != nil
        let document = isDocument ? await AlborDocumentText.read(webView) : nil
        let result = try await webView.callAsyncJavaScript(script, arguments: ["query": query, "given": document ?? ""], contentWorld: .page)
        let found = result as? String ?? "No matches found"
        return isDocument && document == nil ? AlborDocumentText.unreadable + "\n" + found : found
    }

    private func executeGetTabList(browserManager: BrowserManager, windowState: BrowserWindowState) -> String {
        let controller = browserManager.tabs
        let order = tabOrder(controller, windowState)
        guard !order.isEmpty else {
            return "No tabs available"
        }

        var tabList: [[String: Any]] = []
        for (index, itemID) in order.enumerated() {
            var entry: [String: Any] = [
                "index": index,
                "title": tabTitle(itemID, in: controller),
                "url": (controller.session(for: itemID)?.url ?? controller.item(itemID)?.url)?.absoluteString ?? "",
                "isActive": itemID == (agentSpace != nil ? controller.agentItem : windowState.selectedItemID)
            ]
            // Albor: where it sits, for reorganizeTabs.
            switch controller.tree.section(of: itemID) {
            case .favorites: entry["section"] = "favorites"
            case .pinned: entry["section"] = "pinned"
            default: entry["section"] = "tabs"
            }
            if case .folder(let folderID) = controller.item(itemID)?.parent {
                entry["folder"] = controller.item(folderID)?.displayTitle ?? ""
            }
            tabList.append(entry)
        }

        let data = try? JSONSerialization.data(withJSONObject: tabList, options: .prettyPrinted)
        return String(data: data ?? Data(), encoding: .utf8) ?? "[]"
    }

    private func executeSwitchTab(_ args: [String: Any], browserManager: BrowserManager, windowState: BrowserWindowState) throws -> String {
        guard let index = args["index"] as? Int else {
            return "Missing index parameter"
        }

        let controller = browserManager.tabs
        let order = tabOrder(controller, windowState)
        guard !order.isEmpty else {
            return "No tabs available"
        }
        guard order.indices.contains(index) else {
            return "Tab index \(index) out of range (0-\(order.count - 1))"
        }

        controller.select(order[index], in: windowState)
        return "Switched to tab: \(tabTitle(order[index], in: controller))"
    }

    private func executeCreateTab(_ args: [String: Any], browserManager: BrowserManager, windowState: BrowserWindowState) throws -> String {
        if let urlString = args["url"] as? String, !urlString.isEmpty {
            guard let url = webURL(urlString) else {
                return "Invalid URL: only http and https URLs are allowed"
            }
            openTab(url, browserManager.tabs, windowState)
            return "Created new tab with URL: \(urlString)"
        }

        openTab(TabsController.homeURL, browserManager.tabs, windowState)

        return "Created new empty tab"
    }

    private func executeGetSelectedText(browserManager: BrowserManager, windowState: BrowserWindowState) async throws -> String {
        guard let webView = getWebView(browserManager: browserManager, windowState: windowState) else {
            return "No active tab"
        }

        let script = "window.getSelection().toString();"
        let result = try await webView.evaluateJavaScript(script)
        let text = result as? String ?? ""
        return text.isEmpty ? "No text selected" : text
    }

    private func executeJavaScript(_ args: [String: Any], browserManager: BrowserManager, windowState: BrowserWindowState) async throws -> String {
        guard let code = args["code"] as? String else {
            return "Missing code parameter"
        }

        guard let webView = getWebView(browserManager: browserManager, windowState: windowState) else {
            return "No active tab"
        }

        let result = try await webView.evaluateJavaScript(code)
        if let result = result {
            return String(describing: result)
        }
        return "JavaScript executed (no return value)"
    }

    // MARK: - Albor: reorganising tabs

    /// Integers from a JSON array, whichever number type the provider sent.
    private func ints(_ value: Any?) -> [Int] {
        (value as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue ?? ($0 as? String).flatMap { Int($0) } }
    }

    /// Applies a whole plan from the model, after the person confirms it once (plan, one OK).
    /// Only the current space's pinned and tabs sections change; favourites stay as they are.
    private func executeReorganizeTabs(_ args: [String: Any], browserManager: BrowserManager, windowState: BrowserWindowState) async -> String {
        guard agentSpace == nil, let spaceID = windowState.spaceID else { return "Tabs can only be reorganized in a space the person is using." }
        guard let confirm = planConfirmationHandler, let organizer = browserManager.tabOrganizerManager else {
            return "Reorganizing needs the person's confirmation, which isn't available here."
        }
        let tabs = browserManager.tabs
        let order = tabOrder(tabs, windowState)
        var problems: [String] = []
        /// The tab at `index`, if it may be moved.
        func item(_ index: Int) -> UUID? {
            guard order.indices.contains(index) else { problems.append("No tab \(index)."); return nil }
            let id = order[index]
            if case .favorites = tabs.tree.section(of: id) { problems.append("Tab \(index) is a favorite, which stays put."); return nil }
            return id
        }
        let title: (UUID) -> String = { "\u{201C}" + self.tabTitle($0, in: tabs) + "\u{201D}" }

        struct FolderStep { let name: String; let section: Parent; let tabs: [UUID] }
        var folders: [FolderStep] = []
        var claimed = Set<UUID>()
        for raw in args["folders"] as? [[String: Any]] ?? [] {
            let name = (raw["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let section: Parent = (raw["section"] as? String) == "pinned" ? .pinned(spaceID: spaceID) : .tabs(spaceID: spaceID)
            // A tab goes into one folder only: the first that names it.
            let members = ints(raw["tabs"]).compactMap(item).filter { claimed.insert($0).inserted }
            if !members.isEmpty { folders.append(FolderStep(name: String(name.prefix(40)), section: section, tabs: members)) }
        }
        let renames: [(UUID, String)] = (args["rename"] as? [[String: Any]] ?? []).compactMap { raw in
            guard let index = (raw["tab"] as? NSNumber)?.intValue, let id = item(index),
                  let text = (raw["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            return (id, String(text.prefix(60)))
        }
        let pins = ints(args["pin"]).compactMap(item).filter { !claimed.contains($0) }
        let unpins = ints(args["unpin"]).compactMap(item).filter { !claimed.contains($0) }
        let closes = ints(args["close"]).compactMap(item)

        var lines: [String] = []
        for folder in folders {
            let existing = tabs.children(of: folder.section).contains { $0.isFolder && $0.displayTitle.caseInsensitiveCompare(folder.name) == .orderedSame }
            let place = folder.section == .pinned(spaceID: spaceID) ? " (pinned)" : ""
            lines.append((existing ? "Into folder" : "New folder") + " \u{201C}\(folder.name)\u{201D}\(place): " + folder.tabs.map(title).joined(separator: ", "))
        }
        lines += renames.map { "Rename \(title($0.0)) to \u{201C}\($0.1)\u{201D}" }
        if !pins.isEmpty { lines.append("Pin: " + pins.map(title).joined(separator: ", ")) }
        if !unpins.isEmpty { lines.append("Unpin: " + unpins.map(title).joined(separator: ", ")) }
        if !closes.isEmpty { lines.append("Close: " + closes.map(title).joined(separator: ", ")) }
        guard !lines.isEmpty else {
            return "Nothing to change." + (problems.isEmpty ? "" : " " + problems.joined(separator: " "))
        }
        planCounts = ["closes": closes.count, "newFolders": folders.filter { f in
                          !tabs.children(of: f.section).contains { $0.isFolder && $0.displayTitle.caseInsensitiveCompare(f.name) == .orderedSame } }.count,
                      "intoFolders": folders.filter { f in
                          tabs.children(of: f.section).contains { $0.isFolder && $0.displayTitle.caseInsensitiveCompare(f.name) == .orderedSame } }.count,
                      "renames": renames.count, "pins": pins.count, "unpins": unpins.count]
        guard await confirm(lines) else { return "The person cancelled the reorganisation; nothing changed." }

        let before = tabs.tree
        var lastFolder: [Parent: UUID] = [:]
        for folder in folders {
            let folderID: UUID
            var lastTab: UUID?
            if let existing = tabs.children(of: folder.section).first(where: {
                $0.isFolder && $0.displayTitle.caseInsensitiveCompare(folder.name) == .orderedSame
            }) {
                folderID = existing.id
                lastTab = tabs.children(of: .folder(itemID: existing.id)).last?.id
            } else {
                guard let created = tabs.createFolder(title: folder.name, in: folder.section, after: lastFolder[folder.section]) else { continue }
                folderID = created
                lastFolder[folder.section] = created
            }
            for id in folder.tabs where id != folderID {
                tabs.move(id, to: .folder(itemID: folderID), after: lastTab)
                lastTab = id
            }
        }
        for (id, text) in renames { tabs.rename(id, text) }
        for id in pins { tabs.move(id, to: .pinned(spaceID: spaceID), after: tabs.children(of: .pinned(spaceID: spaceID)).last?.id) }
        for id in unpins { tabs.move(id, to: .tabs(spaceID: spaceID), after: tabs.children(of: .tabs(spaceID: spaceID)).last?.id) }
        if !closes.isEmpty { tabs.close(closes, archive: false) }

        lastTabUndoID = organizer.record(undo: TabOrganizationApplier.undoChange(from: before, to: tabs.tree))
        return "Applied (the person can undo it from your reply):\n" + lines.map { "- " + $0 }.joined(separator: "\n")
            + (problems.isEmpty ? "" : "\nSkipped: " + problems.joined(separator: " "))
    }

    /// The built-in Organize Tabs, grouped the way the person asked, after one confirmation.
    private func executeOrganizeTabs(_ args: [String: Any], browserManager: BrowserManager, windowState: BrowserWindowState) async -> String {
        guard agentSpace == nil, let spaceID = windowState.spaceID else { return "Tabs can only be organized in a space the person is using." }
        guard let confirm = planConfirmationHandler, let organizer = browserManager.tabOrganizerManager else {
            return "Organizing needs the person's confirmation, which isn't available here."
        }
        guard organizer.isAvailable else { return "Organize Tabs needs Apple Intelligence. Use reorganizeTabs instead." }
        let before = organizer.undoID
        let result = await organizer.organizeTabs(in: spaceID, using: browserManager.tabs,
                                                  guidance: args["groupBy"] as? String, confirm: confirm)
        if organizer.undoID != before { lastTabUndoID = organizer.undoID }
        return result
    }
}
