// Licensed under GPL-3.0. See LICENSE.
//
//  AlborClickApproval.swift
//  Albor
//
//  Whether Your AI may press a button on a page: a rule the person kept for the site, the payment limit, or their
//  answer on the card. Everything it decides on comes from the page (AlborClickTarget), never from the AI.
//

import Foundation
import NaturalLanguage
import NookWeb

/// The answer about one click.
struct AlborClickAnswer {
    /// What the AI is told when it may not; nil when it may.
    var refusal: String?
    /// Counted as paid; taken back if the click never happens.
    var paid = 0.0
}

@MainActor
extension AlborClickTarget {
    var name: String { AlborClaudeChat.oncePerName(label) }

    var pays: Bool {
        if AlborSiteRules.pays(name) || AlborSiteRules.pays(text) { return true }
        return cardForm && CommitGuard.commits(name) && !AlborSiteRules.deletes(name)
    }

    /// The page's languages: what it says, and what its text looks like (templates often say "en" whatever they hold).
    private var languages: (said: String, seen: String?) {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        let best = recognizer.languageHypotheses(withMaximum: 1).first
        return (language, sample.count >= 40 && (best?.value ?? 0) >= 0.6 ? best?.key.rawValue : nil)
    }

    /// What Albor makes of a name its words don't settle.
    enum Reading: Equatable {
        case harmless
        /// Albor can't tell: a language it has no words or download for, or a form sent with a word it doesn't know.
        case unclear
        /// A translator on this Mac says it sends, pays or deletes: its English.
        case means(String)
    }

    func reading() async -> Reading {
        // A plain link only opens a page, and a time or a number needs no language.
        guard !link, name.contains(where: \.isLetter) else { return .harmless }
        let (said, seen) = languages
        // The recogniser takes a language it doesn't know for one it does (Swahili for Indonesian, and is certain of
        // it), so a page that names one Albor can't read is believed.
        let page = !said.isEmpty && !AlborButtonWords.reads(said) ? said : seen ?? said
        let foreignLetters = AlborButtonWords.hasUnreadLetters(name)
        if AlborButtonWords.isEnglish(page), !foreignLetters { return .harmless }
        if !page.isEmpty, !AlborButtonWords.isEnglish(page) {
            let english = await AlborWordTranslator.english(name, from: page)
            if let risky = english.first(where: AlborButtonWords.soundsRisky) { return .means(risky) }
            // A word given back unchanged was only understood if the page agrees on the language ("Menu").
            let agreed = AlborButtonWords.sameLanguage(said, page)
            let understood = english.contains { agreed || AlborButtonWords.plain($0) != AlborButtonWords.plain(name) }
            if understood { return .harmless }
            if !english.isEmpty { return .unclear }
        }
        if foreignLetters || (!page.isEmpty && !AlborButtonWords.reads(page)) { return .unclear }
        // Nothing says which language it is, though there was enough text to tell.
        if page.isEmpty { return sample.count >= 200 ? .unclear : .harmless }
        return sendsForm ? .unclear : .harmless
    }

    /// What the AI is told when the person said never here; nil when they didn't.
    var never: String? {
        guard AlborSiteRules.shared.verdict(site: site, button: name) == .never else { return nil }
        return "The person never allows “\(name)” on \(site). Don't press it or get around it; say so in your answer."
    }
}

extension AlborClaudeChat {
    func mayClick(_ target: AlborClickTarget) async -> AlborClickAnswer {
        let rules = AlborSiteRules.shared
        let name = target.name
        let shown = name.isEmpty ? "an unnamed button" : "“\(name.prefix(80))”"
        let place = target.site.isEmpty ? "" : " on \(target.site)"
        if let never = target.never {
            say("Not allowed\(place): Click \(shown). You chose never.")
            return AlborClickAnswer(refusal: never)
        }
        let known = target.pays || AlborRisk.isRisky(target.label) || AlborSiteRules.deletes(name) || AlborButtonWords.commits(name)
        // The limit only lets through what Albor's own words say is a payment, never a translation.
        if target.pays, rules.mayPay(target.amount) {
            let paid = rules.spend(target.amount)
            say("Within your payment limit: \(AlborSiteRules.written(paid))\(place)")
            return AlborClickAnswer(paid: paid)
        }
        let reading = known ? AlborClickTarget.Reading.harmless : await target.reading()
        guard known || reading != .harmless else { return AlborClickAnswer() }
        var english = ""
        if case .means(let words) = reading { english = words }
        let pays = target.pays || AlborSiteRules.pays(english)
        // One it can't read might pay: with a price beside it, it is never "always".
        let canAlways = !pays && !target.cardForm && (known || target.amount.isEmpty)
            && [name, target.text, english].allSatisfy(AlborSiteRules.mayBeAlways)
        if canAlways, rules.verdict(site: target.site, button: name) == .always { return AlborClickAnswer() }

        var lines: [String] = []
        if name.count > 80 { lines.append("Button: \u{201C}\(name)\u{201D}") }   // cut in the question, whole here
        if !english.isEmpty { lines.append("In English: “\(english.prefix(80))”") }
        if reading == .unclear { lines.append("Albor can't tell what this button does") }
        if pays { lines.append(target.amount.isEmpty ? "The page doesn't show a clear total" : "Total \(target.amount)") }
        let choice = AlborSiteRules.canKeep(site: target.site, button: name)
            ? Approval.Choice(site: target.site, button: name, canAlways: canAlways) : nil
        guard await askApproval(action: "Click \(shown)", site: target.site.isEmpty ? "this page" : target.site, lines: lines, choice: choice) else {
            return AlborClickAnswer(refusal: target.never ?? "The person didn't allow this. Don't try it another way; ask them what to do.")
        }
        return AlborClickAnswer(paid: pays ? rules.spend(target.amount) : 0)
    }
}
