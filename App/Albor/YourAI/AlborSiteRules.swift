// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSiteRules.swift
//  Albor
//
//  What the person told the AI once, so it doesn't ask again: one button on one site, always or never, and how
//  much it may pay without asking. After Yab's AgentRules (Apache-2.0), with Albor's own limits (owner, 23 Dec 2026):
//  paying and deleting are never "always", and amounts are in the Mac's own currency.
//  Foundation only, so it can be compiled and checked on its own.
//

import Foundation
import Observation

/// What a click is about to press, read from the page itself, never from the AI's words.
struct AlborClickTarget {
    /// Everything the control is called (label, text, title).
    var label = ""
    /// The words written on it.
    var text = ""
    var site = ""
    /// The total as the page writes it ("€42,10"); empty when it isn't clear.
    var amount = ""
    /// It submits a form that holds a card number.
    var cardForm = false
    /// It submits a form that sends something, not a search.
    var sendsForm = false
    /// An ordinary link: it only opens a page.
    var link = false
    /// The language the page says it is in, and some of its text to check that against.
    var language = ""
    var sample = ""
}

@MainActor
@Observable
final class AlborSiteRules {
    static let shared = AlborSiteRules()

    enum Verdict: String, Codable { case always, never }

    struct Rule: Codable, Identifiable, Equatable {
        let site: String
        /// The button, in the page's own words: "Send".
        let button: String
        var verdict: Verdict
        var id: String { site + "|" + button.lowercased() }
    }

    nonisolated static let payLimitKey = "albor.ai.payLimit"
    private static let rulesKey = "albor.ai.siteRules"
    private static let paidKey = "albor.ai.paid"
    /// What a person can pick, per payment; 0 is off.
    nonisolated static let limits = [0, 20, 50, 100]

    private(set) var rules: [Rule] = []
    /// Paid this month, with or without asking, in the Mac's currency.
    private(set) var paidThisMonth = 0.0
    @ObservationIgnored private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        if let data = store.data(forKey: Self.rulesKey), let kept = try? JSONDecoder().decode([Rule].self, from: data) { rules = kept }
        refreshMonth()
    }

    // MARK: - Rules

    /// "mail.example.com": the page's host, without www.
    nonisolated static func site(_ url: URL?) -> String {
        let host = url?.host()?.lowercased() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Whether a rule can be kept for this button at all: it needs a site and a name a person can recognise later.
    nonisolated static func canKeep(site: String, button: String) -> Bool {
        !site.isEmpty && !button.isEmpty && button.count <= 60
    }

    func verdict(site: String, button: String) -> Verdict? {
        guard let found = rules.first(where: { $0.site == site && $0.button.lowercased() == button.lowercased() })?.verdict else { return nil }
        // Kept safe here too, whatever is stored.
        return found == .always && !Self.mayBeAlways(button) ? nil : found
    }

    func set(site: String, button: String, _ verdict: Verdict) {
        guard Self.canKeep(site: site, button: button), verdict == .never || Self.mayBeAlways(button) else { return }
        let rule = Rule(site: site, button: button, verdict: verdict)
        if let at = rules.firstIndex(where: { $0.id == rule.id }) { rules[at] = rule } else { rules.append(rule) }
        keep()
    }

    func remove(_ rule: Rule) {
        rules.removeAll { $0.id == rule.id }
        keep()
    }

    private func keep() {
        if let data = try? JSONEncoder().encode(rules) { store.set(data, forKey: Self.rulesKey) }
    }

    // MARK: - What a button does, by its words

    /// "Always on this site" is never offered for these: they spend money or lose things.
    nonisolated static func mayBeAlways(_ button: String) -> Bool { !aboutMoney(button) && !deletes(button) }

    /// Pressing it pays, in English or any language AlborButtonWords has.
    nonisolated static func pays(_ button: String) -> Bool {
        // "Purchase orders" is a table's name, not a press that buys.
        let purchase = #"purchase(?! (?:orders?|requisitions?|requests?|histor(?:y|ies)|invoices?|records?)(?![\p{L}\p{N}]))"#
        let english = "pay|buy|place (your )?order|order now|" + purchase
            + "|complete (purchase|order|payment)|confirm (and pay|payment|purchase|order|transfer)|submit (payment|order)"
            + "|transfer (money|funds|now)|withdraw (money|funds|now)|send money|donate"
        if AlborButtonWords.pays(button) { return true }
        return button.range(of: "^\\s*(" + english + #")(?![\p{L}\p{N}])"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Anything to do with money, anywhere in its name: wider than `pays`, only to keep "always" away from it.
    nonisolated static func aboutMoney(_ button: String) -> Bool {
        if pays(button) || button.contains(where: { "$€£¥".contains($0) }) { return true }
        return hasWord(button, ["pay", "payment", "buy", "purchase", "order", "checkout", "check out", "donate", "subscribe",
                                "transfer", "withdraw", "send money", "book", "reserve", "bid", "card", "wallet"])
            || AlborButtonWords.aboutMoney(button)
    }

    nonisolated static func deletes(_ button: String) -> Bool {
        hasWord(button, ["delete", "remove", "erase", "trash", "discard", "deactivate", "close account", "reset", "clear", "empty"])
            || AlborButtonWords.deletes(button)
    }

    nonisolated private static func hasWord(_ text: String, _ words: [String]) -> Bool {
        let spaced = " " + text.lowercased().split { !($0.isLetter || $0.isNumber) }.joined(separator: " ") + " "
        return words.contains { spaced.contains(" " + $0 + " ") }
    }

    // MARK: - Money

    /// The currencies a page's amount can be read in; elsewhere the limit is in dollars.
    nonisolated static var currency: String {
        let own = Locale.current.currency?.identifier ?? "USD"
        return ["EUR", "GBP", "USD"].contains(own) ? own : "USD"
    }

    nonisolated static func written(_ value: Double) -> String {
        let whole = value == value.rounded()
        return value.formatted(.currency(code: currency).precision(.fractionLength(whole ? 0 : 2)))
    }

    /// An amount as a page writes it ("€42,10", "1.299,00 €", "US$1,234.56"); nil when its currency or number isn't
    /// certain. "A$", "C$" and "R$" are not US dollars, and "€1.234" could be either, so both ask.
    nonisolated static func money(_ amount: String) -> (currency: String, value: Double)? {
        let text = amount.filter { !$0.isWhitespace && !"'’".contains($0) }
        guard let sign = text.firstIndex(where: { "$€£".contains($0) }) else { return nil }
        let before = text[..<sign], after = text[text.index(after: sign)...]
        let number: Substring, letters: Substring
        if after.isEmpty { number = before; letters = "" } else { number = after; letters = before }
        let code: String
        switch (letters.uppercased(), text[sign]) {
        case ("", "€"): code = "EUR"
        case ("", "£"): code = "GBP"
        case ("", "$"), ("US", "$"): code = "USD"
        default: return nil
        }
        guard let value = digits(String(number)), value > 0 else { return nil }
        return (code, value)
    }

    nonisolated private static func digits(_ text: String) -> Double? {
        func matches(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
        if matches(#"^[0-9]+$"#) { return Double(text) }
        if matches(#"^[0-9]+[.,][0-9]{1,2}$"#) { return Double(text.replacingOccurrences(of: ",", with: ".")) }
        if matches(#"^[0-9]{1,3}(\.[0-9]{3})+,[0-9]{1,2}$"#) || matches(#"^[0-9]{1,3}(\.[0-9]{3}){2,}$"#) {
            return Double(text.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "."))
        }
        if matches(#"^[0-9]{1,3}(,[0-9]{3})+\.[0-9]{1,2}$"#) || matches(#"^[0-9]{1,3}(,[0-9]{3}){2,}$"#) {
            return Double(text.replacingOccurrences(of: ",", with: ""))
        }
        return nil
    }

    /// Whether the AI may pay this without asking: within the limit, and within ten times the limit this month.
    func mayPay(_ amount: String) -> Bool {
        let limit = store.integer(forKey: Self.payLimitKey)
        guard Self.limits.contains(limit), limit > 0, let found = Self.money(amount), found.currency == Self.currency else { return false }
        refreshMonth()
        return found.value <= Double(limit) && paidThisMonth + found.value <= Double(limit * 10)
    }

    /// Counts a payment; returns what was counted, to take back if the click never happened.
    @discardableResult func spend(_ amount: String) -> Double {
        guard let found = Self.money(amount), found.currency == Self.currency else { return 0 }
        add(found.value)
        return found.value
    }

    func takeBack(_ value: Double) { if value > 0 { add(-value) } }

    private func add(_ value: Double) {
        var all = paid
        all[Self.month(0), default: 0] = max(0, (all[Self.month(0)] ?? 0) + value)
        all = all.filter { $0.key >= Self.month(-1) }   // this month and the last are all anyone looks at
        store.set(all, forKey: Self.paidKey)
        refreshMonth()
    }

    func refreshMonth() {
        let now = paid[Self.month(0)] ?? 0
        if now != paidThisMonth { paidThisMonth = now }
    }

    private var paid: [String: Double] { store.dictionary(forKey: Self.paidKey) as? [String: Double] ?? [:] }

    /// "2026-12 EUR": a change of currency starts its own count.
    private static func month(_ offset: Int) -> String {
        let calendar = Calendar(identifier: .gregorian)
        let parts = calendar.dateComponents([.year, .month], from: calendar.date(byAdding: .month, value: offset, to: Date()) ?? Date())
        return String(format: "%04d-%02d ", parts.year ?? 0, parts.month ?? 0) + currency
    }
}
