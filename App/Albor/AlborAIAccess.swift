// Licensed under GPL-3.0. See LICENSE.
//
//  AlborAIAccess.swift
//  Albor
//
//  The AI panel's accessibility settings (step 7 of docs/albor/ai-sidebar-port-plan.md, Part 4),
//  shared by Albor AI and Your AI. Voice is done Yab's way (owner, 20 Dec 2026): no read-aloud of our
//  own (the Mac's Speak Selection, Option-Esc, reads any answer), macOS Dictation and dictation apps
//  type into the chat box, and Ramble's mic sits in it. Increase Contrast, Reduce Transparency and
//  Reduce Motion are read from macOS, not set here.
//

import AppKit
import Observation
import SwiftUI

enum AlborAIAccess {
    /// Chat text size, 0.85...2.0 (1 = normal).
    static let textScaleKey = "albor.ai.textScale"
    static let textScales: ClosedRange<Double> = 0.85...2.0
    /// Heavier text in the chat.
    static let boldKey = "albor.ai.boldText"
    /// Bigger buttons in the panel: 44 points instead of 32.
    static let largeButtonsKey = "albor.ai.largeButtons"
    /// Esc closes the panel (when no text box or card is using it).
    static let escClosesKey = "albor.ai.escCloses"
    /// Opening the panel puts the cursor in its chat box; closing it gives the page the keyboard back.
    static let focusOnOpenKey = "albor.ai.focusOnOpen"
    /// VoiceOver hears "Claude is working" and "Claude is done".
    static let announceKey = "albor.ai.announce"
    /// Albor AI is sent the page's address and title with a question.
    static let sendPageInfoKey = "albor.ai.sendPageInfo"

    /// Defaults for keys that start on.
    static func register() {
        UserDefaults.standard.register(defaults: [
            textScaleKey: 1.0, escClosesKey: true, focusOnOpenKey: true, announceKey: true, sendPageInfoKey: true,
            AlborControlLevel.key: AlborControlLevel.default.rawValue,
        ])
    }

    static var textScale: Double {
        let v = UserDefaults.standard.double(forKey: textScaleKey)
        return v == 0 ? 1 : min(max(v, textScales.lowerBound), textScales.upperBound)
    }

    /// A chat font: `size` scaled by the text-size setting, one weight heavier with Bold on.
    /// Views read the keys with @AppStorage so they redraw when the setting changes.
    static func font(_ size: CGFloat, weight: Font.Weight = .regular, scale: Double, bold: Bool) -> Font {
        .system(size: size * CGFloat(min(max(scale, textScales.lowerBound), textScales.upperBound)),
                weight: bold ? heavier(weight) : weight)
    }

    static func heavier(_ weight: Font.Weight) -> Font.Weight {
        switch weight {
        case .ultraLight, .thin, .light: return .regular
        case .regular: return .semibold
        case .medium, .semibold: return .bold
        default: return .heavy
        }
    }

    /// The panel's button size: 32 points, or 44 with Larger buttons on.
    static func buttonSize(large: Bool) -> CGFloat { large ? 44 : 32 }

    /// Says `text` to VoiceOver (only VoiceOver speaks announcements), when the setting is on.
    @MainActor static func announce(_ text: String) {
        guard UserDefaults.standard.object(forKey: announceKey) == nil || UserDefaults.standard.bool(forKey: announceKey) else { return }
        #if DEBUG
        // What was said, for a test without VoiceOver.
        if let directory = ProcessInfo.processInfo.environment["ALBOR_SNAPSHOT_DIR"] {
            let path = directory + "/announce.txt"
            let before = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
            try? (before + text + "\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
        #endif
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: text,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }
}
