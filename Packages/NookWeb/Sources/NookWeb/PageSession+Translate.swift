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

extension PageSession {
    static let translateWorld = WKContentWorld.world(name: "NookTranslate")
    static let translateHandlerName = "nookTranslate"

    /// Hosts that got "Not Now" this session.
    private static var declinedTranslationHosts: Set<String> = []
    private static let minimumTextForOffer = 200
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

    /// The one entry point for menus and the palette: translate, or show the original.
    public func toggleTranslation() {
        if isTranslated { showOriginal() } else { Task { await translatePage() } }
    }

    public func showOriginal() {
        resetTranslation()
        Task { _ = await callTranslateScript("restore()") }
    }

    #if DEBUG
    /// DEBUG: holds the download card at a progress (nil clears it), to look at it.
    public func debugShowDownloadCard(_ fraction: Double?) {
        translationDownloadLanguage = fraction == nil ? nil : (translationSource ?? Locale.Language(identifier: "fr"))
        translationDownload = fraction
    }
    #endif

    public func declineTranslationOffer() {
        if let host = url.host?.lowercased() { Self.declinedTranslationHosts.insert(host) }
        translationOffer = nil
    }

    /// Ends any translation in flight. The page's text stays as it is.
    func resetTranslation() {
        translationGeneration &+= 1
        translationFeed?.finish()
        translationFeed = nil
        installedTranslation?.cancel()
        installedTranslation = nil
        translationRequest = nil
        translationOffer = nil
        translationSource = nil
        translationDownload = nil
        translationDownloadLanguage = nil
        isTranslated = false
    }

    // MARK: - Offer

    /// After a main-frame load: reads a 2 KB sample of what the page shows and notes when it is in
    /// another language the system can translate. That shows the toolbar's translate button; the
    /// offer toast shows too, unless the person let this site's offer pass.
    func offerTranslationIfNeeded() {
        foreignLanguage = nil
        guard canTranslate, !isTranslated else { return }
        let host = url.host?.lowercased()
        let generation = translationGeneration
        Task {
            var detected = await detectSourceLanguage(minimumLength: Self.minimumTextForOffer)
            if detected == nil {
                // One page in fifteen shows its text only after the load finishes: look once more.
                try? await Task.sleep(for: .seconds(2))
                guard generation == translationGeneration else { return }
                detected = await detectSourceLanguage(minimumLength: Self.minimumTextForOffer)
            }
            guard let source = detected, generation == translationGeneration,
                  PageLanguage.needsTranslation(source, into: PageLanguage.reader)
            else { return }
            let status = await LanguageAvailability().status(from: source, to: PageLanguage.reader)
            // Albor's own models cover languages the system's translator does not.
            var covered = status != .unsupported
            if !covered {
                covered = await AlborTranslateModels.shared.plan(from: source, to: PageLanguage.reader) != nil
            }
            guard covered, generation == translationGeneration, !isTranslated else { return }
            Self.log.notice("Foreign language: \(source.minimalIdentifier, privacy: .public)")
            translationSource = source
            foreignLanguage = source
            if let host, !Self.declinedTranslationHosts.contains(host) { translationOffer = source }
        }
    }

    // MARK: - Translate

    private func translatePage() async {
        guard canTranslate, !isTranslated else { return }
        let generation = translationGeneration
        let target = PageLanguage.reader
        var source = translationSource
        if source == nil { source = await detectSourceLanguage(minimumLength: 1) }
        guard let source, generation == translationGeneration,
              PageLanguage.needsTranslation(source, into: target)
        else { return }
        let found = await AlborTranslateModels.shared.plan(from: source, to: target)
        AlborTranslateTrace.note("plan \(source.minimalIdentifier)->\(target.minimalIdentifier): \(found?.id ?? "none")")
        if let plan = found {
            guard generation == translationGeneration, !isTranslated else { return }
            translationOffer = nil
            isTranslated = true
            installedTranslation = Task { await runAlborTranslation(plan, source: source, target: target, generation: generation) }
            return
        }
        await translateWithSystem(source: source, target: target, generation: generation)
    }

    /// The system's Translation framework: for the languages Albor's models don't cover.
    private func translateWithSystem(source: Locale.Language, target: Locale.Language, generation: Int) async {
        let status = await LanguageAvailability().status(from: source, to: target)
        guard generation == translationGeneration, !isTranslated else { return }
        translationOffer = nil
        switch status {
        case .installed, .supported:
            isTranslated = true
            if status == .installed, #available(macOS 26, iOS 26, *) {
                let session = TranslationSession(installedSource: source, target: target)
                installedTranslation = Task { await runTranslation(with: session) }
            } else {
                // The host view's .translationTask hands back a session that can show the download
                // sheet; Sequoia has no other way to make one.
                translationRequest = TranslationSession.Configuration(source: source, target: target)
            }
        default:
            return
        }
    }

    /// Albor's engine: fetch the models if needed, load them, then translate the page.
    private func runAlborTranslation(_ plan: AlborTranslatePlan, source: Locale.Language, target: Locale.Language, generation: Int) async {
        do {
            if !(await AlborTranslateModels.shared.isDownloaded(plan)) {
                translationDownloadLanguage = source
                translationDownload = 0
                try await AlborTranslateModels.shared.download(plan) { [weak self] fraction in
                    Task { @MainActor in
                        guard let self, self.translationGeneration == generation else { return }
                        self.translationDownload = fraction
                    }
                }
                guard generation == translationGeneration else { return }
                translationDownload = nil
                translationDownloadLanguage = nil
            }
            try await AlborTranslateEngine.shared.load(plan)
        } catch {
            translationDownload = nil
            translationDownloadLanguage = nil
            guard generation == translationGeneration, !Task.isCancelled else { return }
            Self.log.error("Albor translation unavailable, using the system's: \(error.localizedDescription, privacy: .public)")
            AlborTranslateTrace.note("albor failed: \(error.localizedDescription)")
            isTranslated = false
            installedTranslation = nil
            await translateWithSystem(source: source, target: target, generation: generation)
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
                    _ = await callTranslateScript("apply(pairs)", arguments: ["pairs": pairs])
                    failures = 0
                    sent += items.count
                } catch {
                    // Cancelled download sheet, missing model, or the task ended.
                    guard generation == translationGeneration, !Task.isCancelled else { return }
                    Self.log.error("Translation failed: \(error.localizedDescription, privacy: .public)")
                    _ = await callTranslateScript("skip(ids)", arguments: ["ids": items.compactMap { $0["id"] as? String }])
                    failures += 1
                    if failures >= 3 {
                        showOriginal()
                        return
                    }
                }
            }
            guard generation == translationGeneration else { return }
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
