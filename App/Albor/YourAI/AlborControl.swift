// Licensed under GPL-3.0. See LICENSE.
//
//  AlborControl.swift
//  Albor
//
//  How much Your AI may do on its own (step 10 of docs/albor/ai-sidebar-port-plan.md; owner, 20 Dec 2026).
//  Every tool has a class (read, change or risky) and the person's control level decides what runs, what
//  asks first, and what is refused. The read / change / risky split and the MCP annotations that go with it
//  are adapted from Yab (Apache-2.0): McpTool.swift and Mcp.swift (Mcp.Hint).
//

import Foundation

/// What the person lets the AI do without asking. Kept in UserDefaults under `albor.ai.controlLevel`.
enum AlborControlLevel: String, CaseIterable {
    case read, askAll, askRisky, dontAsk

    static let key = "albor.ai.controlLevel"
    static let `default` = AlborControlLevel.askRisky

    static var current: AlborControlLevel {
        AlborControlLevel(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .default
    }

    var label: String {
        switch self {
        case .read: return "Read only"
        case .askAll: return "Ask for every change"
        case .askRisky: return "Ask for risky changes"
        case .dontAsk: return "Don't ask (Undo after)"
        }
    }

    var explanation: String {
        switch self {
        case .read: return "The AI can look at your tabs, pages, bookmarks and settings, but changes nothing."
        case .askAll: return "It asks you before every change: opening tabs, bookmarks, settings."
        case .askRisky: return "It changes small things on its own, and asks before deleting, closing tabs or changing settings."
        case .dontAsk: return "It does it all without asking and offers Undo afterwards. Clicks that send, pay, buy or delete still ask."
        }
    }
}

/// What a tool does to the person's things (Yab's Mcp.Hint, read / change / risky).
enum AlborToolClass {
    /// Looks only.
    case read
    /// Changes something small and easy to put back.
    case change
    /// Deletes, closes or alters things the person would miss.
    case risky

    /// MCP tool annotations: readOnlyHint / destructiveHint, as Yab's Mcp.Hint.annotations.
    func annotations(title: String, openWorld: Bool = false) -> [String: Any] {
        ["title": title, "readOnlyHint": self == .read, "destructiveHint": self == .risky,
         "idempotentHint": self == .read, "openWorldHint": openWorld]
    }
}

/// What a call must do first.
enum AlborGate {
    case run
    case ask
    case refuse(String)
}

enum AlborControl {
    static let readOnlyWords = "The person has set the AI to read only. Don't try to change this another way; tell them what you would have done."

    /// What a tool of this class does at the person's current level.
    static func gate(_ toolClass: AlborToolClass, level: AlborControlLevel = .current) -> AlborGate {
        switch (toolClass, level) {
        case (.read, _): return .run
        case (_, .read): return .refuse(readOnlyWords)
        case (.change, .askAll), (.risky, .askAll), (.risky, .askRisky): return .ask
        default: return .run
        }
    }
}
