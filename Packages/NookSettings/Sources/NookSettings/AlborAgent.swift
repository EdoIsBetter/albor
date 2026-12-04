// Licensed under GPL-3.0. See LICENSE.
//
//  AlborAgent.swift
//  Albor
//
//  Your own agent (28 Nov 2026): Claude, ChatGPT or Gemini, connected with your own API key,
//  for the heavier work (web search, multi-step tasks, Ask Albor). Apple's on-device model keeps
//  the quick things. The key lives in the login keychain, never in a settings file; which agent
//  and model are plain settings.
//

import Foundation
import Security

public enum AlborAgentKind: String, CaseIterable, Identifiable, Sendable {
    case claude, chatgpt, gemini

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .claude: "Claude"
        case .chatgpt: "ChatGPT"
        case .gemini: "Gemini"
        }
    }

    public var company: String {
        switch self {
        case .claude: "Anthropic"
        case .chatgpt: "OpenAI"
        case .gemini: "Google"
        }
    }

    /// Where to make a key.
    public var keyPage: URL {
        switch self {
        case .claude: URL(string: "https://console.anthropic.com/settings/keys")!
        case .chatgpt: URL(string: "https://platform.openai.com/api-keys")!
        case .gemini: URL(string: "https://aistudio.google.com/apikey")!
        }
    }

    public var keyHint: String {
        switch self {
        case .claude: "sk-ant-…"
        case .chatgpt: "sk-…"
        case .gemini: "AIza…"
        }
    }

    /// Whether it can search the web for its answers here.
    public var searchesTheWeb: Bool { self != .chatgpt }
}

public enum AlborAgent {
    public static let kindKey = "albor.agent.kind"
    public static let modelKey = "albor.agent.model"
    public static let modelsKey = "albor.agent.models"
    /// The chat's choice: "auto" (Albor decides), "device" (Apple's model) or "agent".
    public static let chatRouteKey = "albor.chat.route"

    /// The models on the agent's account, as listed when it was connected.
    public static var models: [String] { UserDefaults.standard.stringArray(forKey: modelsKey) ?? [] }

    public static var chatRoute: String { UserDefaults.standard.string(forKey: chatRouteKey) ?? "auto" }

    /// Picks the model the agent uses (from the chat or Settings).
    public static func setModel(_ model: String) {
        UserDefaults.standard.set(model, forKey: modelKey)
        NotificationCenter.default.post(name: .alborAgentChanged, object: nil)
    }

    /// A model id as people say it: "claude-opus-5-5" is "Claude Opus 5.5", "gpt-6.1-sol" is
    /// "GPT 6.1 Sol", "gemini-3-pro" is "Gemini 3 Pro". Date stamps are dropped.
    public static func displayName(_ id: String) -> String {
        var words: [String] = []
        var number: [String] = []
        func flush() { if !number.isEmpty { words.append(number.joined(separator: ".")); number = [] } }
        for part in id.split(separator: "-").map(String.init) {
            if part.count >= 6, part.allSatisfy(\.isNumber) { continue }   // a date stamp
            if part.allSatisfy(\.isNumber) { number.append(part); continue }
            flush()
            switch part.lowercased() {
            case "gpt": words.append("GPT")
            case let p where p.first?.isNumber == true: words.append(p)
            default: words.append(part.prefix(1).uppercased() + part.dropFirst())
            }
        }
        flush()
        return words.joined(separator: " ")
    }
    private static let service = "Albor agent"

    public static var kind: AlborAgentKind? {
        UserDefaults.standard.string(forKey: kindKey).flatMap(AlborAgentKind.init(rawValue:))
    }

    public static var model: String { UserDefaults.standard.string(forKey: modelKey) ?? "" }

    /// Connected: an agent chosen, its key in the keychain and a model picked.
    public static var isConnected: Bool {
        guard let kind else { return false }
        return key(for: kind) != nil && !model.isEmpty
    }

    // MARK: Keychain

    public static func key(for kind: AlborAgentKind) -> String? {
        guard !AlborKeychainGate.isHeld else { return nil }   // Albor: not over the intro
        var query = base(kind)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess,
              let data = found as? Data, let key = String(data: data, encoding: .utf8), !key.isEmpty else { return nil }
        return key
    }

    public static func connect(_ kind: AlborAgentKind, key: String, model: String, models: [String]? = nil) {
        if let models { UserDefaults.standard.set(models, forKey: modelsKey) }
        let data = Data(key.utf8)
        let status = SecItemUpdate(base(kind) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = base(kind)
            add[kSecValueData as String] = data
            add[kSecAttrLabel as String] = "Albor: \(kind.name) API key"
            SecItemAdd(add as CFDictionary, nil)
        }
        UserDefaults.standard.set(kind.rawValue, forKey: kindKey)
        UserDefaults.standard.set(model, forKey: modelKey)
        NotificationCenter.default.post(name: .alborAgentChanged, object: nil)
    }

    public static func disconnect() {
        if let kind { SecItemDelete(base(kind) as CFDictionary) }
        UserDefaults.standard.removeObject(forKey: kindKey)
        UserDefaults.standard.removeObject(forKey: modelKey)
        UserDefaults.standard.removeObject(forKey: modelsKey)
        NotificationCenter.default.post(name: .alborAgentChanged, object: nil)
    }

    private static func base(_ kind: AlborAgentKind) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: kind.rawValue]
    }

    // MARK: Checking a key

    public enum CheckResult: Sendable {
        case ok(models: [String], suggested: String)
        case failed(String)
    }

    /// Lists the account's models with the key: proves it works and gives the model choices.
    public static func check(_ kind: AlborAgentKind, key: String) async -> CheckResult {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failed("Paste your key first.") }
        var request: URLRequest
        switch kind {
        case .claude:
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models?limit=100")!)
            request.setValue(trimmed, forHTTPHeaderField: "x-api-key")
            request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        case .chatgpt:
            request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
            request.setValue("Bearer \(trimmed)", forHTTPHeaderField: "Authorization")
        case .gemini:
            request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=200")!)
            request.setValue(trimmed, forHTTPHeaderField: "x-goog-api-key")
        }
        request.timeoutInterval = 20
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                return .failed(status == 401 || status == 403 || status == 400
                               ? "\(kind.company) didn't accept that key. Check you copied all of it."
                               : "\(kind.company) answered with an error (\(status)). Try again in a moment.")
            }
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            let ids: [String]
            switch kind {
            case .claude, .chatgpt:
                ids = (json["data"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
            case .gemini:
                ids = (json["models"] as? [[String: Any]] ?? []).compactMap { model -> String? in
                    guard let name = model["name"] as? String,
                          (model["supportedGenerationMethods"] as? [String] ?? []).contains("generateContent") else { return nil }
                    return name.replacingOccurrences(of: "models/", with: "")
                }
            }
            let usable = ids.filter { usable($0, kind) }.sorted(by: >)
            return .ok(models: usable, suggested: suggest(from: usable, kind) ?? usable.first ?? "")
        } catch {
            return .failed("Couldn't reach \(kind.company). Check your internet connection.")
        }
    }

    /// Chat models only: no embeddings, speech, images or other special-purpose models.
    private static func usable(_ id: String, _ kind: AlborAgentKind) -> Bool {
        let skip = ["embed", "tts", "audio", "realtime", "transcribe", "image", "dall", "whisper", "moderation",
                    "search", "vision", "aqa", "imagen", "veo", "live", "computer", "codex", "instruct", "babbage", "davinci"]
        if skip.contains(where: { id.contains($0) }) { return false }
        switch kind {
        case .claude: return id.hasPrefix("claude-")
        case .chatgpt: return id.hasPrefix("gpt-") || id.hasPrefix("o")
        case .gemini: return id.hasPrefix("gemini-")
        }
    }

    /// A strong default: Claude Opus 5.5; the newest full GPT; the newest Gemini Pro.
    private static func suggest(from ids: [String], _ kind: AlborAgentKind) -> String? {
        switch kind {
        case .claude:
            return ids.contains("claude-opus-5-5") ? "claude-opus-5-5" : ids.first { $0.contains("opus") } ?? ids.first
        case .chatgpt:
            return ids.first { $0.hasPrefix("gpt-") && !$0.contains("mini") && !$0.contains("nano") && !$0.contains("preview") }
        case .gemini:
            return ids.first { $0.contains("pro") && !$0.contains("preview") && !$0.contains("exp") } ?? ids.first { $0.contains("pro") }
        }
    }
}

public extension Notification.Name {
    static let alborAgentChanged = Notification.Name("albor.agentChanged")
}
