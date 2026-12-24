// Licensed under GPL-3.0. See LICENSE.
//
//  AlborClaudeRunner.swift
//  Albor
//
//  Your AI on Claude Code: one `claude -p` process kept running for the whole chat, stream-json both
//  ways (as Yab runs it, Agents.swift). Web tools and Albor's tab tools only: no files, no shell.
//

import Foundation

@MainActor
final class AlborClaudeRunner: AlborRunner {
    let plan = AlborPlan.claude.id
    weak var sink: AlborRunnerSink?
    var model: String?
    var effort: String?
    var web = true
    /// What the running process was started with: Claude Code takes them only as it starts.
    private var startedModel: String?
    private var startedEffort: String?
    private var startedWeb = true

    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var writing: String?
    /// Pages being fetched or opened, by the tool call's id: a source once the call comes back without an error.
    private var opening: [String: String] = [:]
    /// Claude Code's session id, to carry on after the process ends.
    private(set) var session: String?
    /// The session came from a saved chat and nothing has answered yet: if Claude Code doesn't know it,
    /// the chat starts afresh (resumeFailed).
    private var resumeTried = false
    private var heardAnswer = false
    private var limitHit = false
    private var resetsAt: Date?
    /// The daily memory pass: no web tools, the pass's own brief, no chat behind it.
    var quiet = false
    /// A selection command (AlborSelectionAgent): no tools at all, not Albor's, no memory, its own brief.
    var bare = false

    static func arguments(resume: String?, model: String?, effort: String? = nil, tools mcpConfig: String?, brief: String, quiet: Bool = false, web: Bool = true) -> [String] {
        var args = [
            "-p",
            "--input-format", "stream-json",
            "--output-format", "stream-json", "--verbose",
            "--replay-user-messages",
            "--include-partial-messages",
            // No MCP servers of the person's own, no hooks or plugins from their settings.
            "--mcp-config", mcpConfig ?? #"{"mcpServers":{}}"#, "--strict-mcp-config",
            "--setting-sources", "project",
            "--disable-slash-commands",
            // Read-only web tools only: no files, no shell.
            // The daily memory pass (quiet) has no tools of its own at all: only Albor's memory tools.
            // The chat's web search switch off takes them away too.
            "--tools", quiet || !web ? "" : "WebSearch,WebFetch",
            // Pre-approved, as nobody is there to answer Claude Code's own permission prompt. Albor's own
            // tools ask the person themselves before anything risky (AlborRisk, askApproval).
            "--allowedTools", quiet || !web ? "mcp__albor" : (mcpConfig == nil ? "WebSearch,WebFetch" : "WebSearch,WebFetch,mcp__albor"),
            "--append-system-prompt", brief,
        ]
        if let resume { args += ["--resume", resume] }
        if let model { args += ["--model", model] }
        if let effort { args += ["--effort", effort] }
        return args
    }

    func send(_ text: String, window: UUID, carryOver: String?) async {
        limitHit = false
        opening = [:]
        // Another model or effort was picked, or web search switched: a new process, carrying on the same session.
        if process?.isRunning == true, startedModel != model || startedEffort != effort || startedWeb != web { retire() }
        if process?.isRunning != true {
            guard await start(window: window) else { return }
        }
        let words = carryOver.map { $0 + "\n\n---\n\n" + text } ?? text
        let message: [String: Any] = ["type": "user", "message": ["role": "user", "content": [["type": "text", "text": words]]]]
        guard var line = try? JSONSerialization.data(withJSONObject: message) else { return }
        line.append(0x0A)
        do { try input?.write(contentsOf: line) } catch {
            sink?.failed("Claude stopped. Try again.")
        }
    }

    func stop() {
        process?.interrupt()
        process?.terminate()
    }

    /// Ends the process without its end counting as the end of a turn; the session stays.
    private func retire() {
        guard let old = process else { return }
        old.terminationHandler = nil
        (old.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        (old.standardError as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        process = nil
        input = nil
        buffer = Data()
        writing = nil
        old.terminate()
    }

    func reset() {
        process?.terminate()
        process = nil
        input = nil
        session = nil
        resumeTried = false
    }

    var resumeID: String? { session }

    func resume(from id: String?) {
        session = id
        resumeTried = id != nil
        heardAnswer = false
    }

    private func start(window: UUID) async -> Bool {
        guard let binary = await AlborCLI.find("claude") else {
            sink?.failed("Claude Code isn't on this Mac. Connect Claude again.")
            return false
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        let brief = bare ? AlborSelectionAgent.brief : quiet ? AlborMemory.quietBrief : AlborBrief.text(for: window, web: web)
        let toolConfig = bare ? nil : await AlborToolServer.shared.mcpConfig(for: window)
        process.arguments = Self.arguments(resume: session, model: model, effort: effort, tools: toolConfig, brief: brief, quiet: quiet || bare, web: web)
        startedWeb = web
        startedModel = model
        startedEffort = effort
        process.environment = await AlborCLI.environment()
        process.currentDirectoryURL = AlborYourAI.workFolder
        let out = Pipe(), err = Pipe(), inn = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = inn
        out.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.heard(data) } }
        }
        err.fileHandleForReading.readabilityHandler = { handle in
            if handle.availableData.isEmpty { handle.readabilityHandler = nil }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.process = nil
                    self.input = nil
                    // Claude Code ended without a word on a session it didn't know.
                    if self.resumeTried, !self.heardAnswer { self.resumeTried = false; self.sink?.resumeFailed(); return }
                    self.sink?.finished()
                }
            }
        }
        do {
            try process.run()
        } catch {
            sink?.failed("Claude Code didn't start: \(error.localizedDescription)")
            return false
        }
        self.process = process
        input = inn.fileHandleForWriting
        return true
    }

    private func heard(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard !line.isEmpty, let event = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
            handle(event)
        }
    }

    /// Claude Code's stream-json events (as Yab reads them in Agents.swift `claude(_:_:)`).
    private func handle(_ event: [String: Any]) {
        switch event["type"] as? String {
        case "system":
            if let id = event["session_id"] as? String { session = id }
        case "rate_limit_event":
            // "rejected" with overage in use means the plan's window is spent but the turn runs on extra
            // usage: the answer still comes, so it isn't a limit.
            if let info = event["rate_limit_info"] as? [String: Any], info["status"] as? String == "rejected",
               info["isUsingOverage"] as? Bool != true {
                limitHit = true
                if let at = info["resetsAt"] as? Double { resetsAt = Date(timeIntervalSince1970: at) }
            }
        case "stream_event":
            guard let inner = event["event"] as? [String: Any] else { return }
            if inner["type"] as? String == "message_start" {
                heardAnswer = true
                writing = (inner["message"] as? [String: Any])?["id"] as? String ?? UUID().uuidString
            }
            if inner["type"] as? String == "content_block_delta",
               let delta = inner["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
               let words = delta["text"] as? String {
                sink?.grow((writing ?? "message") + ".text", by: words)
            }
        case "assistant":
            let message = event["message"] as? [String: Any] ?? [:]
            let named = message["id"] as? String ?? UUID().uuidString
            heardAnswer = true
            if event["error"] as? String == "rate_limit" { limitHit = true }
            for part in message["content"] as? [[String: Any]] ?? [] {
                switch part["type"] as? String {
                case "text":
                    // The whole text, in case a delta was missed.
                    if let words = part["text"] as? String { sink?.put(named + ".text", .answer, words) }
                case "tool_use":
                    let id = part["id"] as? String ?? UUID().uuidString
                    let name = (part["name"] as? String ?? "").replacingOccurrences(of: "mcp__albor__", with: "")
                    // Not one of Albor's tools: the web.
                    if (part["name"] as? String)?.hasPrefix("mcp__albor__") != true { sink?.outsideContent() }
                    if ["WebFetch", "mcp__albor__open"].contains(part["name"] as? String), let url = (part["input"] as? [String: Any])?["url"] as? String {
                        opening[id] = url
                    }
                    sink?.put(id, .step, AlborBrief.step(name, part["input"] as? [String: Any] ?? [:]))
                default: break
                }
            }
        case "user":
            // What the tools said back (the replayed messages of the person's own carry no tool_result).
            for part in (event["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? [] where part["type"] as? String == "tool_result" {
                guard let id = part["tool_use_id"] as? String, let url = opening.removeValue(forKey: id), part["is_error"] as? Bool != true else { continue }
                sink?.opened(url)
            }
        case "result":
            // `--resume` of an id Claude Code doesn't have: an error result with no turn and no words
            // ("No conversation found with session ID"). Say so, and the chat begins a fresh session.
            if resumeTried, !heardAnswer, event["is_error"] as? Bool == true, (event["num_turns"] as? Int ?? 0) == 0 {
                resumeTried = false
                sink?.resumeFailed()
                return
            }
            if let id = event["session_id"] as? String { session = id }
            if limitHit {
                sink?.ranOut(until: resetsAt)
            } else if event["is_error"] as? Bool == true {
                let words = (event["result"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                sink?.failed(words ?? "Claude couldn't answer.")
            } else {
                sink?.finished()
            }
        default:
            break
        }
    }
}
