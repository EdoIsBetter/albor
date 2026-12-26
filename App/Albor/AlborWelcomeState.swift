// Licensed under GPL-3.0. See LICENSE.
//
//  AlborWelcomeState.swift
//  Albor
//
//  Where a new person is in the welcome (owner, 26 Dec 2026). The first screens (Onboarding/) end by
//  setting `didFinishOnboarding` and calling `begin()`; the rest happens in the real window, on the new
//  tab page (AlborWelcomePage). The step is saved, so quitting halfway carries on where it was.
//

import Foundation
import Observation

@MainActor @Observable
final class AlborWelcome {
    static let shared = AlborWelcome()

    /// Questions only: what is worth trying is taught while browsing (AlborCoach; owner, 26 Dec 2026).
    enum Step: String, CaseIterable {
        case tabs, look, switches, choices, links
        /// Glass or solid is no question on a macOS without Liquid Glass.
        static let allCases: [Step] = {
            if #available(macOS 26, *) { [.tabs, .look, .switches, .choices, .links] } else { [.tabs, .look, .switches, .links] }
        }()
    }

    private static let key = "albor.welcome.step"

    /// nil when there is no welcome to show: finished, skipped, or an install from before it existed.
    private(set) var step: Step? {
        didSet {
            UserDefaults.standard.set(step?.rawValue, forKey: Self.key)
            // Browsing starts now, and so do the few minutes before the first thing to try.
            if step == nil, oldValue != nil { AlborLearned.shared.browsingBegan() }
        }
    }
    var isActive: Bool { step != nil }

    private init() { step = UserDefaults.standard.string(forKey: Self.key).flatMap(Step.init) }

    func begin() { step = .tabs }
    func finish() { step = nil }

    func next() {
        guard let step, let i = Step.allCases.firstIndex(of: step) else { return }
        self.step = i + 1 < Step.allCases.count ? Step.allCases[i + 1] : nil
    }

    func back() {
        guard let step, let i = Step.allCases.firstIndex(of: step), i > 0 else { return }
        self.step = Step.allCases[i - 1]
    }
}
