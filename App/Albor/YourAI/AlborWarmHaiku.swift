// Licensed under GPL-3.0. See LICENSE.
//
//  AlborWarmHaiku.swift
//  Albor
//
//  A small Claude Haiku helper kept warm on the person's Claude plan, for short text jobs (naming
//  tab groups when Apple's on-device model isn't there). The warm-process idea is Yab's
//  (WarmClaude.swift, Apache-2.0): Claude Code takes 5 to 10 s to start but answers in about a
//  second once running, so one `claude -p` is kept up and each job is a line on its stdin.
//
//  One process, one job at a time, no tools, started on the first ask, quit after five idle minutes.
//  A different system prompt per job would need a restart, so the one system prompt is fixed and the
//  job's own instructions travel in its message.
//

import Foundation

@MainActor
final class AlborWarmHaiku {
    static let shared = AlborWarmHaiku()

    enum Failure: LocalizedError {
        case notReady, notInstalled, couldNotStart(String), timedOut, ended, failed(String)
        var errorDescription: String? {
            switch self {
            case .notReady: return "Claude isn't connected."
            case .notInstalled: return "Claude Code isn't on this Mac."
            case .couldNotStart(let why): return "Claude Code didn't start: \(why)"
            case .timedOut: return "Claude took too long."
            case .ended: return "Claude stopped."
            case .failed(let why): return why
            }
        }
    }

    /// Quits after this long with nothing asked: it never sits running for nothing.
    nonisolated static let idleSeconds: TimeInterval = 300
    /// A job that takes longer is given up on.
    nonisolated static let jobSeconds: TimeInterval = 30
    /// Answers after which it starts afresh, so a long day's jobs don't make each one slower (Yab: 30).
    nonisolated static let freshAfter = 30

    nonisolated static let systemPrompt =
        "You do small, single-purpose text jobs for a web browser. Each message is a new job, unrelated to the ones before it. "
        + "Follow the job's own instructions exactly and reply with only what it asks for."

    /// The arguments after `claude`: no tools, no MCP servers, no hooks or commands of the person's own.
    nonisolated static func arguments() -> [String] {
        [
            "-p",
            "--input-format", "stream-json",
            "--output-format", "stream-json", "--verbose",
            "--model", "haiku",
            "--tools", "",
            "--mcp-config", #"{"mcpServers":{}}"#, "--strict-mcp-config",
            "--setting-sources", "project",
            "--disable-slash-commands",
            "--no-session-persistence",
            "--settings", #"{"alwaysThinkingEnabled":false}"#,
            "--append-system-prompt", systemPrompt,
        ]
    }

    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var answered = 0
    private var idle: Task<Void, Never>?
    private var starting: Task<Process?, Never>?
    /// The job being answered, and the id that tells its timeout it is still the one.
    private var pending: (id: UUID, done: CheckedContinuation<String, Error>)?
    private var busy = false
    private var line: [CheckedContinuation<Void, Never>] = []

    var isRunning: Bool { process?.isRunning ?? false }

    /// Whether the person's Claude plan is connected, so a job could run.
    var canAsk: Bool {
        if case .ready = AlborYourAI.shared.state(.claude) { return true }
        return false
    }

    /// The answer to `prompt`, with `system` as the job's instructions. Jobs wait their turn.
    func ask(_ prompt: String, system: String) async throws -> String {
        guard canAsk else { throw Failure.notReady }
        await takeTurn()
        defer { giveTurn() }
        guard canAsk else { throw Failure.notReady }
        idle?.cancel()
        if answered >= Self.freshAfter { stop() }
        let running = try await ensureRunning()
        let text = system.isEmpty ? prompt : system + "\n\n---\n\n" + prompt
        let message: [String: Any] = ["type": "user", "message": ["role": "user", "content": [["type": "text", "text": text]]]]
        guard var data = try? JSONSerialization.data(withJSONObject: message) else { throw Failure.failed("Couldn't write the job.") }
        data.append(0x0A)
        let id = UUID()
        defer { watchIdle() }
        return try await withCheckedThrowingContinuation { done in
            pending = (id, done)
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(Self.jobSeconds))
                guard let self, self.pending?.id == id, let done = self.pending?.done else { return }
                self.pending = nil
                // Its late answer would be taken for the next job's, so the process goes.
                self.stop()
                done.resume(throwing: Failure.timedOut)
            }
            do { try input?.write(contentsOf: data) } catch {
                pending = nil
                if process === running { stop() }
                done.resume(throwing: Failure.ended)
            }
        }
    }

    /// Quits it now.
    func stop() {
        idle?.cancel()
        let ending = process
        process = nil
        input = nil
        buffer = Data()
        answered = 0
        if let ending, ending.isRunning { ending.terminate() }
        if let waiting = pending {
            pending = nil
            waiting.done.resume(throwing: Failure.ended)
        }
    }

    // MARK: - Queue

    private func takeTurn() async {
        if !busy { busy = true; return }
        await withCheckedContinuation { line.append($0) }
    }

    private func giveTurn() {
        if line.isEmpty { busy = false } else { line.removeFirst().resume() }
    }

    // MARK: - Process

    private func watchIdle() {
        idle?.cancel()
        idle = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.idleSeconds))
            guard !Task.isCancelled, let self, self.pending == nil, self.line.isEmpty else { return }
            self.stop()
        }
    }

    private func ensureRunning() async throws -> Process {
        if let process, process.isRunning { return process }
        guard let binary = await AlborCLI.find("claude") else { throw Failure.notInstalled }
        var env = await AlborCLI.environment()
        env["MAX_THINKING_TOKENS"] = "0"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = Self.arguments()
        process.environment = env
        process.currentDirectoryURL = AlborYourAI.workFolder
        let out = Pipe(), err = Pipe(), inn = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = inn
        out.fileHandleForReading.readabilityHandler = { [weak self, weak process] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let process, self.process === process else { return }
                    self.heard(data)
                }
            }
        }
        err.fileHandleForReading.readabilityHandler = { handle in
            if handle.availableData.isEmpty { handle.readabilityHandler = nil }
        }
        process.terminationHandler = { [weak self] ended in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.process === ended else { return }
                    self.process = nil
                    self.input = nil
                    if let waiting = self.pending {
                        self.pending = nil
                        waiting.done.resume(throwing: Failure.ended)
                    }
                }
            }
        }
        do { try process.run() } catch { throw Failure.couldNotStart(error.localizedDescription) }
        self.process = process
        input = inn.fileHandleForWriting
        buffer = Data()
        answered = 0
        return process
    }

    private func heard(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let bytes = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard let event = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any],
                  event["type"] as? String == "result" else { continue }
            answered += 1
            guard let waiting = pending else { continue }
            pending = nil
            if event["is_error"] as? Bool == true {
                waiting.done.resume(throwing: Failure.failed(event["result"] as? String ?? "Claude couldn't answer."))
            } else {
                waiting.done.resume(returning: event["result"] as? String ?? "")
            }
        }
    }
}
