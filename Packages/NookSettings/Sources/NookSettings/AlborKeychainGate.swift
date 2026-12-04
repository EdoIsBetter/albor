// Licensed under GPL-3.0. See LICENSE.
//
//  AlborKeychainGate.swift
//  Albor
//
//  Holds Albor's own Keychain reads back while the first-run intro plays. Each new build is
//  signed afresh, so macOS asks for the Mac's password before Albor may read an item an older build
//  saved, and that prompt landed on top of the intro (owner, 2026-12-04). While held, reads answer
//  "nothing saved" without asking macOS; nothing caches that answer, so the next read after the
//  intro hands over to onboarding asks as usual.
//

import Foundation
import os

public enum AlborKeychainGate {
    private static let state = OSAllocatedUnfairLock(initialState: false)

    /// True from launch until the intro hands over, when the intro is going to play.
    public static var isHeld: Bool {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }
}
