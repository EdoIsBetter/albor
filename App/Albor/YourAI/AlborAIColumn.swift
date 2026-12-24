// Licensed under GPL-3.0. See LICENSE.
// Adapted from Yab (Apache-2.0): ChatColumn.swift (ChatLook, ChatHead),
// ChatComposer.swift (field and long), FieldViews.swift (FieldGlass),
// ChatMotion.swift (MessageBubble), AgentFace.swift (Eyes), and
// ChatProjectViews.swift (ChatListRowBody). See THIRD_PARTY_NOTICES.md.

import AlborYabPanel
import SwiftUI
import YabDesign
import NookDesign
import NookUI
import NookWeb

private typealias AlborYabPalette = YabDesign.Palette
typealias AlborAIFieldGlass<S: InsettableShape> = YabFieldGlass<S>

enum AlborAIColumn {
    static let normalWidth = YabPanelLook.normal
    static let widths = YabPanelLook.least...YabPanelLook.most
    static let turnsInset = YabPanelLook.turnsInset
    static let fieldInset = YabPanelLook.fieldInset
    static let face: CGFloat = 44
    static let name: CGFloat = 44
    static let leastName: CGFloat = 160
    static let top: CGFloat = 16
    static let quick = YabDesign.Motion.chatQuick
    static let arrival = YabDesign.Motion.chatIn
}

/// ChatSuggestions sits just above the field. Albor supplies its explicit prompt suggestions.
struct AlborAIColumnSuggestions: View {
    let prompts: [String]
    var page: PageSession?
    var choose: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(prompts.enumerated()), id: \.element) { index, idea in
                AlborYabChatIdea(page: page, words: idea, order: index, rise: true) {
                    choose(idea)
                }
            }
        }
        .padding(.horizontal, AlborAIColumn.fieldInset)
        .padding(.bottom, 4)
    }
}

private struct AlborYabChatIdea: View {
    let page: PageSession?
    let words: String

    let order: Int
    /// Coming in now, not standing already.
    let rise: Bool
    let pick: () -> Void
    @State private var over = false
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Button(action: pick) {
            HStack(alignment: .top, spacing: 10) {
                AlborAIPageMark(page: page).padding(.top, 2)

                Text(words)
                    .font(.system(size: 13.5))
                    .foregroundStyle(AlborYabPalette.ink.opacity(0.85))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }

            // The mark starts where the field's words do (its 12 in an
            // opened field), the placeholder right under it.
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(AlborYabPalette.ink.opacity(over ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { over = $0 }
        .opacity(shown || !rise ? 1 : 0)
        .offset(y: shown || !rise ? 0 : 6)
        .onAppear {
            guard rise, !shown else { return }
            if still { shown = true; return }
            withAnimation(AlborAIColumn.arrival.delay(Double(order) * 0.04)) { shown = true }
        }
    }
}

struct AlborAIHeadButton: ButtonStyle {
    private let ui = AlborAIDisplay()

    func makeBody(configuration: Configuration) -> some View {
        let size: YabDesign.ButtonSize = ui.hitSize == nil ? .large : .hero
        YabButtonStyle.yab(.glass, size, icon: .round).makeBody(configuration: configuration)
    }
}

struct AlborAIProviderFace: View {
    let symbol: String?
    var size: CGFloat = AlborAIColumn.face
    var working = false

    var body: some View {
        Group {
            if let symbol {
                Image(systemName: symbol).font(.system(size: size * 0.39, weight: .medium))
            } else {
                ZStack {
                    Circle()
                        .strokeBorder(AlborYabPalette.ink, lineWidth: 1.4)
                        .padding(size * 0.08)
                    AlborYabEyes(gaze: working ? CGPoint(x: 0.48, y: -0.5) : .zero, open: 1, tick: 0)
                        .stroke(AlborYabPalette.ink, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                }
                .frame(width: size * 56 / 88, height: size * 56 / 88)
            }
        }
        .frame(width: size, height: size)
        .background { AlborAIFieldGlass(shape: Circle(), head: true) }
        .accessibilityHidden(true)
    }
}

private struct AlborYabEyes: Shape {
    var gaze: CGPoint
    var open: CGFloat
    var tick: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(gaze.x, gaze.y), AnimatablePair(open, tick)) }
        set {
            gaze = CGPoint(x: newValue.first.first, y: newValue.first.second)
            open = newValue.second.first
            tick = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 24
        let half = 1.25 * max(0.08, open)
        let dx = gaze.x * 2.3, dy = gaze.y * 2
        func mix(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            CGPoint(x: rect.minX + (a.x + (b.x - a.x) * tick) * k, y: rect.minY + (a.y + (b.y - a.y) * tick) * k)
        }
        // Eyes at 9.5 and 14.5, their middles at 11; the tick's corner at
        // (10.7, 15.5), its short end at (7.5, 12.3), its long end at (16.8, 9).
        let left = (top: CGPoint(x: 9.5 + dx, y: 11 + dy - half), foot: CGPoint(x: 9.5 + dx, y: 11 + dy + half))
        let right = (top: CGPoint(x: 14.5 + dx, y: 11 + dy - half), foot: CGPoint(x: 14.5 + dx, y: 11 + dy + half))
        var path = Path()
        path.move(to: mix(left.top, CGPoint(x: 7.5, y: 12.3)))
        path.addLine(to: mix(left.foot, CGPoint(x: 10.7, y: 15.5)))
        path.move(to: mix(right.foot, CGPoint(x: 10.7, y: 15.5)))
        path.addLine(to: mix(right.top, CGPoint(x: 16.8, y: 9)))
        return path
    }
}

/// ChatComposer's one-line field opens into two rows. The input keeps its position
/// in the view tree while controls move below it, so editing and dictation keep their focus.
struct AlborAIComposer<Input: View, Leading: View, Trailing: View, Shelf: View>: View {
    let words: String
    var hasShelf = false
    var hasContext = false
    var extraControlWidth: CGFloat = 0
    var dropping = false
    var focus: () -> Void
    @ViewBuilder let input: () -> Input
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing
    @ViewBuilder let shelf: () -> Shelf
    private let ui = AlborAIDisplay()

    var body: some View {
        YabChatComposer(words: words, hasShelf: hasShelf, hasContext: hasContext,
                        extraControlWidth: extraControlWidth, textScale: ui.textScale, dropping: dropping, focus: focus,
                        input: input, leading: leading, trailing: trailing, shelf: shelf)
    }
}

struct AlborAISendButton: View {
    var working = false
    let enabled: Bool
    let action: () -> Void
    private let ui = AlborAIDisplay()

    var body: some View {
        Button(action: action) {
            Image(systemName: working ? "stop.fill" : "arrow.up")
                .font(.system(size: working ? 10 : 13, weight: .semibold))
                .frame(width: ui.hitSize ?? 26, height: ui.hitSize ?? 26)
                .foregroundStyle(enabled ? Color.white : Color.secondary)
                .background(enabled ? Color.accentColor : Color.primary.opacity(0.07), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(working ? "Stop" : "Send")
        .help(working ? "Stop" : "Send")
    }
}

/// Follow the latest turn until the reader scrolls away, as Yab's ChatTranscript does.
struct AlborAITranscript<Content: View>: View {
    let revision: String?
    @ViewBuilder let content: () -> Content
    @State private var follow = true
    @State private var interactive = false
    private let ui = AlborAIDisplay()
    private static var end: String { "albor-ai-transcript-end" }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    content()
                    Color.clear.frame(height: 1).id(Self.end).accessibilityHidden(true)
                }
                .padding(.horizontal, AlborAIColumn.turnsInset)
                .padding(.top, 6)
                .padding(.bottom, 18)
            }
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(.top, for: .alignment)
            .onScrollPhaseChange { _, phase in
                interactive = phase == .tracking || phase == .interacting || phase == .decelerating
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentSize.height - geometry.visibleRect.maxY <= 56
            } action: { _, nearBottom in
                if interactive { follow = nearBottom }
            }
            .onChange(of: revision) { _, _ in
                if follow { reader.scrollTo(Self.end, anchor: .bottom) }
            }
            .overlay(alignment: .bottomTrailing) {
                if !follow {
                    Button {
                        follow = true
                        withAnimation(ui.reduceMotion ? nil : AlborAIColumn.quick) { reader.scrollTo(Self.end, anchor: .bottom) }
                    } label: { YabDesign.Symbol("arrow.down", size: 13) }
                    .buttonStyle(AlborAIHeadButton())
                    .accessibilityLabel("Go to latest message")
                    .padding(AlborAIColumn.fieldInset)
                }
            }
        }
    }
}

/// The settings reached from the column use the existing Albor controls and preference keys.
struct AlborAIPanelSettings: View {
    private enum Page: String, CaseIterable {
        case general = "General", commands = "Commands", memory = "Memory"
    }

    var openFullSettings: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var page: Page = .general
    @AppStorage(AlborControlLevel.key) private var level = AlborControlLevel.default.rawValue
    @AppStorage(AlborAIAccess.textScaleKey) private var scale = 1.0
    @AppStorage(AlborAIAccess.boldKey) private var bold = false
    @AppStorage(AlborAIAccess.largeButtonsKey) private var large = false
    @AppStorage(AlborAIAccess.focusOnOpenKey) private var focus = true
    @AppStorage(AlborAIAccess.escClosesKey) private var escape = true
    @AppStorage(AlborAIAccess.announceKey) private var announce = true
    @AppStorage(AlborAIAccess.sendPageInfoKey) private var pageInfo = true

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("AI Settings").font(.system(size: 20, weight: .semibold))
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(AlborAIColumn.fieldInset)

            Picker("Settings", selection: $page) {
                ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .padding(.horizontal, AlborAIColumn.fieldInset)

            Form {
                switch page {
                case .general:
                    Section("Control") {
                        Picker("What the AI may do on its own", selection: $level) {
                            ForEach(AlborControlLevel.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                        }
                        Text("It still asks before it sends, pays or deletes, unless you set a rule for a site or a payment limit.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Toggle("Send the page’s address and title", isOn: $pageInfo)
                    }
                    Section("Accessibility") {
                        LabeledContent("Chat text size") {
                            Slider(value: $scale, in: AlborAIAccess.textScales, step: 0.05)
                                .accessibilityLabel("Chat text size")
                            Text(scale, format: .percent.precision(.fractionLength(0)))
                                .monospacedDigit()
                                .frame(width: 46, alignment: .trailing)
                        }
                        Toggle("Bold text", isOn: $bold)
                        Toggle("Larger buttons", isOn: $large)
                        Toggle("Focus the chat box when opening", isOn: $focus)
                        Toggle("Esc closes the panel", isOn: $escape)
                        Toggle("Announce activity with VoiceOver", isOn: $announce)
                    }
                    Button("Open Full AI Settings…", action: openFullSettings)
                case .commands:
                    AlborSelectionSettingsSection()
                case .memory:
                    AlborMemorySection()
                }
            }
            .formStyle(.grouped)
        }
        .frame(minWidth: 520, idealWidth: 560, minHeight: 470, idealHeight: 540)
    }
}

// Yab ChatProjectViews.swift, ChatListRowBody.
struct AlborYabChatListRowBody<Face: View>: View {
    let title: String
    let when: String
    let working: Bool
    let preview: String
    let unread: Bool
    var pinned = false
    @ViewBuilder let face: () -> Face
    private let ui = AlborAIDisplay()

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                if unread {
                    Circle().fill(Color.accentColor).frame(width: 9, height: 9) // design: Messages' unread dot
                        .accessibilityLabel("New")
                }
            }
            .frame(width: 10)
            face()
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title)
                        .font(ui.font(13.5, .semibold))
                        .lineLimit(1)
                    if pinned {
                        YabDesign.Symbol("pin.fill", size: 9)
                            .foregroundStyle(AlborYabPalette.muted)
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 2) {
                        Text(when)
                        YabDesign.Symbol("chevron.right", size: 10)
                    }
                    .font(ui.font(12))
                    .foregroundStyle(working ? Color.green : AlborYabPalette.faint)
                }
                if !preview.isEmpty {
                    Text(preview)
                        .font(ui.font(13))
                        .foregroundStyle(AlborYabPalette.faint)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .padding(.trailing, 8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) {
                Rectangle().fill(AlborYabPalette.hairline).frame(height: 0.5) // design: Messages' row rule, under the words only
            }
        }
        .padding(.leading, 6) // design: Messages' row, the dot's room at the edge
        .padding(.trailing, 12) // design: Messages' row, when and its chevron in from the edge
        .frame(height: 74)
        .contentShape(Rectangle())
    }
}


struct AlborAIPageMark: View {
    let page: PageSession?
    @Environment(\.displayScale) private var scale

    var body: some View {
        Group {
            if let page, page.hasFavicon, let bitmap = page.faviconBitmap {
                AlborSharpFavicon(bitmap: bitmap, scale: scale)
            } else {
                Image(systemName: page == nil ? "text.bubble" : "globe")
                    .font(.system(size: 13))
                    .foregroundStyle(AlborYabPalette.muted)
            }
        }
        .frame(width: 14, height: 14)
        .accessibilityHidden(true)
    }
}

/// Keep the same tab caption that the browser already shows. The chip is visual context;
/// Albor's existing page and permission checks still gate what a provider can read.
struct AlborAIPageContext: View {
    let page: PageSession

    var body: some View {
        let title = page.title.isEmpty ? (page.url.host ?? "Current tab") : page.title
        AlborYabPageChip(words: title, shrinks: true) {
            AlborAIPageMark(page: page)
        }
            .accessibilityLabel("Current tab: \(title)")
            .help("Current tab")
    }
}

private struct AlborYabPageChip<Mark: View>: View {
    let words: String
    var shrinks = false
    @ViewBuilder let mark: Mark
    @State private var over = false

    var body: some View {
        HStack(spacing: 6) {
            mark.frame(width: 14, height: 14)
            label
        }
        .font(.system(size: 12))
        .foregroundStyle(AlborYabPalette.ink.opacity(0.75))
        .padding(.leading, 6) // design: the mark in the capsule's round end
        .padding(.trailing, 8)
        .frame(height: 24)
        .background(AlborYabPalette.ink.opacity(over ? 0.09 : 0.05), in: Capsule())
        .contentShape(Capsule())
        .onHover { over = $0 }
    }

    @ViewBuilder private var label: some View {
        let line = Text(words).lineLimit(1).frame(maxWidth: 190, alignment: .leading)
        if shrinks { line } else { line.fixedSize(horizontal: true, vertical: false) }
    }
}
