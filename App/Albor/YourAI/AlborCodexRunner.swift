// Licensed under GPL-3.0. See LICENSE.
//
//  AlborCodexRunner.swift
//  Albor
//
//  Your AI on ChatGPT: Codex's `app-server` kept running for the whole chat, JSON-RPC one line at a
//  time over stdin and stdout. Web search and Albor's tab tools only: no shell, nothing written.
//  The approach, the `-c` overrides and the events read are adapted from Yab, Yet Another Browser
//  (github.com/yetanotherbrowser/yab, Sources/Fast/CodexServer.swift and Agents.swift `codexArgs`),
//  Copyright Serafim Korablev, Apache License 2.0. Changes: rewritten for Albor's runner protocol;
//  the person's own Codex model and MCP servers are left out; Albor's tools server is reached with its
//  token passed in the environment, never on the command line.
//

import Foundation

@MainActor
final class AlborCodexRunner: AlborRunner {
    let plan = AlborPlan.chatgpt.id
    weak var sink: AlborRunnerSink?
    var model: String?
    var effort: String?
    var web = true
    /// What the running process was started with.
    private var startedWeb = true
    /// The plan's own default model, and whether a pick has replaced it in this thread (Codex keeps a turn's
    /// model for the turns after it, so going back to the default has to be said).
    private var defaultModel: String?
    private var overrode = false

    /// The name of the environment variable that carries Albor's tools-server token to Codex.
    private static let tokenVariable = "ALBOR_MCP_TOKEN"

    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()

    private var nextID = 0
    /// What to do with the answer to each request we sent, by id.
    private var pending: [Int: (_ result: [String: Any]?, _ error: String?) -> Void] = [:]
    private var thread: String?
    /// The thread's session tree (`thread.sessionId`), which may name Codex's folder of pictures.
    private var session: String?
    /// CODEX_HOME as the running process has it.
    private var codexHome = ""
    /// A saved chat's thread to carry on, asked for in place of a new thread (Codex app-server `thread/resume`).
    private var resumeThread: String?
    private var turn: String?
    /// Stop was pressed before the turn had a name to interrupt.
    private var stopWanted = false
    /// A turn asked for and not yet answered.
    private var turnAsked = false
    /// Messages said before the thread was ready.
    private var waiting: [String] = []
    /// What was said at the last step that explains a failed turn.
    private var lastError: [String: Any]?
    private var limitHit = false
    private var resetsAt: Date?
    /// The daily memory pass: no web search, the pass's own brief, no chat behind it.
    var quiet = false
    /// A selection command (AlborSelectionAgent): no tools at all, not Albor's, no memory, its own brief.
    var bare = false
    /// The words the thread starts with (the brief, with memory when it is on).
    private var brief = ""

    // MARK: - Signed in?

    /// Whether Codex is signed in, from its own `login status` (it exits 0 and says "Logged in").
    /// The account name isn't read: Codex's sign-in file holds tokens and Albor never opens it.
    static func account(binary: String) async -> (signedIn: Bool, account: String?) {
        let ran = await AlborCLI.run(binary, ["login", "status"], env: await AlborCLI.environment())
        let said = (ran.output + "\n" + ran.errors).lowercased()
        return (ran.status == 0 && said.contains("logged in"), nil)
    }

    // MARK: - Arguments

    /// The `-c` overrides: read-only sandbox, nothing to approve, no shell, none of the person's own
    /// MCP servers, plugins or hooks, and Albor's tools server named "albor".
    static func arguments(tools server: (url: String, tokenVariable: String)?, otherServers: [String], quiet: Bool = false, web: Bool = true) -> [String] {
        var args = ["app-server"]
        func set(_ setting: String) { args += ["-c", setting] }
        // Its thinking in a few words.
        set(#"model_reasoning_summary="concise""#)
        // Albor asks the person itself, through its tools, before anything risky; Codex never asks.
        set(#"approval_policy="never""#)
        set(#"sandbox_mode="read-only""#)
        set(quiet || !web ? #"web_search="disabled""# : #"web_search="live""#)
        // Pictures, in a chat only: never for the memory pass or a selection command.
        set("features.image_generation=\(!quiet)")
        for feature in ["shell_tool", "unified_exec", "browser_use", "in_app_browser", "plugins", "apps", "hooks",
                        "computer_use", "memories", "multi_agent", "skill_mcp_dependency_install",
                        "tool_suggest"] {
            set("features.\(feature)=false")
        }
        set("suppress_unstable_features_warning=true")
        // Instructions are looked for in the work folder only, not up through the folders over it.
        set("project_root_markers=[]")
        // The person's own MCP servers can read files and run programs: off, each by name.
        for name in otherServers where name != "albor" { set("mcp_servers.\(name).enabled=false") }
        if let server {
            set("mcp_servers.albor.url=\"\(server.url)\"")
            set("mcp_servers.albor.bearer_token_env_var=\"\(server.tokenVariable)\"")
            set("mcp_servers.albor.tool_timeout_sec=900")
            // Albor's tools need no approval from Codex: Albor asks the person before risky clicks.
            set(#"mcp_servers.albor.default_tools_approval_mode="approve""#)
        }
        return args
    }

    /// The names of the MCP servers in the person's Codex config (table headers only, nothing else read).
    private static func personsServers() -> [String] {
        let file = URL(fileURLWithPath: NSHomeDirectory() + "/.codex/config.toml")
        guard let config = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        var names: [String] = []
        for raw in config.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("[mcp_servers."), !line.hasPrefix("[["), let close = line.firstIndex(of: "]") else { continue }
            let path = line[line.index(line.startIndex, offsetBy: 1)..<close].split(separator: ".").map(String.init)
            guard path.count >= 2 else { continue }
            let name = path[1].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            let plain = !name.isEmpty && name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
            if plain, !names.contains(name) { names.append(name) }
        }
        return names
    }

    // MARK: - Runner

    func send(_ text: String, window: UUID, carryOver: String?) async {
        limitHit = false
        resetsAt = nil
        lastError = nil
        stopWanted = false
        var words = carryOver.map { $0 + "\n\n---\n\n" + text } ?? text
        // Web search switched: Codex takes it only as it starts. A new process, carrying on the same thread.
        let switched = process?.isRunning == true && startedWeb != web
        if switched {
            let kept = thread ?? resumeThread
            reset()
            resumeThread = kept
        }
        // A thread carried on keeps the instructions it began with, so the switch is said with the words too.
        if switched || (!web && process?.isRunning != true && resumeThread != nil) {
            words = "(" + (web ? AlborBrief.webOn : AlborBrief.webOff) + ")\n\n" + words
        }
        if process?.isRunning != true {
            guard await start(window: window) else { return }
        }
        say(words)
    }

    func stop() {
        guard process != nil else { return }
        if let thread, let turn {
            request("turn/interrupt", ["threadId": thread, "turnId": turn]) { _, _ in }
        } else {
            // The turn has no name yet: interrupt it the moment it does.
            stopWanted = true
            waiting.removeAll()
        }
    }

    func reset() {
        let old = process
        process = nil
        input = nil
        thread = nil
        resumeThread = nil
        turn = nil
        turnAsked = false
        waiting = []
        pending = [:]
        buffer = Data()
        old?.terminate()
    }

    var resumeID: String? { thread ?? resumeThread }

    func resume(from id: String?) { resumeThread = id }

    // MARK: - The process

    private func start(window: UUID) async -> Bool {
        guard let binary = await AlborCLI.find(AlborPlan.chatgpt.cli) else {
            sink?.failed("Codex isn't on this Mac. Connect ChatGPT again.")
            return false
        }
        brief = bare ? AlborSelectionAgent.brief : quiet ? AlborMemory.quietBrief : AlborBrief.text(for: window, web: web) + "\n\n" + AlborBrief.pictures
        var env = await AlborCLI.environment()
        var server: (url: String, tokenVariable: String)?
        if !bare, let config = await AlborToolServer.shared.mcpConfig(for: window),
           let json = (try? JSONSerialization.jsonObject(with: Data(config.utf8))) as? [String: Any],
           let albor = (json["mcpServers"] as? [String: Any])?["albor"] as? [String: Any],
           let url = albor["url"] as? String,
           let header = (albor["headers"] as? [String: String])?["Authorization"] {
            // The token goes to Codex in its environment only; the command line carries just the variable's name.
            env[Self.tokenVariable] = header.hasPrefix("Bearer ") ? String(header.dropFirst(7)) : header
            server = (url, Self.tokenVariable)
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = Self.arguments(tools: server, otherServers: Self.personsServers(), quiet: quiet || bare, web: web)
        startedWeb = web
        process.environment = env
        codexHome = env["CODEX_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? NSHomeDirectory() + "/.codex"
        process.currentDirectoryURL = AlborYourAI.workFolder
        let out = Pipe(), err = Pipe(), inn = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = inn
        out.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.heard(data, from: process) } }
        }
        // Drained so it can't fill up; never shown (it can carry request details).
        err.fileHandleForReading.readabilityHandler = { handle in
            if handle.availableData.isEmpty { handle.readabilityHandler = nil }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.process === process else { return }
                    let wasWorking = self.turnAsked || self.turn != nil
                    let kept = self.thread
                    self.reset()
                    // The process ended, not the conversation: the next message carries on in the same thread.
                    self.resumeThread = kept
                    if wasWorking { self.sink?.failed("ChatGPT stopped. Try again.") }
                }
            }
        }
        do {
            try process.run()
        } catch {
            sink?.failed("Codex didn't start: \(error.localizedDescription)")
            return false
        }
        self.process = process
        input = inn.fileHandleForWriting
        buffer = Data()
        openThread()
        return true
    }

    /// initialize, then a new thread with Albor's brief as the developer's instructions and a model the plan takes.
    private func openThread() {
        request("initialize", ["clientInfo": ["name": "albor", "title": "Albor", "version": "1"], "capabilities": NSNull()]) { [weak self] _, error in
            guard let self else { return }
            if let error { self.sink?.failed(error); return }
            self.notify("initialized")
            // The person's own config may name a model their plan doesn't take: use the plan's default.
            self.request("model/list", [:]) { [weak self] result, _ in
                let models = result?["data"] as? [[String: Any]] ?? []
                let chosen = models.first { $0["isDefault"] as? Bool == true } ?? models.first
                self?.defaultModel = chosen?["id"] as? String
                if let old = self?.resumeThread { self?.loadThread(old, model: chosen?["id"] as? String) }
                else { self?.startThread(model: chosen?["id"] as? String) }
            }
        }
    }

    private func startThread(model: String?) {
        var params: [String: Any] = [
            "developerInstructions": brief,
            "cwd": AlborYourAI.workFolder.path,
        ]
        if let model { params["model"] = model }
        request("thread/start", params) { [weak self] result, error in
            guard let self else { return }
            guard let id = (result?["thread"] as? [String: Any])?["id"] as? String else {
                self.sink?.failed(error ?? "ChatGPT didn't start.")
                return
            }
            self.thread = id
            self.session = (result?["thread"] as? [String: Any])?["sessionId"] as? String
            let said = self.waiting
            self.waiting = []
            for words in said { self.say(words) }
        }
    }

    /// A saved chat's thread, loaded from Codex's own record of it: `thread/resume` with the thread's id and
    /// the same instructions and folder as a new one. Codex answers an error for a thread it no longer has
    /// ("no rollout found for thread id"); the chat then starts afresh with the words carried over.
    private func loadThread(_ id: String, model: String?) {
        var params: [String: Any] = [
            "threadId": id,
            "developerInstructions": brief,
            "cwd": AlborYourAI.workFolder.path,
        ]
        if let model { params["model"] = model }
        request("thread/resume", params) { [weak self] result, error in
            guard let self else { return }
            guard error == nil, let thread = (result?["thread"] as? [String: Any])?["id"] as? String else {
                self.resumeThread = nil
                self.sink?.resumeFailed()
                return
            }
            self.thread = thread
            self.session = (result?["thread"] as? [String: Any])?["sessionId"] as? String
            let said = self.waiting
            self.waiting = []
            for words in said { self.say(words) }
        }
    }

    /// One message: the next turn.
    private func say(_ text: String) {
        guard let thread else { waiting.append(text); return }
        turnAsked = true
        let item: [String: Any] = ["type": "text", "text": text, "text_elements": [Any]()]
        var params: [String: Any] = ["threadId": thread, "input": [item]]
        if let model { params["model"] = model; overrode = true }
        else if overrode, let defaultModel { params["model"] = defaultModel }
        if let effort { params["effort"] = effort }
        request("turn/start", params) { [weak self] result, error in
            guard let self else { return }
            if let error {
                self.turnAsked = false
                self.sink?.failed(error)
                return
            }
            if let id = (result?["turn"] as? [String: Any])?["id"] as? String, self.turn == nil, self.turnAsked { self.turn = id }
            if self.stopWanted, self.turn != nil { self.stopWanted = false; self.stop() }
        }
    }

    // MARK: - Lines

    private func request(_ method: String, _ params: [String: Any], _ then: @escaping (_ result: [String: Any]?, _ error: String?) -> Void) {
        nextID += 1
        pending[nextID] = then
        line(["id": nextID, "method": method, "params": params])
    }

    private func notify(_ method: String) { line(["method": method]) }

    private func line(_ object: [String: Any]) {
        guard var data = try? JSONSerialization.data(withJSONObject: object) else { return }
        data.append(0x0A)
        try? input?.write(contentsOf: data)
    }

    private func heard(_ data: Data, from source: Process) {
        guard source === process else { return }
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let text = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard !text.isEmpty, let message = (try? JSONSerialization.jsonObject(with: text)) as? [String: Any] else { continue }
            handle(message)
        }
    }

    /// Codex's app-server messages, as seen from a real turn: answers by id, then notifications
    /// (turn/started, item/started, item/agentMessage/delta, item/completed, account/rateLimits/updated,
    /// error, turn/completed) and, rarely, requests of ours it wants answered.
    private func handle(_ message: [String: Any]) {
        let method = message["method"] as? String
        if let id = message["id"] as? Int {
            if let method {
                answer(id, method)
                return
            }
            guard let done = pending.removeValue(forKey: id) else { return }
            if let error = message["error"] as? [String: Any] {
                done(nil, error["message"] as? String ?? "ChatGPT said no.")
            } else {
                done(message["result"] as? [String: Any] ?? [:], nil)
            }
            return
        }
        guard let method else { return }
        let params = message["params"] as? [String: Any] ?? [:]
        // Only this thread's.
        if let about = params["threadId"] as? String, let thread, about != thread { return }
        switch method {
        case "turn/started":
            if let id = (params["turn"] as? [String: Any])?["id"] as? String {
                turn = id
                if stopWanted { stopWanted = false; stop() }
            }
        case "item/started", "item/completed":
            item(params["item"] as? [String: Any] ?? [:], done: method == "item/completed")
        case "item/agentMessage/delta":
            if let words = params["delta"] as? String, let id = params["itemId"] as? String { sink?.grow(id, by: words) }
        case "account/rateLimits/updated":
            if let limits = params["rateLimits"] as? [String: Any] { heard(limits: limits) }
        case "error":
            // One it will try again after isn't the turn's end.
            guard params["willRetry"] as? Bool != true else { return }
            lastError = params["error"] as? [String: Any]
            if Self.isLimit(lastError) { limitHit = true }
        case "turn/completed":
            ended(params["turn"] as? [String: Any] ?? [:])
        default:
            break
        }
    }

    /// Nobody is there to approve in Codex: its sandbox and policy already say what it may do.
    private func answer(_ id: Int, _ method: String) {
        switch method {
        case "item/commandExecution/requestApproval", "item/fileChange/requestApproval":
            line(["id": id, "result": ["decision": "decline"]])
        case "mcpServer/elicitation/request":
            line(["id": id, "result": ["action": "decline", "content": NSNull(), "_meta": NSNull()]])
        default:
            line(["id": id, "error": ["code": -32601, "message": "Albor doesn't answer \(method)"]])
        }
    }

    private func item(_ item: [String: Any], done: Bool) {
        guard let id = item["id"] as? String else { return }
        switch item["type"] as? String {
        case "agentMessage":
            // The whole text when it ends, in case a delta was missed.
            if done, let words = item["text"] as? String, !words.isEmpty { sink?.put(id, .answer, words) }
        case "mcpToolCall":
            var name = item["tool"] as? String ?? ""
            name = name.replacingOccurrences(of: "mcp__albor__", with: "")
            if done, name == "open", item["status"] as? String == "completed", let url = (item["arguments"] as? [String: Any])?["url"] as? String {
                sink?.opened(url)
            }
            // Said once, as it starts: when it ends, a deleted or renamed note no longer goes by that name.
            if done, AlborNoteTools.names.contains(name) { break }
            sink?.put(id, .step, AlborBrief.step(name, item["arguments"] as? [String: Any] ?? [:]))
        case "imageGeneration":
            picture(item, id: id, done: done)
        case "webSearch":
            sink?.outsideContent()
            // A search alone is no source; a page it opened, or looked through, is (WebSearchAction openPage, findInPage).
            if done, let action = item["action"] as? [String: Any], ["openPage", "findInPage"].contains(action["type"] as? String),
               let url = action["url"] as? String {
                sink?.opened(url)
            }
            let query = (item["query"] as? String) ?? ((item["action"] as? [String: Any])?["query"] as? String) ?? ""
            sink?.put(id, .step, query.isEmpty ? "Searching the web" : AlborBrief.step("web_search", ["query": query]))
        default:
            break
        }
    }

    /// An `imageGeneration` item: {status, result (base64), savedPath?, failure?}.
    private func picture(_ item: [String: Any], id: String, done: Bool) {
        guard !quiet, !bare else { return }
        guard done else { sink?.put(id, .step, "Making a picture"); return }
        if let failure = item["failure"] as? [String: Any] {
            // A note, and not in the words a used-up plan is told by: the chat itself can go on.
            let back = (failure["resetsAt"] as? NSNumber).map { " until " + Date(timeIntervalSince1970: $0.doubleValue).formatted(date: .abbreviated, time: .shortened) } ?? " for now"
            sink?.put("no-" + id, .note, "No more pictures on your ChatGPT plan\(back): its picture limit is reached.")
        } else if item["status"] as? String == "failed" {
            sink?.put("no-" + id, .note, "ChatGPT couldn't make that picture.")
        } else {
            let folders = [thread, session].compactMap { $0 }
                .filter { !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } }
                .map { URL(fileURLWithPath: codexHome, isDirectory: true).appendingPathComponent("generated_images/" + $0, isDirectory: true) }
            sink?.picture("pic-" + id, savedPath: item["savedPath"] as? String, base64: item["result"] as? String, folders: folders)
        }
    }

    /// The plan's windows, as Codex says them: a window used up, or a reached type, means no room left.
    private func heard(limits: [String: Any]) {
        var reset: Date?
        var full = false
        for key in ["primary", "secondary"] {
            guard let window = limits[key] as? [String: Any], let used = (window["usedPercent"] as? NSNumber)?.doubleValue else { continue }
            let at = (window["resetsAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
            if used >= 100 { full = true; reset = [reset, at].compactMap { $0 }.max() }
            else if reset == nil { reset = at }
        }
        if let reached = limits["rateLimitReachedType"], !(reached is NSNull) { full = true }
        if full { limitHit = true }
        if reset != nil, full || resetsAt == nil { resetsAt = reset }
    }

    private static func isLimit(_ error: [String: Any]?) -> Bool {
        guard let error else { return false }
        let info = error["codexErrorInfo"]
        let kind = (info as? String) ?? (info as? [String: Any])?.keys.first ?? ""
        let said = ((error["message"] as? String) ?? "").lowercased()
        return ["usagelimitexceeded", "usage_limit_exceeded"].contains(kind.lowercased())
            || ["usage limit", "usage_limit", "weekly limit", "limit reached", "hit your"].contains { said.contains($0) }
    }

    /// The turn is over: completed, interrupted or failed.
    private func ended(_ ended: [String: Any]) {
        turn = nil
        turnAsked = false
        let error = ended["error"] as? [String: Any] ?? lastError
        if Self.isLimit(error) { limitHit = true }
        let status = ended["status"] as? String ?? "completed"
        if limitHit, status == "failed" || error != nil {
            sink?.ranOut(until: resetsAt)
        } else if status == "failed" {
            sink?.failed((error?["message"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "ChatGPT couldn't answer.")
        } else {
            sink?.finished()
        }
    }
}
