// Licensed under GPL-3.0. See LICENSE.
//
//  AlborAIBrand.swift
//  Albor
//
//  Whose colour the AI cursor wears: Claude's, ChatGPT's or Gemini's when that AI is at work, and under Albor AI
//  the person's own AI's (owner, 26 Dec 2026). The colours are LobeHub Icons' (MIT); a custom provider nobody
//  lists has its colour read from its site's icon, once.
//

import AppKit
import NookSettings
import Observation

@MainActor @Observable
final class AlborAIBrand {
    static let shared = AlborAIBrand()

    /// Set as the AI services are wired up.
    @ObservationIgnored weak var config: AIConfigService?

    /// Colours read from sites, by domain.
    private var fetched: [String: UInt32] = [:]
    /// Being asked, or given up on for this run.
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private var failures: [String: Int] = [:]

    enum Source: Equatable {
        case dawn
        case maker(String)
        case site(String, name: String)
    }

    /// `own` stands in for the saved provider and model, and `listed` false leaves the table out (the debug word).
    func source(name: String, own: (provider: AIProviderConfig, model: String?)? = nil, listed: Bool = true) -> Source {
        switch name {
        case "Claude": return .maker("claude")
        case "ChatGPT": return .maker("chatgpt")
        case "Gemini": return .maker("gemini")
        case "Albor AI": break
        default: return .dawn
        }
        guard let provider = own?.provider ?? config?.activeProvider, provider.providerType != .appleIntelligence else { return .dawn }
        let url = URL(string: provider.baseURL)
        // The model's maker first: a host like OpenRouter or Groq serves everybody's.
        if listed, let model = own.map(\.model) ?? config?.config.activeModelId, let maker = Self.maker(in: model) { return .maker(maker) }
        if listed, let host = url?.host, let maker = Self.maker(in: host, isHost: true) { return .maker(maker) }
        if provider.providerType == .gemini { return .maker("gemini") }
        if provider.providerType == .ollama { return .maker("ollama") }   // it runs on this Mac: no site to read
        guard provider.providerType == .openAICompatible, let url, AlborAIBrandFetch.allows(url), let host = url.host else { return .dawn }
        let domain = Self.registrable(host)
        look(up: domain)
        return .site(domain, name: provider.displayName)
    }

    func light(_ source: Source) -> AlborAILight {
        switch source {
        case .dawn: .dawn
        case .maker("gemini"): .gemini
        case .maker(let key): (Self.colors[key] ?? Self.hostColors[key]).map(AlborAILight.brand) ?? .dawn
        case .site(let domain, _): fetched[domain].map(AlborAILight.brand) ?? .dawn
        }
    }

    /// Whose name the label wears: the person's own AI goes by its own, as Claude and ChatGPT do; "Albor AI" is the dawn's
    /// alone (owner, 26 Dec 2026).
    func title(_ name: String, _ source: Source) -> String {
        guard name == "Albor AI" else { return name }
        switch source {
        case .dawn: return name
        case .maker(let key): return Self.names[key] ?? key.capitalized
        case .site(_, let given):
            let given = given.trimmingCharacters(in: .whitespacesAndNewlines)
            return given.isEmpty ? name : given.count > 24 ? given.prefix(23) + "…" : given
        }
    }

    private func look(up domain: String) {
        guard fetched[domain] == nil, asked.insert(domain).inserted else { return }
        let key = "albor.ai.brand." + domain
        if let saved = UserDefaults.standard.string(forKey: key), let hex = UInt32(saved.dropFirst(), radix: 16) {
            fetched[domain] = hex
            return
        }
        Task {
            guard let hex = await AlborAIBrandFetch.color(of: domain) else {
                // One slow answer shouldn't cost the colour: the next presses try twice more.
                failures[domain, default: 0] += 1
                if failures[domain, default: 0] < 3 { asked.remove(domain) }
                return
            }
            UserDefaults.standard.set(String(format: "#%06X", hex), forKey: key)
            fetched[domain] = hex
        }
    }

    // MARK: - The table

    /// Gemini has no one colour: see `AlborAILight.gemini`.
    nonisolated static let colors: [String: UInt32] = [
        "claude": 0xD97757, "anthropic": 0xD97757,
        "gpt": 0x0099FF, "openai": 0x0099FF, "chatgpt": 0x0099FF, "codex": 0x0099FF, "o1": 0x0099FF, "o3": 0x0099FF, "o4": 0x0099FF,
        "gemma": 0x2E96FF,
        "mistral": 0xFA520F, "mixtral": 0xFA520F, "ministral": 0xFA520F, "codestral": 0xFA520F, "devstral": 0xFA520F,
        "magistral": 0xFA520F, "pixtral": 0xFA520F,
        "deepseek": 0x4D6BFE, "qwen": 0x082DFF, "qwq": 0x082DFF, "grok": 0x000000, "xai": 0x000000,
        "llama": 0x1D65C1, "meta": 0x1D65C1, "command": 0x39594D, "cohere": 0x39594D, "sonar": 0x22B8CD, "perplexity": 0x22B8CD,
        "kimi": 0x16191E, "moonshot": 0x16191E, "glm": 0x3859FF, "zhipu": 0x3859FF, "zai": 0x3859FF, "minimax": 0xF23F5D,
        "nemotron": 0x74B71B, "nvidia": 0x74B71B, "phi": 0x00A4EF, "microsoft": 0x00A4EF, "granite": 0x0F62FE, "ibm": 0x0F62FE,
        "yi": 0x003425, "jamba": 0xE91E63, "ai21": 0xE91E63,
        "hunyuan": 0x0053E0, "tencent": 0x0053E0, "ernie": 0x2932E1, "baidu": 0x2932E1, "amazon": 0x6842FF,
        "solar": 0x908AF9, "upstage": 0x908AF9, "falcon": 0x6400FF, "tiiuae": 0x6400FF, "olmo": 0xF0529C, "allenai": 0xF0529C,
        "aya": 0x416FDC, "arcee": 0x008C8C, "internlm": 0x1B3882, "dolphin": 0x6186DB, "inflection": 0x038247,
        "mimo": 0x000000, "xiaomi": 0x000000, "stepfun": 0x000000,
    ]
    /// How a maker writes its name, where a capital letter isn't enough.
    nonisolated static let names: [String: String] = [
        "anthropic": "Claude", "gpt": "OpenAI", "openai": "OpenAI", "chatgpt": "OpenAI", "codex": "OpenAI", "o1": "OpenAI", "o3": "OpenAI", "o4": "OpenAI",
        "mixtral": "Mistral", "ministral": "Mistral", "codestral": "Mistral", "devstral": "Mistral", "magistral": "Mistral", "pixtral": "Mistral",
        "deepseek": "DeepSeek", "qwq": "Qwen", "xai": "Grok", "meta": "Llama", "command": "Cohere", "sonar": "Perplexity", "moonshot": "Kimi",
        "glm": "GLM", "zhipu": "GLM", "zai": "GLM", "minimax": "MiniMax", "nvidia": "Nemotron", "microsoft": "Phi", "ibm": "Granite",
        "ai21": "Jamba", "openrouter": "OpenRouter", "lmstudio": "LM Studio",
        "tencent": "Hunyuan", "baidu": "Ernie", "amazon": "Nova", "upstage": "Solar", "tiiuae": "Falcon", "olmo": "OLMo", "allenai": "OLMo",
        "internlm": "InternLM", "mimo": "MiMo", "xiaomi": "MiMo", "stepfun": "StepFun", "sambanova": "SambaNova",
        "siliconflow": "SiliconFlow", "huggingface": "Hugging Face", "together": "Together AI", "deepinfra": "DeepInfra",
    ]
    /// Names that only count in a provider's address.
    nonisolated static let hostColors: [String: UInt32] = [
        "groq": 0xF55036, "cerebras": 0xF15A29, "fireworks": 0x5019C5, "openrouter": 0xC8FF00, "lmstudio": 0x4338CA,
        "sambanova": 0xEE7624, "nebius": 0xDAFF33, "novita": 0x23D57C, "hyperbolic": 0x594CE9, "cloudflare": 0xF38020,
        "siliconflow": 0x6E29F6, "venice": 0xE05A2D, "replicate": 0xEA2805, "baseten": 0x19E76E, "vercel": 0x000000,
        "huggingface": 0xFFD21E,
        // Read by Albor itself from their sites' icons.
        "together": 0xFC4C02, "deepinfra": 0x7F8CFF, "ollama": 0x8D8D8D,
    ]

    /// The first maker named in a model's id or a host, by whole words only ("phi4" is Phi, "dolphin" is not).
    nonisolated static func maker(in text: String, isHost: Bool = false) -> String? {
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        for (index, word) in words.enumerated() {
            var bare = word
            while bare.last?.isNumber == true { bare.removeLast() }
            // "x-ai" and "z-ai" are written apart.
            let joined = (word == "x" || word == "z") && index + 1 < words.count && words[index + 1] == "ai" ? word + "ai" : nil
            for key in [joined, word, bare].compactMap({ $0 }) {
                if key == "gemini" || colors[key] != nil || (isHost && hostColors[key] != nil) { return key }
            }
        }
        return nil
    }

    /// "api.example.co.uk" is "example.co.uk".
    nonisolated static func registrable(_ host: String) -> String {
        let parts = host.lowercased().split(separator: ".")
        let country = parts.count > 2 && parts.last?.count == 2 && ["co", "com", "net", "org", "ac", "gov", "edu"].contains(parts[parts.count - 2])
        return parts.suffix(country ? 3 : 2).joined(separator: ".")
    }
}

/// One colour from a site's icon. Asks for the home page and the icon, and sends nothing of the person's.
enum AlborAIBrandFetch {
    private static let most = 1_000_000

    /// https to a public name only: never this Mac, an address in numbers, or a name only the local network knows.
    static func allows(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(),
              LinkPreviewGate.mayFetch(url: url, isPrivate: false, isAgent: false, blocked: false),
              !host.contains(":"), !host.hasSuffix(".test"),
              let last = host.split(separator: ".").last else { return false }
        return last.first?.isNumber == false
    }

    static func color(of domain: String) async -> UInt32? {
        let setup = URLSessionConfiguration.ephemeral
        setup.httpCookieStorage = nil
        setup.httpShouldSetCookies = false
        setup.urlCredentialStorage = nil
        setup.timeoutIntervalForRequest = 8
        setup.timeoutIntervalForResource = 8
        let session = URLSession(configuration: setup, delegate: Guard(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        guard let home = URL(string: "https://\(domain)/") else { return nil }
        var icons: [URL] = []
        // A long page is cut short: its icon is named at the top.
        if let (data, base) = await get(home, session, cut: true),
           let icon = LinkPreviewExtract.page(fromHTML: String(decoding: data, as: UTF8.self), baseURL: base).iconURL {
            icons.append(icon)
        }
        if let plain = URL(string: "/favicon.ico", relativeTo: home)?.absoluteURL { icons.append(plain) }
        for icon in icons {
            if let (data, _) = await get(icon, session, cut: false), let hex = mainColor(data) { return hex }
        }
        return nil
    }

    private static func get(_ url: URL, _ session: URLSession, cut: Bool) async -> (Data, URL)? {
        guard allows(url), let host = url.host, await LinkPreviewGate.resolvesToPublic(host),
              let (bytes, response) = try? await session.bytes(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        defer { bytes.task.cancel() }
        var data = Data()
        do {
            for try await byte in bytes {
                if data.count == most { return cut ? (data, response.url ?? url) : nil }
                data.append(byte)
            }
        } catch {
            return nil
        }
        return (data, response.url ?? url)
    }

    /// A redirect is held to the same rule as the first address.
    private final class Guard: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? {
            guard let url = request.url, AlborAIBrandFetch.allows(url), let host = url.host,
                  await LinkPreviewGate.resolvesToPublic(host) else { return nil }
            return request
        }
    }

    /// The biggest hue at 32x32, weighed by how strong it is. Near-white, near-black and clear pixels don't count;
    /// an icon that is all grey gives its grey.
    static func mainColor(_ data: Data) -> UInt32? {
        var rect = CGRect(x: 0, y: 0, width: 32, height: 32)
        guard let image = NSImage(data: data)?.cgImage(forProposedRect: &rect, context: nil, hints: nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: 32, height: 32))
        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var hues = [(weight: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 12)
        var grey = (count: 0.0, value: 0.0)
        for offset in stride(from: 0, to: 32 * 32 * 4, by: 4) {
            let alpha = Double(pixels[offset + 3])
            guard alpha > 127 else { continue }
            let r = min(1, Double(pixels[offset]) / alpha), g = min(1, Double(pixels[offset + 1]) / alpha), b = min(1, Double(pixels[offset + 2]) / alpha)
            let high = max(r, g, b), low = min(r, g, b)
            guard high > 0.12, low < 0.92 else { continue }
            let strength = (high - low) / high
            guard strength > 0.15 else {
                grey = (grey.count + 1, grey.value + (r + g + b) / 3)
                continue
            }
            let spread = high - low
            let hue = high == r ? (g - b) / spread : high == g ? (b - r) / spread + 2 : (r - g) / spread + 4
            // Half a step over, so reds either side of zero are one group.
            let group = Int((hue + 6.25) * 2) % 12
            hues[group] = (hues[group].weight + strength, hues[group].r + r * strength, hues[group].g + g * strength, hues[group].b + b * strength)
        }
        func hex(_ r: Double, _ g: Double, _ b: Double) -> UInt32 {
            UInt32((r * 255).rounded()) << 16 | UInt32((g * 255).rounded()) << 8 | UInt32((b * 255).rounded())
        }
        if let top = hues.max(by: { $0.weight < $1.weight }), top.weight > 0 {
            return hex(top.r / top.weight, top.g / top.weight, top.b / top.weight)
        }
        guard grey.count > 0 else { return nil }
        let value = grey.value / grey.count
        return hex(value, value, value)
    }
}
