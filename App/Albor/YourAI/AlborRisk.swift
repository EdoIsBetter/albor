// Licensed under GPL-3.0. See LICENSE.
//
//  AlborRisk.swift
//  Albor
//
//  Which clicks Your AI must ask about (owner, 19 Dec 2026: only risky ones). Look It Up's
//  CommitGuard words (pay, buy, send, sign in, confirm, submit…) plus what changes or loses the
//  person's things: delete, remove, upload, post, publish, transfer, share.
//

import Foundation
import NookWeb

enum AlborRisk {
    // Whole words, matched like CommitGuard's.
    private static let words = [
        "delete", "remove", "discard", "erase", "trash", "archive", "unsubscribe", "cancel subscription",
        "upload", "attach", "choose file", "post", "publish", "reply", "forward", "transfer", "withdraw",
        "share", "invite", "install", "download", "close account", "deactivate", "reset",
    ]

    static func isRisky(_ label: String) -> Bool {
        if CommitGuard.commits(label) { return true }
        let parts = label.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
        // A control with no name could be anything: ask.
        if parts.isEmpty { return true }
        let text = " " + parts.joined(separator: " ") + " "
        return words.contains { text.contains(" " + $0 + " ") }
    }
}
