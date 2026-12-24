import AppKit
import SwiftUI

// The chat's own lines in a turn, read from the provider stream:
// neither your words nor the agent's, so never a
// bubble. A divider where the context was compacted, a quiet line (you
// stopped it, a model switched, a background task done, another
// session's message), where it stands (out of room), an error, a notice,
// the files it sent you; its thoughts folded; a subagent's report; text
// you pasted, as a chip.

/// One of the chat's own lines (ChatItem.notes), by its name.
struct ChatNote: View {
    let item: ChatItem
    /// Albor host hook: for a file line's card: the panel it is in, and the turn's files (← and → in Quick Look).
    let browser: Browser
    var files: [String] = []
    /// Albor host hook: the turn's pictures, the same way.
    var pictures: [String] = []

    var body: some View {
        switch item.name {
        case "compacted":
            // A thin divider across the turn, never a message.
            HStack(spacing: 8) {
                Rectangle().fill(Palette.hairline).frame(height: 1)
                Text("Context compacted")
                    .chatFont(11.5)
                    .foregroundStyle(Palette.muted)
                    .fixedSize()
                Rectangle().fill(Palette.hairline).frame(height: 1)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        case "status":
            HStack(spacing: 8) {
                Circle().fill(Palette.muted).frame(width: 6, height: 6)
                Text(item.text)
                    .chatFont(13)
                    .foregroundStyle(Palette.ink.opacity(0.75))
            }
            .padding(.leading, MessageBubble.words)
            .pointerTip(item.extra?["raw"] ?? item.text)
        case "error":
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                StepMark(art: .fail, tint: ButtonCSS.danger)
                    .frame(width: 14, height: 14)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.text)
                        .chatFont(13)
                        .foregroundStyle(Palette.ink)
                    if let raw = item.extra?["raw"], raw != item.text {
                        Text(raw)
                            .chatFont(12)
                            .foregroundStyle(Palette.muted)
                            .lineLimit(2)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(.leading, MessageBubble.words)
        case "sent":
            ChatSent(item: item)
                .padding(.leading, MessageBubble.words)
        case "note" where AlborHost.isOn && item.extra?[AlborHost.madePicture] != nil:
            // Albor host hook: a picture the AI made, shown where it was made.
            AlborPictureView(browser: browser, item: item.id, path: item.extra?[AlborHost.madePicture] ?? "", group: pictures)
                .padding(.leading, MessageBubble.words)
        case "note" where AlborHost.isOn && item.extra?[AlborHost.savedFile] != nil:
            // Albor host hook: a file it saved, as Yab's file card with the line's buttons under it.
            let path = item.extra?[AlborHost.savedFile] ?? ""
            ChatFileCard(path: path, group: files, albor: .init(buttons: AlborHost.line(for: item.id)?.buttons ?? []) {
                AlborHost.look(path, of: files, in: browser)
            })
            .padding(.leading, MessageBubble.words)
        default:
            // "note" and "notice": one quiet line.
            // Albor host hook: a line from Albor can carry buttons (Undo; Forget).
            let line = AlborHost.line(for: item.id)
            Group {
                if let buttons = line?.buttons, buttons.count > 1 {
                    // Beside the words when all fits on one line, else under them.
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            noteWords.fixedSize()
                            ForEach(buttons.indices, id: \.self) { AlborLineButtonView(button: buttons[$0]) }
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            noteWords
                            WrapRow(spacing: 8) { ForEach(buttons.indices, id: \.self) { AlborLineButtonView(button: buttons[$0]) } }
                        }
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        noteWords
                        if let only = line?.buttons.first { AlborLineButtonView(button: only) }
                    }
                }
            }
            .padding(.leading, MessageBubble.words)
        }
    }

    private var noteWords: some View {
        Text(item.text)
            .chatFont(12.5)
            .foregroundStyle(item.extra?["failed"] != nil ? ButtonCSS.danger : Palette.muted)
            .lineLimit(item.name == "notice" ? 3 : AlborHost.line(for: item.id) == nil ? 2 : 6) // Albor host hook
            .truncationMode(.tail)
            .textSelection(.enabled)
    }

}

/// Albor host hook: one button of a line, under its words or its file card.
struct AlborLineButtonView: View {
    let button: AlborHost.LineButton

    var body: some View {
        Button(button.title, action: button.run)
            .buttonStyle(.yab(.secondary, .small))
            .focusable(false)
            .fixedSize()
    }
}

/// Albor host hook: views in a row, the next line begun when one no longer fits.
struct WrapRow: Layout {
    let spacing: CGFloat
    /// Between the lines, when not the same as between the views.
    var lines: CGFloat? = nil

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(in: proposal.width ?? .infinity, subviews)
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(in: bounds.width, subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(in width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        return subviews.map { subview in
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += row + (lines ?? spacing); row = 0 }
            let frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
            x += size.width + spacing
            row = max(row, size.height)
            return frame
        }
    }
}

/// What it sent you with SendUserFile: its caption, and each file not a
/// picture as a chip that opens it. Its pictures stand under the turn.
private struct ChatSent: View {
    let item: ChatItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !item.text.isEmpty {
                Text(item.text)
                    .chatFont(13)
                    .foregroundStyle(Palette.ink.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            let files = (item.extra?["files"] ?? "").split(separator: "\n").map(String.init)
            if !files.isEmpty { ChatFileCards(paths: files) }
        }
    }
}

/// Its thoughts, folded: "Thought for 12s", their words when opened.
struct ChatThought: View {
    let items: [ChatItem]
    @State private var open = false
    @Environment(\.accessibilityReduceMotion) private var still

    /// How long it thought, all told, in seconds.
    static func seconds(_ items: [ChatItem]) -> Double {
        items.reduce(0) { $0 + (Double($1.extra?["ms"] ?? "") ?? 0) } / 1000
    }

    /// "Thought for 12s", or "Thought" with no time kept.
    static func words(_ items: [ChatItem]) -> String {
        let seconds = seconds(items)
        return seconds >= 1 ? "Thought for " + Chat.span(seconds) : "Thought"
    }

    var body: some View {
        let text = items.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n\n")
        VStack(alignment: .leading, spacing: 4) {
            let line = HStack(spacing: 6) {
                Text(Self.words(items))
                if !text.isEmpty {
                    Symbol("chevron.right", size: 9.5, weight: .semibold)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
            }
            .chatFont(13)
            .foregroundStyle(Palette.muted)
            .contentShape(Rectangle())
            if text.isEmpty {
                line
            } else {
                Button { withAnimation(still ? nil : Motion.chatQuick) { open.toggle() } } label: { line }
                    .buttonStyle(.plain)
                    .keyTip(open ? "Hide its thinking" : "Show its thinking")
                    .accessibilityValue(open ? "Expanded" : "Collapsed")
            }
            if open, !text.isEmpty {
                Text(AgentAnswer.rich(text))
                    .chatFont(12.5)
                    .foregroundStyle(Palette.muted)
                    .chatLineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .transition(.opacity)
            }
        }
        .padding(.leading, MessageBubble.words)
    }
}

/// A subagent's report under its step: its first lines, the rest a click
/// away.
struct ChatReport: View {
    let text: String
    @State private var all = false

    static let first = 6

    var body: some View {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let more = lines.count > Self.first
        VStack(alignment: .leading, spacing: 6) {
            Text(AgentAnswer.rich(all || !more ? text : lines.prefix(Self.first).joined(separator: "\n")))
                .chatFont(12)
                .foregroundStyle(Palette.ink.opacity(0.75))
                .chatLineSpacing(1)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                if more {
                    Button(all ? "Show Less" : "Show All") { all.toggle() }
                        .buttonStyle(.yab(.secondary, .small))
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Palette.ink.opacity(0.04), in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
    }
}

/// Text you pasted, as a chip over your words: "Pasted text · 412 lines".
struct ChatPasteChip: View {
    let text: String
    let open: Bool
    let toggle: () -> Void

    static func words(_ text: String) -> String {
        let count = AgentLines.lineCount(text)
        return "Pasted text \u{00B7} \(count) " + (count == 1 ? "line" : "lines")
    }

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 4) {
                Symbol("doc.on.clipboard", size: 11).foregroundStyle(Palette.muted)
                Text(Self.words(text)).lineLimit(1)
            }
            .chatFont(12)
            .foregroundStyle(Palette.ink.opacity(0.75))
            .padding(.horizontal, 6)
            .frame(maxWidth: 190, minHeight: 22)
            .background(Palette.ink.opacity(open ? 0.1 : 0.05), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .keyTip(open ? "Hide the pasted text" : "Show the pasted text")
    }
}

/// The pasted text itself, opened from its chip.
struct ChatPasted: View {
    let text: String

    var body: some View {
        ThreadScrollView(.vertical) {
            Text(text)
                .chatFont(11.5, design: .monospaced)
                .foregroundStyle(Palette.ink.opacity(0.75))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
        }
        .frame(maxHeight: 240)
        .background(Palette.ink.opacity(0.04), in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
    }
}
