// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarAIChat.swift
//  Nook
//
//  AI chat panel for sidebar — view-only layer delegating to AIService
//

import AlborYabPanel
import SwiftUI
import NookSettings
import AppKit
import NookDesign
import NookWeb
import NookUI
import WebKit

struct ChatMessage: Identifiable, Equatable {
    let id = UUID()
    let role: Role
    let content: String
    let timestamp: Date
    var citations: [URLCitation] = []
    var usedWebSearch: Bool = false
    /// Albor: the tab reorganisation this reply made, which it offers to undo (TabOrganizerManager.undoID).
    var tabUndoID: UUID?
    /// Albor: settings shown live under the reply (AlborSettingsIndex ids), and tabs found for it.
    var settingIDs: [String] = []
    var foundTabs: [AlborFoundTab] = []
    /// Albor: an error in place of an answer; it and its question never go to a model.
    var failed = false
    /// Albor: a question's file chips, as the panel labels them.
    var attached: [String]? = nil

    enum Role {
        case user
        case assistant
    }
}

struct URLCitation: Identifiable, Equatable, Codable {
    var id = UUID()
    let url: String
    let title: String?
    let content: String?
    let startIndex: Int
    let endIndex: Int

    var displayTitle: String {
        title ?? url
    }

    var domain: String {
        if let urlObj = URL(string: url),
           let host = urlObj.host {
            return host.replacingOccurrences(of: "www.", with: "")
        }
        return url
    }
}

struct SidebarAIChat: View {
    @Environment(BrowserWindowState.self) private var windowState
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(\.nookSettings) var nookSettings
    @Environment(AIService.self) var aiService
    @Environment(AIConfigService.self) var configService

    @State private var messageText: String = ""
    @State private var showAddModelPopover: Bool = false
    @State private var newModelId: String = ""
    @FocusState private var isTextFieldFocused: Bool

    // Albor: accessibility settings (AlborAIAccess) and what macOS display settings ask for.
    @AppStorage(AlborAIAccess.textScaleKey) private var textScale = 1.0
    @AppStorage(AlborAIAccess.boldKey) private var bold = false
    @AppStorage(AlborAIAccess.largeButtonsKey) private var largeButtons = false
    @AppStorage(AlborAIAccess.escClosesKey) private var escCloses = true
    @AppStorage(AlborAIAccess.focusOnOpenKey) private var focusOnOpen = true
    @AppStorage(AlborAIAccess.sendPageInfoKey) private var pageInfo = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    /// Albor: which AI the panel shows (Albor AI here, or Your AI: AlborClaudePanel).
    @AppStorage private var aiSource: String
    @AppStorage private var planID: String
    @State private var panelSettings = false
    /// Albor: Chat Settings, over the chats (AlborPanelQuickSettings).
    @State private var quickSettings = false
    @State private var panelActions = false
    @State private var panelProviders = false
    /// Albor: 0 for the first panel, 1 for the second beside it (AlborPanelLayout).
    let panel: Int

    init(panel: Int = 0) {
        self.panel = panel
        _aiSource = AppStorage(wrappedValue: panel == 0 ? "albor" : "yours", AlborAISource.key(panel))
        _planID = AppStorage(wrappedValue: AlborPlan.claude.id, AlborAISource.planKey(panel))
    }

    /// Albor AI has one chat, so it shows in one panel: the second shows it only when the first doesn't.
    private var alborAIElsewhere: Bool { panel == 1 && !AlborAISource.isYours(firstPanelSource) }
    @AppStorage(AlborAISource.key) private var firstPanelSource = "albor"

    var body: some View {
        content
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
            // Esc closes the panel. Open menus and popovers take Esc themselves before it gets here.
            .onKeyPress(.escape) { handleEscape() }
            .sheet(isPresented: $panelSettings) {
                AlborAIPanelSettings {
                    panelSettings = false
                    showSettings()
                }
            }
    }

    /// Albor: whether this panel shows its saved chats in place of the chat (the Chats button).
    private var chatList: AlborChatListState { AlborChatListState.of(windowState.id, panel: panel) }

    /// Albor: the original Yab chat panel, one mount (one Yab Browser) per panel, with a website of the picker's
    /// Websites group shown over it while one is picked (AlborYabSiteLayer; the Yab chat stays mounted under it).
    @ViewBuilder private var content: some View {
        let site = AlborPanelSite.of(windowState.id, panel: panel).site
        ZStack {
            AlborOriginalYabPanel(panel: panel)
                .onChange(of: windowState.agentDraft, initial: true) { takeAgentDraft() }
                .yabVeiled(site != nil || quickSettings)
                // Albor: the bridge that lets Albor's assistants answer in the Yab panel (AlborYabBridge, one per window).
                .task {
                    while windowState.window == nil { try? await Task.sleep(for: .milliseconds(100)) }
                    if let window = windowState.window {
                        AlborYabBridge.attach(window: window, windowState: windowState, browserManager: browserManager, aiService: aiService)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: Notification.Name("AlborOriginalPanelClose"))) { note in
                    guard ownsPanel(note) else { return }
                    closePanel()
                }
                .onReceive(NotificationCenter.default.publisher(for: Notification.Name("AlborOriginalPanelSettings"))) { note in
                    guard ownsPanel(note) else { return }
                    if note.userInfo?["quick"] as? Bool == true { quickSettings = true } else { showSettings() }
                }
                .onReceive(NotificationCenter.default.publisher(for: Notification.Name("AlborOriginalPanelScreenshot"))) { note in
                    guard ownsPanel(note), let reply = note.userInfo?["reply"] as? @MainActor (NSImage?) -> Void else { return }
                    Task { reply(await capturePreviewTabScreenshot()) }
                }
            if let site {
                AlborYabSiteLayer(site: site, panel: panel, showClose: AlborPanelLayout.of(windowState.id).second || !nookSettings.developerModeEnabled, close: closePanel)
                    .id(site)
                    .transition(.yabHaze(depth: 1.03))
            }
            if quickSettings {
                AlborPanelQuickSettings(window: { windowState.window }, back: { quickSettings = false }, close: closePanel, openAll: {
                    quickSettings = false
                    showSettings()
                })
                .transition(.yabHaze(depth: 1.03))
            }
        }
        .animation(YabPanelMotion.screen, value: site)
        .animation(YabPanelMotion.screen, value: quickSettings)
    }

    /// A Yab panel's notification names its window and panel; each panel's view answers its own.
    private func ownsPanel(_ note: Notification) -> Bool {
        guard let window = note.object as? NSWindow, window === windowState.window else { return false }
        return (note.userInfo?["panel"] as? Int ?? 0) == panel
    }

    private func capturePreviewTabScreenshot() async -> NSImage? {
        guard let session = browserManager.tabs.selectedSession(in: windowState),
              let webView = browserManager.getWebView(for: session.itemID, in: windowState.id),
              let url = webView.url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              webView.bounds.width > 0 else { return nil }

        func canCapture() async -> Bool {
            guard webView.url == url,
                  browserManager.tabs.selectedSession(in: windowState)?.itemID == session.itemID,
                  let hasSecret = try? await webView.evaluateJavaScript(AlborMoreTools.secretScript) as? Bool else { return false }
            return !hasSecret && webView.url == url
                && browserManager.tabs.selectedSession(in: windowState)?.itemID == session.itemID
        }

        guard await canCapture() else { return nil }
        let configuration = WKSnapshotConfiguration()
        let scale = webView.window?.backingScaleFactor ?? 2
        configuration.snapshotWidth = NSNumber(value: min(webView.bounds.width, 1200 / scale))
        guard let image = try? await webView.takeSnapshot(configuration: configuration),
              await canCapture() else { return nil }
        return image
    }

    @ViewBuilder private var conversation: some View {
        if AlborAISource.isYours(aiSource) {
            AlborClaudePanel(header: headerView, panel: panel)
        } else if alborAIElsewhere {
            VStack(spacing: 12) {
                Text("Albor AI is open in the other panel.")
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.secondary)
                Button("Use Your AI here") { aiSource = "yours" }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .top) { headerView }
            .safeAreaPadding(.top, 8)
        } else {
            albor
        }
    }

    private var albor: some View {
        YabChatPane(showingTurns: !aiService.messages.isEmpty || aiService.isLoading) {
            headerView
        } turns: {
            AlborAITranscript(revision: aiService.streamingText.isEmpty
                              ? aiService.messages.last?.id.uuidString : aiService.streamingText) {
                if !aiService.hasApiKey {
                    if onDevice { onDeviceUnavailableView } else { apiKeyRequiredView }
                } else if aiService.messages.isEmpty {
                    if !onDevice { emptyStateView }
                } else {
                    ForEach(aiService.messages) { message in
                        MessageBubble(message: message)
                    }
                }

                if aiService.isLoading {
                    if aiService.streamingText.isEmpty {
                        loadingView
                    } else {
                        MessageBubble(message: ChatMessage(role: .assistant, content: aiService.streamingText, timestamp: .now),
                                      isStreaming: true)
                    }
                }
            }
        } composer: {
            VStack(spacing: 0) {
                if onDevice, aiService.hasApiKey, aiService.messages.isEmpty, !aiService.isLoading {
                    onDeviceEmptyState
                }
                inputAreaView
            }
        }
        .onAppear {
            if focusOnOpen { isTextFieldFocused = true }

            if configService.activeProviderType == .ollama {
                Task { await configService.fetchOllamaModels() }
            }
        }
        .onChange(of: configService.config.activeProviderId) { _, _ in
            if configService.activeProviderType == .ollama {
                Task { await configService.fetchOllamaModels() }
            }
        }
        .onChange(of: aiService.isLoading) { _, loading in
            AlborAIAccess.announce(loading ? "Albor AI is working" : "Albor AI is done")
        }
    }

    /// Esc closes the panel (just itself while two are open, else the AI column) unless the setting is off
    /// or Your AI is waiting on an approval or a plan offer, which Esc answers there.
    private func handleEscape() -> KeyPress.Result {
        guard escCloses else { return .ignored }
        if AlborAISource.isYours(aiSource) {
            let chat = AlborClaudeChats.of(windowState.id, panel: panel)
            if chat.approval != nil || chat.offer != nil { return .ignored }
        }
        withAnimation(YabPanelMotion.panel(open: false)) {
            if !AlborPanelLayout.of(windowState.id).close(panel) {
                windowState.isSidebarAIChatVisible = false
            }
        }
        return .handled
    }

    // MARK: - Header

    private var providerPlan: AlborPlan { AlborPlan.of(planID) ?? .claude }
    private var providerWebsite: AlborWebSite? { AlborWebSite.of(planID) }
    private var cloudChat: AlborClaudeChat { AlborClaudeChats.of(windowState.id, panel: panel) }
    private var showingYourAI: Bool { AlborAISource.isYours(aiSource) }

    private var historyHeader: some View {
        HStack(spacing: 8) {
            Text("Chats").font(.system(size: 20, weight: .semibold))
            Spacer()
            Button("New Chat", systemImage: "square.and.pencil", action: newChat)
                .labelStyle(.iconOnly)
                .buttonStyle(AlborAIHeadButton())
                .help("New Chat")
            Button("Back to Chat", systemImage: "chevron.left") { chatList.showing = false }
                .labelStyle(.iconOnly)
                .buttonStyle(AlborAIHeadButton())
                .help("Back to Chat")
        }
        .padding(.horizontal, AlborAIColumn.turnsInset)
        .padding(.top, AlborAIColumn.top)
    }

    private var headerView: some View {
        YabChatHead {
            providerMenu
        } leading: {
            Button("Your Chats", systemImage: "clock.arrow.circlepath") {
                chatList.note = nil
                chatList.showing = true
            }
            .labelStyle(.iconOnly)
            .buttonStyle(AlborAIHeadButton())
            .help("Your Chats")
        } trailing: {
            HStack(spacing: 6) {
                Button("More", systemImage: "ellipsis") { panelActions.toggle() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(AlborAIHeadButton())
                    .help("More")
                    .popover(isPresented: $panelActions, arrowEdge: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            panelRow("New Chat", symbol: "square.and.pencil") {
                                panelActions = false
                                newChat()
                            }
                            .disabled(showingYourAI ? cloudChat.entries.isEmpty : aiService.messages.isEmpty)
                            if panel == 0, !AlborPanelLayout.of(windowState.id).second {
                                panelRow("Open Another Panel", symbol: "rectangle.split.2x1") {
                                    panelActions = false
                                    withAnimation(reduceMotion ? nil : AlborAIColumn.quick) {
                                        AlborPanelLayout.of(windowState.id).second = true
                                    }
                                }
                            }
                            Divider().padding(.vertical, 3)
                            panelRow("AI Settings…", symbol: "gearshape") {
                                panelActions = false
                                panelSettings = true
                            }
                        }
                        .frame(width: 210)
                        .padding(6)
                    }
                if panel == 1 || !nookSettings.developerModeEnabled {
                    Button("Hide Chat", systemImage: "xmark", action: closePanel)
                        .labelStyle(.iconOnly)
                        .buttonStyle(AlborAIHeadButton())
                        .help("Hide Chat")
                }
            }
        }
    }

    /// The provider picker belongs under the face, where Yab puts the chat's name and model.
    private var providerMenu: some View {
        let provider = showingYourAI ? providerWebsite?.name ?? providerPlan.name : "Albor AI"
        let first = showingYourAI
            ? cloudChat.entries.first(where: { $0.kind == .user })?.text
            : aiService.messages.first(where: { $0.role == .user })?.content
        let title = providerWebsite != nil ? provider : first.map(AlborSavedChat.title(from:)) ?? "New chat"
        let working = showingYourAI ? cloudChat.working : aiService.isLoading
        let symbol: String? = showingYourAI ? (providerWebsite == nil ? nil : "globe") : "laptopcomputer"
        let subtitle = working ? "Working…" : providerWebsite != nil ? "Website"
            : showingYourAI ? provider : "Albor AI · on this Mac"
        return VStack(spacing: 0) {
            AlborAIProviderFace(symbol: symbol, working: working)
                .zIndex(1)
            VStack(spacing: 1) {
                Button {
                    panelProviders.toggle()
                } label: {
                    VStack(spacing: 1) {
                        Text(title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1)
                        HStack(spacing: 4) {
                            if showingYourAI, providerWebsite == nil {
                                Image(systemName: providerPlan == .claude ? "sun.max" : "sparkles")
                            }
                            Text(subtitle).lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 8))
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(showingYourAI && cloudChat.working)
                .accessibilityLabel("AI provider")
                .accessibilityValue(provider)
                .help("Choose the AI for this panel")
                .popover(isPresented: $panelProviders, arrowEdge: .top) {
                    providerOptions
                }
            }
            .padding(.horizontal, 16)
            .frame(width: AlborAIColumn.leastName, height: AlborAIColumn.name)
            .background { AlborAIFieldGlass(shape: Capsule(), head: true) }
            .padding(.top, -6)
        }
    }

    private var providerOptions: some View {
        VStack(alignment: .leading, spacing: 2) {
            panelRow("Albor AI", symbol: "laptopcomputer", selected: !showingYourAI) {
                panelProviders = false
                AlborPanelLayout.of(windowState.id).activePanel = panel
                aiSource = "albor"
            }
            Divider().padding(.vertical, 3)
            providerSection("On your plan")
            ForEach(AlborPlan.all) { plan in
                panelRow(plan.name, symbol: "sparkles", selected: showingYourAI && planID == plan.id) {
                    pickProvider(plan.id)
                }
            }
            Divider().padding(.vertical, 3)
            providerSection("Website")
            ForEach(AlborWebSite.all, id: \.id) { site in
                panelRow(site == .custom ? "Other website…" : site.name, symbol: "globe",
                         selected: showingYourAI && planID == site.id) {
                    pickProvider(site.id)
                }
            }
        }
        .frame(width: 210)
        .padding(6)
    }

    private func providerSection(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .accessibilityAddTraits(.isHeader)
    }

    private func panelRow(_ title: String, symbol: String, selected: Bool = false,
                          action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).frame(width: 16).accessibilityHidden(true)
                Text(title)
                Spacer(minLength: 4)
                if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 8)
            .frame(minHeight: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func pickProvider(_ id: String) {
        panelProviders = false
        AlborPanelLayout.of(windowState.id).activePanel = panel
        planID = id
        aiSource = "yours"
    }

    private func newChat() {
        chatList.showing = false
        chatList.note = nil
        if showingYourAI { cloudChat.clear() } else { aiService.newChat() }
    }

    private func closePanel() {
        quickSettings = false
        withAnimation(YabPanelMotion.panel(open: false)) {
            if !AlborPanelLayout.of(windowState.id).close(panel) { windowState.isSidebarAIChatVisible = false }
        }
    }

    // MARK: - Input Area

    private var composerPage: PageSession? {
        guard pageInfo, !windowState.isIncognito,
              let page = browserManager.tabs.selectedSession(in: windowState),
              ["http", "https"].contains(page.url.scheme ?? "") else { return nil }
        return page
    }

    private var inputAreaView: some View {
        let hasWebSearch = configService.activeProviderType == .gemini || configService.activeProviderType == .openRouter
        return AlborAIComposer(words: messageText, hasContext: composerPage != nil, extraControlWidth: largeButtons ? 44 : 30,
                               focus: { isTextFieldFocused = true }) {
            TextField("Ask about this page…", text: $messageText, axis: .vertical)
                .textFieldStyle(.plain)
                .font(AlborAIAccess.font(13.5, weight: .regular, scale: textScale, bold: bold))
                .lineLimit(1...8)
                .focused($isTextFieldFocused)
                .onSubmit(sendMessage)
                .accessibilityLabel("Message to Albor AI")
        } leading: {
            if hasWebSearch { webSearchToggle }
            if let composerPage { AlborAIPageContext(page: composerPage) }
        } trailing: {
            AlborMicButton(surface: .ask) { words in messageText += (messageText.isEmpty ? "" : " ") + words }
                .modifier(AlborLargeHitTarget(large: largeButtons))
            if !messageText.isEmpty {
                AlborAISendButton(enabled: !messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                                  !aiService.isLoading && aiService.hasApiKey, action: sendMessage)
            }
        } shelf: {
            EmptyView()
        }
    }

    // MARK: - Model Selector

    private var modelSelectorMenu: some View {
        Menu(configService.activeModel?.displayName ?? "Add Model") {
            let models = configService.modelsForActiveProvider()
            ForEach(models) { model in
                Button(action: { configService.setActiveModel(model.id) }) {
                    HStack {
                        Text(model.displayName)
                        if configService.config.activeModelId == model.id {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }

            // Show fetched dynamic models if available
            if !configService.ollamaModels.isEmpty && configService.activeProviderType == .ollama {
                Divider()
                ForEach(configService.ollamaModels) { model in
                    Button(action: {
                        configService.addModel(model)
                        configService.setActiveModel(model.id)
                    }) {
                        HStack {
                            Text(model.displayName)
                            if configService.config.activeModelId == model.id {
                                Spacer()
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }

            Divider()

            if configService.activeProviderType != .appleIntelligence {
                Button(action: { showAddModelPopover = true }) {
                    Label("Add Model...", systemImage: "plus.circle")
                }
            }

            Button(action: { showSettings() }) {
                Label("Manage Models...", systemImage: "gearshape")
            }
        }
        .menuStyle(.button)
        .buttonStyle(RectNavButtonStyle())
        .controlSize(.small)
        .popover(isPresented: $showAddModelPopover, arrowEdge: .top) {
            VStack(spacing: 8) {
                Text("Add Model by ID")
                    .font(NookDesign.Font.secondary)
                TextField("Model ID (e.g. gpt-4o)", text: $newModelId)
                    .textFieldStyle(.roundedBorder)
                    .font(NookDesign.Font.secondary)
                    .frame(width: 200)
                HStack {
                    Button("Cancel") {
                        newModelId = ""
                        showAddModelPopover = false
                    }
                    .controlSize(.small)
                    Button("Add") {
                        guard !newModelId.isEmpty,
                              let providerId = configService.config.activeProviderId else { return }
                        configService.addModelById(newModelId, displayName: nil, providerId: providerId)
                        configService.setActiveModel(newModelId)
                        newModelId = ""
                        showAddModelPopover = false
                    }
                    .controlSize(.small)
                    .disabled(newModelId.isEmpty || configService.config.activeProviderId == nil)
                }
            }
            .padding(12)
        }
    }

    // MARK: - Web Search Toggle

    private var webSearchToggle: some View {
        Button(action: {
            withAnimation(NookDesign.Motion.standard) {
                var config = configService.generationConfig
                config.webSearchEnabled.toggle()
                configService.generationConfig = config
            }
        }) {
            Image(systemName: configService.generationConfig.webSearchEnabled ? "globe.americas.fill" : "globe")
                .foregroundStyle(configService.generationConfig.webSearchEnabled ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
        }
        .buttonStyle(NookIconButtonStyle(size: AlborAIAccess.buttonSize(large: largeButtons)))
        .accessibilityLabel("Web search")
        .accessibilityValue(configService.generationConfig.webSearchEnabled ? "On" : "Off")
        .help(configService.generationConfig.webSearchEnabled ? "Web Search On" : "Web Search Off")
    }

    // MARK: - Empty/Loading States

    /// Albor: Albor AI on Apple's on-device model.
    private var onDevice: Bool { configService.activeProviderType == .appleIntelligence }

    /// What Albor AI on this Mac can and can't do, so nobody takes it for a web search.
    private var onDeviceEmptyState: some View {
        AlborAIColumnSuggestions(prompts: [
            "Summarize this page", "Find my open tabs", "How do I move the sidebar?"
        ], page: composerPage) { prompt in
            messageText = prompt
            isTextFieldFocused = true
        }
    }

    /// Apple Intelligence is off or unsupported on this Mac.
    private var onDeviceUnavailableView: some View {
        VStack(spacing: 12) {
            Image(systemName: "sparkle")
                .font(NookDesign.Font.display)
                .foregroundStyle(.tertiary)
            Text("Albor AI needs Apple Intelligence")
                .font(NookDesign.Font.label)
                .foregroundStyle(.primary)
            Text("Turn it on in System Settings › Apple Intelligence & Siri. Albor AI then runs privately on this Mac.")
                .font(NookDesign.Font.secondary)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
            Button("Open System Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension") { NSWorkspace.shared.open(url) }
            }
            .font(NookDesign.Font.secondary)
            .buttonStyle(RectNavButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 60)
    }

    private var apiKeyRequiredView: some View {
        VStack(spacing: 12) {
            Image(systemName: "key.fill")
                .font(NookDesign.Font.display)
                .foregroundStyle(.tertiary)

            Text("API Key Required")
                .font(NookDesign.Font.label)
                .foregroundStyle(.primary)

            Text("Add your API key to start chatting")
                .font(NookDesign.Font.secondary)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("Add API Key") { showSettings() }
                .font(NookDesign.Font.secondary)
                .buttonStyle(RectNavButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 60)
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            let webSearchEnabled = configService.generationConfig.webSearchEnabled
            let supportsWebSearch = configService.activeProviderType == .openRouter || configService.activeProviderType == .gemini

            Image(systemName: webSearchEnabled && supportsWebSearch ? "globe" : "sparkle")
                .font(NookDesign.Font.display)
                .foregroundStyle(webSearchEnabled && supportsWebSearch ? AnyShapeStyle(.green.opacity(0.6)) : AnyShapeStyle(.tertiary))

            Text("Ask Albor")
                .font(NookDesign.Font.label)
                .foregroundStyle(.primary)

            if webSearchEnabled && supportsWebSearch {
                VStack(spacing: 6) {
                    Text("Questions about this page, or just curious? I'm here.")
                        .font(NookDesign.Font.secondary)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(NookDesign.Font.caption)
                            .foregroundStyle(.green.opacity(0.7))
                        Text("Web search enabled")
                            .font(NookDesign.Font.caption)
                            .foregroundStyle(.green.opacity(0.7))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.green.opacity(0.12))
                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.sm))
                }
            } else {
                Text("Questions about this page, or just curious? I'm here.")
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 60)
    }

    private var loadingView: some View {
        HStack(spacing: 8) {
            ProgressView()
                .scaleEffect(0.7)
            VStack(alignment: .leading, spacing: 2) {
                if let toolName = aiService.currentToolName {
                    Text("Using \(toolName)...")
                        .font(NookDesign.Font.secondary)
                        .foregroundStyle(.purple.opacity(0.8))
                } else {
                    Text("Thinking...")
                        .font(NookDesign.Font.secondary)
                        .foregroundStyle(contrast == .increased ? HierarchicalShapeStyle.primary : .secondary)
                }
                if configService.generationConfig.webSearchEnabled && !aiService.isExecutingTools {
                    Text("Searching the web...")
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
    }

    // MARK: - Actions

    private func sendMessage() {
        guard !messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              aiService.hasApiKey, !aiService.isLoading else { return }
        let text = messageText
        messageText = ""
        Task {
            await aiService.sendMessage(text, windowState: windowState)
        }
    }

    /// Albor: words left for the chat box (Look It Up, the element picker) go to the panel, once it is there.
    private func takeAgentDraft() {
        guard let draft = windowState.agentDraft else { return }
        windowState.agentDraft = nil
        AlborNoteTools.cameFromOutside(draft)   // not the person's own words
        AlborYabBridge.draft(draft, in: windowState)
    }

    private func showSettings() {
        browserManager.openSettings(tab: .ai)
    }
}

// MARK: - Message Bubble

struct MessageBubble: View {
    let message: ChatMessage
    /// The answer is still arriving: no copy or read-aloud buttons yet.
    var isStreaming = false
    var speaker = "Albor AI"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AlborAIAccess.largeButtonsKey) private var largeButtons = false
    @EnvironmentObject var gradientColorManager: GradientColorManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.openURL) var openURL
    @State private var isHovered: Bool = false
    @State private var showCopied: Bool = false
    @AppStorage(AlborAIAccess.textScaleKey) private var textScale = 1.0
    @AppStorage(AlborAIAccess.boldKey) private var bold = false
    @Environment(\.colorSchemeContrast) private var contrast
    /// The chat's text size and weight settings, applied to a size the view used before.
    private func f(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        AlborAIAccess.font(size, weight: weight, scale: textScale, bold: bold)
    }
    /// Increase Contrast turns secondary text to primary.
    private var secondaryStyle: HierarchicalShapeStyle { contrast == .increased ? .primary : .secondary }

    /// The person's own messages carry the space's accent; private windows keep the neutral one.
    private var accent: Color {
        windowState.isIncognito ? SpaceGradient.incognito.primaryColor : gradientColorManager.accentColor
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if message.role == .user {
                Spacer(minLength: 40)
            }

            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 4) {
                if message.role == .assistant {
                    VStack(alignment: .leading, spacing: 0) {
                        if message.usedWebSearch {
                            HStack(spacing: 4) {
                                Image(systemName: "globe")
                                    .font(f(11, .medium))
                                Text("Web Search")
                                    .font(f(11, .medium))
                                if !message.citations.isEmpty {
                                    Text("• \(message.citations.count) \(message.citations.count == 1 ? "source" : "sources")")
                                        .font(f(11, .medium))
                                }
                            }
                            .foregroundStyle(secondaryStyle)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.green.opacity(0.15))
                            .clipShape(NookDesign.Radius.shape(NookDesign.Radius.sm))
                            .padding(.horizontal, 12)
                            .padding(.top, 10)
                            .padding(.bottom, 6)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(parseMarkdown(message.content).enumerated()), id: \.offset) { _, block in
                                block
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        // VoiceOver reads the answer as one piece; the cards and sources below stay their own controls.
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(speaker): \(message.content)")
                        .padding(.horizontal, 12)
                        .padding(.top, message.usedWebSearch ? 6 : 10)
                        .padding(.bottom, message.citations.isEmpty ? 10 : 6)

                        // Albor: undo a tab reorganisation this reply made.
                        AlborTabUndoButton(undoID: message.tabUndoID)
                            .padding(.horizontal, 12)
                            .padding(.bottom, 10)

                        // Albor: the settings and tabs this reply found.
                        AlborReplyCards(settingIDs: message.settingIDs, foundTabs: message.foundTabs)

                        if !message.citations.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Divider()
                                    .padding(.horizontal, 12)

                                Text("Sources")
                                    .font(f(11, .medium))
                                    .foregroundStyle(secondaryStyle)
                                    .padding(.horizontal, 12)

                                VStack(spacing: 4) {
                                    ForEach(message.citations) { citation in
                                        CitationView(citation: citation)
                                    }
                                }
                                .padding(.horizontal, 12)
                            }
                            .padding(.bottom, 10)
                        }
                    }
                    .background {
                        YabMessageBubble(mine: false).fill(Color.primary.opacity(contrast == .increased ? 0.13 : 0.07))
                    }
                    .padding(.bottom, YabMessageBubble.tailDrop)
                    .overlay(alignment: .topTrailing) {
                        if !isStreaming {
                            // Always in the tree so VoiceOver and the keyboard reach them; sighted users see them on hover.
                            let visible = isHovered || showCopied
                            HStack(spacing: 4) {
                            Button(action: {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(message.content, forType: .string)
                                showCopied = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                    showCopied = false
                                }
                            }) {
                                Image(systemName: showCopied ? "checkmark" : "doc.on.doc")
                                    .font(f(11, .medium))
                                    .foregroundStyle(secondaryStyle)
                                    .frame(width: actionSize, height: actionSize)
                                    // Frosted so it stands off the words under it
                                    .nookFrostedControl(in: NookDesign.Radius.shape(NookDesign.Radius.md))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(showCopied ? "Copied" : "Copy answer")
                            }
                            .padding(6)
                            .opacity(visible ? 1 : 0)
                            .allowsHitTesting(visible)
                            .animation(reduceMotion ? nil : NookDesign.Motion.hover(isHovered), value: visible)
                        }
                    }
                } else {
                    Text(message.content)
                        .font(f(13, .regular))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background { YabMessageBubble(mine: true).fill(accent.opacity(contrast == .increased ? 0.35 : 0.24)) }
                        .padding(.bottom, YabMessageBubble.tailDrop)
                        .accessibilityLabel("You: \(message.content)")
                }
            }

            if message.role == .assistant {
                Spacer(minLength: 40)
            }
        }
        .onHoverTracking { hovering in
            withAnimation(reduceMotion ? nil : NookDesign.Motion.hover(hovering)) {
                isHovered = hovering
            }
        }
    }

    /// The copy and read-aloud buttons: 28 points, or 44 with Larger buttons on.
    private var actionSize: CGFloat { largeButtons ? AlborAIAccess.buttonSize(large: true) : 28 }

    private func parseMarkdown(_ content: String) -> [AnyView] {
        var views: [AnyView] = []
        let lines = content.components(separatedBy: .newlines)
        var i = 0
        var inCodeBlock = false
        var codeBlockContent: [String] = []
        var codeBlockLanguage: String = ""

        while i < lines.count {
            let line = lines[i]

            if line.hasPrefix("```") {
                if inCodeBlock {
                    let code = codeBlockContent.joined(separator: "\n")
                    views.append(AnyView(codeBlockView(code, language: codeBlockLanguage)))
                    codeBlockContent = []
                    codeBlockLanguage = ""
                    inCodeBlock = false
                } else {
                    inCodeBlock = true
                    codeBlockLanguage = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                }
                i += 1
                continue
            }

            if inCodeBlock {
                codeBlockContent.append(line)
                i += 1
                continue
            }

            if line.hasPrefix("### ") {
                views.append(AnyView(headerView(String(line.dropFirst(4)), level: 3)))
            } else if line.hasPrefix("## ") {
                views.append(AnyView(headerView(String(line.dropFirst(3)), level: 2)))
            } else if line.hasPrefix("# ") {
                views.append(AnyView(headerView(String(line.dropFirst(2)), level: 1)))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                views.append(AnyView(bulletView(String(line.dropFirst(2)))))
            } else if line.range(of: #"^\d+\.\s"#, options: .regularExpression) != nil {
                let text = line.replacingOccurrences(of: #"^\d+\.\s"#, with: "", options: .regularExpression)
                views.append(AnyView(numberedView(text)))
            } else if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                views.append(AnyView(paragraphView(line)))
            }

            i += 1
        }

        return views
    }

    private func headerView(_ text: String, level: Int) -> some View {
        let fontSize: CGFloat = level == 1 ? 17 : level == 2 ? 15 : 14
        let weight: Font.Weight = level == 1 ? .bold : level == 2 ? .semibold : .medium

        return Text(parseInlineMarkdown(text))
            .font(f(fontSize, weight))
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 2)
    }

    private func paragraphView(_ text: String) -> some View {
        Text(parseInlineMarkdown(text))
            .font(f(13, .regular))
            .lineSpacing(4)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bulletView(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("•")
                .font(f(13, .medium))
                .foregroundStyle(secondaryStyle)
                .padding(.top, 1)
            Text(parseInlineMarkdown(text))
                .font(f(13, .regular))
                .lineSpacing(4)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func numberedView(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("•")
                .font(f(13, .medium))
                .foregroundStyle(secondaryStyle)
                .padding(.top, 1)
            Text(parseInlineMarkdown(text))
                .font(f(13, .regular))
                .lineSpacing(4)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func codeBlockView(_ code: String, language: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if !language.isEmpty {
                Text(language)
                    .font(f(11, .medium))
                    .foregroundStyle(secondaryStyle)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(NookDesign.Surface.fill)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
            }
            Text(code)
                .font(f(12, .medium).monospaced())
                .foregroundStyle(.primary)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(NookDesign.Surface.fillPressed)
                .clipShape(NookDesign.Radius.shape(NookDesign.Radius.md))
        }
    }

    private func parseInlineMarkdown(_ text: String) -> AttributedString {
        do {
            return try AttributedString(markdown: text, options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        } catch {
            return AttributedString(text)
        }
    }
}

// MARK: - Citation View

struct CitationView: View {
    let citation: URLCitation
    @Environment(\.openURL) var openURL
    @State private var isHovered = false
    @AppStorage(AlborAIAccess.textScaleKey) private var textScale = 1.0
    @AppStorage(AlborAIAccess.boldKey) private var bold = false
    @Environment(\.colorSchemeContrast) private var contrast
    /// The chat's text size and weight settings, applied to a size the view used before.
    private func f(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        AlborAIAccess.font(size, weight: weight, scale: textScale, bold: bold)
    }
    /// Increase Contrast turns secondary text to primary.
    private var secondaryStyle: HierarchicalShapeStyle { contrast == .increased ? .primary : .secondary }

    var body: some View {
        Button(action: {
            if let url = URL(string: citation.url) {
                openURL(url)
            }
        }) {
            HStack(spacing: 6) {
                Image(systemName: "link")
                    .font(f(11, .medium))
                    .foregroundStyle(.tertiary)

                VStack(alignment: .leading, spacing: 2) {
                    Text(citation.domain)
                        .font(f(11, .medium))
                        .foregroundStyle(isHovered ? .primary : secondaryStyle)
                        .lineLimit(1)

                    if let title = citation.title, !title.isEmpty {
                        Text(title)
                            .font(f(11, .medium))
                            .foregroundStyle(secondaryStyle)
                            .lineLimit(1)
                    }
                }

                Spacer()

                Image(systemName: "arrow.up.forward")
                    .font(f(11, .medium))
                    .foregroundStyle(isHovered ? secondaryStyle : .tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                NookDesign.Radius.shape(NookDesign.Radius.sm)
                    .fill(isHovered ? NookDesign.Surface.fillPressed : NookDesign.Surface.fill)
            )
        }
        .buttonStyle(.plain)
        .onHoverTracking { hovering in
            withAnimation(NookDesign.Motion.hover(hovering)) {
                isHovered = hovering
            }
        }
    }
}

extension View {
    /// Increase Contrast: a visible 1 pt border around a bubble or the input box.
    func alborContrastBorder(_ radius: CGFloat) -> some View { modifier(AlborContrastBorder(radius: radius)) }
}

private struct AlborContrastBorder: ViewModifier {
    let radius: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.overlay {
            if contrast == .increased {
                NookDesign.Radius.shape(radius).strokeBorder(Color.primary.opacity(0.6), lineWidth: 1)
            }
        }
    }
}

/// Icon buttons in the panel header: Nook's one button look, 32 points or 44 with Larger buttons on.
private extension View {
    @ViewBuilder func alborPanelIconButtons(large: Bool) -> some View {
        if large {
            labelStyle(.iconOnly)
                .buttonStyle(NookIconButtonStyle(size: AlborAIAccess.buttonSize(large: true)))
                .foregroundStyle(.primary)
        } else {
            nookIconButtons()
        }
    }
}

/// A 44 point hit target for the input's buttons with Larger buttons on; untouched otherwise.
private struct AlborLargeHitTarget: ViewModifier {
    let large: Bool

    func body(content: Content) -> some View {
        if large {
            content.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        } else {
            content
        }
    }
}
