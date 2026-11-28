// Licensed under GPL-3.0. See LICENSE.
//
//  AlborAgentRouter.swift
//  Albor
//
//  Who answers (28 Nov 2026): Apple's on-device model keeps the quick things (this page, your
//  tabs, rewriting text, getting around Albor); the user's own agent takes what needs the web
//  or several steps. Only used when an agent is connected.
//

import Foundation

enum AlborAgentRouter {
    /// Words that mean the answer is out on the web, or the job takes several steps.
    private static let webWords = [
        "search", "look up", "lookup", "google", "on the web", "online", "internet", "latest", "news", "today",
        "this week", "current", "price", "prices", "cost of", "compare", "best ", "review", "reviews", "weather",
        "who won", "score", "stock", "release date", "near me", "find me", "research", "sources",
    ]
    private static let taskWords = [
        "book ", "order ", "buy ", "fill in", "fill out", "sign up", "go through", "for each", "all the tabs",
        "every tab", "step by step", "plan ", "organise", "organize", "write me", "draft ", "summarize all", "summarise all",
    ]

    static func wantsAgent(_ text: String) -> Bool {
        let t = " " + text.lowercased() + " "
        if webWords.contains(where: { t.contains($0) }) { return true }
        if taskWords.contains(where: { t.contains($0) }) { return true }
        // Long requests are more than the Mac's small model can hold.
        return text.count > 600
    }

    static let systemPrompt = """
        You are Albor AI, the assistant in Albor, a web browser, working as the user's own agent. \
        You get the heavier work: questions that need the web, and tasks with several steps in the browser. \
        Search the web when the answer may have changed or isn't in the page, and say where facts come from. \
        Use the browser tools to act on pages and tabs only when the person asks you to do something. \
        Reply in the language the person writes in, as briefly as the question allows. Never make up facts, figures or links.
        """
}
