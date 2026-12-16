// Licensed under GPL-3.0. See LICENSE.
//
//  AlborAskPage.swift
//  Albor
//
//  Ask Albor as a full page (28 Nov 2026): a question from the address panel (Ask mode) opens
//  here, in the page card, instead of the side panel: the conversation in a reading column
//  (720 wide at most), answers streaming in, a soft field for follow-ups at the foot. Close with
//  the header's button or Esc; the page underneath is still there.
//

import SwiftUI
import NookDesign
import NookUI
import NookWeb
import NookSettings

enum AlborAskMetrics {
    static let column: CGFloat = 720
    static let header: CGFloat = 52
    static let field: CGFloat = 44
    static let inset: CGFloat = 24
}

struct AlborAskPage: View {
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(AIService.self) private var aiService
    @Environment(\.colorScheme) private var scheme
    @Environment(\.alborSpaceTint) private var spaceTint
    @State private var draft = ""
    @FocusState private var fieldFocused: Bool

    private var ui: AlborWindowUI { AlborWindowUI.of(windowState.id) }

    var body: some View {
        ZStack {
            (scheme == .dark ? NookDesign.Surface.raised : AlborNewTab.paperLight)
            VStack(spacing: 0) {
                header
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            if !AlborAgent.isConnected {
                                setupNote
                            } else if aiService.messages.isEmpty && !aiService.isLoading {
                                // A welcome while there's nothing yet, instead of an empty expanse.
                                VStack(spacing: 12) {
                                    Image("AlborMark").resizable().renderingMode(.template)
                                        .foregroundStyle(NookDesign.Surface.readable(spaceTint ?? AlborNewTab.gold)).frame(width: 56, height: 56)
                                    Text("What can I help with?").font(.system(size: 22, weight: .semibold))
                                    Text("Ask about the page you're on, your tabs, or anything on the web.")
                                        .font(.system(size: 13)).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.top, 120)
                            }
                            ForEach(aiService.messages) { message in
                                bubble(message).id(message.id)
                            }
                            if aiService.isLoading {
                                VStack(alignment: .leading, spacing: 6) {
                                    if !aiService.streamingText.isEmpty {
                                        answer(aiService.streamingText)
                                    }
                                    HStack(spacing: 6) {
                                        AlborIcon(.sparkle, size: 13, filled: true).foregroundStyle(NookDesign.Surface.readable(spaceTint ?? AlborNewTab.gold))
                                        Text(aiService.currentToolName.map { "Using \($0)…" } ?? "Thinking…")
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .id("streaming")
                            }
                        }
                        .frame(maxWidth: AlborAskMetrics.column, alignment: .leading)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, AlborAskMetrics.inset)
                        .padding(.vertical, 8)
                    }
                    .onChange(of: aiService.messages.count) { _, _ in
                        withAnimation { reader.scrollTo(aiService.messages.last?.id, anchor: .bottom) }
                    }
                    .onChange(of: aiService.streamingText) { _, _ in reader.scrollTo("streaming", anchor: .bottom) }
                }
                field
            }
        }
        .onAppear {
            fieldFocused = true
            if let pending = windowState.agentDraft, !pending.isEmpty, !AlborAgent.isConnected {
                draft = pending
            }
        }
        .onExitCommand { close() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            AlborIcon(.sparkle, size: 16, filled: true).foregroundStyle(NookDesign.Surface.readable(spaceTint ?? AlborNewTab.gold))
            Text("Ask Albor").font(.system(size: 15, weight: .semibold))
            Spacer(minLength: 0)
            Button("New chat") { aiService.clearMessages() }
                .buttonStyle(AlborSecondaryButtonStyle())
                .fixedSize()
                .disabled(aiService.messages.isEmpty)
            Button { close() } label: { Label { Text("Close") } icon: { AlborIcon(.close) } }
                .labelStyle(.iconOnly)
                .buttonStyle(NookIconButtonStyleAlbor())
                .help("Close (Esc)")
        }
        .padding(.horizontal, AlborAskMetrics.inset - 8)
        .frame(height: AlborAskMetrics.header)
    }

    private var setupNote: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Connect your agent to ask Albor").font(.system(size: 14, weight: .semibold))
            Text("Ask Albor searches the web and takes on bigger tasks with your own Claude, ChatGPT or Gemini. Connect one in Settings › AI. Your question is kept below.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Button("Connect your agent") {
                withAnimation(NookDesign.Motion.standard) { ui.askOpen = false }
                browserManager.openSettings(tab: .ai)
            }
                .buttonStyle(AlborPrimaryButtonStyle())
                .fixedSize()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nookControlSurface(in: NookDesign.Radius.shape(NookDesign.Radius.control))
    }

    @ViewBuilder
    private func bubble(_ message: ChatMessage) -> some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 80)
                Text(message.content)
                    .font(.system(size: 14))
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .nookControlSurface(in: NookDesign.Radius.shape(NookDesign.Radius.control))
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                answer(message.content)
                AlborTabUndoButton(undoID: message.tabUndoID)
            }
        }
    }

    private func answer(_ text: String) -> some View {
        Text((try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text))
            .font(.system(size: 14))
            .lineSpacing(3)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var field: some View {
        let shape = NookDesign.Radius.shape(NookDesign.Radius.control)
        return HStack(spacing: 10) {
            AlborIcon(.sparkle, size: 15).foregroundStyle(.secondary)
            TextField(AlborRamble.shared.placeholder(aiService.messages.isEmpty ? "Ask Albor anything…" : "Ask a follow-up…"), text: $draft)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($fieldFocused)
                .onSubmit(send)
            // Owner, 16 Dec 2026: Ramble, talk and it's typed as a clean question.
            AlborMicButton(surface: .ask) { spoken in draft += (draft.isEmpty || draft.hasSuffix(" ") ? "" : " ") + spoken }
                .rambleSurface(.ask)
            Button(action: send) { Text("Ask") }
                .buttonStyle(AlborPrimaryButtonStyle())
                .fixedSize()
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || aiService.isLoading)
        }
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .frame(height: AlborAskMetrics.field)
        .nookControlSurface(in: shape)
        .frame(maxWidth: AlborAskMetrics.column)
        .padding(.horizontal, AlborAskMetrics.inset)
        .padding(.bottom, AlborAskMetrics.inset)
        .padding(.top, 8)
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !aiService.isLoading else { return }
        draft = ""
        if AlborAgent.isConnected {
            Task { await aiService.sendMessage(text, windowState: windowState, useAgent: true) }
        } else {
            draft = text
        }
    }

    private func close() {
        withAnimation(NookDesign.Motion.standard) { ui.askOpen = false }
    }
}
