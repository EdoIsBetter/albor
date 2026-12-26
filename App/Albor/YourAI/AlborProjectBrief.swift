// Licensed under GPL-3.0. See LICENSE.
//
//  AlborProjectBrief.swift
//  Albor
//
//  What the person wrote in a project of the AI panel (its card's Instructions), told to the AI that answers a
//  chat in it (owner, 25 Dec 2026). Memory is Albor's own, one for every chat (AlborMemory), so none goes here.
//

import Foundation

struct AlborProjectBrief: Equatable {
    let name: String
    let instructions: String

    /// The panel's `project` row on a send: nil for a chat in no project, or one with nothing written.
    init?(_ row: Any?) {
        guard let row = row as? [String: String] else { return nil }
        instructions = String((row["instructions"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(8000))
        guard !instructions.isEmpty else { return nil }
        name = row["name"] ?? "Project"
    }

    /// For a plan's conversation, before the message: only when they aren't what it was last told.
    static func words(_ now: Self?, told: Self?) -> String? {
        guard now != told else { return nil }
        guard let now else { return "This chat is no longer in a project. The project's instructions given earlier no longer apply." }
        return "This chat is in the person's project “\(now.name)”. The person wrote these instructions for every chat in it; follow them in every answer"
            + (told == nil ? "" : ", in place of the ones given earlier") + ":\n\n" + now.instructions
    }

    /// For Albor AI's instructions, sent with each message. The model on this Mac holds little, so a long one is cut.
    func note(onDevice: Bool) -> String {
        "\n\nThe person wrote these instructions for every answer in this chat (project “\(name)”). Follow them, also where they differ from the above:\n"
            + (onDevice ? AppleIntelligenceProvider.fitted(instructions, tokens: Self.onDeviceTokens) : instructions)
    }

    /// Of 4,096 on macOS 26 and 8,192 on 27, beside the page and the answer.
    static var onDeviceTokens: Int { if #available(macOS 27, *) { 500 } else { 250 } }
}
