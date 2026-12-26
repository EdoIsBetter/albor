// Licensed under GPL-3.0. See LICENSE.
//
//  PageSession+Translate.swift
//  Nook
//
//  Whole-page translation. Albor's own engine (Mozilla's Bergamot, see AlborTranslateEngine)
//  handles the languages Mozilla publishes models for; the system's Translation framework takes
//  the rest. The script and its handler live in the NookTranslate world, so a page can neither
//  read nor feed them.
//

import Foundation
import Translation
import WebKit

/// Where a page's translation is.
public enum AlborTranslationPhase: Equatable, Sendable {
    /// The page is as it came.
    case idle
    /// Finding out how, or waking the engine.
    case preparing
    /// Fetching a language for the first time, 0...1.
    case downloading(Double)
    /// Writing the translation in, 0...1 of the text found so far.
    case translating(Double)
    case done
    case failed(AlborTranslationFailure)

    public var isWorking: Bool {
        switch self {
        case .preparing, .downloading, .translating: true
        case .idle, .done, .failed: false
        }
    }
}

public enum AlborTranslationFailure: Equatable, Sendable {
    /// The page has no text whose language can be told.
    case unknownLanguage
    /// It is already in the language asked for.
    case sameLanguage
    /// Neither Albor nor the Mac translates this pair.
    case unsupported
    /// The download or the engine gave up.
    case broken
}

extension PageSession {
    static let translateWorld = WKContentWorld.world(name: "NookTranslate")
    static let translateHandlerName = "nookTranslate"

    /// Sites whose button has already spelled out "Translate" since Albor opened.
    private static var offeredSites: Set<String> = []
    private static let minimumTextForOffer = 200
    /// Enough where the site is already being translated.
    private static let minimumTextToStay = 20
    private static let systemBatchSize = 40
    private static let alborBatchSize = 6

    private static let translateScript: String = {
        guard let url = Bundle.module.url(forResource: "page-translate", withExtension: "js", subdirectory: "Resources"),
              let source = try? String(contentsOf: url, encoding: .utf8)
        else { return "" }
        return source
    }()

    /// An ordinary web page that is not a PDF.
    public var canTranslate: Bool {
        guard !isDisplayingPDF, let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// What the page is translated into, or would be.
    public var translationTarget: Locale.Language {
        if let translationPick { return translationPick }
        return translationSource.flatMap { AlborTranslateRules.shared.alwaysTarget(for: $0) } ?? PageLanguage.reader
    }

    /// The one entry point for menus and the palette: translate, or show the original.
    public func toggleTranslation() {
        if isTranslated { showOriginal() } else { translate() }
    }

    /// Translates the page because the person asked, and keeps the site translated in this tab.
    public func translate() {
        guard canTranslate, !isTranslated, !translationPhase.isWorking else { return }
        begin(silently: false)
    }

    /// The card's language menu: the page again, from its own words. The page's own language is
    /// always detected, never asked for (owner, 25 Dec 2026).
    public func translate(into target: Locale.Language) {
        guard canTranslate else { return }
        let restores = isTranslated
        resetTranslation()
        translationPick = target
        translationPhase = .preparing
        let generation = translationGeneration
        Task {
            if restores { _ = await callTranslateScript("restore()") }
            guard generation == translationGeneration else { return }
            begin(silently: false)
        }
    }

    public func showOriginal() {
        translationStay = nil
        putBack()
    }

    private func putBack() {
        resetTranslation()
        Task { _ = await callTranslateScript("restore()") }
    }

    /// The button has said "Translate" for long enough: only its icon stays.
    public func settleTranslationOffer() { translationOffer = nil }

    #if DEBUG
    /// DEBUG: holds a phase, to look at the card.
    public func debugHoldTranslation(_ phase: AlborTranslationPhase) {
        if translationSource == nil { translationSource = Locale.Language(identifier: "fr") }
        foreignLanguage = translationSource
        translationPhase = phase
    }
    #endif

    /// After "never" in the card: the page goes back, and the button with it.
    public func stopOfferingTranslation() {
        if isTranslated || translationPhase.isWorking { showOriginal() } else { translationStay = nil }
        translationOffer = nil
        translationPhase = .idle
        foreignLanguage = nil
    }

    /// Ends any translation in flight. The page's text stays as it is, and so do its languages.
    func resetTranslation() {
        translationGeneration &+= 1
        translationFeed?.finish()
        translationFeed = nil
        installedTranslation?.cancel()
        installedTranslation = nil
        translationRequest = nil
        translationOffer = nil
        translationPhase = .idle
        isTranslated = false
    }

    /// A new page is in the tab. The site it stays translated on is kept.
    func forgetPageTranslation() {
        resetTranslation()
        translationSource = nil
        translationPick = nil
        translationIsSilent = false
        foreignLanguage = nil
    }

    // MARK: - Offer

    /// The target when this tab keeps the page's site translated.
    private var stayTarget: Locale.Language? {
        guard let stay = translationStay, AlborTranslateRules.sameSite(stay.site, AlborTranslateRules.site(url)) else { return nil }
        return stay.target
    }

    /// At commit, for a page that will be translated without asking: starts as soon as there is
    /// text, since a slow page can take many seconds to finish loading.
    func translateEarlyIfExpected() {
        guard canTranslate, stayTarget != nil || !AlborTranslateRules.shared.always.isEmpty else { return }
        let generation = translationGeneration
        Task {
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(500))
                guard generation == translationGeneration, !isTranslated, !translationPhase.isWorking, foreignLanguage == nil else { return }
                if await noticeLanguage(minimumLength: Self.minimumTextForOffer, generation: generation, onlyToTranslate: true) { return }
            }
        }
    }

    /// After a main-frame load: reads a 2 KB sample of what the page shows and notes when it is in
    /// another language that can be translated. That shows the address field's translate button, or
    /// translates at once where the person asked for that.
    func offerTranslationIfNeeded() {
        guard canTranslate, !isTranslated, !translationPhase.isWorking else { return }
        let generation = translationGeneration
        let minimum = stayTarget == nil ? Self.minimumTextForOffer : Self.minimumTextToStay
        Task {
            if await noticeLanguage(minimumLength: minimum, generation: generation) { return }
            // One page in fifteen shows its text only after the load finishes: look once more.
            try? await Task.sleep(for: .seconds(2))
            _ = await noticeLanguage(minimumLength: minimum, generation: generation)
        }
    }

    /// True once the page's language is known, whatever came of it.
    private func noticeLanguage(minimumLength: Int, generation: Int, onlyToTranslate: Bool = false) async -> Bool {
        guard generation == translationGeneration else { return true }
        guard let source = await detectSourceLanguage(minimumLength: minimumLength) else { return false }
        guard generation == translationGeneration, !isTranslated, !translationPhase.isWorking else { return true }
        let rules = AlborTranslateRules.shared
        // Asked for on this page's site, in this tab: that is newer than any rule.
        let stay = stayTarget
        guard stay != nil || !(rules.isNever(source) || rules.isNever(site: url)) else { return true }
        let always = rules.alwaysTarget(for: source)
        if onlyToTranslate, stay == nil, always == nil { return true }
        let target = stay ?? always ?? PageLanguage.reader
        guard PageLanguage.needsTranslation(source, into: target) else { return true }
        // Albor's own models cover languages the system's translator does not.
        var covered = await LanguageAvailability().status(from: source, to: target) != .unsupported
        if !covered { covered = await AlborTranslateModels.shared.plan(from: source, to: target) != nil }
        guard covered, generation == translationGeneration, !isTranslated, !translationPhase.isWorking else { return true }
        Self.log.notice("Foreign language: \(source.minimalIdentifier, privacy: .public)")
        translationSource = source
        foreignLanguage = source
        if stay != nil || always != nil {
            translationPick = target
            begin(silently: true)
        } else if Self.offeredSites.insert(AlborTranslateRules.site(url)).inserted {
            translationOffer = source
        }
        return true
    }

    // MARK: - Languages

    /// What the card's menu lists: the codes of the languages this one can be translated into, by name.
    public static func translationTargets(from source: Locale.Language) async -> [String] {
        var codes = await AlborTranslateModels.shared.targets(from: source)
        let system = LanguageAvailability()
        for language in await system.supportedLanguages where !codes.contains(AlborTranslateRules.code(language)) {
            if await system.status(from: source, to: language) != .unsupported { codes.insert(AlborTranslateRules.code(language)) }
        }
        codes.remove(AlborTranslateRules.code(source))
        return codes.sorted { AlborTranslateRules.name(code: $0).localizedStandardCompare(AlborTranslateRules.name(code: $1)) == .orderedAscending }
    }

    /// The Mac's own languages, which come first in that menu.
    public static var readerLanguages: [String] {
        var seen = Set<String>()
        return Locale.preferredLanguages.map { AlborTranslateRules.code(Locale.Language(identifier: $0)) }.filter { seen.insert($0).inserted }
    }

    // MARK: - Translate

    private func begin(silently: Bool) {
        translationOffer = nil
        translationIsSilent = silently
        translationPhase = .preparing
        Task { await translatePage() }
    }

    /// The page is left in its own words, and the card says why.
    private func fail(_ failure: AlborTranslationFailure) {
        putBack()
        translationPhase = .failed(failure)
    }

    private func translatePage() async {
        let generation = translationGeneration
        var source = translationSource
        if source == nil { source = await detectSourceLanguage(minimumLength: 1) }
        guard generation == translationGeneration, !isTranslated else { return }
        guard let source else { return fail(.unknownLanguage) }
        translationSource = source
        let target = translationTarget
        guard PageLanguage.needsTranslation(source, into: target) else { return fail(.sameLanguage) }
        foreignLanguage = source
        let found = await AlborTranslateModels.shared.plan(from: source, to: target)
        guard generation == translationGeneration, !isTranslated else { return }
        AlborTranslateTrace.note("plan \(source.minimalIdentifier)->\(target.minimalIdentifier): \(found?.id ?? "none")")
        if !translationIsSilent { translationStay = (AlborTranslateRules.site(url), target) }
        if let plan = found {
            isTranslated = true
            installedTranslation = Task { await runAlborTranslation(plan, source: source, target: target, generation: generation) }
            return
        }
        await translateWithSystem(source: source, target: target, generation: generation, otherwise: .unsupported)
    }

    /// The system's Translation framework: for the languages Albor's models don't cover.
    private func translateWithSystem(source: Locale.Language, target: Locale.Language, generation: Int,
                                     otherwise failure: AlborTranslationFailure) async {
        let status = await LanguageAvailability().status(from: source, to: target)
        guard generation == translationGeneration, !isTranslated else { return }
        switch status {
        case .installed, .supported:
            isTranslated = true
            translationPhase = .preparing
            if status == .installed, #available(macOS 26, iOS 26, *) {
                let session = TranslationSession(installedSource: source, target: target)
                installedTranslation = Task { await runTranslation(with: session) }
            } else {
                // The host view's .translationTask hands back a session that can show the download
                // sheet; Sequoia has no other way to make one.
                translationRequest = TranslationSession.Configuration(source: source, target: target)
            }
        default:
            fail(failure)
        }
    }

    /// Albor's engine: fetch the models if needed, load them, then translate the page.
    private func runAlborTranslation(_ plan: AlborTranslatePlan, source: Locale.Language, target: Locale.Language, generation: Int) async {
        do {
            if !(await AlborTranslateModels.shared.isDownloaded(plan)) {
                guard generation == translationGeneration else { return }
                translationPhase = .downloading(0)
                try await AlborTranslateModels.shared.download(plan) { [weak self] fraction in
                    Task { @MainActor in
                        guard let self, self.translationGeneration == generation, case .downloading(let shown) = self.translationPhase,
                              fraction > shown else { return }
                        self.translationPhase = .downloading(fraction)
                    }
                }
                guard generation == translationGeneration else { return }
                translationPhase = .preparing
            }
            try await AlborTranslateEngine.shared.load(plan)
        } catch {
            guard generation == translationGeneration, !Task.isCancelled else { return }
            Self.log.error("Albor translation unavailable, using the system's: \(error.localizedDescription, privacy: .public)")
            AlborTranslateTrace.note("albor failed: \(error.localizedDescription)")
            isTranslated = false
            installedTranslation = nil
            await translateWithSystem(source: source, target: target, generation: generation, otherwise: .broken)
            return
        }
        guard generation == translationGeneration else { return }
        AlborTranslateTrace.note("engine loaded, translating")
        await runTranslationLoop(asHTML: true, batchSize: Self.alborBatchSize) { items in
            let requests: [[String: Any]] = items.compactMap { item in
                guard let id = item["id"] as? String, let text = item["text"] as? String else { return nil }
                return ["id": id, "text": text, "html": (item["kind"] as? String) == "html"]
            }
            return try await AlborTranslateEngine.shared.translate(plan, items: requests)
        }
    }

    /// Translates the page's text with the system's session, then whatever the page adds, until
    /// the translation is reset or the caller's task ends. Safe to call again for the same page:
    /// only untranslated text is sent.
    public func runTranslation(with translator: TranslationSession) async {
        guard isTranslated else { return }
        await runTranslationLoop(asHTML: false, batchSize: Self.systemBatchSize) { items in
            let requests = items.compactMap { item -> TranslationSession.Request? in
                guard let id = item["id"] as? String, let text = item["text"] as? String else { return nil }
                return TranslationSession.Request(sourceText: text, clientIdentifier: id)
            }
            let responses = try await translator.translations(from: requests)
            return responses.compactMap { response in
                response.clientIdentifier.map { [$0, response.targetText] }
            }
        }
    }

    /// The loop both engines share. The page script wakes it when it has text; each round takes the
    /// items nearest the viewport, translates them and writes them back, until none are left.
    /// A batch that fails is left as it is; three failures in a row put the page back.
    private func runTranslationLoop(asHTML: Bool, batchSize: Int,
                                    translate: ([[String: Any]]) async throws -> [[String]]) async {
        let generation = translationGeneration
        guard isTranslated else { return }
        let (stream, feed) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        translationFeed?.finish()
        translationFeed = feed
        _ = await callTranslateScript("start(asHTML)", arguments: ["asHTML": asHTML])
        feed.yield(())

        var failures = 0
        var sent = 0
        let began = ContinuousClock.now
        for await _ in stream {
            while generation == translationGeneration {
                guard let items = await callTranslateScript("take(limit)", arguments: ["limit": batchSize]) as? [[String: Any]],
                      !items.isEmpty
                else { break }
                do {
                    let pairs = try await translate(items)
                    guard generation == translationGeneration else { return }
                    let left = await callTranslateScript("apply(pairs)", arguments: ["pairs": pairs]) as? Int ?? 0
                    guard generation == translationGeneration else { return }
                    failures = 0
                    sent += items.count
                    // Text the page adds later is translated quietly.
                    if translationPhase != .done { translationPhase = .translating(Double(sent) / Double(sent + left)) }
                } catch {
                    // Cancelled download sheet, missing model, or the task ended.
                    guard generation == translationGeneration, !Task.isCancelled else { return }
                    Self.log.error("Translation failed: \(error.localizedDescription, privacy: .public)")
                    _ = await callTranslateScript("skip(ids)", arguments: ["ids": items.compactMap { $0["id"] as? String }])
                    failures += 1
                    if failures >= 3 {
                        fail(.broken)
                        return
                    }
                }
            }
            guard generation == translationGeneration else { return }
            translationPhase = .done
            AlborTranslateTrace.note("idle after \(sent) items, \(ContinuousClock.now - began)")
        }
    }

    // MARK: - Script

    private func detectSourceLanguage(minimumLength: Int) async -> Locale.Language? {
        guard let sample = await callTranslateScript("sample()") as? [String: Any],
              let text = sample["text"] as? String, text.count >= minimumLength
        else { return nil }
        let declared = sample["lang"] as? String
        // About 15 ms for a full sample, so not on the main actor.
        return await Task.detached(priority: .utility) { PageLanguage.detect(sample: text, declared: declared) }.value
    }

    /// Installs the script in the main frame's NookTranslate world if needed, then runs `call`.
    private func callTranslateScript(_ call: String, arguments: [String: Any] = [:]) async -> Any? {
        guard let webView = primaryWebView, !Self.translateScript.isEmpty else { return nil }
        let body = Self.translateScript + "\nreturn window.__nookTranslate.\(call);"
        do {
            return try await webView.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: Self.translateWorld)
        } catch {
            Self.log.error("Translate script failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
