// Licensed under GPL-3.0. See LICENSE.
//
//  AlborAgentConnect.swift
//  NookUI
//
//  Connect your own agent (28 Nov 2026), in Settings › AI and in onboarding: pick Claude, ChatGPT
//  or Gemini, get a key from its site, paste it, and Albor checks it and picks a strong model.
//

import SwiftUI
#if os(macOS)
import AppKit
#endif
import NookDesign
import NookSettings

public struct AlborAgentConnect: View {
    @State private var kind: AlborAgentKind = AlborAgent.kind ?? .claude
    @State private var key = ""
    @State private var checking = false
    @State private var error: String?
    @State private var models: [String] = AlborAgent.models
    @State private var model = AlborAgent.model
    @State private var connected = AlborAgent.isConnected
    @Environment(\.alborSpaceTint) private var tint

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                ForEach(AlborAgentKind.allCases) { option in
                    agentCard(option)
                }
            }
            .disabled(connected)

            if connected {
                connectedView
            } else {
                steps
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .alborAgentChanged)) { _ in
            connected = AlborAgent.isConnected
            model = AlborAgent.model
        }
    }

    // MARK: Pieces

    private func agentCard(_ option: AlborAgentKind) -> some View {
        let selected = kind == option
        let shape = NookDesign.Radius.shape(14)
        return Button {
            kind = option
            error = nil
            models = []
        } label: {
            HStack(spacing: 10) {
                AlborAgentMark(kind: option).frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(option.name).font(.system(size: 13, weight: .semibold))
                    Text(option.company).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(Color.primary.opacity(selected ? 0.10 : 0.04), in: shape)
            .overlay(shape.strokeBorder(selected ? (tint.map { NookDesign.Surface.readable($0, minimum: 3) } ?? .accentColor) : Color.primary.opacity(0.1), lineWidth: selected ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .opacity(connected && !selected ? 0.4 : 1)
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                stepNumber(1)
                Text("Get a key from \(kind.company)").font(.system(size: 13))
                Spacer()
                Button {
                    #if os(macOS)
                    NSWorkspace.shared.open(kind.keyPage)
                    #endif
                } label: {
                    Label("Open \(kind.company)", systemImage: "arrow.up.right.square")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.bordered)
            }
            HStack(spacing: 10) {
                stepNumber(2)
                SecureField("Paste your key (\(kind.keyHint))", text: $key)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(check)
                Button(action: check) {
                    if checking { ProgressView().controlSize(.small) } else { Text("Connect") }
                }
                .buttonStyle(.borderedProminent)
                .disabled(checking || key.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
            }
            Text("Your key stays in this Mac's keychain. \(kind.company) bills you for what your agent uses.\(kind.searchesTheWeb ? "" : " ChatGPT does tasks here; web search comes with Claude or Gemini.")")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var connectedView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("\(kind.name) is connected").font(.system(size: 13, weight: .semibold))
                Spacer()
                if !models.isEmpty {
                    Picker("Model", selection: $model) {
                        ForEach(models, id: \.self) { Text(AlborAgent.displayName($0)).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .onChange(of: model) { _, value in
                        AlborAgent.setModel(value)
                    }
                } else {
                    Text(model).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
                }
                Button("Disconnect", role: .destructive) {
                    AlborAgent.disconnect()
                    key = ""
                    models = []
                }
            }
            Text("Web searches, bigger tasks and Ask Albor go to \(kind.name). Quick things stay on this Mac with Apple's model.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
    }

    private func stepNumber(_ n: Int) -> some View {
        Text("\(n)")
            .font(.system(size: 11, weight: .bold))
            .frame(width: 20, height: 20)
            .background(Color.primary.opacity(0.1), in: Circle())
    }

    private func check() {
        let candidate = key.trimmingCharacters(in: .whitespacesAndNewlines)
        checking = true
        error = nil
        let chosen = kind
        Task { @MainActor in
            let result = await AlborAgent.check(chosen, key: candidate)
            checking = false
            switch result {
            case let .ok(list, suggested):
                guard !suggested.isEmpty else { error = "That key works, but no chat model is available on it."; return }
                models = list
                model = suggested
                AlborAgent.connect(chosen, key: candidate, model: suggested, models: list)
                key = ""
            case let .failed(message):
                error = message
            }
        }
    }
}

/// The agent's own app icon when its Mac app is installed, otherwise its initial on a tile.
public struct AlborAgentMark: View {
    let kind: AlborAgentKind
    public init(kind: AlborAgentKind) { self.kind = kind }

    private var bundleIDs: [String] {
        switch kind {
        case .claude: ["com.anthropic.claudefordesktop"]
        case .chatgpt: ["com.openai.chat"]
        case .gemini: []
        }
    }

    public var body: some View {
        #if os(macOS)
        if let url = bundleIDs.lazy.compactMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }).first {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().interpolation(.high)
        } else {
            fallback
        }
        #else
        fallback
        #endif
    }

    private var fallback: some View {
        let colors: [Color] = switch kind {
        case .claude: [Color(red: 0.85, green: 0.47, blue: 0.34), Color(red: 0.76, green: 0.38, blue: 0.27)]
        case .chatgpt: [Color(red: 0.2, green: 0.2, blue: 0.2), Color(red: 0.05, green: 0.05, blue: 0.05)]
        case .gemini: [Color(red: 0.26, green: 0.52, blue: 0.96), Color(red: 0.6, green: 0.4, blue: 0.95)]
        }
        return RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(Text(String(kind.name.prefix(1))).font(.system(size: 15, weight: .bold)).foregroundStyle(.white))
    }
}
