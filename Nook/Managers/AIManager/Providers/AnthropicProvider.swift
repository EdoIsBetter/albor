// Licensed under GPL-3.0. See LICENSE.
//
//  AnthropicProvider.swift
//  Albor
//
//  Albor (28 Nov 2026): Claude as the user's own agent, through the Messages API over raw
//  HTTP (there is no official Swift SDK). Streams the reply, runs Albor's browser tools as
//  client tools, and searches the web with Claude's web search server tool when asked.
//  An assistant turn's content blocks (thinking, server tool results, fallback markers) are
//  kept as `providerPayload` and replayed unchanged, as the API expects in a tool loop.
//

import Foundation
import OSLog
import NookSettings

struct AnthropicProvider: AIProviderProtocol {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Albor", category: "AnthropicProvider")
    static let defaultModel = "claude-opus-5-5"
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let apiVersion = "2026-10-21"

    let apiKey: String

    func sendMessage(
        messages: [AIMessage],
        model: String,
        config: AIGenerationConfig,
        tools: [AIToolDefinition],
        onStream: @escaping @Sendable (String) -> Void
    ) async throws -> AIResponse {
        let system = messages.filter { $0.role == .system }.map(\.content).joined(separator: "\n\n")
        var wire = Self.wireMessages(messages)

        var toolList: [[String: Any]] = tools.map {
            ["name": $0.name, "description": $0.description, "input_schema": $0.parameters,
             // Streams large tool inputs as they're written; inputs are validated by parsing below.
             "eager_input_streaming": true]
        }
        if config.webSearchEnabled {
            toolList.append(["type": "web_search_20260209", "name": "web_search", "max_uses": 5])
        }

        // A long server-side search can pause the turn; continue it (up to three times).
        var text = ""
        var lastBlocks: [[String: Any]] = []
        var stopReason = "end_turn"
        for _ in 0..<4 {
            var body: [String: Any] = [
                "model": model,
                "max_tokens": 64000,
                "stream": true,
                "messages": wire,
                "output_config": ["effort": "medium"],
                // On a policy decline the API re-runs the request on a fallback model it picks.
                "fallbacks": "default",
            ]
            if !system.isEmpty { body["system"] = system }
            if !toolList.isEmpty { body["tools"] = toolList }

            let turn = try await stream(body: body, prefix: text, onStream: onStream)
            text = turn.text
            lastBlocks = turn.blocks
            stopReason = turn.stopReason
            guard stopReason == "pause_turn" else { break }
            wire.append(["role": "assistant", "content": turn.blocks])
        }

        if stopReason == "refusal" {
            let note = "Claude declined to answer this request."
            return AIResponse(content: text.isEmpty ? note : text, finishReason: .stop)
        }

        let toolCalls: [AIToolCall] = lastBlocks.compactMap { block in
            guard block["type"] as? String == "tool_use", let id = block["id"] as? String,
                  let name = block["name"] as? String else { return nil }
            return AIToolCall(id: id, name: name, arguments: block["input"] as? [String: Any] ?? [:])
        }
        let citations: [URLCitation] = lastBlocks.flatMap { block -> [URLCitation] in
            (block["citations"] as? [[String: Any]] ?? []).compactMap { c in
                guard let url = c["url"] as? String else { return nil }
                return URLCitation(url: url, title: c["title"] as? String, content: c["cited_text"] as? String,
                                   startIndex: 0, endIndex: 0)
            }
        }
        let payload = try? JSONSerialization.data(withJSONObject: lastBlocks)
        let finish: AIFinishReason = stopReason == "tool_use" && !toolCalls.isEmpty ? .toolCalls
            : stopReason == "max_tokens" ? .maxTokens : .stop
        return AIResponse(content: text, toolCalls: toolCalls, citations: citations,
                          finishReason: finish, providerPayload: payload)
    }

    // MARK: - Messages

    /// Albor's messages as Messages API turns: system goes top-level, tool results become a
    /// user turn of `tool_result` blocks, and an assistant turn with a payload is replayed as is.
    static func wireMessages(_ messages: [AIMessage]) -> [[String: Any]] {
        var out: [[String: Any]] = []
        for message in messages {
            switch message.role {
            case .system:
                continue
            case .user:
                out.append(["role": "user", "content": message.content])
            case .assistant:
                if let data = message.providerPayload,
                   let blocks = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]], !blocks.isEmpty {
                    out.append(["role": "assistant", "content": blocks])
                } else if !message.toolCalls.isEmpty {
                    var blocks: [[String: Any]] = []
                    if !message.content.isEmpty { blocks.append(["type": "text", "text": message.content]) }
                    for call in message.toolCalls {
                        blocks.append(["type": "tool_use", "id": call.id, "name": call.name, "input": call.arguments])
                    }
                    out.append(["role": "assistant", "content": blocks])
                } else if !message.content.isEmpty {
                    out.append(["role": "assistant", "content": message.content])
                }
            case .tool:
                let results: [[String: Any]] = message.toolResults.map {
                    ["type": "tool_result", "tool_use_id": $0.toolCallId, "content": $0.content, "is_error": $0.isError]
                }
                out.append(["role": "user", "content": results])
            }
        }
        return out
    }

    // MARK: - Streaming

    private struct Turn {
        var text: String
        var blocks: [[String: Any]]
        var stopReason: String
    }

    private func stream(body: [String: Any], prefix: String, onStream: @escaping @Sendable (String) -> Void) async throws -> Turn {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw AIProviderError.invalidResponse }
        guard http.statusCode == 200 else {
            var errorBody = ""
            for try await line in bytes.lines { errorBody += line }
            switch http.statusCode {
            case 401, 403: throw AIProviderError.invalidAPIKey
            case 429: throw AIProviderError.rateLimited
            default: throw AIProviderError.httpError(http.statusCode, Self.errorMessage(errorBody))
            }
        }

        var blocks: [Int: [String: Any]] = [:]
        var partialJSON: [Int: String] = [:]
        var text = prefix
        var stopReason = "end_turn"

        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let json = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard let data = json.data(using: .utf8),
                  let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = event["type"] as? String else { continue }
            let index = event["index"] as? Int ?? 0
            switch type {
            case "content_block_start":
                if var block = event["content_block"] as? [String: Any] {
                    if block["type"] as? String == "text", !text.isEmpty, !(blocks.isEmpty) { text += "\n\n" }
                    if ["tool_use", "server_tool_use"].contains(block["type"] as? String) { block["input"] = [String: Any]() }
                    blocks[index] = block
                }
            case "content_block_delta":
                guard let delta = event["delta"] as? [String: Any], var block = blocks[index] else { continue }
                switch delta["type"] as? String {
                case "text_delta":
                    let piece = delta["text"] as? String ?? ""
                    block["text"] = (block["text"] as? String ?? "") + piece
                    text += piece
                    onStream(text)
                case "input_json_delta":
                    partialJSON[index, default: ""] += delta["partial_json"] as? String ?? ""
                case "thinking_delta":
                    block["thinking"] = (block["thinking"] as? String ?? "") + (delta["thinking"] as? String ?? "")
                case "signature_delta":
                    block["signature"] = delta["signature"] as? String ?? ""
                case "citations_delta":
                    if let citation = delta["citation"] as? [String: Any] {
                        block["citations"] = (block["citations"] as? [[String: Any]] ?? []) + [citation]
                    }
                default:
                    break
                }
                blocks[index] = block
            case "content_block_stop":
                if let raw = partialJSON[index], var block = blocks[index] {
                    // A truncated or invalid input is an empty one; the tool then reports the error.
                    let parsed = raw.isEmpty ? [:] : (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any]
                    block["input"] = parsed ?? [:]
                    blocks[index] = block
                }
            case "message_delta":
                if let delta = event["delta"] as? [String: Any], let reason = delta["stop_reason"] as? String {
                    stopReason = reason
                }
            case "error":
                let message = (event["error"] as? [String: Any])?["message"] as? String ?? "Claude returned an error."
                throw AIProviderError.httpError(500, message)
            default:
                break
            }
        }
        let ordered = blocks.keys.sorted().compactMap { blocks[$0] }
        return Turn(text: text, blocks: ordered, stopReason: stopReason)
    }

    private static func errorMessage(_ body: String) -> String {
        guard let data = body.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = json["error"] as? [String: Any], let message = error["message"] as? String else { return body }
        return message
    }
}
