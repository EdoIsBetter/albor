// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSelectionCard.swift
//  Albor
//
//  The result card of a selection command, over the page near the selection. The look is Your AI's approval
//  card (box, padding 12, capsule buttons); the states and words (Rewriting…, Replaced + Undo, Nothing to
//  change, Result with Copy) follow Yab's SelectionDock.swift (Apache-2.0). See THIRD_PARTY_NOTICES.md.
//

import NookDesign
import NookWeb
import SwiftUI

/// Over the web content area (WebsiteView): draws the card when this window's run belongs to the page shown.
struct AlborSelectionCardHost: View {
    let session: PageSession
    let window: UUID
    @State private var run: AlborSelectionRun

    init(session: PageSession, window: UUID) {
        self.session = session
        self.window = window
        _run = State(initialValue: AlborSelectionRun.of(window))
    }

    var body: some View {
        GeometryReader { area in
            if run.stage != .closed, run.itemID == session.itemID {
                AlborSelectionCard(run: run, area: area.size)
                    .position(position(in: area.size))
                    .transition(.opacity)
            }
        }
        // Leaving the page (a new address) or the tab closes it.
        .onChange(of: session.url) { _, _ in AlborSelectionRun.closeCards(on: session.itemID) }
        .onDisappear { AlborSelectionRun.closeCards(on: session.itemID) }
    }

    /// Below the selection, or above when it would run off the bottom; clamped inside the page.
    private func position(in size: CGSize) -> CGPoint {
        let width = AlborSelectionCard.width(for: run, area: size)
        let height = AlborSelectionCard.estimatedHeight(for: run)
        let rect = run.snapshot?.rect ?? .zero
        let zoom = run.zoom
        let gap = NookDesign.Spacing.md
        var x = rect.minX * zoom + width / 2
        x = min(max(x, width / 2 + gap), max(width / 2 + gap, size.width - width / 2 - gap))
        var y = rect.maxY * zoom + gap + height / 2
        if y + height / 2 > size.height - gap { y = rect.minY * zoom - gap - height / 2 }
        y = min(max(y, height / 2 + gap), max(height / 2 + gap, size.height - height / 2 - gap))
        return CGPoint(x: x, y: y)
    }
}

struct AlborSelectionCard: View {
    let run: AlborSelectionRun
    let area: CGSize
    @Environment(\.alborSpaceAccent) private var spaceAccent
    private let ui = AlborAIDisplay()

    static func width(for run: AlborSelectionRun, area: CGSize) -> CGFloat {
        let wide = run.stage == .result || run.stage == .chooseProvider || (run.stage == .failed && !run.noChange)
        // Min 160, max 456 (Yab's dock); the small states hug their words.
        let full = max(160, min(456, area.width - 24))
        return wide ? full : min(full, run.stage == .running ? 220 : 240)
    }

    /// A close guess, to place the card before it is measured: text height up to the scroll limit.
    static func estimatedHeight(for run: AlborSelectionRun) -> CGFloat {
        switch run.stage {
        case .result, .failed:
            if run.noChange { return 56 }
            let lines = max(1, min(14, run.output.count / 52 + 1 + run.output.filter { $0 == "\n" }.count))
            return 24 + CGFloat(lines) * 18 + 56 + (run.offersAgent ? 36 : 0)
        case .chooseProvider: return 112
        default: return 56
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.md) {
            switch run.stage {
            case .running: running
            case .chooseProvider: providerPicker
            case .result: result
            case .failed: failed
            case .receipt: receipt
            case .closed: EmptyView()
            }
        }
        .padding(NookDesign.Spacing.lg)
        .frame(width: Self.width(for: run, area: area), alignment: .leading)
        .modifier(AlborSelectionBox(shape: shape))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("selection-command-card")
    }

    private var shape: some InsettableShape { NookDesign.Radius.shape(NookDesign.Radius.lg) }

    // MARK: States

    private var running: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.md) {
            HStack(spacing: NookDesign.Spacing.md) {
                ProgressView().controlSize(.small)
                Text(run.runningWords).font(ui.font(13, .semibold))
                Spacer(minLength: NookDesign.Spacing.md)
                pill("Stop", filled: false) { run.stop() }
            }
            if !run.output.isEmpty, !(run.command?.rewrites(editable: run.snapshot?.editable == true) ?? false) {
                answer(run.output).lineLimit(4)
            }
        }
    }

    private var providerPicker: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.md) {
            header("Choose an AI")
            Text("Albor will send the selected text to the AI you choose.")
                .font(ui.font(13))
                .foregroundStyle(ui.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: NookDesign.Spacing.md) {
                ForEach(run.providerChoices) { plan in
                    pill(plan.name, filled: false) { run.chooseProvider(plan) }
                }
            }
        }
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.md) {
            header(run.command?.menuTitle ?? "Result")
            ScrollView { answer(run.output).frame(maxWidth: .infinity, alignment: .leading) }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 220)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: NookDesign.Spacing.md) {
                Spacer(minLength: 0)
                pill("Continue in chat", filled: false) { run.continueInChat() }
                pill("Copy", filled: true) { run.copy() }
            }
        }
    }

    private var failed: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.md) {
            if run.noChange {
                HStack(spacing: NookDesign.Spacing.md) {
                    Text("Nothing to change").font(ui.font(13, .semibold))
                    Spacer(minLength: 0)
                    close
                }
            } else {
                header("Couldn\u{2019}t finish")
                Text(run.error)
                    .font(ui.font(13))
                    .foregroundStyle(ui.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !run.output.isEmpty { ScrollView { answer(run.output) }.frame(maxHeight: 160).fixedSize(horizontal: false, vertical: true) }
                HStack(spacing: NookDesign.Spacing.md) {
                    Spacer(minLength: 0)
                    if run.offersAgent { pill("Use Your AI", filled: false) { run.useAgent() } }
                    if !run.output.isEmpty { pill("Copy", filled: true) { run.copy() } }
                }
            }
        }
    }

    private var receipt: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            Image(systemName: "checkmark").font(ui.font(12, .semibold)).foregroundStyle(ui.secondary)
            Text(run.receipt).font(ui.font(13, .semibold))
            Spacer(minLength: NookDesign.Spacing.md)
            if run.canUndo { pill("Undo", filled: false) { run.undo() } }
        }
    }

    // MARK: Pieces

    private func header(_ title: String) -> some View {
        HStack(spacing: NookDesign.Spacing.md) {
            Text(title).font(ui.font(11, .medium)).foregroundStyle(ui.secondary).lineLimit(1)
            Spacer(minLength: 0)
            close
        }
    }

    private var close: some View {
        Button { run.close() } label: {
            Image(systemName: "xmark")
                .font(ui.font(11, .semibold))
                .foregroundStyle(ui.secondary)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
    }

    /// The words, markdown, selectable.
    private func answer(_ text: String) -> some View {
        Text((try? AttributedString(markdown: text, options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text))
            .font(ui.font(13))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pill(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(ui.font(13, .semibold))
                .padding(.horizontal, 14)
                .frame(height: ui.capsuleHeight)
                .background(filled ? NookDesign.Surface.action(accent: spaceAccent) : NookDesign.Surface.fill, in: Capsule(style: .continuous))
                .foregroundStyle(filled ? NookDesign.Surface.onAction(accent: spaceAccent) : Color.primary)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// The soft control fill, or with Reduce Transparency a solid surface, and with Increase Contrast a visible
/// border: the same box as Your AI's cards.
private struct AlborSelectionBox<S: InsettableShape>: ViewModifier {
    let shape: S
    private let ui = AlborAIDisplay()

    func body(content: Content) -> some View {
        Group {
            if ui.reduceTransparency {
                content.background(shape.fill(NookDesign.Surface.raised))
                    .overlay(shape.strokeBorder(NookDesign.Surface.hairline, lineWidth: NookDesign.Size.hairlineWidth))
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
            } else {
                content.nookFloatingSurface(in: shape)   // Albor (owner, 23 Dec 2026): Liquid Glass
            }
        }
        .overlay(shape.strokeBorder(Color.primary.opacity(ui.increasedContrast ? 0.6 : 0), lineWidth: 1))
    }
}
