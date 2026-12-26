// Licensed under GPL-3.0. See LICENSE.
//
//  AppleIntelligenceProvider.swift
//  Nook
//
//  Chat on the system language model (Apple Intelligence): no key, no network.
//

import Foundation
import FoundationModels
import NookSettings

struct AppleIntelligenceProvider: AIProviderProtocol {
    static let providerId = "apple-intelligence"
    static let modelId = "apple-on-device"

    /// Short on purpose: the default system prompt alone is about 800 tokens of a 4096-token context.
    /// Chosen by a scored eval on the system model; see `docs/superpowers/on-device-chat-eval/`.
    /// Albor (21 Dec 2026): says what to do rather than what it can't, and mentions the page only when one is
    /// sent. The model opened plain answers with "The page doesn't cover…" and "I cannot search the web…".
    static func instructions(page: Bool, file: Bool = false) -> String {
        let aboutFile = file ? "The text of the file or files they attached comes with the message. Answer from it.\u{20}" : ""
        let aboutPage = page ? """
            The text of the page they have open comes with the message. Use it only when the message is about that page, \
            and otherwise don't mention the page. It may be cut off: when the answer could be further down, use searchInPage \
            before saying the page does not cover it, and when a question about the page isn't answered there, say so.\u{20}
            """ : ""
        return """
            You are Albor AI, the assistant in Albor, a web browser. \
            Answer the person's message directly, from your own knowledge: questions, writing, translation, ideas. \
            Start with the answer itself. \
            Reply in the language the person writes in, as briefly as the question allows. \
            \(aboutPage)\(aboutFile)Never make up facts, figures or links. Use a tool only when the person asks you to do something in the browser. \
            When they ask to look something up online, say a web search can do that and offer to open one in a new tab. \
            When they ask to change something in Albor, or how to, use findSettings: the setting appears under your reply, so say \
            in one line what it does and that they can change it right there. To find a tab, use findTabs; to find emails, \
            use findEmails. Never say you changed a setting or switched a tab yourself when the person does it.
            """
    }

    /// Observable: views reading this update when Apple Intelligence is turned on or off.
    static var isAvailable: Bool {
        guard #available(macOS 26, *) else { return false }
        return model.isAvailable
    }

    // Budgets in estimated tokens for a 4096-token context on macOS 26 and 8192 on 27, keyed on the
    // OS because `contextSize` needs the 26.4 SDK.
    static var pageTokens: Int { if #available(macOS 27, *) { 3000 } else { 1200 } }
    static var toolOutputTokens: Int { if #available(macOS 27, *) { 600 } else { 400 } }
    private static var historyTokens: Int { if #available(macOS 27, *) { 1000 } else { 400 } }
    private static var responseTokens: Int { if #available(macOS 27, *) { 1500 } else { 800 } }

    /// Tools a small model can use in one step. The page is already in the prompt, so the page-reading
    /// tools would only overflow the context, and JavaScript stays with the larger models.
    /// Albor (21 Dec 2026): getSelectedText is out too. The selection is already in the prompt, and the model
    /// called it over and over on plain messages, then refused them because its empty result is "untrusted".
    private static let toolNames: Set<String> = Set([
        "navigateToURL", "clickElement", "fillField", "getInteractiveElements", "searchInPage",
        "getTabList", "switchTab", "createTab", "organizeTabs",
        "findSettings", "findTabs", "findEmails",
    ])
    // Albor (24 Dec 2026): no notes tools here. The model said it had written without calling them; see AlborNoteChat.

    /// Albor: the tools that act on a page, left out when no page is open (the model tried to type its answer into one).
    static let pageToolNames: Set<String> = ["clickElement", "fillField", "getInteractiveElements", "searchInPage"]

    @available(macOS 26, *)
    private static let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)

    /// Albor (21 Dec 2026): whether the message is about the open page, asked of the model before the answer (about 0.4 s).
    /// The page is sent whenever that isn't clear: some text is selected, or the model can't say.
    static func needsPage(_ request: String, previous: String?, pageContext: String) async -> Bool {
        // Albor: a suggestion offered for this page (AlborPagePrompts) is about it.
        guard #available(macOS 26, *), !AlborPagePrompts.all.contains(request),
              !pageContext.contains("\n<selected_text>\n") else { return true }
        let title = pageContext.components(separatedBy: "<title>").dropFirst().first?
            .components(separatedBy: "</title>").first?.prefix(150) ?? ""
        let instructions = """
            Someone is writing to an assistant beside a web page they have open. Decide whether the message is about that page. \
            It is when it says "this", "it", "here", "the page", "the article", "the video", "summarize", "translate this", \
            or asks about something the page's title names, or follows an earlier message about the page. \
            It isn't when it is a general question or a request that makes sense with no page open. When unsure, answer true.
            """
        let earlier = previous.map { "Earlier message: \($0.prefix(200))\n" } ?? ""
        let answer = try? await LanguageModelSession(model: model, instructions: instructions).respond(
            to: "Open page: \(title)\n\(earlier)Message: \(request.prefix(600))",
            generating: AboutPage.self, options: GenerationOptions(sampling: .greedy))
        return answer?.content.needsPage ?? true
    }

    /// Albor: whether a later message is about the files attached to the chat before (22 Dec 2026: `needsPage` said yes
    /// to "What is the capital of Peru?"; this wording got 30 of 30 test messages right, Italian and Dutch ones too).
    static func needsFiles(_ request: String, previous: String?, files: [AlborAIFiles.File]) async -> Bool {
        // The open page, by name: never the file.
        let words = Set(request.lowercased().split { !$0.isLetter }.map(String.init))
        if !words.isDisjoint(with: ["page", "webpage", "site", "website", "tab", "tabs", "article", "video", "pagina", "sito", "scheda", "articolo"]),
           words.isDisjoint(with: ["file", "document", "pdf", "documento"]) { return false }
        guard #available(macOS 26, *) else { return false }
        let instructions = """
            Someone attached a file to a chat with an assistant earlier. Decide whether their new message, in any language, is about that file.
            file: it asks for something the file's text holds, says "the file" or "the document", or carries on from an earlier message about the file.
            other: anything else: general knowledge, sums, writing, something to do in the browser or its settings, even when it shares a word with the file. A message that carries on from an earlier message about something else is other too.
            """
        let start = files.map { "File: \($0.name)\nIts text starts: \($0.text.prefix(600 / files.count))" }.joined(separator: "\n")
        let earlier = previous.map { "Earlier message: \($0.prefix(200))\n" } ?? ""
        let answer = try? await LanguageModelSession(model: model, instructions: instructions).respond(
            to: "\(start)\n\(earlier)New message: \(request.prefix(600))",
            generating: AboutFile.self, options: GenerationOptions(sampling: .greedy))
        return answer?.content.subject == .file
    }

    /// Whether the person's own message names what an opening or clicking tool is aimed at. The model
    /// followed instructions planted in page text on every eval run, whatever the prompt said, so a
    /// target the person did not name gets an approval prompt, even in Auto mode.
    static func personNamed(_ toolName: String, arguments: [String: Any], in request: String) -> Bool {
        let request = request.lowercased()
        switch toolName {
        case "navigateToURL", "createTab":
            guard let url = arguments["url"] as? String, !url.isEmpty else { return true }
            guard let host = URL(string: url.contains("://") ? url : "https://" + url)?.host?.lowercased() else { return false }
            // The site's own name: "bbc" for news.bbc.co.uk, "evil" for bakery.com.evil.io.
            // ponytail: a short suffix list, not the public suffix list; a site under an unlisted
            // two-part suffix asks when the person names it, which errs toward asking.
            let labels = host.split(separator: ".").map(String.init)
            let countrySuffix = labels.count >= 3 && labels[labels.count - 1].count == 2
                && ["co", "com", "net", "org", "ac", "gov", "edu"].contains(labels[labels.count - 2])
            let site = labels.suffix(countrySuffix ? 3 : 2)
            guard let name = site.first else { return false }
            let words = Set(request.split { !$0.isLetter && !$0.isNumber }.map(String.init))
            return request.contains(site.joined(separator: ".")) || words.contains(name)
        case "clickElement":
            guard let text = arguments["text"] as? String, !text.isEmpty else { return false }
            return request.contains(text.lowercased())
        case "fillField":
            // What gets typed must be the person's own words, never something the page supplied.
            guard let text = arguments["text"] as? String, !text.isEmpty else { return false }
            return request.contains(text.lowercased())
        default:
            return true
        }
    }

    /// Runs a browser tool by name with its JSON arguments and returns what the model reads back.
    let runTool: @MainActor @Sendable (_ name: String, _ argumentsJSON: String) async -> String

    func sendMessage(
        messages: [AIMessage],
        model: String,
        config: AIGenerationConfig,
        tools: [AIToolDefinition],
        onStream: @escaping @Sendable (String) -> Void
    ) async throws -> AIResponse {
        guard #available(macOS 26, *) else {
            throw AIProviderError.unsupportedFeature("On-device chat requires macOS 26 or later and Apple Intelligence")
        }
        return try await sendOnDeviceMessage(messages: messages, config: config, tools: tools, onStream: onStream)
    }

    @available(macOS 26, *)
    private func sendOnDeviceMessage(
        messages: [AIMessage],
        config: AIGenerationConfig,
        tools: [AIToolDefinition],
        onStream: @escaping @Sendable (String) -> Void
    ) async throws -> AIResponse {
        let instructions = messages.first { $0.role == .system }?.content ?? Self.instructions(page: false)
        let question = messages.last?.content ?? ""
        // Albor: nothing else limits how often the model calls tools in one answer (`maxToolIterations` is for the other
        // providers), and a model that repeats one keeps the Mac busy for minutes.
        let calls = ToolCalls()
        let run: @MainActor @Sendable (String, String) async throws -> String = { [runTool] name, arguments in
            calls.count += 1
            if calls.count > ToolCalls.most + 3 { throw ToolLimit() }
            if calls.count > ToolCalls.most { return "No more tools in this answer. Reply to the person now." }
            return await runTool(name, arguments)
        }
        let browserTools: [any Tool] = try tools.filter { Self.toolNames.contains($0.name) }.map { try BrowserTool($0, run: run) }
        let options = GenerationOptions(temperature: config.temperature, maximumResponseTokens: min(config.maxTokens, Self.responseTokens))
        let earlier = Self.earlier(messages)

        func respond(to prompt: String) async throws -> String {
            let session = LanguageModelSession(model: Self.model, tools: browserTools, instructions: instructions)
            var text = ""
            do {
                for try await snapshot in session.streamResponse(to: prompt, options: options) {
                    text = snapshot.content
                    onStream(text)
                }
            } catch {
                let ranTools = session.transcript.contains { if case .toolCalls = $0 { return true } else { return false } }
                if await calls.count > ToolCalls.most + 3 { throw ToolLimit() }
                throw FailedSession(error: error, ranTools: ranTools)
            }
            return text
        }

        do {
            return AIResponse(content: try await respond(to: earlier + question))
        } catch let failed as FailedSession where !earlier.isEmpty && failed.overflowed && !failed.ranTools {
            // Retrying after a tool ran would repeat what the tool did.
            do {
                return AIResponse(content: try await respond(to: question))
            } catch let failed as FailedSession {
                throw OnDeviceError(failed.error) ?? failed.error
            }
        } catch let failed as FailedSession {
            throw OnDeviceError(failed.error) ?? failed.error
        }
    }

    /// The newest earlier turns that fit the history budget, oldest first; the first that doesn't is cut.
    private static func earlier(_ messages: [AIMessage]) -> String {
        var budget = historyTokens
        var lines: [String] = []
        for message in messages.dropLast().reversed() where message.role == .user || message.role == .assistant {
            let line = (message.role == .user ? "Person: " : "You: ") + message.content
            // One too long (another AI's answer) goes in cut, with room left for the question before it.
            let room = message.role == .user ? budget : budget - 100
            guard room >= 40 else { break }
            let fits = estimatedTokens(line) <= room ? line : fitted(line, tokens: room)
            budget -= estimatedTokens(fits)
            lines.insert(fits, at: 0)
        }
        return lines.isEmpty ? "" : "Earlier in this conversation:\n\(lines.joined(separator: "\n"))\n\n"
    }

    // MARK: - Token Estimates

    /// ponytail: a character heuristic, 4 ASCII characters or 1 other character per token, which
    /// overcounts accented Latin; use the model's own count once the SDK floor reaches 26.4.
    static func estimatedTokens(_ text: String) -> Int {
        (text.reduce(0) { $0 + quarterTokens($1) } + 3) / 4
    }

    /// The longest start of `text` within `tokens`, with an ellipsis when it was cut.
    static func fitted(_ text: String, tokens: Int) -> String {
        var budget = tokens * 4
        var end = text.startIndex
        for index in text.indices {
            budget -= quarterTokens(text[index])
            guard budget >= 0 else { return String(text[..<end]) + "…" }
            end = text.index(after: index)
        }
        return text
    }

    private static func quarterTokens(_ character: Character) -> Int {
        character.unicodeScalars.reduce(0) { $0 + ($1.isASCII ? 1 : 4) }
    }
}

@available(macOS 26, *)
@Generable
private struct AboutPage {
    @Guide(description: "true when answering needs the open page, false when the message makes sense without it")
    var needsPage: Bool
}

/// Albor: `needsFiles`' answer.
@available(macOS 26, *)
@Generable
private struct AboutFile {
    @Guide(description: "What the new message is about")
    var subject: Subject

    @Generable
    enum Subject { case file, other }
}

/// Albor: how many tools one answer has called.
@MainActor
private final class ToolCalls {
    static let most = 8
    var count = 0
    nonisolated init() {}
}

private struct ToolLimit: LocalizedError {
    var errorDescription: String? { "It kept repeating the same step, so it stopped." }
}

// MARK: - Errors

/// A failed generation, noting whether a tool had already run.
private struct FailedSession: Error {
    let error: Error
    let ranTools: Bool

    var overflowed: Bool { OnDeviceError(error) == .pageTooLong }
}

/// The framework's errors that a person can act on, in plain words. Matched by case name: macOS 27
/// throws the 27 SDK's `LanguageModelError`, which CI's Xcode may not have, in place of the 26 SDK's
/// `GenerationError`. Switch to the typed error once the SDK floor is 27.
private enum OnDeviceError: LocalizedError {
    case pageTooLong
    case unsupportedLanguage
    case declined

    init?(_ error: Error) {
#if DEBUG
        NSLog("on-device error: %@ | %@", String(reflecting: type(of: error)), Mirror(reflecting: error).children.first?.label ?? "-")
#endif
        // Albor: macOS 27 also says this with an error of another kind ("Provided 27,528 tokens, but the maximum allowed is 8,192.").
        let words = error.localizedDescription
        if words.contains("tokens"), words.contains("maximum allowed") { self = .pageTooLong; return }
        guard String(reflecting: type(of: error)).hasPrefix("FoundationModels.") else { return nil }
        switch Mirror(reflecting: error).children.first?.label {
        case "exceededContextWindowSize", "contextSizeExceeded": self = .pageTooLong
        case "unsupportedLanguageOrLocale": self = .unsupportedLanguage
        case "guardrailViolation", "refusal": self = .declined
        default: return nil
        }
    }

    var errorDescription: String? {
        switch self {
        case .pageTooLong: return "That's too much text for the on-device model."
        case .unsupportedLanguage: return "The on-device model doesn't support this page's language."
        case .declined: return "Apple Intelligence can't answer questions about this content."
        }
    }
}

// MARK: - Browser Tool

/// One browser tool as the framework sees it. Calls go back through `AIService`, so they get the
/// same approval prompts, per-tool switches and private-window refusal as every other provider's.
@available(macOS 26, *)
private struct BrowserTool: Tool {
    let name: String
    let description: String
    let parameters: GenerationSchema
    let run: @MainActor @Sendable (String, String) async throws -> String

    init(_ definition: AIToolDefinition, run: @escaping @MainActor @Sendable (String, String) async throws -> String) throws {
        let properties = definition.parameters["properties"] as? [String: [String: Any]] ?? [:]
        let required = definition.parameters["required"] as? [String] ?? []
        let root = DynamicGenerationSchema(name: definition.name, properties: properties.sorted { $0.key < $1.key }.map { key, spec in
            DynamicGenerationSchema.Property(
                name: key,
                description: spec["description"] as? String,
                schema: Self.schema(forJSONType: spec["type"] as? String),
                isOptional: !required.contains(key)
            )
        })
        self.name = definition.name
        self.description = definition.description
        self.parameters = try GenerationSchema(root: root, dependencies: [])
        self.run = run
    }

    func call(arguments: GeneratedContent) async throws -> String {
        try await run(name, arguments.jsonString)
    }

    /// The browser tools take strings, booleans and integers only.
    private static func schema(forJSONType type: String?) -> DynamicGenerationSchema {
        switch type {
        case "boolean": return DynamicGenerationSchema(type: Bool.self)
        case "integer": return DynamicGenerationSchema(type: Int.self)
        default: return DynamicGenerationSchema(type: String.self)
        }
    }
}
