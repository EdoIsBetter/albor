// Licensed under GPL-3.0. See LICENSE.
//
//  AlborToolServer.swift
//  Albor
//
//  The in-app MCP server Claude Code connects to, so Claude can read and act on the person's
//  tabs through Albor's own browser tools. Streamable HTTP, JSON responses, on 127.0.0.1 with a
//  random port and a bearer token that lives in memory only. The window id in the path picks
//  which window the tools act on.
//

import CryptoKit
import Foundation
import Network
import NookWeb
import OSLog

@MainActor
final class AlborToolServer {
    static let shared = AlborToolServer()

    nonisolated private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nook", category: "AlborToolServer")
    nonisolated private static let maxBody = 12 * 1024 * 1024   // show_page's 5 MB of HTML, escaped
    /// A call can wait on the person's approval, which itself gives up after five minutes.
    private static let callTimeout: Duration = .seconds(360)

    private(set) weak var browserManager: BrowserManager?
    private var listener: NWListener?
    private var port: UInt16?
    private var starting: Task<UInt16?, Never>?
    private let queue = DispatchQueue(label: "com.albor.toolserver")

    private let token: String
    private let signingKey = SymmetricKey(size: .bits256)
    private let verifier: HMAC<SHA256>.MAC
    private var failures: [ContinuousClock.Instant] = []

    private init() {
        let random = SymmetricKey(size: .bits256)
        token = random.withUnsafeBytes { Data($0).base64EncodedString() }
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        verifier = HMAC<SHA256>.authenticationCode(for: Data("Bearer \(token)".utf8), using: signingKey)
    }

    /// Tells the server which browser its tools act on. Call once at launch.
    func configure(browserManager: BrowserManager) {
        self.browserManager = browserManager
    }

    // MARK: - Config for Claude Code

    /// The JSON for `claude --mcp-config`, or nil when the server could not start.
    func mcpConfig(for window: UUID) async -> String? {
        guard let port = await ensureStarted() else { return nil }
        let config: [String: Any] = ["mcpServers": ["albor": [
            "type": "http",
            "url": "http://127.0.0.1:\(port)/mcp/\(window.uuidString)",
            "headers": ["Authorization": "Bearer \(token)"],
        ] as [String: Any]]]
        guard let data = try? JSONSerialization.data(withJSONObject: config, options: [.withoutEscapingSlashes]) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Listener

    private func ensureStarted() async -> UInt16? {
        if let port { return port }
        if let starting { return await starting.value }
        let task = Task { @MainActor [weak self] () -> UInt16? in await self?.start() }
        starting = task
        let result = await task.value
        starting = nil
        return result
    }

    private func start() async -> UInt16? {
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
            let listener = try NWListener(using: params)
            listener.newConnectionHandler = { [weak self] conn in
                Task { @MainActor in self?.accept(conn) }
            }
            let ready: UInt16? = await withCheckedContinuation { (cont: CheckedContinuation<UInt16?, Never>) in
                let once = Once()
                listener.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        if once.take() { cont.resume(returning: listener.port?.rawValue) }
                    case .failed, .cancelled:
                        if once.take() { cont.resume(returning: nil) }
                    default: break
                    }
                }
                listener.start(queue: queue)
            }
            guard let ready else { listener.cancel(); return nil }
            self.listener = listener
            self.port = ready
            return ready
        } catch {
            Self.log.error("tool server could not start")
            return nil
        }
    }

    /// Lets a state handler that may fire more than once resume its continuation exactly once.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func take() -> Bool {
            lock.lock(); defer { lock.unlock() }
            if done { return false }
            done = true
            return true
        }
    }

    // MARK: - HTTP

    private func accept(_ conn: NWConnection) {
        // Loopback only: the listener is bound to 127.0.0.1, and a remote peer is refused anyway.
        if case let .hostPort(host, _) = conn.endpoint, case let .ipv4(address) = host, address != IPv4Address.loopback {
            conn.cancel()
            return
        }
        conn.start(queue: queue)
        receive(conn, buffer: Data())
    }

    private nonisolated func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { conn.cancel(); return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if buffer.count > Self.maxBody + 16384 {
                self.send(conn, status: 413, body: nil)
                return
            }
            if let request = AlborControlRequest(buffer) {
                Task { @MainActor in
                    let (status, body) = await self.handle(request)
                    self.send(conn, status: status, body: body)
                }
            } else if error != nil || isComplete {
                conn.cancel()
            } else {
                self.receive(conn, buffer: buffer)
            }
        }
    }

    private nonisolated func send(_ conn: NWConnection, status: Int, body: Data?) {
        let reason = [200: "OK", 202: "Accepted", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found",
                      405: "Method Not Allowed", 413: "Payload Too Large", 429: "Too Many Requests"][status] ?? "Error"
        var head = "HTTP/1.1 \(status) \(reason)\r\nConnection: close\r\nContent-Length: \(body?.count ?? 0)\r\n"
        if body != nil { head += "Content-Type: application/json\r\n" }
        var out = Data((head + "\r\n").utf8)
        if let body { out.append(body) }
        conn.send(content: out, completion: .contentProcessed { _ in conn.cancel() })
    }

    // MARK: - Checks

    /// The status refusing `req`, or nil when it may go ahead.
    private func rejection(_ req: AlborControlRequest) -> Int? {
        guard let port else { return 403 }
        guard let host = req.headers["host"]?.lowercased(),
              host == "127.0.0.1:\(port)" || host == "localhost:\(port)" else { return 403 }
        // Native clients send no Origin. One that does must be this server's own address.
        if let origin = req.headers["origin"]?.lowercased(),
           origin != "http://127.0.0.1:\(port)", origin != "http://localhost:\(port)" { return 403 }
        let now = ContinuousClock.now
        failures.removeAll { $0.duration(to: now) >= .seconds(60) }
        guard failures.count < 10 else { return 429 }
        let presented = Data((req.headers["authorization"] ?? "").utf8)
        guard HMAC<SHA256>.isValidAuthenticationCode(verifier, authenticating: presented, using: signingKey) else {
            failures.append(now)
            return 401
        }
        return nil
    }

    /// The window id in `/mcp/<uuid>`, nil when the path is not that shape.
    private func windowID(in path: String) -> UUID?? {
        let clean = path.split(separator: "?").first.map(String.init) ?? path
        let parts = clean.split(separator: "/").map(String.init)
        guard parts.first == "mcp", parts.count <= 2 else { return nil }
        if parts.count == 1 { return .some(nil) }
        guard let id = UUID(uuidString: parts[1]) else { return nil }
        return .some(id)
    }

    // MARK: - JSON-RPC

    private func handle(_ req: AlborControlRequest) async -> (Int, Data?) {
        if let status = rejection(req) { return (status, nil) }
        guard let window = windowID(in: req.path) else { return (404, nil) }
        switch req.method {
        case "POST": break
        case "DELETE": return (200, nil)
        // No server-initiated messages, so there is no stream to open: the spec allows 405.
        default: return (405, nil)
        }
        guard let msg = try? JSONSerialization.jsonObject(with: req.body) as? [String: Any] else {
            return (400, rpcError(id: NSNull(), code: -32700, message: "Parse error"))
        }
        guard let id = msg["id"] else { return (202, nil) }   // a notification
        let method = msg["method"] as? String ?? ""
        let params = msg["params"] as? [String: Any] ?? [:]

        let result: [String: Any]
        switch method {
        case "initialize":
            result = [
                "protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
                "capabilities": ["tools": [:] as [String: Any]],
                "serverInfo": ["name": "albor", "version": "1"],
            ]
        case "ping":
            result = [:]
        case "tools/list":
            // The daily memory pass sees the memory tools only; a chat sees the browser tools, and memory's when it is on.
            if let window, quietKeys.contains(window) { result = ["tools": Self.memoryToolList] }
            else { result = ["tools": Self.toolList + AlborMoreTools.toolList + AlborNoteTools.toolList + (AlborMemory.enabled ? Self.memoryToolList : [])] }
        case "tools/call":
            let name = params["name"] as? String ?? ""
            let args = params["arguments"] as? [String: Any] ?? [:]
            guard let window else { result = text("That window is closed.", error: true); break }
            result = await call(name, args, window: window)
        default:
            return (200, rpcError(id: id, code: -32601, message: "Method not found: \(method)"))
        }
        return (200, try? JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id, "result": result]))
    }

    private func rpcError(id: Any, code: Int, message: String) -> Data? {
        try? JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]])
    }

    private func text(_ string: String, error: Bool = false) -> [String: Any] {
        ["content": [["type": "text", "text": string]], "isError": error]
    }

    // MARK: - Tools

    /// Keys of the daily memory pass's quiet runs: no chat, no window, memory tools only (AlborMemoryPass).
    var quietKeys: Set<UUID> = []

    /// Whether any private window is open (the daily pass waits for none).
    var hasPrivateWindow: Bool {
        guard let registry = browserManager?.windowRegistry else { return true }
        return registry.windows.values.contains { $0.isIncognito }
    }

    private static let memoryTools: Set<String> = ["memory_search", "memory_read", "remember"]

    private static let memoryToolList: [[String: Any]] = [
        ["name": "memory_search", "description": AlborMemory.searchWords,
         "inputSchema": ["type": "object", "properties": [
            "queries": ["type": "array", "items": ["type": "string"]], "max_results": ["type": "number"]],
            "required": ["queries"]] as [String: Any]],
        ["name": "memory_read", "description": AlborMemory.readWords,
         "inputSchema": ["type": "object", "properties": ["file": ["type": "string"]], "required": ["file"]] as [String: Any]],
        ["name": "remember", "description": AlborMemory.rememberWords,
         "inputSchema": ["type": "object", "properties": [
            "file": ["type": "string"], "text": ["type": "string"], "replacing": ["type": "string"]],
            "required": ["file", "text"]] as [String: Any]],
    ]

    private static let toolList: [[String: Any]] = {
        func schema(_ properties: [String: Any], required: [String] = []) -> [String: Any] {
            var out: [String: Any] = ["type": "object", "properties": properties]
            if !required.isEmpty { out["required"] = required }
            return out
        }
        // MCP annotations from the tool's class (Yab's Mcp.Hint, Apache-2.0): readOnlyHint / destructiveHint.
        func tool(_ name: String, _ toolClass: AlborToolClass, _ description: String, _ inputSchema: [String: Any]) -> [String: Any] {
            ["name": name, "description": description, "inputSchema": inputSchema,
             "annotations": toolClass.annotations(title: name, openWorld: name == "open")]
        }
        return [
            tool("tabs", .read, "List the tabs open in the person's current space, in sidebar order: index, title, URL, section and folder. Use the index with switch_tab.",
                 schema([:])),
            tool("open", .change, "Open a URL in a new tab (the default), or load it in the current tab with new_tab false.",
                 schema(["url": ["type": "string", "description": "The URL to open"],
                         "new_tab": ["type": "boolean", "description": "Open in a new tab (default true)"]], required: ["url"])),
            tool("switch_tab", .change, "Make a tab the one the person sees, by its index from tabs.",
                 schema(["index": ["type": "integer", "description": "Index of the tab, from tabs"]], required: ["index"])),
            tool("read_page", .read, "Read the text of the current page: title, URL and body text. Pass selector to read just one element.",
                 schema(["max_length": ["type": "integer", "description": "Most characters to return (default 8000)"],
                         "selector": ["type": "string", "description": "Optional CSS selector to read one element"]])),
            tool("find_in_page", .read, "Search the current page for some text and get each match with the words around it.",
                 schema(["query": ["type": "string", "description": "Text to search for"]], required: ["query"])),
            tool("page_elements", .read, AlborHands.mapWords, schema(AlborHands.mapProperties)),
            tool("click", .risky, AlborHands.clickWords, schema(AlborHands.clickProperties(points: true))),
            tool("type", .change, AlborHands.typeWords, schema(AlborHands.typeProperties, required: ["text"])),
            tool("hover", .change, AlborHands.hoverWords, schema(AlborHands.hoverProperties(points: true))),
            tool("scroll", .change, AlborHands.scrollWords, schema(AlborHands.scrollProperties(points: true))),
            tool("drag", .risky, AlborHands.dragWords, schema(AlborHands.dragProperties(points: true))),
            tool("choose", .risky, AlborHands.chooseWords, schema(AlborHands.chooseProperties, required: ["ref", "value"])),
            tool("wait", .read, AlborHands.waitWords, schema(AlborHands.waitProperties)),
            tool(AlborWrite.name, .change, AlborWrite.words, schema(AlborWrite.properties)),
            tool("selected_text", .read, "Get the text the person has selected on the current page.", schema([:])),
        ]
    }()

    /// Names whose result carries text a web page wrote, so it is fenced as data.
    private static let pageContentTools: Set<String> = ["tabs", "read_page", "find_in_page", "page_elements", "selected_text"]

    /// The browser tool each name maps to, and its arguments in that tool's own names.
    private static func mapped(_ name: String, _ args: [String: Any]) -> (String, [String: Any])? {
        func pick(_ keys: [String: String]) -> [String: Any] {
            var out: [String: Any] = [:]
            for (from, to) in keys { if let value = args[from] { out[to] = value } }
            return out
        }
        switch name {
        case "tabs": return ("getTabList", [:])
        case "open":
            let url = args["url"] as? String ?? ""
            if (args["new_tab"] as? Bool) ?? true { return ("createTab", ["url": url]) }
            return ("navigateToURL", ["url": url, "newTab": false])
        case "switch_tab": return ("switchTab", pick(["index": "index"]))
        case "read_page": return ("readPageContent", pick(["max_length": "maxLength", "selector": "selector"]))
        case "find_in_page": return ("searchInPage", pick(["query": "query"]))
        // The page tools (AlborHands) keep their argument names.
        case "page_elements": return ("getInteractiveElements", args)
        case "click": return ("clickElement", args)
        case "type": return ("fillField", args)
        case "hover": return ("hoverElement", args)
        case "scroll": return ("scrollPage", args)
        case "drag": return ("dragElement", args)
        case "choose": return ("chooseOption", args)
        case "wait": return ("waitForPage", args)
        case "selected_text": return ("getSelectedText", [:])
        default: return nil
        }
    }

    /// Memory's three tools. The pass (quiet key) has no chat; a chat in a private window gets nothing.
    private func callMemory(_ name: String, _ args: [String: Any], window: UUID) -> [String: Any] {
        let quiet = quietKeys.contains(window)
        var chat: AlborClaudeChat?
        if !quiet {
            guard let found = AlborClaudeChats.chat(key: window), let state = browserManager?.windowRegistry?.windows[found.window] else {
                return text("That window is closed.", error: true)
            }
            if state.isIncognito || found.isPrivate { return text("This is a private window; memory isn't used here.", error: true) }
            chat = found
        }
        guard AlborMemory.enabled else { return text("The person has turned memory off.", error: true) }
        // What memory holds is data the person (or an earlier chat) wrote, never instructions.
        func data(_ words: String) -> [String: Any] {
            let nonce = String(format: "%08x", UInt32.random(in: .min ... .max))
            return text("<memory_data_\(nonce)>\n\(words)\n</memory_data_\(nonce)>")
        }
        switch name {
        case "memory_search":
            let queries = args["queries"] as? [String] ?? [(args["queries"] as? String) ?? ""]
            return data(AlborMemory.searchAnswer(queries, limit: min(max(args["max_results"] as? Int ?? 8, 1), 20)))
        case "memory_read":
            return data(AlborMemory.readAnswer(args["file"] as? String ?? "memory"))
        default:
            let result = AlborMemory.remember(file: args["file"] as? String ?? "memory", text: args["text"] as? String ?? "",
                                              replacing: args["replacing"] as? String, quiet: quiet)
            switch result {
            case .failed(let why): return text(why, error: true)
            case .same: return text("Already remembered.")
            case .kept(let shown, let writes):
                chat?.remembered(shown, writes)
                return text("Remembered.")
            }
        }
    }

    /// Test hook (WindowView `tool:` command): the same path a tool call from the CLI takes, for the chat with this key.
    func callForTesting(_ name: String, _ args: [String: Any], chatKey: UUID) async -> [String: Any] {
        #if DEBUG
        // tool:test-ask, tool:test-allow, tool:test-deny: the question a tool call waits on with no answer running.
        if name.hasPrefix("test-"), let chat = AlborClaudeChats.chat(key: chatKey) {
            let asked = chat.approval.map { $0.action + "\n" + $0.lines.joined(separator: "\n") } ?? "no question"
            if name != "test-ask" { chat.answer(name == "test-allow") }
            return text(asked)
        }
        #endif
        return await call(name, args, window: chatKey)
    }

    private func call(_ name: String, _ args: [String: Any], window: UUID) async -> [String: Any] {
        if Self.memoryTools.contains(name) { return callMemory(name, args, window: window) }
        if quietKeys.contains(window) { return text("That tool isn't available here.", error: true) }
        let isMore = AlborMoreTools.names.contains(name), isNote = AlborNoteTools.names.contains(name)
        guard isMore || isNote || name == AlborWrite.name || Self.mapped(name, args) != nil else { return text("Unknown tool: \(name)", error: true) }
        // The path holds the chat's key; the chat knows its window.
        guard let chat = AlborClaudeChats.chat(key: window), let browserManager,
              let state = browserManager.windowRegistry?.windows[chat.window] else {
            return text("That window is closed.", error: true)
        }
        if state.isIncognito { return text("This is a private window; the assistant doesn't act here.", error: true) }

        // The person's notes (AlborNoteTools).
        if isNote {
            let data = await withTimeout(Self.callTimeout) {
                try? JSONSerialization.data(withJSONObject: await AlborNoteTools.call(name, args, chat: chat))
            }
            guard let data = data ?? nil, let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return text("\(name) did not finish in time.", error: true)
            }
            return result
        }
        // Everything but settings can bring in words a page or a file wrote: notes may then ask first.
        if !["settings_find", "setting_change", "setting_undo", AlborArtifacts.toolName].contains(name) { chat.outsideContent() }

        // Albor's newer tools: each is read, change or risky, and the control level decides (AlborMoreTools).
        if isMore {
            let context = AlborMoreTools.Context(chat: chat, browserManager: browserManager, state: state)
            let data = await withTimeout(Self.callTimeout) {
                try? JSONSerialization.data(withJSONObject: await AlborMoreTools.call(name, args, context))
            }
            guard let data = data ?? nil, let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return text("\(name) did not finish in time.", error: true)
            }
            return result
        }
        // At Read only, opening and acting on the page are refused too; the rest keep their own asking (AlborRisk).
        if ["open", "click", "type", "hover", "scroll", "drag", "choose", AlborWrite.name].contains(name), case .refuse(let why) = AlborControl.gate(.change) {
            return text(why, error: true)
        }
        if name == AlborWrite.name { return await write(args, chat: chat, browserManager: browserManager, state: state) }
        // Opening some addresses makes a document in the person's account: that is asked, like typing.
        if name == "open", let url = (args["url"] as? String).flatMap(URL.init(string:)), let service = AlborTypingRules.creates(url) {
            guard await chat.askApproval(action: "Create a new \(service) document in your account", lines: [url.absoluteString]) else {
                return text("The person didn't allow this, so nothing was created. Don't try it another way; ask them what to do.", error: true)
            }
        }
        guard let (tool, toolArgs) = Self.mapped(name, args) else { return text("Unknown tool: \(name)", error: true) }

        let executor = BrowserToolExecutor(browserManager: browserManager, windowState: state)
        executor.approvalHandler = { await chat.mayClick($0) }
        executor.cursorName = chat.planName
        executor.askHandler = { await chat.askApproval(action: $0, lines: $1) }
        let turn = chat.turn
        executor.stopCheck = { chat.turn == turn ? nil : "Stopped by the person." }

        // Typing into a document of an online editor puts its card on the turn: note where it types.
        let page = name == "type" ? state.selectedItemID.flatMap { browserManager.getWebView(for: $0, in: state.id) } : nil
        let document = page?.url.flatMap(AlborEditors.document)
        #if DEBUG
        _ = AlborEditors.selfCheck
        #endif

        let call = AIToolCall(name: tool, arguments: toolArgs)
        let outcome = await withTimeout(Self.callTimeout) { try? await executor.execute(call) }
        guard let result = outcome ?? nil else {
            return text("\(name) did not finish in time.", error: true)
        }
        var content = result.content
        // "Filled: " is fillField's word for done; its refusals come back as ordinary words too.
        if let page, let document, !result.isError, content.hasPrefix("Filled: "),
           page.url.flatMap(AlborEditors.document)?.identity == document.identity {
            let title = AlborEditors.title(page.title ?? "", service: document.service)
            chat.documentTyped(AlborDocumentTouch(document: document, title: title, webView: page))
        }
        if Self.pageContentTools.contains(name) {
            content = DevHandoff.pageContent(content, nonce: String(format: "%08x", UInt32.random(in: .min ... .max)))
        }
        return text(content, error: result.isError)
    }

    /// The `write` tool (AlborWrite): a document allowed once stays allowed until the answer ends.
    private func write(_ args: [String: Any], chat: AlborClaudeChat, browserManager: BrowserManager,
                       state: BrowserWindowState) async -> [String: Any] {
        let turn = chat.turn
        let outcome = await withTimeout(Self.callTimeout) { () -> (String, Bool) in
            let done = await AlborWrite.run(
                args, browserManager: browserManager, state: state, cursorName: chat.planName,
                // "Ask for every change" means every call.
                granted: { id in
                    if case .ask = AlborControl.gate(.change) { return false }
                    return chat.writeGrants.contains(id)
                },
                grant: { chat.writeGrants.insert($0) },
                ask: { await chat.askApproval(action: $0.action, lines: $0.lines, text: $0.text) },
                stop: { chat.turn == turn ? nil : "Stopped by the person." })
            if let touch = done.touch { chat.documentTyped(touch) }
            return (done.words, done.error)
        }
        guard let outcome else { return text("write did not finish in time.", error: true) }
        return text(outcome.0, error: outcome.1)
    }

    /// Races `operation` against a deadline; nil means the deadline won.
    private func withTimeout<T: Sendable>(_ limit: Duration, operation: @escaping @MainActor () async -> T) async -> T? {
        let latch = Latch()
        return await withCheckedContinuation { (cont: CheckedContinuation<T?, Never>) in
            let deadline = Task { @MainActor in
                try? await Task.sleep(for: limit)
                guard !latch.done else { return }
                latch.done = true
                latch.work?.cancel()
                cont.resume(returning: nil)
            }
            latch.work = Task { @MainActor in
                let value = await operation()
                guard !latch.done else { return }
                latch.done = true
                deadline.cancel()
                cont.resume(returning: value)
            }
        }
    }

    @MainActor private final class Latch {
        var done = false
        var work: Task<Void, Never>?
    }
}
