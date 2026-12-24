// Licensed under GPL-3.0. See LICENSE.
//
//  AlborGeminiRunner.swift
//  Albor
//
//  Your AI on Gemini, through Google's Antigravity CLI (`agy`) on the person's own Google plan.
//  One `agy --print` process per message, stream-json both ways, the chat carried on with
//  `--conversation ID`. The way agy is run, the event shapes it prints and the "native tools
//  denied" policy are adapted from Yab, Yet Another Browser (github.com/yetanotherbrowser/yab,
//  Sources/Fast/GeminiRunner.swift), Copyright Serafim Korablev, Apache License 2.0. Changes:
//  rewritten for Albor; the policy goes in with `--settings` (this run only, nothing saved) instead
//  of a private profile folder; no hooks, no bypass-permissions mode.
//
//  Albor's tab tools are NOT given to Gemini yet: agy takes stdio MCP servers from a workspace
//  file, and nobody has proven it reaches an HTTP server with a bearer header. Web search only.
//

import Foundation

@MainActor
final class AlborGeminiRunner: AlborRunner {
    let plan = AlborPlan.gemini.id
    weak var sink: AlborRunnerSink?
    /// Kept, not used yet: agy runs on its own default model.
    var model: String?
    var effort: String?
    /// agy has no switch for its web search (`agy --help`, 1.5): off is said to the model, no more.
    var web = true
    private var saidWebOff = false

    private var process: Process?
    private var buffer = Data()
    /// agy's id for this chat, to carry on with the next message.
    private(set) var conversation: String?
    /// The conversation came from a saved chat and nothing has answered yet (see resumeFailed).
    private var resumeTried = false
    /// Each turn has its own number, so the streamed answers of two turns never share an entry.
    private var turn = 0
    /// Words streamed so far per answer step, to know whether a whole answer still has to be put.
    private var streamed: [Int: String] = [:]
    private var ended = false
    private var stopped = false
    private var problem: String?
    private var sawAnswer = false
    private var quotaWords: String?

    /// Natives the model may never use: files, shell, fetching and running URLs, subagents.
    /// (The same list Yab denies; nothing is allowed, so anything else that needs approval is
    /// refused too, since print mode has nobody to ask.)
    static let denied = ["read_file(*)", "write_file(*)", "command(*)", "read_url(*)", "execute_url(*)", "invoke_subagent(*)"]

    /// The `--settings` JSON: this run only, never saved.
    static var settings: String {
        let policy: [String: Any] = ["deny": denied, "allow": [String](), "ask": [String]()]
        let data = (try? JSONSerialization.data(withJSONObject: ["permissions": policy], options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    static func arguments(conversation: String?) -> [String] {
        var args = [
            // Empty on purpose: a bare --print takes the next word as its prompt (agy 1.5.27).
            "--print=",
            "--input-format", "stream-json",
            "--output-format", "stream-json",
            "--disable-slash-commands",
            "--settings", settings,
        ]
        if let conversation { args += ["--conversation", conversation] }
        return args
    }

    /// Whether agy is signed in, without sending the model anything. `agy usage` asks Google for
    /// the plan's quota and says "Please sign in" when there's no login; it never opens a browser.
    /// agy doesn't tell an email here, so the account stays nil. Tokens are never read.
    static func account(binary: String) async -> (signedIn: Bool, account: String?) {
        let ran = await AlborCLI.run(binary, ["usage"], env: await AlborCLI.environment())
        let said = (ran.output + "\n" + ran.errors).lowercased()
        let signedOut = said.contains("sign in") || said.contains("not signed in") || said.contains("login required")
        return (ran.status == 0 && !signedOut && !ran.output.isEmpty, nil)
    }

    // MARK: - Sending

    func send(_ text: String, window: UUID, carryOver: String?) async {
        if process?.isRunning == true { return }
        guard let binary = await AlborCLI.find("agy") else {
            sink?.failed("Antigravity isn't on this Mac. Connect Gemini again.")
            return
        }
        // agy has no system-prompt flag that doesn't need a file in its own folders, so the
        // instructions open the first message of the chat.
        var words = text
        if let carryOver { words = carryOver + "\n\n---\n\n" + words }
        if conversation == nil {
            words = AlborBrief.text(for: window, canRemember: false, web: web) + " Albor's tab tools are not available in this chat"
                + (web ? "; use web search only." : ".") + "\n\n---\n\n" + words
        } else if !web || saidWebOff {
            words = "(" + (web ? AlborBrief.webOn : AlborBrief.webOff) + ")\n\n" + words
        }
        saidWebOff = !web
        let message: [String: Any] = ["event": "user", "message": ["content": words]]
        guard var line = try? JSONSerialization.data(withJSONObject: message) else { return }
        line.append(0x0A)

        turn += 1
        buffer = Data()
        streamed = [:]
        ended = false
        stopped = false
        problem = nil
        sawAnswer = false
        quotaWords = nil

        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = Self.arguments(conversation: conversation)
        var env = await AlborCLI.environment()
        // Never the person's own Google API settings: the plan login only.
        for key in ["GEMINI_API_KEY", "GOOGLE_API_KEY", "AGY_ADC_AUTH", "GOOGLE_GEMINI_BASE_URL", "GOOGLE_CLOUD_PROJECT"] { env[key] = nil }
        process.environment = env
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
        // stderr: drained, and read for a sign-in or quota complaint.
        err.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            let said = String(decoding: data, as: UTF8.self)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.diagnostic(said) } }
        }
        process.terminationHandler = { [weak self] ended in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.process === process else { return }
                    self.process = nil
                    self.over(code: ended.terminationStatus)
                }
            }
        }
        do {
            try process.run()
        } catch {
            sink?.failed("Antigravity didn't start: \(error.localizedDescription)")
            return
        }
        self.process = process
        _ = fcntl(inn.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        // One message, then the end of input: agy finishes the turn and exits.
        do {
            try inn.fileHandleForWriting.write(contentsOf: line)
            try inn.fileHandleForWriting.close()
        } catch {
            sink?.failed("Gemini stopped. Try again.")
        }
    }

    func stop() {
        stopped = true
        process?.interrupt()
        process?.terminate()
    }

    func reset() {
        stopped = true
        ended = true
        process?.terminate()
        process = nil
        conversation = nil
        resumeTried = false
        turn = 0
    }

    var resumeID: String? { conversation }

    func resume(from id: String?) {
        conversation = id
        resumeTried = id != nil
    }

    // MARK: - Reading

    private func heard(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard !line.isEmpty, let event = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
            handle(event)
        }
    }

    private func diagnostic(_ said: String) {
        let lower = said.lowercased()
        if Self.isQuota(lower) { quotaWords = said }
        if ["authentication required", "not signed in", "sign in", "login required", "no credentials"].contains(where: lower.contains) {
            problem = "Gemini isn't signed in. Connect Gemini again."
        }
    }

    /// agy's stream-json events (as Yab reads them): init, step_update, result.
    private func handle(_ event: [String: Any]) {
        switch event["event"] as? String {
        case "init":
            if let id = event["conversation_id"] as? String, !id.isEmpty { conversation = id }
        case "step_update":
            guard let info = event["step_update"] as? [String: Any],
                  let index = info["step_index"] as? Int, let type = info["step_type"] as? String else { return }
            let state = info["state"] as? String ?? ""
            switch type {
            case "agent_response":
                if let delta = info["text_delta"] as? String, !delta.isEmpty {
                    streamed[index, default: ""] += delta
                    sawAnswer = true
                    sink?.grow("gemini.\(turn).\(index).text", by: delta)
                }
            case "tool":
                let tool = info["tool_info"] as? [String: Any] ?? [:]
                let name = info["tool_name"] as? String ?? tool["name"] as? String ?? "tool"
                let args = (tool["parameters"] ?? tool["args"] ?? tool["arguments"]) as? [String: Any] ?? [:]
                if !AlborNoteTools.names.contains(name) { sink?.outsideContent() }
                sink?.put("gemini.\(turn).\(index).step", .step, AlborBrief.step(name, args))
                if state == "ERROR" {
                    let error = tool["error"] as? [String: Any]
                    let said = [error?["type"] as? String, error?["message"] as? String].compactMap { $0 }.joined(separator: " ")
                    if Self.isQuota(said.lowercased()) { quotaWords = said }
                }
            default:
                break
            }
        case "result":
            guard let info = event["result"] as? [String: Any] else { return }
            if let id = info["conversation_id"] as? String, !id.isEmpty { conversation = id }
            let error = (info["error"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            if let error, Self.isQuota(error.lowercased()) { quotaWords = error }
            // The whole answer, in case nothing streamed.
            if !sawAnswer, let response = info["response"] as? String, !response.isEmpty {
                sink?.put("gemini.\(turn).response", .answer, response)
            }
            finish(error: error)
        default:
            break
        }
    }

    /// The turn is over, one way or another; said once.
    private func finish(error: String?) {
        guard !ended else { return }
        ended = true
        // A conversation agy doesn't have: no answer and an error. The chat starts afresh.
        if resumeTried, !sawAnswer, error != nil, quotaWords == nil, problem == nil {
            resumeTried = false
            sink?.resumeFailed()
            return
        }
        if quotaWords != nil {
            sink?.ranOut(until: Self.resets(quotaWords ?? ""))
        } else if let words = error ?? problem {
            sink?.failed(words)
        } else {
            sink?.finished()
        }
    }

    /// The process ended: a turn that never said its result is a failure, unless it was stopped.
    private func over(code: Int32) {
        guard !ended else { return }
        if stopped {
            ended = true
            sink?.finished()
        } else if quotaWords != nil || problem != nil {
            finish(error: nil)
        } else {
            finish(error: code == 0 ? "Gemini stopped before it finished. Try again."
                   : "Gemini stopped before it finished (exit code \(code)). Try again, or check Antigravity in Terminal.")
        }
    }

    // MARK: - Quota

    /// Google's way of saying the plan has no room left.
    private static func isQuota(_ lower: String) -> Bool {
        ["quota", "resource_exhausted", "resource exhausted", "rate limit", "rate-limit", "too many requests", "usage limit", "429"]
            .contains(where: lower.contains)
    }

    /// A reset time in agy's words, when it gives one ("resets in 2h 30m", "try again in 45 minutes").
    private static func resets(_ words: String) -> Date? {
        let lower = words.lowercased()
        var seconds = 0.0
        // Not \b after the unit: agy writes "Resets in 90h21m46s", with no space between parts.
        for (pattern, unit) in [(#"(\d+)\s*(?:days|day|d)(?![a-z])"#, 86_400.0), (#"(\d+)\s*(?:hours|hour|hrs|hr|h)(?![a-z])"#, 3_600.0),
                                (#"(\d+)\s*(?:minutes|minute|mins|min|m)(?![a-z])"#, 60.0), (#"(\d+)\s*(?:seconds|second|secs|sec|s)(?![a-z])"#, 1.0)] {
            if let range = lower.range(of: pattern, options: .regularExpression),
               let number = Double(lower[range].prefix { $0.isNumber }) {
                seconds += number * unit
            }
        }
        return seconds > 0 ? Date(timeIntervalSinceNow: seconds) : nil
    }
}
