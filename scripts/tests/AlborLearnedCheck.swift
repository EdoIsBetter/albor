// Licensed under GPL-3.0. See LICENSE.
//
// swiftc App/Albor/AlborLearned.swift scripts/tests/AlborLearnedCheck.swift -o /tmp/learned-check && /tmp/learned-check

import Foundation

@main
struct AlborLearnedCheck {
    @MainActor
    static func main() {
        let suite = "albor.learned.check.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date(timeIntervalSince1970: 1_800_000_000), day = 86_400.0

        // An existing install is seeded: nothing left to show.
        defaults.set(true, forKey: "settings.didFinishOnboarding")
        let old = AlborLearned(defaults, now: now)
        precondition(AlborLearned.Key.allCases.allSatisfy(old.has) && !old.tipsPending)
        old.visited("example.com", now: now)
        precondition(old.visits.isEmpty)
        // Seeded once only: what a new person has not learned stays that way after onboarding finishes.
        old.start(now: now)
        precondition(!AlborLearned(defaults, now: now).has(.peekLesson))

        // A new install before its welcome: nothing counts.
        defaults.removePersistentDomain(forName: suite)
        let new = AlborLearned(defaults, now: now)
        precondition(!new.tipsPending && !new.tipAllowed(now: now + 9 * day))

        // The first a few minutes into the first session, then one a day.
        new.start(now: now)
        precondition(new.tipsPending && !new.tipAllowed(now: now + 3 * 60) && new.tipAllowed(now: now + 4 * 60) && new.tipAllowed(now: now + day))
        new.browsingBegan(now: now + 60)   // the minutes count from the end of the welcome
        precondition(!new.tipAllowed(now: now + 4 * 60) && new.tipAllowed(now: now + 5 * 60) && new.isFirstDay(now: now + 60))
        new.showedTip(.splitTip, now: now + day)
        precondition(!new.tipAllowed(now: now + day) && new.tipAllowed(now: now + 2 * day))

        // "Not now" is final, across launches.
        precondition(!new.pending(.splitTip) && !AlborLearned(defaults, now: now).pending(.splitTip))
        // Using the feature on one's own means no tip.
        precondition(new.pending(.spaceTip))
        new.mark(.spaces)
        precondition(!new.pending(.spaceTip))
        precondition(new.pending(.wideTip) && new.pending(.tabCardTip))
        new.mark(.wide)
        precondition(!new.pending(.wideTip) && new.pending(.tabCardTip))

        // Four switches between two tabs within a few minutes.
        let a = UUID(), b = UUID(), c = UUID()
        func log(_ ids: [UUID], every: TimeInterval = 10) -> [(id: UUID, at: Date)] {
            ids.enumerated().map { (id: $0.element, at: now + Double($0.offset) * every) }
        }
        precondition(AlborTipRules.backAndForth(log([a, b, a, b, a]))! == (a, b))
        precondition(AlborTipRules.backAndForth(log([c, a, b, a, b, a])) != nil)
        precondition(AlborTipRules.backAndForth(log([a, b, a, b])) == nil, "three switches")
        precondition(AlborTipRules.backAndForth(log([a, b, c, b, a])) == nil)
        precondition(AlborTipRules.backAndForth(log([a, b, a, b, a], every: 60)) == nil, "too slow")

        // Three different days.
        precondition(!AlborTipRules.openedOften([1, 1, 2]) && AlborTipRules.openedOften([1, 3, 9]))
        new.visited("example.com", now: now)
        new.visited("example.com", now: now + 1)
        new.visited("example.com", now: now + day)
        precondition(!AlborTipRules.openedOften(new.visits["example.com"]!))
        new.visited("example.com", now: now + 2 * day)
        precondition(AlborTipRules.openedOften(new.visits["example.com"]!))
        // Gone after fourteen days, and fifty hosts at most.
        new.visited("other.com", now: now + 20 * day)
        precondition(new.visits["example.com"] == nil)
        for i in 0..<60 { new.visited("site\(i).com", now: now + 21 * day) }
        precondition(new.visits.count == 50 && new.visits["site59.com"] != nil && new.visits["other.com"] == nil)
        new.showedTip(.favouritesTip, now: now + 22 * day)
        precondition(new.visits.isEmpty)

        // More than twelve tabs, one space.
        precondition(!AlborTipRules.wantsSpace(tabsPerSpace: [12]) && AlborTipRules.wantsSpace(tabsPerSpace: [13]))
        precondition(!AlborTipRules.wantsSpace(tabsPerSpace: [13, 1]))

        print("AlborLearnedCheck ok")
    }
}
