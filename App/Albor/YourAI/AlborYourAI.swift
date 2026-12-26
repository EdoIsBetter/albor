// Licensed under GPL-3.0. See LICENSE.
//
//  AlborYourAI.swift
//  Albor
//
//  Your AI (19 Dec 2026): Claude, ChatGPT or Gemini on the plan the person already pays for, run
//  through the vendor's own command-line tool (Claude Code, Codex, Antigravity), never an API key.
//  The approach, the plans table and the Claude Code arguments are adapted from Yab, Yet Another
//  Browser (github.com/yetanotherbrowser/yab, Sources/Fast/AgentPlans.swift, AgentLaunch.swift and
//  Agents.swift `claudeArgs`), Copyright Serafim Korablev, Apache License 2.0. Changes: rewritten
//  for Albor; one account per plan; no browser tools yet (step 3 of
//  docs/albor/ai-sidebar-port-plan.md); no bypass-permissions mode.
//

import AppKit
import Foundation
import Observation

// MARK: - Plans

/// One row per plan Albor connects: what people read, the tool it runs, how it installs and signs in.
struct AlborPlan: Identifiable, Hashable {
    /// The command's name: "claude", "codex", "agy".
    let cli: String
    /// Whose plan, in every word people read.
    let name: String
    /// The tool Albor runs for it.
    let tool: String
    /// Who the install downloads from.
    let maker: String
    let install: String
    let signIn: [String]
    /// The plans it runs on.
    let needs: String
    /// Albor can run chats on it.
    let ready: Bool

    var id: String { cli }

    static let claude = AlborPlan(
        cli: "claude", name: "Claude", tool: "Claude Code", maker: "Anthropic",
        install: "curl -fsSL https://claude.ai/install.sh | bash", signIn: ["auth", "login", "--claudeai"],
        needs: "Claude needs Pro, Max, Team or Enterprise.", ready: true)
    static let chatgpt = AlborPlan(
        cli: "codex", name: "ChatGPT", tool: "Codex", maker: "OpenAI",
        install: "npm install -g @openai/codex", signIn: ["login"],
        needs: "ChatGPT works on Plus, Pro, Business, Enterprise and Edu.", ready: true)
    static let gemini = AlborPlan(
        cli: "agy", name: "Gemini", tool: "Antigravity CLI", maker: "Google",
        install: "curl -fsSL https://antigravity.google/cli/install.sh | bash", signIn: [],
        // Off until a real turn shows agy refuses its own command, file and browser tools (20 Dec 2026:
        // its init lists run_command, write_to_file, execute_browser_javascript… and Albor's deny list
        // couldn't be proven, the plan's quota being spent).
        needs: "Gemini runs on your Google AI plan.", ready: false)

    static let all = [claude, chatgpt, gemini]
    static func of(_ cli: String) -> AlborPlan? { all.first { $0.cli == cli } }
}

// MARK: - Finding the tools

/// Where the tools are: the login shell's PATH (what Terminal sees), plus the usual install folders.
enum AlborCLI {
    private static var cachedPath: String?

    /// The PATH a login shell has, read once (installers add their folder there).
    static func loginPath() async -> String {
        if let cachedPath { return cachedPath }
        let out = await run("/bin/zsh", ["-l", "-c", "printf %s \"$PATH\""], env: ProcessInfo.processInfo.environment)
        let home = NSHomeDirectory()
        let extra = ["\(home)/.local/bin", "\(home)/.claude/local", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.npm-global/bin"]
        let path = (out.output.isEmpty ? (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin") : out.output)
            .split(separator: ":").map(String.init) + extra
        var seen = Set<String>()
        let joined = path.filter { seen.insert($0).inserted }.joined(separator: ":")
        cachedPath = joined
        return joined
    }

    /// Forget the PATH, after an install.
    static func refresh() { cachedPath = nil }

    /// The environment every tool runs in.
    static func environment() async -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = await loginPath()
        // Albor's own debug switches never reach the tool.
        env = env.filter { !$0.key.hasPrefix("ALBOR_") }
        return env
    }

    /// Copies that come inside the vendors' Mac apps: ChatGPT.app carries Codex, Gemini.app carries agy.
    private static let bundled: [String: [String]] = [
        "codex": ["ChatGPT.app/Contents/Resources/codex-cli/bin/codex", "Codex.app/Contents/Resources/codex"],
        "agy": ["Gemini.app/Contents/Helpers/agy", "Antigravity.app/Contents/Resources/bin/agy"],
    ]

    /// The tool's full path, or nil when it isn't on this Mac. An installed command wins over an app's copy.
    static func find(_ cli: String) async -> String? {
        for dir in await loginPath().split(separator: ":") {
            let file = "\(dir)/\(cli)"
            if FileManager.default.isExecutableFile(atPath: file) { return file }
        }
        for apps in ["/Applications", NSHomeDirectory() + "/Applications"] {
            for inside in bundled[cli] ?? [] where FileManager.default.isExecutableFile(atPath: "\(apps)/\(inside)") {
                return "\(apps)/\(inside)"
            }
        }
        return nil
    }

    struct Ran { let status: Int32; let output: String; let errors: String }

    /// Runs a command to its end.
    static func run(_ binary: String, _ args: [String], env: [String: String], input: String? = nil) async -> Ran {
        await withCheckedContinuation { done in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: binary)
            process.arguments = args
            process.environment = env
            process.currentDirectoryURL = AlborYourAI.workFolder
            let out = Pipe(), err = Pipe()
            process.standardOutput = out
            process.standardError = err
            process.standardInput = FileHandle.nullDevice
            do { try process.run() } catch {
                done.resume(returning: Ran(status: -1, output: "", errors: error.localizedDescription)); return
            }
            // Read both pipes to the end while it runs, so a long output (an install) can't fill a pipe and stall it.
            DispatchQueue.global(qos: .userInitiated).async {
                var errData = Data()
                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global(qos: .userInitiated).async { errData = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
                let outData = out.fileHandleForReading.readDataToEndOfFile()
                group.wait()
                process.waitUntilExit()
                done.resume(returning: Ran(status: process.terminationStatus,
                                           output: String(decoding: outData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines),
                                           errors: String(decoding: errData, as: UTF8.self)))
            }
        }
    }
}

// MARK: - Connection state

@MainActor
@Observable
final class AlborYourAI {
    static let shared = AlborYourAI()

    /// Chats run in a folder of their own, away from any project's instructions.
    nonisolated static var workFolder: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "org.alborbrowser.albor", isDirectory: true)
            .appendingPathComponent("Your AI", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    enum State: Equatable {
        case unknown, looking
        case notInstalled
        case installing
        case installFailed(String)
        case signedOut
        case signingIn
        case signInFailed(String)
        case ready(account: String?)
    }

    private(set) var states: [String: State] = [:]
    /// Opens a sign-in page in an Albor tab (set by the panel, which knows the window).
    var openPage: ((URL) -> Void)?
    private var signIns: [String: Process] = [:]
    /// The sign-in's stdin: some sign-ins show a code on the page to paste back into the tool.
    private var signInInputs: [String: FileHandle] = [:]

    /// Gives the tool the code its sign-in page showed. The person pastes it; Albor only passes it on.
    func submitCode(_ code: String, for plan: AlborPlan) {
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty, let input = signInInputs[plan.cli] else { return }
        try? input.write(contentsOf: Data((code + "\n").utf8))
    }

    func state(_ plan: AlborPlan) -> State { states[plan.cli] ?? .unknown }

    /// Looks again: installed? signed in?
    func look(_ plan: AlborPlan) async {
        if case .installing = state(plan) { return }
        if case .signingIn = state(plan) { return }
        states[plan.cli] = .looking
        guard let binary = await AlborCLI.find(plan.cli) else { states[plan.cli] = .notInstalled; return }
        let found: (signedIn: Bool, account: String?)
        switch plan.cli {
        case AlborPlan.chatgpt.cli: found = await AlborCodexRunner.account(binary: binary)
        case AlborPlan.gemini.cli: found = await AlborGeminiRunner.account(binary: binary)
        default:
            let ran = await AlborCLI.run(binary, ["auth", "status"], env: await AlborCLI.environment())
            let json = (try? JSONSerialization.jsonObject(with: Data(ran.output.utf8))) as? [String: Any]
            found = (json?["loggedIn"] as? Bool == true, json?["email"] as? String)
        }
        states[plan.cli] = found.signedIn ? .ready(account: found.account) : .signedOut
    }

    /// The plans signed in and ready, in Albor's order.
    var readyPlans: [AlborPlan] {
        AlborPlan.all.filter { plan in
            if case .ready = state(plan) { return plan.ready }
            return false
        }
    }

    /// Runs the vendor's own install command, then looks again.
    func install(_ plan: AlborPlan) async {
        states[plan.cli] = .installing
        let ran = await AlborCLI.run("/bin/zsh", ["-l", "-c", plan.install], env: await AlborCLI.environment())
        AlborCLI.refresh()
        if ran.status != 0, await AlborCLI.find(plan.cli) == nil {
            let last = ran.errors.split(separator: "\n").last.map(String.init) ?? "The install stopped."
            states[plan.cli] = .installFailed(last)
            return
        }
        states[plan.cli] = .unknown
        await look(plan)
    }

    /// The tool's own sign-in. Its page opens in an Albor tab; the tool keeps the sign-in, Albor never sees it.
    func signIn(_ plan: AlborPlan) async {
        guard let binary = await AlborCLI.find(plan.cli) else { states[plan.cli] = .notInstalled; return }
        signIns[plan.cli]?.terminate()
        states[plan.cli] = .signingIn
        var env = await AlborCLI.environment()
        // The tool opens its page through $BROWSER: a script that hands the address to Albor.
        let folder = Self.workFolder
        let pageFile = folder.appendingPathComponent("signin-page.txt")
        try? FileManager.default.removeItem(at: pageFile)
        let script = folder.appendingPathComponent("open-page.sh")
        try? "#!/bin/sh\nprintf '%s\\n' \"$1\" > \"$ALBOR_SIGNIN_PAGE\"\nexit 0\n".write(to: script, atomically: true, encoding: .utf8)
        chmod(script.path, 0o700)
        env["BROWSER"] = script.path
        env["ALBOR_SIGNIN_PAGE"] = pageFile.path

        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = plan.signIn
        process.environment = env
        process.currentDirectoryURL = folder
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        let stdin = Pipe()
        process.standardInput = stdin   // kept open: the tool may wait there for a pasted code
        var opened = false
        let open: (URL) -> Void = { [weak self] url in
            guard !opened else { return }
            opened = true
            if let openPage = self?.openPage { openPage(url) } else { NSWorkspace.shared.open(url) }
        }
        // Two addresses: the one handed to $BROWSER calls back to this Mac and signs in by itself; the one
        // printed is a fallback whose page shows a code to paste. Prefer the first; use the printed one only
        // if no page was handed over within a few seconds.
        let said = SignInOutput()
        for pipe in [out, err] {
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty else { handle.readabilityHandler = nil; return }
                said.add(String(decoding: data, as: UTF8.self))
            }
        }
        let started = Date()
        let watch = Timer(timeInterval: 0.25, repeats: true) { timer in
            if let text = try? String(contentsOf: pageFile, encoding: .utf8), let url = Self.firstLink(in: text) {
                timer.invalidate()
                DispatchQueue.main.async { open(url) }
            } else if Date().timeIntervalSince(started) > 3, let url = Self.firstLink(in: said.text) {
                timer.invalidate()
                DispatchQueue.main.async { open(url) }
            }
            if !process.isRunning { timer.invalidate() }
        }
        RunLoop.main.add(watch, forMode: .common)
        process.terminationHandler = { [weak self] p in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    for pipe in [out, err] { pipe.fileHandleForReading.readabilityHandler = nil }
                    self.signIns[plan.cli] = nil
                    self.signInInputs[plan.cli] = nil
                    if p.terminationStatus == 0 {
                        self.states[plan.cli] = .unknown
                        Task { await self.look(plan) }
                    } else if case .signingIn = self.state(plan) {
                        // Claude Code's own last words, minus anything that looks like an address or a code.
                        let last = said.text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                            .last { !$0.isEmpty && !$0.contains("http") && !$0.lowercased().contains("paste code") }
                        self.states[plan.cli] = .signInFailed("The sign-in didn't finish." + (last.map { " \($0)" } ?? ""))
                    }
                }
            }
        }
        do {
            try process.run()
            signIns[plan.cli] = process
            signInInputs[plan.cli] = stdin.fileHandleForWriting
        } catch {
            states[plan.cli] = .signInFailed(error.localizedDescription)
        }
    }

    /// For a tool that only signs in interactively (Gemini's agy): opens Terminal running it. The person
    /// signs in there; Albor checks again when they come back.
    func signInInTerminal(_ plan: AlborPlan) async {
        guard let binary = await AlborCLI.find(plan.cli) else { states[plan.cli] = .notInstalled; return }
        let script = Self.workFolder.appendingPathComponent("Sign in to \(plan.name).command")
        let quoted = "'" + binary.replacingOccurrences(of: "'", with: "'\\''") + "'"
        try? "#!/bin/zsh -l\ncd ~\n\(quoted)\n".write(to: script, atomically: true, encoding: .utf8)
        chmod(script.path, 0o700)
        NSWorkspace.shared.open(script)
    }

    func cancelSignIn(_ plan: AlborPlan) {
        signIns[plan.cli]?.terminate()
        signIns[plan.cli] = nil
        signInInputs[plan.cli] = nil
        states[plan.cli] = .signedOut
    }

    nonisolated static func firstLink(in text: String) -> URL? {
        guard let range = text.range(of: #"https://[^\s"'<>]+"#, options: .regularExpression) else { return nil }
        return URL(string: String(text[range]))
    }
}

/// What a sign-in printed, gathered from its pipes' threads.
final class SignInOutput: @unchecked Sendable {
    private let lock = NSLock()
    private var words = ""
    func add(_ more: String) { lock.lock(); words += more; lock.unlock() }
    var text: String { lock.lock(); defer { lock.unlock() }; return words }
}

// MARK: - A chat on Claude Code

/// One line in a Your AI chat.
struct AlborChatEntry: Identifiable, Equatable {
    enum Kind: String, Equatable { case user, answer, step, note, error, memory, memoryNotice, undo, file, artifact, picture }
    let id: String
    var kind: Kind
    var text: String
    /// A "Remembered:" line: what undoes it (Forget).
    var memory: [AlborMemoryWrite]? = nil
    /// A `.file` line: the saved file's path.
    var path: String? = nil
    /// A question's file chips, as the panel labels them.
    var attached: [String]? = nil
    /// When it was said; nil in chats saved before this was kept.
    var at: Date? = Date()
    /// An answer's web pages.
    var sources: [AlborSource]? = nil
}

/// One Your AI chat in a window: entries, approvals and plan; the CLI work is the runner's (AlborRunner).
@MainActor
@Observable
final class AlborClaudeChat {
    /// The window whose tabs this chat's tools act on.
    let window: UUID
    /// This chat's own key: Albor's tools server finds the chat by it, so an approval asks in the
    /// panel whose assistant wanted it (two panels can each hold a chat).
    let key = UUID()
    init(window: UUID) { self.window = window }

    // MARK: Saved chat (AlborSavedChats)

    /// This chat's file in the saved chats. A new chat gets a new one.
    private(set) var savedID = UUID().uuidString
    /// Each plan's own conversation id, and how many entries that conversation had seen: kept with the chat so
    /// the next message carries on there (Claude `--resume`, Codex `thread/resume`, agy `--conversation`).
    private var resumeIDs: [String: String] = [:]
    private var resumeAt: [String: Int] = [:]
    private var persistWaiting = false
    /// The chat's web search switch, as the panel last said it.
    var web = true
    /// The project the chat is in, as the panel last said it, and what the running conversation was told of it.
    @ObservationIgnored var project: AlborProjectBrief?
    @ObservationIgnored private var toldProject: AlborProjectBrief?

    /// A private window's chat is never written.
    var isPrivate: Bool { AlborSavedChats.shared.isPrivate(window: window) }
    /// Whether the notes tools must ask first (AlborNoteTools).
    @ObservationIgnored private(set) var noteSafety = AlborNoteTools.Safety()
    func outsideContent() { noteSafety.outside = true }

    /// The online documents the running turn typed in, newest of each (AlborDocuments).
    @ObservationIgnored private var documents: [AlborDocumentTouch] = []

    /// The documents `write` may type in during the answer under way, and how many answers have begun or ended.
    @ObservationIgnored var writeGrants: Set<String> = []
    @ObservationIgnored private(set) var turn = 0
    private func endTurn() {
        turn += 1
        writeGrants = []
    }

    /// The `type` or `write` tool changed a document. Outside a turn (a test, or a call that ends after Stop) its card comes at once.
    func documentTyped(_ touch: AlborDocumentTouch) {
        guard !isPrivate else { return }
        documents.removeAll { $0.document.identity == touch.document.identity }
        documents.append(touch)
        if !working { showDocuments() }
    }

    #if DEBUG
    /// For the yab-doc test line (AlborYabBridge).
    func setPath(_ path: String, of id: String) {
        guard let at = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[at].path = path
        persist()
    }
    #endif

    /// The turn is over: a card for each, then its picture.
    private func showDocuments() {
        endTurn()
        let touched = documents
        documents = []
        for touch in touched {
            guard let made = AlborDocuments.shared.add(touch.document, chat: savedID) else { continue }
            entries.append(AlborChatEntry(id: UUID().uuidString, kind: .artifact, text: touch.title, path: "\(made.id)/\(made.version)"))
            AlborDocuments.shared.take(touch, chat: savedID, id: made.id, version: made.version)
        }
        if !touched.isEmpty { persist() }
    }

    /// Keeps the chat as it is now (a moment later on disk). Only chats with a question in them, never a private window's.
    func persist() {
        guard !isPrivate, let first = entries.first(where: { $0.kind == .user }) else { return }
        let now = Date()
        let saved = AlborSavedChat(
            id: savedID, kind: AlborSavedChat.yoursKind, plan: plan,
            title: AlborSavedChat.title(from: first.text), titleOverride: nil, created: now, updated: now,
            entries: entries.map { AlborSavedEntry(id: $0.id, kind: $0.kind.rawValue, text: $0.text, memory: $0.memory, path: $0.path, attached: $0.attached, at: $0.at, sources: $0.sources) },
            resume: resumeIDs, resumeAt: resumeAt, files: allowedFiles.isEmpty ? nil : allowedFiles)
        AlborSavedChats.shared.keep(saved)
    }

    /// Words arriving: kept every couple of seconds, not every word.
    private func persistSoon() {
        guard !persistWaiting else { return }
        persistWaiting = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            self?.persistWaiting = false
            self?.persist()
        }
    }

    /// The runner's conversation id for this plan, and how far it has read, after a turn.
    private func captureResume() {
        guard let id = runner?.resumeID else { return }
        resumeIDs[plan] = id
        resumeAt[plan] = entries.count
    }

    /// Opens a saved chat here: its transcript, its plan and its conversation ids. What was running stops.
    func open(_ saved: AlborSavedChat) {
        answer(false)
        runner?.stop()
        runner?.sink = nil   // what the old process still says is no longer this chat's
        runner?.reset()
        runner = nil
        savedID = saved.id
        web = saved.web ?? true
        documents = []
        endTurn()
        entries = saved.entries.map { AlborChatEntry(id: $0.id, kind: AlborChatEntry.Kind(rawValue: $0.kind) ?? .note, text: $0.text, memory: $0.memory, path: $0.path, attached: $0.attached, at: $0.at, sources: $0.sources) }
        allowedFiles = saved.files ?? []
        attachments = []
        plan = saved.plan ?? AlborPlan.claude.id
        noteSafety = .init(outside: true)   // what came in before isn't known
        resumeIDs = saved.resume
        resumeAt = saved.resumeAt
        // A chat rewound or branched has no conversation of the plan's own: the next message tells it what came before.
        carryOver = resumeIDs[plan] == nil && entries.contains { $0.kind == .answer } ? AlborBrief.carryOver(entries) : nil
        offer = nil
        working = false
        limitHit = false
    }

    private(set) var entries: [AlborChatEntry] = []
    private(set) var working = false

    /// Try Again in the Yab panel: the failed message `words`, and all after it, leave the transcript. Only when it
    /// is the last one asked and ended in an error (a message that failed before reaching here was never kept). The
    /// vendor's own conversation may still remember the words.
    func dropFailedTurn(_ words: String) {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !working, let at = entries.lastIndex(where: { $0.kind == .user }),
              entries[at...].contains(where: { $0.kind == .error }) else { return }
        let asked = entries[at].text
        // With files, the words as sent carry "Attached: …" lines after them.
        guard asked == words || asked.hasPrefix(words.isEmpty ? "Attached: " : words + "\n\nAttached: ") else { return }
        let removed = Array(entries[at...])
        entries.removeSubrange(at...)
        AlborArtifacts.shared.trim(chat: savedID, removed: removed, kept: entries)
        AlborPictures.trim(chat: savedID, removed: removed, kept: entries)
        resumeAt = resumeAt.mapValues { min($0, at) }
        offer = nil
        limitHit = false
    }

    /// An earlier message said again in other words: it and all after it leave the chat. The plan's own conversation
    /// can't be taken back, so the next message starts a new one, told what came before. `turn` is how many questions
    /// stood before it; the words settle it if the two sides count differently.
    func cutBack(turn: Int, words: String) {
        guard !working else { return }
        func says(_ at: Int) -> Bool {
            entries[at].text == words || entries[at].text.hasPrefix(words + "\n\nAttached: ")
        }
        let asked = entries.indices.filter { entries[$0].kind == .user }
        guard let at = asked.indices.contains(turn) && says(asked[turn]) ? asked[turn]
            : asked.last(where: says) ?? (asked.indices.contains(turn) ? asked[turn] : nil) else { return }
        // The edited message's own files go with it again.
        let edited = entries[at].text
        attachments = allowedFiles.filter { edited.contains("(file id \(AlborFileTools.id(of: $0)))") }
        let removed = Array(entries[at...])
        entries.removeSubrange(at...)
        AlborArtifacts.shared.trim(chat: savedID, removed: removed, kept: entries)
        AlborPictures.trim(chat: savedID, removed: removed, kept: entries)
        runner?.stop()
        runner?.sink = nil   // what the old process still says is no longer this chat's
        runner?.reset()
        runner = nil
        resumeIDs = [:]
        resumeAt = [:]
        carryOver = entries.contains { $0.kind == .answer } ? AlborBrief.carryOver(entries) : nil
        offer = nil
        limitHit = false
    }

    /// Rewind: back to before that message, its words in the field again. Its files go too: the field shows what is sent.
    func rewind(turn: Int, words: String) {
        cutBack(turn: turn, words: words)
        attachments = []
        persist()
    }
    private(set) var limitHit = false

    /// A risky action waiting for the person (owner, 19 Dec 2026: asked in the chat, only for risky ones).
    struct Approval: Identifiable, Equatable {
        let id = UUID()
        /// What Claude wants to do, in plain words: "Click “Place order”". Built by Albor from the real data,
        /// never from the model's own wording.
        let action: String
        /// The site it happens on; empty when the action is not on a page (bookmarks, settings).
        let site: String
        /// More lines under the action, one per change (a tab plan).
        var lines: [String] = []
        /// A long text the card shows whole, scrolling (`write`).
        var text = ""
        /// A click the person can answer once for this site (AlborSiteRules); nil when there is nothing to keep.
        struct Choice: Equatable {
            let site: String
            let button: String
            /// False for paying and deleting: those can only be "never".
            let canAlways: Bool
        }
        var choice: Choice?
    }
    private(set) var approval: Approval?
    private var approvalWaiter: CheckedContinuation<Bool, Never>?

    /// A line in the chat about something Albor decided by the person's own rules.
    func say(_ words: String) {
        entries.append(AlborChatEntry(id: UUID().uuidString, kind: .note, text: words))
    }

    /// Asks the person about `action`, said exactly as it will happen (Albor builds the words from the real data);
    /// false if they say no, or don't answer within five minutes.
    func askApproval(action: String, site: String = "", lines: [String] = [], choice: Approval.Choice? = nil,
                     text: String = "") async -> Bool {
        answer(false)   // only one at a time: an older question counts as no
        let request = Approval(action: action, site: site, lines: lines, text: text, choice: choice)
        approval = request
        AlborAIAccess.announce("\(planName) needs your OK")
        let allowed = await withCheckedContinuation { (waiter: CheckedContinuation<Bool, Never>) in
            approvalWaiter = waiter
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(300))
                if self?.approval?.id == request.id { self?.answer(false) }
            }
        }
        entries.append(AlborChatEntry(id: UUID().uuidString, kind: .note,
                                      text: (allowed ? "Allowed: " : "Not allowed: ") + request.action + (site.isEmpty ? "" : " on " + site)))
        return allowed
    }

    // MARK: Undo after a change (step 10)

    /// What undoes one change the AI made, kept until the app quits (not saved with the chat).
    struct Undo {
        /// Whether the undo still applies (nothing has changed it since).
        let valid: () -> Bool
        /// Puts it back; returns the words for the chat ("Put the bookmark back").
        let run: () -> String
    }
    private var undos: [String: Undo] = [:]

    /// Adds a chat line saying what changed, with an Undo button while `undo` still applies.
    func offerUndo(_ words: String, _ undo: Undo) {
        let id = UUID().uuidString
        undos[id] = undo
        entries.append(AlborChatEntry(id: id, kind: .undo, text: words))
        persist()
    }

    /// Whether the line `entryID` still has an Undo that applies.
    func canUndo(_ entryID: String) -> Bool { undos[entryID]?.valid() ?? false }

    /// Undo on a line: puts the change back and rewrites the line as a note.
    func undo(_ entryID: String) {
        guard let action = undos.removeValue(forKey: entryID), action.valid(),
              let at = entries.firstIndex(where: { $0.id == entryID }) else { return }
        let said = action.run()
        entries[at].kind = .note
        entries[at].text = said
        persist()
    }

    /// A control's label reaches us once per attribute that holds it ("Delete account Delete account"):
    /// said once.
    static func oncePerName(_ label: String) -> String {
        let parts = label.split(whereSeparator: \.isWhitespace).map(String.init)
        for size in stride(from: parts.count / 2, through: 1, by: -1) where parts.count % size == 0 {
            let first = Array(parts[0..<size])
            if stride(from: 0, to: parts.count, by: size).allSatisfy({ Array(parts[$0..<$0 + size]) == first }) {
                return first.joined(separator: " ")
            }
        }
        return parts.joined(separator: " ")
    }

    /// "Always on this site" or "Never on this site": kept, then it answers this one too.
    func answer(_ verdict: AlborSiteRules.Verdict) {
        guard let choice = approval?.choice, verdict == .never || choice.canAlways else { return }
        AlborSiteRules.shared.set(site: choice.site, button: choice.button, verdict)
        answer(verdict == .always)
    }

    /// The person's answer to the waiting approval.
    func answer(_ allow: Bool) {
        let waiter = approvalWaiter
        approvalWaiter = nil
        approval = nil
        waiter?.resume(returning: allow)
    }

    /// The plan this chat runs on now (AlborPlan id).
    private(set) var plan = "claude"
    private var runner: AlborRunner?
    /// The earlier conversation, waiting to go with the next message after a plan switch.
    private var carryOver: String?
    /// The message in flight and what went with it, to send again if the saved conversation is gone.
    private var lastSent = ""
    /// The web pages opened in the turn under way, for its answer.
    private var turnSources: [AlborSource] = []
    private var lastCarryOver: String?

    /// The plan ran out and another one is ready (owner, 19 Dec 2026: ask in the chat, don't switch alone).
    struct Offer: Equatable {
        let from: String
        let to: AlborPlan
        let until: Date?
    }
    private(set) var offer: Offer?

    /// Starts on `plan`, keeping the conversation for the next message.
    func use(_ plan: String) {
        guard plan != self.plan else { return }
        captureResume()
        runner?.stop()
        runner?.sink = nil   // what the old process still says is no longer this chat's
        runner?.reset()
        runner = nil
        self.plan = plan
        offer = nil
        carryOver = nil
        guard entries.contains(where: { $0.kind == .answer }) else { return }
        if resumeIDs[plan] != nil {
            // Back on a plan that has its own conversation: it only needs what was said elsewhere since.
            let since = Array(entries.dropFirst(min(resumeAt[plan] ?? 0, entries.count)))
            if since.contains(where: { $0.kind == .answer || $0.kind == .user }) { carryOver = AlborBrief.carryOver(since) }
        } else {
            carryOver = AlborBrief.carryOver(entries)
        }
    }

    /// The person took the offer: same chat, next plan, last message sent again.
    func acceptOffer() async {
        guard let offer else { return }
        let last = entries.last(where: { $0.kind == .user })?.text
        use(offer.to.id)
        entries.append(AlborChatEntry(id: UUID().uuidString, kind: .note, text: "Continuing on \(offer.to.name)."))
        if let last { await send(last, echo: false) }
    }

    func dismissOffer() { offer = nil }

    func send(_ text: String, attached: [String]? = nil) async {
        noteSafety.said(text, attached: !attachments.isEmpty)
        await send(takingAttachments(text), echo: true, attached: attached)
    }

    /// Attached files go with this message: named in its words (the model reads them with files_read), and from
    /// now on this chat's own (kept with the saved chat).
    private func takingAttachments(_ text: String) -> String {
        guard !attachments.isEmpty else { return text }
        let lines = attachments.map { "Attached: \(AlborFileTools.name(of: $0)) (file id \(AlborFileTools.id(of: $0)))" }
        for path in attachments where !allowedFiles.contains(path) { allowedFiles.append(path) }
        attachments = []
        return text.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n" + lines.joined(separator: "\n")
    }

    /// A question's words without the "Attached: …" lines added above, for showing beside its file chips.
    static func shownWords(_ text: String) -> String {
        var parts = text.components(separatedBy: "\n\n")
        let added = parts.last?.split(separator: "\n").allSatisfy {
            $0.hasPrefix("Attached: ") && $0.contains(" (file id ") && $0.hasSuffix(")")
        } ?? false
        if added { parts.removeLast() }
        return parts.joined(separator: "\n\n")
    }

    /// A question refused before it could be sent, kept with its error as `send` would have written it.
    /// `newPlan` is for a chat with nothing in it yet.
    func keepFailed(_ text: String, files: [URL], attached: [String]?, reason: String, newPlan: String) {
        if entries.isEmpty { plan = newPlan }
        if !files.isEmpty { attach(files) }
        let words = takingAttachments(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        entries.append(AlborChatEntry(id: UUID().uuidString, kind: .user, text: words, attached: attached))
        entries.append(AlborChatEntry(id: UUID().uuidString, kind: .error, text: reason))
        persist()
    }

    // MARK: Files (step 10, pass 2)

    /// Files waiting under the input box, to go with the next message (real paths).
    private(set) var attachments: [String] = []
    /// Every file the person attached to this chat: files_search and files_read may read these (real paths).
    private(set) var allowedFiles: [String] = []
    static let mostAttachments = 10

    /// Adds files the person dropped or picked as chips. Folders and anything Albor never reads are said so in the
    /// chat; private windows take none. Returns what was said, for the debug command.
    @discardableResult
    func attach(_ urls: [URL]) -> [String] {
        guard !isPrivate else { return ["Files can't be attached in a private window."] }
        var said: [String] = []
        for url in urls {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue { said.append("\(url.lastPathComponent) is a folder; attach its files instead."); continue }
            if let why = AlborFileTools.refuse(url) { said.append(why); continue }
            let real = AlborFileTools.real(url)
            if attachments.contains(real) { continue }
            guard attachments.count < Self.mostAttachments else { said.append("Up to \(Self.mostAttachments) files go with one message."); break }
            attachments.append(real)
            AlborFileTools.remember(real)
        }
        for line in said { entries.append(AlborChatEntry(id: UUID().uuidString, kind: .note, text: line)) }
        return said
    }

    /// The ✕ on a chip.
    func detach(_ path: String) { attachments.removeAll { $0 == path } }

    /// A file the AI saved: a line in the chat with Show in Finder and Open.
    func fileSaved(_ url: URL, size: String) {
        entries.append(AlborChatEntry(id: UUID().uuidString, kind: .file, text: url.lastPathComponent + (size.isEmpty ? "" : " (\(size))"), path: url.path))
        persist()
    }

    /// A page the AI showed: its card in the chat. `path` is "<id>/<version>".
    func artifactShown(id: String, version: Int, title: String) {
        entries.append(AlborChatEntry(id: UUID().uuidString, kind: .artifact, text: title, path: "\(id)/\(version)"))
        persist()
    }

    private func send(_ text: String, echo: Bool, attached: [String]? = nil) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        endTurn()   // a new message is asked about anew
        if echo { entries.append(AlborChatEntry(id: UUID().uuidString, kind: .user, text: text, attached: attached)) }
        UserDefaults.standard.set(plan, forKey: AlborMemory.lastPlanKey)
        showMemoryNoticeOnce()
        persist()
        lastSent = text
        turnSources = []
        working = true
        AlborAIAccess.announce("\(planName) is working")
        limitHit = false
        offer = nil
        let runner = self.runner ?? makeRunner()
        self.runner = runner
        // The pick belongs to the plan it was made for; another plan runs on its own default.
        runner.model = picked?.plan == plan ? picked?.model : nil
        runner.effort = picked?.plan == plan ? picked?.effort : nil
        runner.web = web
        let context = carryOver
        carryOver = nil
        lastCarryOver = context
        await runner.send(text, window: key, carryOver: withProject(context, new: runner.resumeID == nil))
    }

    /// The project's instructions before the earlier conversation, when this one hasn't been told them.
    /// `new`: the plan has no conversation yet, so whatever was said before it got lost.
    private func withProject(_ context: String?, new: Bool) -> String? {
        let words = AlborProjectBrief.words(project, told: new ? nil : toldProject)
        toldProject = project
        return words.map { [$0, context].compactMap { $0 }.joined(separator: "\n\n---\n\n") } ?? context
    }

    /// The first Your AI chat with memory on says what memory is, once (owner, 20 Dec 2026).
    private func showMemoryNoticeOnce() {
        let defaults = UserDefaults.standard
        guard AlborMemory.enabled, !isPrivate, !defaults.bool(forKey: AlborMemory.noticeKey) else { return }
        defaults.set(true, forKey: AlborMemory.noticeKey)
        let maker = AlborPlan.of(plan)?.maker ?? "the company behind your plan"
        entries.append(AlborChatEntry(id: UUID().uuidString, kind: .memoryNotice, text:
            "Albor remembers things you tell it, as notes on this Mac. Those notes are sent with your messages to \(maker), the company behind your plan. Each time it keeps something, you will see it here and can forget it."))
    }

    /// A tool call kept something: say so in the chat, with what undoes it.
    func remembered(_ shown: String, _ writes: [AlborMemoryWrite]) {
        // `shown` is already the facts alone (AlborMemory.shortLine).
        let words = shown
        entries.append(AlborChatEntry(id: UUID().uuidString, kind: .memory, text: "Remembered: " + words, memory: writes))
        persist()
    }

    /// How a "Remembered:" line reads once Forget was pressed: it went, or it couldn't.
    static let forgotten = "Forgotten: "
    static let notForgotten = "Couldn't forget that one. It is in Settings \u{203A} AI \u{203A} Memory."

    /// Forget on a "Remembered:" line: undoes exactly that write.
    func forget(_ entryID: String) {
        guard let at = entries.firstIndex(where: { $0.id == entryID }), let writes = entries[at].memory else { return }
        let said = entries[at].text.replacingOccurrences(of: "Remembered: ", with: "")
        let ok = AlborMemory.forget(writes)
        entries[at].kind = .note
        entries[at].memory = nil
        entries[at].text = ok ? Self.forgotten + said : Self.notForgotten
        persist()
    }

    /// The model and effort picked in the panel, and the plan they are for.
    private var picked: (plan: String, model: String?, effort: String?)?
    func pick(model: String?, effort: String?) { picked = (plan, model, effort) }

    private func makeRunner() -> AlborRunner {
        let made: AlborRunner
        switch plan {
        case AlborPlan.chatgpt.id: made = AlborCodexRunner()
        case AlborPlan.gemini.id: made = AlborGeminiRunner()
        default: made = AlborClaudeRunner()
        }
        made.sink = self
        toldProject = nil
        // A saved chat carries on in the vendor's own conversation, when it has one for this plan.
        made.resume(from: resumeIDs[plan])
        return made
    }

    /// The plan's name for what VoiceOver says: "Claude", "ChatGPT", "Gemini".
    var planName: String { AlborPlan.all.first { $0.id == plan }?.name ?? "Your AI" }

    /// Stops what the assistant is doing; the chat stays.
    func stop() {
        answer(false)
        runner?.stop()
        working = false
        showDocuments()
    }

    /// A fresh chat that takes the given saved-chat id (the Yab panel names its chats; Albor keeps them under that name).
    func begin(id: String) {
        clear()
        savedID = id
    }

    /// A fresh chat; the one that was here stays in the saved chats.
    func clear() {
        persist()
        answer(false)
        runner?.stop()
        runner?.sink = nil   // what the old process still says is no longer this chat's
        runner?.reset()
        runner = nil
        savedID = UUID().uuidString
        web = true
        project = nil
        resumeIDs = [:]
        resumeAt = [:]
        entries = []
        documents = []
        endTurn()
        noteSafety = .init()
        allowedFiles = []
        attachments = []
        carryOver = nil
        offer = nil
        working = false
        limitHit = false
    }
}

extension AlborClaudeChat: AlborRunnerSink {
    func grow(_ id: String, by words: String) {
        if let at = entries.firstIndex(where: { $0.id == id }) { entries[at].text += words }
        else { entries.append(AlborChatEntry(id: id, kind: .answer, text: words)) }
        persistSoon()
    }

    func put(_ id: String, _ kind: AlborChatEntry.Kind, _ text: String) {
        if let at = entries.firstIndex(where: { $0.id == id }) { entries[at].text = text }
        else { entries.append(AlborChatEntry(id: id, kind: kind, text: text)) }
        persistSoon()
    }

    func finished() {
        // The runner can report the end after the person pressed Stop; only a turn that was running counts.
        let wasWorking = working
        guard wasWorking else { working = false; return }
        attachSources()
        showDocuments()
        working = false
        captureResume()
        persist()
        AlborAIAccess.announce("\(planName) is done")
        Task { await AlborMemoryPass.shared.runIfDue() }
    }

    func opened(_ url: String) { AlborSource.add(url, to: &turnSources) }

    /// A picture ChatGPT made: kept in Albor's folder, its line naming the copy.
    func picture(_ id: String, savedPath: String?, base64: String?, folders: [URL]) {
        guard !entries.contains(where: { $0.id == id }) else { return }
        guard let name = AlborPictures.keep(chat: savedID, savedPath: savedPath, base64: base64, folders: folders) else {
            put(id, .note, "Couldn't show the picture ChatGPT made.")
            return
        }
        entries.append(AlborChatEntry(id: id, kind: .picture, text: "Picture", path: name))
        persist()
    }

    /// The turn's pages go on its last answer; a turn that said nothing has none.
    private func attachSources() {
        defer { turnSources = [] }
        guard !turnSources.isEmpty, let at = entries.lastIndex(where: { $0.kind == .answer }),
              at > (entries.lastIndex { $0.kind == .user } ?? -1) else { return }
        entries[at].sources = turnSources
    }

    func failed(_ words: String) {
        showDocuments()
        attachSources()
        working = false
        captureResume()
        entries.append(AlborChatEntry(id: UUID().uuidString, kind: .error, text: words))
        persist()
    }

    /// The saved conversation isn't there any more (Claude, Codex or agy didn't know it): a fresh one, with the
    /// words so far carried over, and the message sent again. Nothing the person wrote is lost.
    func resumeFailed() {
        guard working, !lastSent.isEmpty else { return }
        resumeIDs[plan] = nil
        resumeAt[plan] = nil
        runner?.stop()
        runner?.sink = nil   // what the old process still says is no longer this chat's
        runner?.reset()
        runner = nil
        // Everything before this message (the entry just added is the message itself).
        var before = entries
        if let last = before.lastIndex(where: { $0.kind == .user }) { before.removeSubrange(last...) }
        let earlier = before.contains { $0.kind == .answer } ? AlborBrief.carryOver(before) : nil
        let text = lastSent
        carryOver = earlier ?? lastCarryOver
        Task { await send(text, echo: false) }
    }

    func ranOut(until: Date?) {
        showDocuments()
        attachSources()
        limitHit = true
        working = false
        captureResume()
        let name = AlborPlan.all.first { $0.id == plan }?.name ?? "This plan"
        let back = until.map { " until " + $0.formatted(date: .omitted, time: .shortened) } ?? " for now"
        entries.append(AlborChatEntry(id: UUID().uuidString, kind: .error, text: "Your \(name) plan has reached its limit\(back)."))
        if let next = AlborYourAI.shared.readyPlans.first(where: { $0.id != plan }) {
            offer = Offer(from: plan, to: next, until: until)
        }
        persist()
    }
}
