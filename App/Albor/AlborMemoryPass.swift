// Licensed under GPL-3.0. See LICENSE.
//
//  AlborMemoryPass.swift
//  Albor
//
//  The daily quiet pass over memory: at most once in 24 hours, and only after five or more new memory
//  entries since the last, it runs the plan last used (Claude or ChatGPT; Gemini has no Albor tools) in the
//  `Your AI` folder with only the three memory tools, to file the day's log into pages and the two notes.
//  Never a chat, never while a private window is open. Adapted from Yab (Apache-2.0): Agents.swift
//  `dreamIfDue`. See THIRD_PARTY_NOTICES.md.
//

import AppKit
import Foundation

@MainActor
final class AlborMemoryPass: AlborRunnerSink {
    static let shared = AlborMemoryPass()

    private var runner: AlborRunner?
    private var key: UUID?
    private var timeout: Task<Void, Never>?
    private var watching = false

    /// A pass this long is cut off.
    private static let longest: Duration = .seconds(600)

    /// Called at launch: looks again about two minutes later, and stops a running pass when the app quits.
    func scheduleAtLaunch() {
        if !watching {
            watching = true
            NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { AlborMemoryPass.shared.cancel() }
            }
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(120))
            await self.runIfDue()
        }
    }

    /// Starts the pass when one is due (a launch, or a chat that finished).
    func runIfDue() async {
        let defaults = UserDefaults.standard
        guard runner == nil, AlborMemory.enabled, !AlborToolServer.shared.hasPrivateWindow else { return }
        let last = defaults.object(forKey: AlborMemory.passKey) as? Date ?? .distantPast
        guard defaults.integer(forKey: AlborMemory.entriesKey) >= 5,
              Date().timeIntervalSince(last) >= 24 * 3600,
              !AlborMemory.recentDays(14).isEmpty else { return }
        // The plan last used, on Claude or ChatGPT only.
        guard let id = defaults.string(forKey: AlborMemory.lastPlanKey),
              id == AlborPlan.claude.id || id == AlborPlan.chatgpt.id, let plan = AlborPlan.of(id) else { return }
        if case .unknown = AlborYourAI.shared.state(plan) { await AlborYourAI.shared.look(plan) }
        guard runner == nil, case .ready = AlborYourAI.shared.state(plan) else { return }

        defaults.set(Date(), forKey: AlborMemory.passKey)
        defaults.set(0, forKey: AlborMemory.entriesKey)
        let made: AlborRunner
        if id == AlborPlan.chatgpt.id { let codex = AlborCodexRunner(); codex.quiet = true; made = codex }
        else { let claude = AlborClaudeRunner(); claude.quiet = true; made = claude }
        made.sink = self
        let quietKey = UUID()
        key = quietKey
        runner = made
        AlborToolServer.shared.quietKeys.insert(quietKey)
        timeout = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.longest)
            if !Task.isCancelled { self?.cancel() }
        }
        await made.send(AlborMemory.dreamPrompt(), window: quietKey, carryOver: nil)
    }

    /// Ends the pass and its process.
    func cancel() {
        timeout?.cancel()
        timeout = nil
        runner?.sink = nil
        runner?.stop()
        runner?.reset()
        runner = nil
        if let key { AlborToolServer.shared.quietKeys.remove(key) }
        key = nil
    }

    // MARK: AlborRunnerSink: the pass is never shown

    func grow(_ id: String, by words: String) {}
    func put(_ id: String, _ kind: AlborChatEntry.Kind, _ text: String) {}
    func finished() { cancel() }
    func failed(_ words: String) { cancel() }
    func ranOut(until: Date?) { cancel() }
    func resumeFailed() { cancel() }
}
