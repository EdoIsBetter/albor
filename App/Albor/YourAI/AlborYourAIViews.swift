// Licensed under GPL-3.0. See LICENSE.
//
//  AlborYourAIViews.swift
//  Albor
//
//  The AI panel's Your AI side (19 Dec 2026): Connect (install, sign in) and the chat, on Claude,
//  ChatGPT or Gemini. Albor AI keeps its own side (SidebarAIChat); the switch at the panel's top picks
//  one, and the menu above Your AI's input picks the plan (owner's choice: two-way switch + menu).
//

import AlborYabPanel
import SwiftUI
import YabDesign
import UniformTypeIdentifiers
import NookDesign
import NookSettings
import NookUI
import NookWeb

/// What the panel's views need from the accessibility settings (Albor's own: text size, bold, larger
/// buttons) and from macOS (Reduce Motion, Reduce Transparency, Increase Contrast), read in one place so a
/// view only declares `private let ui = AlborAIDisplay()`. Being a DynamicProperty, it makes the view redraw
/// when any of them changes.
struct AlborAIDisplay: DynamicProperty {
    @AppStorage(AlborAIAccess.textScaleKey) private var scale = 1.0
    @AppStorage(AlborAIAccess.boldKey) private var bold = false
    @AppStorage(AlborAIAccess.largeButtonsKey) private var large = false
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    /// A text font at today's size, scaled and made heavier by the settings (no change at 100% / off).
    func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        AlborAIAccess.font(size, weight: weight, scale: scale, bold: bold)
    }

    /// Larger buttons on: icon buttons get a 44 pt hit target. Off: nil, the button keeps today's size.
    var hitSize: CGFloat? { large ? AlborAIAccess.buttonSize(large: true) : nil }
    var textScale: CGFloat { CGFloat(scale) }
    /// Height of the capsule buttons on the cards: 30 today, 44 with larger buttons.
    var capsuleHeight: CGFloat { large ? AlborAIAccess.buttonSize(large: true) : 30 }

    var increasedContrast: Bool { contrast == .increased }
    /// Secondary text becomes primary text with Increase Contrast.
    var secondary: AnyShapeStyle { increasedContrast ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary) }
}

/// A box for the input, the cards and the notes: the soft control fill, or with Reduce Transparency a solid
/// surface, and with Increase Contrast a visible 1 pt border.
private struct AlborYourAIBox<S: InsettableShape>: ViewModifier {
    let shape: S
    private let ui = AlborAIDisplay()

    func body(content: Content) -> some View {
        Group {
            if ui.reduceTransparency {
                content.background(shape.fill(NookDesign.Surface.raised))
                    .overlay(shape.strokeBorder(NookDesign.Surface.hairline, lineWidth: NookDesign.Size.hairlineWidth))
            } else {
                content.nookControlSurface(in: shape)
            }
        }
        .overlay { if ui.increasedContrast { shape.strokeBorder(Color.primary.opacity(0.6), lineWidth: 1) } }
    }
}

private extension View {
    func alborYourAIBox<S: InsettableShape>(in shape: S) -> some View { modifier(AlborYourAIBox(shape: shape)) }
}

/// A small "working" mark: the spinner, or with Reduce Motion a still mark (no animation).
private struct AlborBusyMark: View {
    var scale: CGFloat = 0.7
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        if reduceMotion { YabDesign.Symbol("ellipsis", size: 11).foregroundStyle(.secondary) }
        else { ProgressView().scaleEffect(scale) }
    }
}

/// Which AI a panel shows. The first panel keeps the original keys; the second adds ".2".
enum AlborAISource {
    static let key = "albor.aiPanel.source"
    static func key(_ panel: Int) -> String { panel == 0 ? key : key + ".2" }
    static func planKey(_ panel: Int) -> String { panel == 0 ? planKey : planKey + ".2" }
    /// Which plan Your AI runs on (AlborPlan id).
    static let planKey = "albor.yourAI.plan"

    /// True for Your AI; "claude" is what the switch saved before ChatGPT and Gemini joined.
    static func isYours(_ source: String) -> Bool { source == "yours" || source == "claude" }
}

/// One Your AI chat per panel of a window.
@MainActor
enum AlborClaudeChats {
    private static var chats: [String: AlborClaudeChat] = [:]
    static func of(_ window: UUID, panel: Int = 0) -> AlborClaudeChat {
        let id = "\(window.uuidString)/\(panel)"
        if let chat = chats[id] { return chat }
        let chat = AlborClaudeChat(window: window)
        chats[id] = chat
        return chat
    }

    /// Every chat, in any window, that holds the saved chat `id`.
    static func holding(_ id: String) -> [AlborClaudeChat] { chats.values.filter { $0.savedID == id } }

    /// Which window and panel hold the saved chat `id` open, if any: "<window>/<panel>".
    static func holder(of id: String) -> (window: UUID, panel: Int)? {
        for (key, chat) in chats where chat.savedID == id {
            let parts = key.split(separator: "/")
            if parts.count == 2, let window = UUID(uuidString: String(parts[0])), let panel = Int(parts[1]) { return (window, panel) }
        }
        return nil
    }

    /// The chat with this key (AlborClaudeChat.key), for Albor's tools server.
    static func chat(key: UUID) -> AlborClaudeChat? { chats.values.first { $0.key == key } }
}

/// The AI column's panels in one window (owner, 20 Dec 2026): one, or two side by side.
@MainActor @Observable
final class AlborPanelLayout {
    private static var layouts: [UUID: AlborPanelLayout] = [:]
    static func of(_ window: UUID) -> AlborPanelLayout {
        if let layout = layouts[window] { return layout }
        let layout = AlborPanelLayout()
        layouts[window] = layout
        return layout
    }

    /// The panels open now, left to right: 0, 1 or both. Either can be the one that stays (owner, 23 Dec 2026).
    private(set) var panels = [0] {
        didSet {
            if let activePanel, !panels.contains(activePanel) { self.activePanel = nil }
            // The panels show "Open Another Panel" only while there is one.
            if panels.count != oldValue.count { NotificationCenter.default.post(name: Notification.Name("AlborPanel.layout"), object: nil) }
        }
    }
    var activePanel: Int?

    /// Whether two are open. Opening adds the other one on the right; closing takes the right one away.
    var second: Bool {
        get { panels.count > 1 }
        set {
            if newValue, panels.count == 1 { panels.append(1 - panels[0]) }
            else if !newValue, panels.count > 1 { panels.removeLast() }
        }
    }

    /// Closes one of two panels, the other staying as it is. False when it is the only one: then the column closes.
    func close(_ panel: Int) -> Bool {
        guard panels.count > 1, panels.contains(panel) else { return false }
        if panels.first == panel { primaryWidth = secondWidth }   // the one that stays keeps its width
        panels.removeAll { $0 == panel }
        return true
    }

    /// What each Yab panel's picker says now (AlborYabBridge): a plan's cli, "mac" for Albor AI, "site" for a website.
    var providers: [Int: String] = [:]

    /// The plan the selection commands run on: the one the active panel's picker has. With two panels and none
    /// active yet, the only panel that has a plan; Albor AI, a website or nothing known gives nil, and the
    /// command then falls back as it always has (a provider picker).
    func selectionPlan() -> AlborPlan? {
        let open = panels
        func plan(_ panel: Int) -> AlborPlan? { providers[panel].flatMap(AlborYabBridge.plan(forCli:)) }
        if !second { return plan(panels[0]) }
        if let activePanel, open.contains(activePanel) { return plan(activePanel) }
        let withPlan = open.filter { plan($0) != nil }
        return withPlan.count == 1 ? withPlan.first.flatMap(plan) : nil
    }
    var windowWidth: CGFloat?
    var windowHeight: CGFloat?
    var tabRail: CGFloat = 0
    var aiOpen = false
    /// What the page keeps beside the panels, while the window has it.
    static let pageRoom: CGFloat = 280
    /// The least the page can take; when two panels side by side leave less, they stack in one column.
    static let leastPage: CGFloat = 180

    /// The AI column's room beside the page, with `taken` used by a panel next to it.
    func room(taken: CGFloat = 0) -> CGFloat {
        max(Self.widths.lowerBound, (windowWidth ?? 900) - tabRail - taken - Self.pageRoom)
    }
    /// Notes' height over two AI panels in one column: a third, or less so that each of those keeps the 284 its
    /// head, greeting and field need. Nil with one, which shares the column evenly.
    var heightOverTwo: CGFloat? {
        guard second, let windowHeight else { return nil }
        return min(windowHeight / 3, max(120, windowHeight - 2 * 284))
    }
    /// Notes (or the library's panel) and the AI column, both on the right, don't fit side by side.
    func stacks(settings: NookSettingsService) -> Bool {
        aiOpen && settings.sidebarPosition == .left
            && (windowWidth ?? 900) - tabRail - 2 * Self.widths.lowerBound - 3 * NookDesign.Chrome.pageInset < Self.leastPage
    }
    var primaryWidth = AlborAIColumn.normalWidth
    var secondWidth = AlborAIColumn.normalWidth
    static let widths = AlborAIColumn.widths
}

/// The Claude side of the panel: Connect until Claude Code is installed and signed in, then the chat.
struct AlborClaudePanel<Header: View>: View {
    let header: Header
    var panel = 0
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(TabsController.self) private var tabs
    @State private var connection = AlborYourAI.shared
    @State private var draft = ""
    @State private var dropping = false
    @FocusState private var focused: Bool
    private let ui = AlborAIDisplay()
    @AppStorage(AlborAIAccess.focusOnOpenKey) private var focusOnOpen = true
    /// The answer the pointer is over (its read-aloud button shows).

    @AppStorage private var planID: String
    private var plan: AlborPlan { AlborPlan.of(planID) ?? .claude }
    /// The website fallback chosen in the plan menu (owner, 20 Dec 2026), nil on a plan.
    private var webSite: AlborWebSite? { AlborWebSite.of(planID) }
    private var chat: AlborClaudeChat { AlborClaudeChats.of(windowState.id, panel: panel) }

    init(header: Header, panel: Int = 0) {
        self.header = header
        self.panel = panel
        _planID = AppStorage(wrappedValue: AlborPlan.claude.id, AlborAISource.planKey(panel))
    }

    private var isReady: Bool {
        if case .ready = connection.state(plan) { return plan.ready }
        return false
    }

    var body: some View {
        if let webSite {
            VStack(spacing: 6) {
                if webSite == .custom, AlborWebSite.custom.home == nil {
                    customSitePrompt.frame(maxHeight: .infinity, alignment: .top)
                } else {
                    AlborWebPanelView(site: webSite, window: windowState.id, panel: panel)
                        .clipShape(NookDesign.Radius.shape(NookDesign.Radius.lg))
                        .padding(.horizontal, 8)
                }
            }
            .safeAreaInset(edge: .top) { header }
            .safeAreaPadding(.top, 8)
            .safeAreaPadding(.bottom, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            planBody
        }
    }

    @State private var customAddress = ""

    /// "Other website": the address to use, asked once.
    private var customSitePrompt: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Which website?").font(ui.font(13, .semibold))
            Text("The address of the AI chat site you use, such as chat.mistral.ai.")
                .font(ui.font(11, .medium))
                .foregroundStyle(ui.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Address", text: $customAddress)
                .textFieldStyle(.plain)
                .font(ui.font(13, .medium))
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(NookDesign.Surface.fill, in: NookDesign.Radius.shape(NookDesign.Radius.sm))
                .onSubmit(saveCustom)
                .accessibilityLabel("Website address")
            Button("Open", action: saveCustom).disabled(customAddress.isEmpty)
        }
        .padding(16)
        .alborYourAIBox(in: NookDesign.Radius.shape(NookDesign.Radius.lg))
        .padding(.horizontal, 12)
    }

    private func saveCustom() {
        UserDefaults.standard.set(customAddress.trimmingCharacters(in: .whitespacesAndNewlines), forKey: AlborWebSite.customURLKey)
        customAddress = ""
        // Re-pick so the view reads the new address.
        planID = AlborPlan.claude.id
        planID = AlborWebSite.custom.id
    }

    private var planBody: some View {
        YabChatPane(showingTurns: !chat.entries.isEmpty || chat.working) {
            header
        } turns: {
            if isReady { messages } else {
                AlborConnectCard(plan: plan)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        } composer: {
            if isReady {
                VStack(spacing: 8) {
                    if let approval = chat.approval { AlborApprovalCard(approval: approval, chat: chat) }
                    if let offer = chat.offer { AlborPlanOfferCard(offer: offer, chat: chat, planID: $planID) }
                    if chat.entries.isEmpty && !chat.working { emptyState }
                    inputArea
                }
            }
        }
        .task {
            connection.openPage = { [tabs, windowState] url in
                _ = tabs.open(url: url, in: windowState, placement: .newTab)
            }
            if webSite == nil { chat.use(plan.id) }
            if case .unknown = connection.state(plan) { await connection.look(plan) }
            // The other plans too, so a plan that runs out can offer the next one.
            for other in AlborPlan.all where other != plan {
                if case .unknown = connection.state(other) { await connection.look(other) }
            }
        }
        .onChange(of: planID) { _, id in
            guard AlborPlan.of(id) != nil else { return }
            chat.use(id)
            Task { if case .unknown = connection.state(plan) { await connection.look(plan) } }
        }
        // Focus on open is a setting (Settings › AI › Accessibility): off, the cursor stays where it was.
        .onChange(of: isReady) { _, ready in if ready, focusOnOpen { focused = true } }
        .onChange(of: focused) { _, focused in
            if focused { AlborPanelLayout.of(windowState.id).activePanel = panel }
        }
    }

    // MARK: Chat

    private var messages: some View {
        AlborAITranscript(revision: chat.entries.last.map { $0.id + $0.text }) {
            ForEach(transcriptSections) { section in
                if section.isActivity, !chat.working {
                    DisclosureGroup("Activity") {
                        ForEach(section.entries) { row($0) }
                    }
                    .font(ui.font(11, .medium))
                    .foregroundStyle(ui.secondary)
                    .padding(.horizontal, 12)
                } else if !section.isActivity {
                    ForEach(section.entries) { row($0) }
                }
            }
            if chat.working, chat.entries.last?.kind != .answer {
                HStack(spacing: 8) {
                    AlborBusyMark()
                    Text("\(plan.name) is thinking…").font(ui.font(12)).foregroundStyle(ui.secondary)
                }
                .padding(.horizontal, 12)
                .accessibilityElement(children: .combine)
            }
        }
        .id(chat.savedID)
    }

    /// Keep adjacent tool steps together, with the original order of answers, approval receipts and files.
    private var transcriptSections: [AlborAITranscriptSection] {
        var sections: [AlborAITranscriptSection] = []
        for entry in chat.entries where entry.kind != .step || entry.text != "Remembering" {
            if entry.kind == .step, let last = sections.indices.last, sections[last].isActivity {
                sections[last].entries.append(entry)
            } else {
                sections.append(AlborAITranscriptSection(id: entry.id, isActivity: entry.kind == .step, entries: [entry]))
            }
        }
        return sections
    }

    /// Each entry is one VoiceOver element that says who it is from: "You: …", "Claude: …", "Error: …".
    @ViewBuilder
    private func row(_ entry: AlborChatEntry) -> some View {
        switch entry.kind {
        case .user:
            MessageBubble(message: ChatMessage(role: .user, content: entry.text, timestamp: .now))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("You: \(entry.text)")
        case .answer:
            MessageBubble(
                message: ChatMessage(role: .assistant, content: entry.text, timestamp: .now),
                isStreaming: chat.working && entry.id == chat.entries.last?.id,
                speaker: plan.name
            )
        case .step where entry.text == "Remembering":
            EmptyView()   // the "Remembered: …" line right after says it
        case .step:
            Label { Text(entry.text) } icon: { YabDesign.Symbol(entry.text.hasSuffix("your notes") ? "brain" : "globe", size: 11) }
                .font(ui.font(11, .medium))
                .foregroundStyle(ui.secondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(entry.text)
        case .memory:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label { Text(entry.text) } icon: { YabDesign.Symbol("brain", size: 11) }
                    .font(ui.font(11, .medium))
                    .foregroundStyle(ui.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Forget") { chat.forget(entry.id) }
                    .buttonStyle(.plain)
                    .font(ui.font(11, .semibold))
                    .foregroundStyle(.primary)
                    .accessibilityLabel("Forget: \(entry.text.replacingOccurrences(of: "Remembered: ", with: ""))")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(NookDesign.Surface.fill, in: NookDesign.Radius.shape(NookDesign.Radius.sm))
            .overlay { if ui.increasedContrast { NookDesign.Radius.shape(NookDesign.Radius.sm).strokeBorder(Color.primary.opacity(0.6), lineWidth: 1) } }
            .accessibilityElement(children: .contain)
        case .memoryNotice:
            VStack(alignment: .leading, spacing: 6) {
                Label { Text(entry.text) } icon: { YabDesign.Symbol("brain", size: 11) }
                    .font(ui.font(11, .medium))
                    .foregroundStyle(ui.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Memory settings") { AlborSettingsTab.open(in: windowState, tabs: tabs, page: .ai) }
                    .buttonStyle(.plain)
                    .font(ui.font(11, .semibold))
                    .foregroundStyle(.primary)
                    .accessibilityLabel("Open Memory settings")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(NookDesign.Surface.fill, in: NookDesign.Radius.shape(NookDesign.Radius.sm))
            .overlay { if ui.increasedContrast { NookDesign.Radius.shape(NookDesign.Radius.sm).strokeBorder(Color.primary.opacity(0.6), lineWidth: 1) } }
            .accessibilityElement(children: .contain)
        case .undo:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label { Text(entry.text) } icon: { YabDesign.Symbol("arrow.uturn.backward", size: 11) }
                    .font(ui.font(11, .medium))
                    .foregroundStyle(ui.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if chat.canUndo(entry.id) {
                    Button("Undo") { chat.undo(entry.id) }
                        .buttonStyle(.plain)
                        .font(ui.font(11, .semibold))
                        .foregroundStyle(.primary)
                        .accessibilityLabel("Undo: \(entry.text)")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(NookDesign.Surface.fill, in: NookDesign.Radius.shape(NookDesign.Radius.sm))
            .overlay { if ui.increasedContrast { NookDesign.Radius.shape(NookDesign.Radius.sm).strokeBorder(Color.primary.opacity(0.6), lineWidth: 1) } }
            .accessibilityElement(children: .contain)
        case .picture:
            Label(entry.text, systemImage: "photo")
                .font(ui.font(11, .medium))
                .foregroundStyle(ui.secondary)
        case .artifact:
            Label(entry.text, systemImage: "chart.bar.doc.horizontal")
                .font(ui.font(11, .medium))
                .foregroundStyle(ui.secondary)
        case .file:
            let path = entry.path ?? ""
            let there = !path.isEmpty && FileManager.default.fileExists(atPath: path)
            VStack(alignment: .leading, spacing: 6) {
                Label { Text(entry.text) } icon: { YabDesign.Symbol("doc", size: 11) }
                    .font(ui.font(11, .medium))
                    .foregroundStyle(ui.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if there {
                    HStack(spacing: 12) {
                        Button("Show in Finder") { AlborFileTools.showInFinder(path) }
                            .accessibilityLabel("Show in Finder: \(entry.text)")
                        Button("Open") { AlborFileTools.open(path) }
                            .accessibilityLabel("Open: \(entry.text)")
                    }
                    .buttonStyle(.plain)
                    .font(ui.font(11, .semibold))
                    .foregroundStyle(.primary)
                } else {
                    Text("The file is no longer there.")
                        .font(ui.font(11, .medium))
                        .foregroundStyle(ui.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(NookDesign.Surface.fill, in: NookDesign.Radius.shape(NookDesign.Radius.sm))
            .overlay { if ui.increasedContrast { NookDesign.Radius.shape(NookDesign.Radius.sm).strokeBorder(Color.primary.opacity(0.6), lineWidth: 1) } }
            .accessibilityElement(children: .contain)
        case .note, .error:
            Label(entry.text, systemImage: entry.kind == .error ? "exclamationmark.triangle" : "info.circle")
                .font(ui.font(11, .medium))
                .foregroundStyle(entry.kind == .error ? AnyShapeStyle(NookDesign.Surface.bad) : ui.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(NookDesign.Surface.fill, in: NookDesign.Radius.shape(NookDesign.Radius.sm))
                .overlay { if ui.increasedContrast { NookDesign.Radius.shape(NookDesign.Radius.sm).strokeBorder(Color.primary.opacity(0.6), lineWidth: 1) } }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(entry.kind == .error ? "Error: \(entry.text)" : entry.text)
        }
    }

    private var composerPage: PageSession? {
        guard !chat.isPrivate, let page = tabs.selectedSession(in: windowState),
              ["http", "https"].contains(page.url.scheme ?? "") else { return nil }
        return page
    }

    private var emptyState: some View {
        AlborAIColumnSuggestions(prompts: [
            "Summarize this page", "What should I know about this?", "Find more like this"
        ], page: composerPage) { prompt in
            draft = prompt
            focused = true
        }
    }

    // MARK: Input

    private var inputArea: some View {
        AlborAIComposer(
            words: draft, hasShelf: !chat.attachments.isEmpty, hasContext: composerPage != nil, extraControlWidth: ui.hitSize ?? 30,
            dropping: dropping, focus: { focused = true }
        ) {
            TextField("Ask anything, or give a task…", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(ui.font(13.5))
                .lineLimit(1...8)
                .focused($focused)
                .onSubmit(send)
                .accessibilityLabel("Message to \(plan.name)")
        } leading: {
            if !chat.isPrivate {
                Button(action: pickFiles) {
                    YabDesign.Symbol("plus", size: 15)
                        .frame(width: ui.hitSize ?? 26, height: ui.hitSize ?? 26)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(ui.secondary)
                .accessibilityLabel("Attach files")
                .help("Attach files, or drop them here")
            }
            if let composerPage { AlborAIPageContext(page: composerPage) }
        } trailing: {
            AlborMicButton(surface: .ask) { words in draft += (draft.isEmpty ? "" : " ") + words }
                .frame(minWidth: ui.hitSize, minHeight: ui.hitSize)
            if chat.working || !draft.isEmpty {
                AlborAISendButton(working: chat.working,
                                  enabled: chat.working || !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                    if chat.working { chat.stop() } else { send() }
                }
            }
        } shelf: {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(chat.attachments, id: \.self) { path in
                    HStack(spacing: 6) {
                        YabDesign.Symbol("paperclip", size: 11).accessibilityHidden(true)
                        Text(AlborFileTools.name(of: path)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        Button { chat.detach(path) } label: {
                            YabDesign.Symbol("xmark.circle.fill", size: 12)
                                .frame(minWidth: ui.hitSize, minHeight: ui.hitSize)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(AlborFileTools.name(of: path))")
                    }
                    .font(ui.font(11, .medium))
                    .foregroundStyle(ui.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.07), in: Capsule())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onDrop(of: [.fileURL], isTargeted: $dropping, perform: dropFiles)
        .onAppear { if focusOnOpen { DispatchQueue.main.async { focused = true } } }
    }

    /// Files dropped on the input box become chips (Yab ChatComposer); not in a private window, folders refused in the chat.
    private func dropFiles(_ providers: [NSItemProvider]) -> Bool {
        guard !chat.isPrivate else { return false }
        var taken = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            taken = true
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in chat.attach([url]) }
            }
        }
        return taken
    }

    /// The paperclip: pick files in a panel.
    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "Attach"
        panel.message = "Choose files for \(plan.name) to read."
        guard panel.runModal() == .OK else { return }
        chat.attach(panel.urls)
    }

    private func send() {
        let text = draft
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !chat.working else { return }
        draft = ""
        Task { await chat.send(text) }
    }
}

private struct AlborAITranscriptSection: Identifiable {
    let id: String
    let isActivity: Bool
    var entries: [AlborChatEntry]
}

/// Install and sign-in for one plan, one step at a time.
struct AlborConnectCard: View {
    let plan: AlborPlan
    @State private var connection = AlborYourAI.shared
    @Environment(\.alborSpaceAccent) private var spaceAccent
    @State private var code = ""
    private let ui = AlborAIDisplay()
    /// The room round the box in the old panel; the chat style (the Yab panel's) has none and takes the whole width.
    private let margins: EdgeInsets
    private let style: AlborCardStyle

    init(plan: AlborPlan, margins: EdgeInsets = EdgeInsets(top: 8, leading: 12, bottom: 0, trailing: 12), style: AlborCardStyle = .panel) {
        self.plan = plan
        self.margins = margins
        self.style = style
    }

    private var chat: Bool { style == .chat }
    /// The small words of a step.
    private var stepFont: Font { chat ? ui.font(12.5) : ui.font(11, .medium) }

    var body: some View {
        if chat { chatBody } else { panelBody }
    }

    private var chatBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Connect \(plan.name)")
                .font(ui.font(13.5, .semibold))
                .fixedSize(horizontal: false, vertical: true)
            // Claude and ChatGPT leave out free accounts, which the person can't guess; Gemini's line adds nothing.
            Text("Uses \(plan.tool), \(plan.maker)'s own tool, with the plan you already pay for. No extra cost."
                 + (plan == .gemini ? "" : " \(plan.needs)"))
                .font(ui.font(12.5))
                .lineSpacing(2)
                .foregroundStyle(ui.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 8) { step }
                .padding(.top, 12)
        }
        .modifier(AlborChatCardBox())
    }

    private var panelBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Connect \(plan.name)")
                .font(ui.font(13, .semibold))
            Text("Albor runs \(plan.tool), \(plan.maker)'s own tool, on the plan you already pay for. No extra cost. \(plan.needs)")
                .font(ui.font(12, .medium))
                .foregroundStyle(ui.secondary)
                .fixedSize(horizontal: false, vertical: true)
            step
        }
        .padding(16)
        .alborYourAIBox(in: NookDesign.Radius.shape(NookDesign.Radius.lg))
        .padding(margins)
    }

    @ViewBuilder
    private var step: some View {
        switch connection.state(plan) {
        case .unknown, .looking:
            HStack(spacing: 8) { AlborBusyMark(scale: 0.6); Text("Checking this Mac…").font(stepFont).fixedSize(horizontal: false, vertical: true) }
                .foregroundStyle(ui.secondary)
        case .notInstalled:
            explain("\(plan.tool) isn't on this Mac yet. Albor installs it from \(plan.maker).")
            action("Install \(plan.tool)") { await connection.install(plan) }
        case .installing:
            HStack(spacing: 8) { AlborBusyMark(scale: 0.6); Text("Installing \(plan.tool)…").font(stepFont).fixedSize(horizontal: false, vertical: true) }
                .foregroundStyle(ui.secondary)
        case .installFailed(let why):
            explain("The install didn't finish: \(why) You can run this in Terminal instead:")
            Text(plan.install)
                .font(.system(size: (chat ? 12 : 11) * CGFloat(AlborAIAccess.textScale), design: .monospaced))
                .textSelection(.enabled)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(chat ? AnyShapeStyle(Color.primary.opacity(0.06)) : AnyShapeStyle(NookDesign.Surface.fill),
                            in: NookDesign.Radius.shape(chat ? 8 : NookDesign.Radius.sm))
            action("Check again", second: true) { await connection.look(plan) }
        case .signedOut where plan.signIn.isEmpty:
            explain("\(plan.tool) signs in from Terminal: choose Google when it asks and finish in your browser. If the page shows a code, paste it into the Terminal window, not here. Then click Check again.")
            action("Sign in in Terminal") { await connection.signInInTerminal(plan) }
            action("Check again", second: true) { await connection.look(plan) }
        case .signedOut:
            explain("Sign in to \(plan.name) in the tab that opens. \(plan.tool) keeps the sign-in; Albor never sees it.")
            action("Sign in to \(plan.name)") { await connection.signIn(plan) }
        case .signingIn:
            HStack(spacing: 8) { AlborBusyMark(scale: 0.6); Text("Finish signing in in the new tab…").font(stepFont).fixedSize(horizontal: false, vertical: true) }
                .foregroundStyle(ui.secondary)
            explain("If the page shows a code, paste it here. Don't share it with anyone.")
            HStack(spacing: 8) {
                SecureField("Code from the page", text: $code)
                    .textFieldStyle(.plain)
                    .font(ui.font(13, chat ? .regular : .medium))
                    .padding(.horizontal, 10)
                    .frame(height: chat ? ui.hitSize ?? 28 : 30)
                    .background(chat ? AnyShapeStyle(Color.primary.opacity(0.06)) : AnyShapeStyle(NookDesign.Surface.fill),
                                in: NookDesign.Radius.shape(chat ? 8 : NookDesign.Radius.sm))
                    .onSubmit(submit)
                    .accessibilityLabel("Sign-in code")
                action("Continue") { submit() }
                    .disabled(code.isEmpty)
                    // One word: the field gives up the room, not the button.
                    .fixedSize(horizontal: chat, vertical: false)
            }
            if chat {
                Button { connection.cancelSignIn(plan) } label: { capsule("Cancel", second: true) }
                    .buttonStyle(.plain)
            } else {
                Button("Cancel") { connection.cancelSignIn(plan) }
                    .buttonStyle(.plain)
                    .font(ui.font(11, .medium))
                    .foregroundStyle(ui.secondary)
            }
        case .signInFailed(let why):
            explain(why)
            action("Try again") { await connection.signIn(plan) }
        case .ready where !plan.ready:
            explain("\(plan.name) is signed in. Albor turns its chat on once it has checked that \(plan.tool)'s own command, file and browser tools stay off.")
        case .ready:
            EmptyView()
        }
    }

    private func submit() {
        connection.submitCode(code, for: plan)
        code = ""
    }

    private func explain(_ text: String) -> some View {
        Text(text)
            .font(stepFont)
            .lineSpacing(chat ? 2 : 0)
            .foregroundStyle(ui.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func action(_ title: String, second: Bool = false, _ run: @escaping () async -> Void) -> some View {
        Button { Task { await run() } } label: {
            if chat {
                capsule(title, second: second)
            } else {
                Text(title)
                    .font(ui.font(13, .semibold))
                    .padding(.horizontal, 14)
                    .frame(height: ui.capsuleHeight)
                    .background(NookDesign.Surface.action(accent: spaceAccent), in: Capsule(style: .continuous))
                    .foregroundStyle(NookDesign.Surface.onAction(accent: spaceAccent))
                    .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    /// The chat style's button: 28 pt (44 with larger buttons), growing when its words wrap.
    private func capsule(_ title: String, second: Bool) -> some View {
        Text(title)
            .font(ui.font(13, .semibold))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .frame(minHeight: ui.hitSize ?? 28)
            .background(second ? AnyShapeStyle(Color.primary.opacity(0.1))
                               : AnyShapeStyle(NookDesign.Surface.action(accent: spaceAccent)),
                        in: Capsule(style: .continuous))
            .foregroundStyle(second ? AnyShapeStyle(.primary) : AnyShapeStyle(NookDesign.Surface.onAction(accent: spaceAccent)))
            .contentShape(Capsule())
    }
}

/// A risky action waiting in the chat (owner, 19 Dec 2026): what Claude wants to do, where, and the
/// person's answer. Return allows and Esc says no (accessibility, 20 Dec 2026), but only while this card
/// is showing: it is in the view tree only then, so the keys do nothing the rest of the time.
struct AlborApprovalCard: View {
    let approval: AlborClaudeChat.Approval
    let chat: AlborClaudeChat
    @Environment(\.alborSpaceAccent) private var spaceAccent
    private let ui = AlborAIDisplay()
    /// VoiceOver's cursor goes to the card when it appears, so the question is heard at once.
    private var provider: String { AlborPlan.of(chat.plan)?.name ?? "Your AI" }
    @AccessibilityFocusState private var cardFocused: Bool
    @FocusState private var keyFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label { Text("\(provider) wants to") } icon: { YabDesign.Symbol("hand.raised", size: 11) }
                .font(ui.font(11, .medium))
                .foregroundStyle(ui.secondary)
            Text(approval.action)
                .font(ui.font(13, .semibold))
                .fixedSize(horizontal: false, vertical: true)
            if !approval.lines.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(approval.lines.prefix(12).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(ui.font(11, .medium))
                            .foregroundStyle(ui.secondary)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if approval.lines.count > 12 {
                        Text("and \(approval.lines.count - 12) more")
                            .font(ui.font(11, .medium))
                            .foregroundStyle(ui.secondary)
                    }
                }
            }
            if !approval.text.isEmpty {
                ScrollView {
                    Text(approval.text)
                        .font(ui.font(11, .medium))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 180)
                .fixedSize(horizontal: false, vertical: approval.text.count < 300 && !approval.text.contains("\n"))
            }
            if !approval.site.isEmpty {
                Text("on \(approval.site)")
                    .font(ui.font(11, .medium))
                    .foregroundStyle(ui.secondary)
            }
            if let choice = approval.choice {
                HStack(spacing: 14) {
                    Spacer()
                    Button("Never on this site") { chat.answer(.never) }
                    if choice.canAlways { Button("Always on this site") { chat.answer(.always) } }
                }
                .buttonStyle(.plain)
                .font(ui.font(11, .medium))
                .foregroundStyle(ui.secondary)
            }
            HStack(spacing: 8) {
                Spacer()
                Button { chat.answer(false) } label: {
                    Text("Don't allow")
                        .font(ui.font(13, .semibold))
                        .padding(.horizontal, 14)
                        .frame(height: ui.capsuleHeight)
                        .background(NookDesign.Surface.fill, in: Capsule(style: .continuous))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Don't allow")
                Button { chat.answer(true) } label: {
                    Text("Allow")
                        .font(ui.font(13, .semibold))
                        .padding(.horizontal, 14)
                        .frame(height: ui.capsuleHeight)
                        .background(NookDesign.Surface.action(accent: spaceAccent), in: Capsule(style: .continuous))
                        .foregroundStyle(NookDesign.Surface.onAction(accent: spaceAccent))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Allow")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .alborYourAIBox(in: NookDesign.Radius.shape(NookDesign.Radius.lg))
        .padding(.horizontal, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(provider) wants to \(approval.action)" + (approval.site.isEmpty ? "" : " on \(approval.site)")
                            + (approval.lines.isEmpty ? "" : ". " + approval.lines.prefix(12).joined(separator: ". "))
                            + (approval.text.isEmpty ? "" : ". " + approval.text))
        .accessibilityFocused($cardFocused)
        // Return allows only while the card itself has the keyboard (Tab to it), never from the chat box:
        // a Return meant to send a message must not approve a risky action. Esc anywhere is "Don't allow".
        .focusable()
        .focused($keyFocused)
        .onKeyPress(.return) { chat.answer(true); return .handled }
        // "Needs your OK" is announced by the chat when the question is asked (AlborClaudeChat.askApproval).
        .onAppear { cardFocused = true }
    }
}

/// The plan ran out and another is ready (owner, 19 Dec 2026): ask, don't switch alone.
struct AlborPlanOfferCard: View {
    let offer: AlborClaudeChat.Offer
    let chat: AlborClaudeChat
    @Binding var planID: String
    @Environment(\.alborSpaceAccent) private var spaceAccent
    private let ui = AlborAIDisplay()
    @FocusState private var keyFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Continue on \(offer.to.name)?")
                .font(ui.font(13, .semibold))
            Text("\(offer.to.name) gets this conversation and your last message.")
                .font(ui.font(11, .medium))
                .foregroundStyle(ui.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Spacer()
                Button { chat.dismissOffer() } label: {
                    Text("Not now")
                        .font(ui.font(13, .semibold))
                        .padding(.horizontal, 14)
                        .frame(height: ui.capsuleHeight)
                        .background(NookDesign.Surface.fill, in: Capsule(style: .continuous))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Not now")
                Button {
                    planID = offer.to.id
                    Task { await chat.acceptOffer() }
                } label: {
                    Text("Continue")
                        .font(ui.font(13, .semibold))
                        .padding(.horizontal, 14)
                        .frame(height: ui.capsuleHeight)
                        .background(NookDesign.Surface.action(accent: spaceAccent), in: Capsule(style: .continuous))
                        .foregroundStyle(NookDesign.Surface.onAction(accent: spaceAccent))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Continue")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .alborYourAIBox(in: NookDesign.Radius.shape(NookDesign.Radius.lg))
        .padding(.horizontal, 8)
        .accessibilityElement(children: .contain)
        // Return continues only while the card has the keyboard, so a Return in the chat box still sends.
        .focusable()
        .focused($keyFocused)
        .onKeyPress(.return) {
            planID = offer.to.id
            Task { await chat.acceptOffer() }
            return .handled
        }
        .onAppear {
            AlborAIAccess.announce("Plan limit reached. Continue on \(offer.to.name)?")
        }
    }
}
