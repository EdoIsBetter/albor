// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSelectionRun.swift
//  Albor
//
//  Runs one selection command in a window and holds what its card shows. The flow (read the selection,
//  run the command on the Mac's model or on Your AI, replace in place with an Undo receipt or show a
//  card) follows Yab's SelectionCommands.swift (Apache-2.0): `run`, `receive`, `apply`,
//  `undoReplacement`, `finish`. See THIRD_PARTY_NOTICES.md.
//

import AppKit
import FoundationModels
import NookWeb
import Observation
import WebKit

@MainActor
@Observable
final class AlborSelectionRun {
    private static var runs: [UUID: AlborSelectionRun] = [:]
    static func of(_ window: UUID) -> AlborSelectionRun {
        if let run = runs[window] { return run }
        let run = AlborSelectionRun(window: window)
        runs[window] = run
        return run
    }

    /// Every window's run, for a page click or a navigation that closes a card.
    static func closeCards(on itemID: UUID, onlyResults: Bool = false) {
        for run in runs.values where run.itemID == itemID && run.stage != .closed {
            if onlyResults, run.stage == .receipt { continue }
            run.close()
        }
    }

    enum Stage: Equatable { case closed, running, chooseProvider, result, failed, receipt }

    let window: UUID
    private init(window: UUID) { self.window = window }

    var stage: Stage = .closed
    var command: AlborSelectionCommand?
    var snapshot: AlborSelectionSnapshot?
    var output = ""
    var error = ""
    var noChange = false
    var receipt = ""
    var canUndo = false
    /// A Mac command that could not run offers Your AI in its place.
    var offersAgent = false
    private(set) var providerChoices: [AlborPlan] = []
    /// Which AI answered, for Continue in chat.
    var usedExecutor = AlborSelectionCommand.mac
    var usedPlan: String?
    var itemID: UUID?
    var zoom: CGFloat = 1

    @ObservationIgnored private weak var webView: WKWebView?
    @ObservationIgnored private weak var browserManager: BrowserManager?
    @ObservationIgnored private weak var windowState: BrowserWindowState?
    @ObservationIgnored private var isPrivate = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var agent: AlborSelectionAgent?
    @ObservationIgnored private var keyMonitor: Any?
    @ObservationIgnored private var receiptTask: Task<Void, Never>?

    /// The longest selection the on-device model is given whole (Yab `macLimit`).
    static let macLimit = 2_500

    static let world = WKContentWorld.world(name: "AlborSelectionCommands")

    // MARK: Words

    var runningWords: String {
        guard let command else { return "Thinking…" }
        return command.rewrites(editable: snapshot?.editable == true) || AlborSelectionCommand.rewriteIDs.contains(command.id) ? "Rewriting…" : "Thinking…"
    }

    // MARK: Starting

    /// Runs `command` on the selection described by `snapshot`, in the page `webView` of `session`.
    func start(_ command: AlborSelectionCommand, snapshot: AlborSelectionSnapshot, webView: WKWebView, session: PageSession,
               window state: BrowserWindowState, browser: BrowserManager) {
        close()
        self.command = command
        self.snapshot = snapshot
        self.webView = webView
        browserManager = browser
        windowState = state
        isPrivate = session.isPrivate
        itemID = session.itemID
        zoom = webView.pageZoom
        output = ""
        error = ""
        noChange = false
        receipt = ""
        offersAgent = false
        usedExecutor = command.executor
        usedPlan = nil
        let sidebarVisible = state.isSidebarAIChatVisible &&
            (browser.nookSettings?.developerModeEnabled != true || state.devPanelTab == .agent)
        let preferredPlan = sidebarVisible ? AlborPanelLayout.of(state.id).selectionPlan() : nil
        installKeys()
        launch(command, snapshot: snapshot, plan: preferredPlan)
    }

    private func launch(_ command: AlborSelectionCommand, snapshot: AlborSelectionSnapshot, plan: AlborPlan?) {
        generation += 1
        let current = generation
        stage = .running
        task = Task { [weak self] in
            await self?.run(command, snapshot: snapshot, plan: plan, generation: current)
        }
    }

    private func run(_ command: AlborSelectionCommand, snapshot: AlborSelectionSnapshot, plan: AlborPlan?, generation current: Int) async {
        let rewrite = command.rewrites(editable: snapshot.editable)
        do {
            let text: String
            if command.executor == AlborSelectionCommand.agent {
                if isPrivate { throw Failure.message("Your AI doesn't work in private windows.", offerAgent: false) }
                guard let plan, AlborSelectionAgent.supportedPlans.contains(plan) else {
                    try await offerProviderPicker(generation: current)
                    return
                }
                await AlborSelectionAgent.checkConnection(for: plan)
                try Task.checkCancellation()
                guard AlborSelectionAgent.readyPlans.contains(plan) else {
                    try await offerProviderPicker(excluding: plan, generation: current)
                    return
                }
                usedPlan = plan.id
                text = try await runAgent(command, snapshot: snapshot, plan: plan, streaming: !rewrite, generation: current)
            } else {
                text = try await runMac(command, snapshot: snapshot, streaming: !rewrite, generation: current)
            }
            guard current == generation, stage == .running else { return }
            receive(text, rewrite: rewrite)
        } catch is CancellationError {
            return
        } catch AlborSelectionAgent.Failure.ranOut {
            try? await offerProviderPicker(excluding: plan, generation: current)
        } catch {
            guard current == generation, stage == .running else { return }
            let failure = error as? Failure
            fail(failure?.words ?? error.localizedDescription, offerAgent: failure?.offerAgent ?? false)
        }
    }

    enum Failure: Error {
        case message(String, offerAgent: Bool)
        var words: String { if case .message(let words, _) = self { words } else { "" } }
        var offerAgent: Bool { if case .message(_, let offer) = self { offer } else { false } }
    }

    // MARK: The Mac's model (Albor AI, on this Mac)

    /// Whether Apple Intelligence can answer now.
    static var macAvailable: Bool { AppleIntelligenceProvider.isAvailable }

    private func canOfferAgent() -> Bool { !isPrivate && !AlborSelectionAgent.readyPlans.isEmpty }

    private func runMac(_ command: AlborSelectionCommand, snapshot: AlborSelectionSnapshot, streaming: Bool, generation current: Int) async throws -> String {
        guard Self.macAvailable else {
            throw Failure.message("Apple Intelligence isn't available on this Mac.", offerAgent: canOfferAgent())
        }
        // The model reads about 4,000 characters in all: a longer selection would come back as a rewrite of
        // its start, and Replace would put that over the whole of it (Yab).
        guard snapshot.text.count <= Self.macLimit else {
            throw Failure.message("Too long for the on-device model.", offerAgent: canOfferAgent())
        }
        guard #available(macOS 26, *) else {
            throw Failure.message("Apple Intelligence isn't available on this Mac.", offerAgent: canOfferAgent())
        }
        return try await onDevice(command, snapshot: snapshot, streaming: streaming, generation: current)
    }

    @available(macOS 26, *)
    private func onDevice(_ command: AlborSelectionCommand, snapshot: AlborSelectionSnapshot, streaming: Bool, generation current: Int) async throws -> String {
        let instructions = AlborSelectionPrompt.instructions(for: command, snapshot: snapshot)
        let input = AlborSelectionPrompt.input(for: snapshot, limit: Self.macLimit)
        do {
            let session = LanguageModelSession(model: SystemLanguageModel(guardrails: .permissiveContentTransformations),
                                               instructions: instructions)
            var written = ""
            for try await partial in session.streamResponse(to: input) {
                written = partial.content
                if streaming, current == generation { output = AlborSelectionPrompt.clean(written) }
            }
            return written
        } catch {
            if error is CancellationError { throw error }
            let label = String(reflecting: type(of: error)).hasPrefix("FoundationModels.") ? Mirror(reflecting: error).children.first?.label : nil
            switch label {
            case "exceededContextWindowSize", "contextSizeExceeded":
                throw Failure.message("Too long for the on-device model.", offerAgent: canOfferAgent())
            case "unsupportedLanguageOrLocale":
                throw Failure.message("The on-device model doesn't support this language.", offerAgent: canOfferAgent())
            case "guardrailViolation", "refusal":
                throw Failure.message("Apple Intelligence can't work with this text.", offerAgent: canOfferAgent())
            default:
                throw Failure.message("The on-device model couldn't answer.", offerAgent: canOfferAgent())
            }
        }
    }

    // MARK: Your AI

    private func offerProviderPicker(excluding unavailable: AlborPlan? = nil, generation current: Int) async throws {
        for option in AlborSelectionAgent.supportedPlans where option != unavailable {
            try Task.checkCancellation()
            await AlborSelectionAgent.checkConnection(for: option)
        }
        guard current == generation, !Task.isCancelled else { return }
        providerChoices = AlborSelectionAgent.readyPlans.filter { $0 != unavailable }
        if providerChoices.isEmpty {
            let message = unavailable.map { "\($0.name) is unavailable. Connect another AI in Your AI." }
                ?? "Connect Claude or ChatGPT in Your AI."
            fail(message, offerAgent: false)
        } else {
            output = ""
            stage = .chooseProvider
        }
    }

    func chooseProvider(_ plan: AlborPlan) {
        guard stage == .chooseProvider, !isPrivate, providerChoices.contains(plan), let command, let snapshot else { return }
        launch(command, snapshot: snapshot, plan: plan)
    }

    private func runAgent(_ command: AlborSelectionCommand, snapshot: AlborSelectionSnapshot, plan: AlborPlan,
                          streaming: Bool, generation current: Int) async throws -> String {
        let prompt = AlborSelectionPrompt.instructions(for: command, snapshot: snapshot) + "\n\n" + AlborSelectionPrompt.input(for: snapshot, limit: AlborSelectionSnapshot.limit)
        let one = AlborSelectionAgent()
        agent = one
        defer { if agent === one { agent = nil } }
        return try await one.run(prompt, plan: plan) { [weak self] partial in
            guard let self, streaming, current == self.generation else { return }
            self.output = AlborSelectionPrompt.clean(partial)
        }
    }

    // MARK: Results

    private func receive(_ text: String, rewrite: Bool) {
        guard let snapshot else { return }
        let clean = AlborSelectionPrompt.clean(text)
        if clean.isEmpty { fail("No response. Try again.", offerAgent: false); return }
        if clean == snapshot.text.trimmingCharacters(in: .whitespacesAndNewlines) {
            output = ""
            error = "Nothing to change"
            noChange = true
            stage = .failed
            let current = generation
            receiptTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled, self?.generation == current { self?.close() }
            }
            return
        }
        output = clean
        if rewrite { replaceInPlace() } else { stage = .result }
    }

    private func fail(_ words: String, offerAgent: Bool) {
        error = words
        noChange = false
        offersAgent = offerAgent
        stage = .failed
    }

    /// Puts the result where the selection was (execCommand insertText, so the field's own undo stack keeps it),
    /// then a receipt with Undo for about 8 seconds.
    private func replaceInPlace() {
        guard let snapshot, let webView else { fail("The page is gone. Copy the result instead.", offerAgent: false); return }
        let current = generation
        webView.evaluateJavaScript(AlborSelectionScript.apply(output, id: snapshot.recordID), in: nil, in: Self.world) { [weak self] result in
            MainActor.assumeIsolated {
                guard let self, self.generation == current else { return }
                var value = "failed"
                if case .success(let any) = result, let string = any as? String { value = string }
                if value == "ok" {
                    self.canUndo = true
                    self.showReceipt("Replaced", seconds: 8)
                } else {
                    // The words are not lost: the card keeps them, with Copy.
                    self.error = value == "changed" ? "The text changed while you looked. Copy the result instead."
                        : value == "gone" ? "The field is gone. Copy the result instead."
                        : "This page didn't take the text. Copy the result instead."
                    self.stage = .failed
                }
            }
        }
    }

    private func showReceipt(_ words: String, seconds: Double) {
        receipt = words
        stage = .receipt
        receiptTask?.cancel()
        let current = generation
        receiptTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled, self?.generation == current { self?.close() }
        }
    }

    // MARK: Buttons

    /// Restores the original text. The page refuses it when something else has changed it since.
    func undo() {
        guard stage == .receipt, canUndo, let snapshot, let webView else { return }
        let current = generation
        canUndo = false
        webView.evaluateJavaScript(AlborSelectionScript.undo(id: snapshot.recordID), in: nil, in: Self.world) { [weak self] result in
            MainActor.assumeIsolated {
                guard let self, self.generation == current else { return }
                if case .success(let any) = result, any as? String == "ok" {
                    self.showReceipt("Original restored", seconds: 1.4)
                } else {
                    self.receiptTask?.cancel()
                    self.error = "The text changed after replacement. Use Undo in the field instead."
                    self.stage = .failed
                }
            }
        }
    }

    func copy() {
        guard !output.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(output, forType: .string)
        close()
    }

    /// Stop while it runs: the process or the on-device turn ends and the card goes.
    func stop() {
        agent?.stop()
        close()
    }

    /// The Mac's model could not run it: the same command on Your AI.
    func useAgent() {
        guard var command, let snapshot, let webView, let browserManager, let windowState,
              let session = browserManager.tabs.session(for: itemID ?? UUID()) else { return }
        command.executor = AlborSelectionCommand.agent
        start(command, snapshot: snapshot, webView: webView, session: session, window: windowState, browser: browserManager)
    }

    /// Opens the AI panel on the matching side, in a new chat that holds the command, the selected words and
    /// the result.
    func continueInChat() {
        guard stage == .result || (stage == .failed && !output.isEmpty), let command, let snapshot, let browserManager, let windowState else { return }
        let yours = usedExecutor == AlborSelectionCommand.agent
        let result = output
        let limit = yours ? 6_000 : 1_200
        let quoted = String(snapshot.text.prefix(limit)).split(separator: "\n", omittingEmptySubsequences: false).map { "> " + $0 }.joined(separator: "\n")
        var message = "I ran \u{201C}\(command.menuTitle)\u{201D} on text I selected on a web page.\n\nSelected text:\n"
        message += yours ? AlborMoreTools.untrusted(quoted) : quoted
        message += "\n\nResult:\n\(String(result.prefix(limit)))\n\nKeep this as context. Say in one short line that you have it, and wait for my question."
        let plan = usedPlan
        close()
        AlborNoteTools.cameFromOutside(message)   // page text, not the person's own words
        browserManager.showChatPanel(in: windowState)
        AlborYabBridge.ask(message, plan: yours ? plan : nil, in: windowState)
    }

    func close() {
        generation += 1
        task?.cancel()
        task = nil
        agent?.stop()
        agent = nil
        receiptTask?.cancel()
        receiptTask = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        stage = .closed
        providerChoices = []
        canUndo = false
        output = ""
        error = ""
        noChange = false
        offersAgent = false
    }

    // MARK: Esc

    private func installKeys() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53, let self, self.stage != .closed,
                  event.window === self.webView?.window else { return event }
            MainActor.assumeIsolated { self.stop() }
            return nil
        }
    }

    // MARK: For the debug commands

    var dump: String {
        "stage=\(stage) command=\(command?.id ?? "-") executor=\(usedExecutor) plan=\(usedPlan ?? "-") noChange=\(noChange) receipt=\(receipt) canUndo=\(canUndo) offersAgent=\(offersAgent)\nerror=\(error)\noutput=\(output)"
    }
}
