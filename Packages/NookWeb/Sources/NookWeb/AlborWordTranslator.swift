// Licensed under GPL-3.0. See LICENSE.
//
//  AlborWordTranslator.swift
//  NookWeb
//
//  A button's few words in English, only with languages already on this Mac: Albor's own models and the system's
//  translator (owner, 23 Dec 2026). It never downloads a language, and the words never leave the Mac.
//

import Foundation
import Translation

@MainActor
public enum AlborWordTranslator {
    private static var kept: [String: [String]] = [:]

    /// What each downloaded translator makes of `words`; empty when none has the language, or none answers in time.
    public static func english(_ words: String, from code: String) async -> [String] {
        let source = Locale.Language(identifier: code), english = Locale.Language(identifier: "en")
        guard !words.isEmpty, words.count <= 120, source.languageCode != nil, source.languageCode != english.languageCode else { return [] }
        let key = code + "|" + words
        if let known = kept[key] { return known }
        async let own = soon { await albor(words, from: source, to: english) }
        async let system = soon { await apple(words, from: source, to: english) }
        let found = [await own, await system].compactMap { $0 }.filter { !$0.isEmpty }
        if !found.isEmpty {
            if kept.count > 500 { kept = [:] }
            kept[key] = found
        }
        return found
    }

    private static func albor(_ words: String, from source: Locale.Language, to target: Locale.Language) async -> String? {
        let models = AlborTranslateModels.shared
        guard let plan = await models.plan(from: source, to: target), await models.isDownloaded(plan) else { return nil }
        do {
            try await AlborTranslateEngine.shared.load(plan)
            return try await AlborTranslateEngine.shared.translate(plan, items: [["id": "w", "text": words, "html": false]]).first?.last
        } catch { return nil }
    }

    private static func apple(_ words: String, from source: Locale.Language, to target: Locale.Language) async -> String? {
        guard #available(macOS 26, iOS 26, *), await LanguageAvailability().status(from: source, to: target) == .installed else { return nil }
        return try? await TranslationSession(installedSource: source, target: target).translate(words).targetText
    }

    /// The answer, or nil after six seconds (the first use of a language takes about three).
    private static func soon(_ work: @escaping @MainActor () async -> String?) async -> String? {
        await withCheckedContinuation { (done: CheckedContinuation<String?, Never>) in
            var open = true
            func finish(_ value: String?) { if open { open = false; done.resume(returning: value) } }
            Task { @MainActor in finish(await work()) }
            Task { @MainActor in try? await Task.sleep(for: .seconds(6)); finish(nil) }
        }
    }
}
