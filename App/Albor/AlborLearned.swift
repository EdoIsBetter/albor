// Licensed under GPL-3.0. See LICENSE.
//
//  AlborLearned.swift
//  Albor
//
//  What a new person has already used or been shown, and the rules for the first days' tips
//  (owner, 26 Dec 2026; sketch onboarding/flow-src.html). Everything stays in UserDefaults
//  (`albor.learned.*`). Foundation only, so scripts/tests/AlborLearnedCheck.swift runs it alone.
//

import Foundation

/// The decisions, with no state and no UI.
enum AlborTipRules {
    /// Four switches between the same two tabs within this long.
    static let switchWindow: TimeInterval = 3 * 60
    static let visitsKept = 14
    static let hostsKept = 50

    /// The calendar day as a running number.
    static func day(_ date: Date, _ calendar: Calendar = .current) -> Int {
        calendar.ordinality(of: .day, in: .era, for: date) ?? 0
    }

    /// The two tabs, when the last five activations alternate between them (four switches).
    static func backAndForth(_ log: [(id: UUID, at: Date)]) -> (UUID, UUID)? {
        let last = Array(log.suffix(5))
        guard last.count == 5, last[4].at.timeIntervalSince(last[0].at) <= switchWindow else { return nil }
        let a = last[0].id, b = last[1].id
        guard a != b, last.enumerated().allSatisfy({ $0.element.id == ($0.offset.isMultiple(of: 2) ? a : b) }) else { return nil }
        return (a, b)
    }

    /// The same site on three different days.
    static func openedOften(_ days: [Int]) -> Bool { Set(days).count >= 3 }

    /// More than twelve tabs in a space, and it is the only one.
    static func wantsSpace(tabsPerSpace: [Int]) -> Bool { tabsPerSpace.count == 1 && tabsPerSpace[0] > 12 }

    /// How long someone browses before the first thing to try.
    static let firstTipAfter: TimeInterval = 4 * 60

    /// A few minutes into the first session, then one a calendar day at most.
    static func tipAllowed(today: Int, lastTipDay: Int?, browsingFor: TimeInterval) -> Bool {
        lastTipDay != today && browsingFor >= firstTipAfter
    }

    /// `visits` with `host` opened today: old days dropped, the hosts kept capped. nil: nothing changes.
    static func visiting(_ host: String, today: Int, in visits: [String: [Int]]) -> [String: [Int]]? {
        guard visits[host]?.last != today else { return nil }
        var next = visits.compactMapValues { days -> [Int]? in
            let recent = days.filter { $0 > today - visitsKept }
            return recent.isEmpty ? nil : recent
        }
        next[host, default: []].append(today)
        while next.count > hostsKept, let oldest = next.filter({ $0.key != host }).min(by: { ($0.value.last ?? 0, $0.key) < ($1.value.last ?? 0, $1.key) }) {
            next[oldest.key] = nil
        }
        return next
    }
}

@MainActor
final class AlborLearned {
    /// What is used, the lessons shown once each, and the tips.
    enum Key: String, CaseIterable {
        case splitView, spaces, favourites, pill, tabCard, wide, notes, ramble, peek, ai, recording
        case splitLesson, spacesLesson, notesLesson, rambleLesson, peekLesson, aiLesson, recordingLesson
        case splitTip, favouritesTip, spaceTip, pillTip, tabCardTip, wideTip

        static let tips: [Key] = [.splitTip, .favouritesTip, .spaceTip, .pillTip, .tabCardTip, .wideTip]
        /// Using this on one's own means the tip never shows.
        var feature: Key? {
            switch self {
            case .splitTip: .splitView
            case .favouritesTip: .favourites
            case .spaceTip: .spaces
            case .pillTip: .pill
            case .tabCardTip: .tabCard
            case .wideTip: .wide
            default: nil
            }
        }
    }

    static let shared = AlborLearned(.standard)

    private static let startedKey = "albor.learned.startedAt"
    private static let keysKey = "albor.learned.keys"
    private static let visitsKey = "albor.learned.visits"
    private static let tipDayKey = "albor.learned.tipDay"

    private let defaults: UserDefaults
    private var keys: Set<String>
    private(set) var visits: [String: [Int]]

    /// An install that finished onboarding before this existed has learned everything: it sees nothing.
    init(_ defaults: UserDefaults, now: Date = Date()) {
        self.defaults = defaults
        keys = Set(defaults.stringArray(forKey: Self.keysKey) ?? [])
        visits = defaults.dictionary(forKey: Self.visitsKey) as? [String: [Int]] ?? [:]
        if defaults.bool(forKey: "settings.didFinishOnboarding"), startedAt == nil {
            defaults.set(now, forKey: Self.startedKey)
            keys = Set(Key.allCases.map(\.rawValue))
            defaults.set(keys.sorted(), forKey: Self.keysKey)
        }
    }

    /// nil until a new person's welcome begins: nothing is shown or counted.
    var startedAt: Date? { defaults.object(forKey: Self.startedKey) as? Date }

    /// A new install, as its welcome begins.
    func start(now: Date = Date()) {
        keys = []
        visits = [:]
        for key in [Self.keysKey, Self.visitsKey, Self.tipDayKey] { defaults.removeObject(forKey: key) }
        defaults.set(now, forKey: Self.startedKey)
    }

    /// The welcome ended: the clock for the first thing to try starts here.
    func browsingBegan(now: Date = Date()) {
        if startedAt != nil { defaults.set(now, forKey: Self.startedKey) }
    }

    func isFirstDay(now: Date = Date()) -> Bool {
        startedAt.map { AlborTipRules.day($0) == AlborTipRules.day(now) } ?? false
    }

    func has(_ key: Key) -> Bool { keys.contains(key.rawValue) }

    func mark(_ key: Key) {
        guard keys.insert(key.rawValue).inserted else { return }
        defaults.set(keys.sorted(), forKey: Self.keysKey)
    }

    func unmark(_ key: Key) {
        guard keys.remove(key.rawValue) != nil else { return }
        defaults.set(keys.sorted(), forKey: Self.keysKey)
    }

    /// Not shown yet (so "Not now" is for good), and the feature not used.
    func pending(_ tip: Key) -> Bool { !has(tip) && tip.feature.map { !has($0) } ?? true }

    var tipsPending: Bool { startedAt != nil && Key.tips.contains(where: pending) }

    func tipAllowed(now: Date = Date()) -> Bool {
        guard let startedAt else { return false }
        return AlborTipRules.tipAllowed(today: AlborTipRules.day(now), lastTipDay: defaults.object(forKey: Self.tipDayKey) as? Int,
                                        browsingFor: now.timeIntervalSince(startedAt))
    }

    func showedTip(_ tip: Key, now: Date = Date()) {
        mark(tip)
        defaults.set(AlborTipRules.day(now), forKey: Self.tipDayKey)
        if tip == .favouritesTip { forgetVisits() }
    }

    /// Hosts only, kept just while the Favourites tip could still come.
    func visited(_ host: String, now: Date = Date()) {
        guard startedAt != nil, pending(.favouritesTip),
              let next = AlborTipRules.visiting(host, today: AlborTipRules.day(now), in: visits) else { return }
        visits = next
        defaults.set(next, forKey: Self.visitsKey)
    }

    #if DEBUG
    /// As if only `key` had not been learned yet, days into browsing (AlborCoachGallery's pages to try).
    func stage(_ key: Key, feature: Key?, host: String, now: Date = Date()) {
        keys = Set(Key.allCases.filter { $0 != key && $0 != feature }.map(\.rawValue))
        defaults.set(keys.sorted(), forKey: Self.keysKey)
        defaults.set(now.addingTimeInterval(-5 * 86_400), forKey: Self.startedKey)
        defaults.removeObject(forKey: Self.tipDayKey)
        let today = AlborTipRules.day(now)
        visits = key == .favouritesTip ? [host: [today - 2, today - 1, today]] : [:]
        defaults.set(visits, forKey: Self.visitsKey)
    }
    #endif

    func forgetVisits() {
        visits = [:]
        defaults.removeObject(forKey: Self.visitsKey)
    }
}
