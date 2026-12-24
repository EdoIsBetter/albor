// Licensed under the Apache License, Version 2.0 (the Yab notice in this package applies).
//
//  AlborConversation.swift
//  Albor's panel layout (21 Dec 2026), from docs/albor/design/panel-layout.html: the orb is not in the head but in
//  the conversation. Only when AlborHost.isOn (the hooks in ChatColumn and ChatTranscript are marked
//  `Albor host hook`).
//
//  - the head is one row as the list of chats has it (ChatHead.alborRow): the title and the model line, glass buttons;
//  - an empty chat has the orb, 104 pt, in the middle of the free space with "What are we doing?" under it;
//  - in a chat there is one orb, 36 pt, at the very end after the last turn, with what it is doing beside it;
//  - on the first send the one orb shrinks and travels from the middle to that place, and back with a new chat.
//  The orb that travels (AlborFlyer) and the one at the end (AlborEndRow) share a simulation (AlborOrbView key),
//  so one takes over from the other on the same frame.

import SwiftUI

// MARK: your words and the replies

/// The chat's messages as the mockup has them (.me, .it): your words in a neutral grey bubble with no tail, at the
/// right; replies as plain text on the turns' left edge.
enum AlborBubble {
    /// The conversation's margin at both sides of the panel.
    static let sideInset: CGFloat = 16
    static let radius: CGFloat = 18
    static let padX: CGFloat = 13
    static let padY: CGFloat = 8
    /// The widest your bubble goes, of the turn's width.
    static let maxShare: CGFloat = 0.84
    /// Between a reply's paragraphs, and between a turn's rows.
    static let gap: CGFloat = 14
    /// What your bubble adds to that gap under it (16 in all).
    static let underMine: CGFloat = 2
    /// #2b2b2b in the dark, #dbdbdb in the light: grey with no tint (owner, 23 Dec 2026).
    static let ground = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0x2b / 255.0, green: 0x2b / 255.0, blue: 0x2b / 255.0, alpha: 1)
            : NSColor(srgbRed: 0xdb / 255.0, green: 0xdb / 255.0, blue: 0xdb / 255.0, alpha: 1)
    }
}

/// A line of yours at the right. In Albor no wider than `AlborBubble.maxShare` of the turn; otherwise Yab's row.
struct AlborSentRow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        if AlborHost.isOn {
            AlborShareLayout { content }
        } else {
            HStack {
                Spacer(minLength: 48)
                content
            }
        }
    }
}

/// Takes the whole width and offers its one view a share of it: a short one hugs its words, at the right.
private struct AlborShareLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        let size = view.sizeThatFits(ProposedViewSize(width: width.map { $0 * AlborBubble.maxShare }, height: nil))
        return CGSize(width: width ?? size.width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.maxX, y: bounds.minY), anchor: .topTrailing,
                              proposal: ProposedViewSize(width: bounds.width * AlborBubble.maxShare, height: nil))
    }
}

// MARK: an answer's sources

/// The websites the AI opened for an answer, quiet under it: five, then "+N" for the rest.
struct AlborSourcesRow: View {
    let browser: Browser
    let sources: [AlborHost.Source]
    @State private var all = false
    private static let most = 5

    var body: some View {
        let shown = all ? sources : Array(sources.prefix(Self.most))
        WrapRow(spacing: 6) {
            Text("Sources")
                .chatFont(12)
                .foregroundStyle(Palette.muted)
                .frame(height: AlborChatType.grown(ButtonSize.small.height))
                .padding(.trailing, 2)
            ForEach(shown, id: \.url) { source in
                Button { AlborHost.open(source, in: browser) } label: {
                    HStack(spacing: 4) {
                        if let icon = AlborHost.siteIcon(source.host, in: browser) {
                            Image(nsImage: icon)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: 12, height: 12)
                                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                        } else {
                            Symbol("globe", size: 11)
                                .frame(width: 12, height: 12)
                        }
                        Text(source.host)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.yab(.secondary, .small)) // as Open and Show in Finder on a file's line
                .focusable(false)
                .help([source.title, source.url.absoluteString].compactMap { $0 }.joined(separator: "\n"))
                .accessibilityLabel("Source: \(source.host)")
            }
            if shown.count < sources.count {
                Button("+\(sources.count - shown.count)") { all = true }
                .buttonStyle(.yab(.secondary, .small))
                .focusable(false)
                .accessibilityLabel("Show \(sources.count - shown.count) more sources")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: the orb of a chat

/// The orb as the chat is: asking you, a step in the last 2.2 seconds, thinking while it works, stuck when it
/// failed, otherwise idle. The debug command (yab-orb:) can force a state.
struct AlborLiveOrb: View {
    let browser: Browser
    let chat: Chat?
    let live: Bool
    let asking: Bool
    var size: CGFloat
    var running = true
    @ObservedObject private var feed = AgentFeed.shared
    @ObservedObject private var force = AlborOrbForce.shared
    @State private var clock = 0

    var body: some View {
        let _ = clock
        let act = latest
        AlborOrbView(state: state(act), size: size, key: "orb-\(ObjectIdentifier(browser).hashValue)", running: running)
            .task(id: act?.count) {
                guard let act else { return }
                let left = 2.2 - Date().timeIntervalSince(act.at)
                guard left > 0 else { return }
                try? await Task.sleep(for: .seconds(left + 0.05))
                if !Task.isCancelled { clock += 1 }
            }
    }

    private var latest: AgentFeed.Act? {
        guard live, let session = chat.flatMap({ Agents.shared.session($0.id) }) else { return nil }
        return Agents.shared.tabs(of: session).compactMap { feed.last[$0.id] }.max { $0.count < $1.count }
    }

    private func state(_ act: AgentFeed.Act?) -> AlborOrb.State {
        // A blank chat's orb only rests (owner, 23 Dec 2026): no other state, not even a forced one.
        guard let chat else { return .idle }
        if let forced = force.state(for: browser) { return forced }
        if asking { return .ask }
        if live {
            if let act, Date().timeIntervalSince(act.at) < 2.2 { return .step }
            return .think
        }
        return chat.state == "failed" || Self.endsInError(chat) ? .stuck : .idle
    }

    /// A real error ends the chat (Albor's runner said it: AlborHost "error"/"limit"): its line is the last of the
    /// last turn. Yab's failed state is not used for it, since it would show a failure card besides that line. Read
    /// from the turns themselves, so it clears with the next message and holds when the chat is shown again.
    static func endsInError(_ chat: Chat) -> Bool {
        guard let last = chat.turns.last?.last(where: { !$0.isThought }) else { return false }
        return last.kind == .message && last.name == "error"
    }
}

// MARK: Albor's live cards

/// A card Albor handed over (AlborHost "card"), the turn's whole width.
struct AlborCardRow: View {
    let card: (view: AnyView, label: String)

    var body: some View {
        card.view
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(card.label)
    }
}

// MARK: why it failed

/// An error's reason as the chat says it: the words as they came when they read as words (Albor's own sentences,
/// most providers' messages); Yab's plain title and advice (ChatProblem) for an envelope, code or nothing.
enum AlborErrorText {
    static let longest = 300

    /// Albor AI's cli is "mac", which Yab's names don't have (it came out as "Claude").
    @MainActor static func agent(_ cli: String) -> String { cli == "mac" ? "Albor AI" : AgentModels.agentName(cli) }

    static func reason(_ raw: String, agent: String) -> String {
        let problem = ChatProblem(raw, agent: agent)
        var words = problem.message.trimmingCharacters(in: .whitespacesAndNewlines)
        for lead in ["Error:", "error:", "ERROR:", "Fatal:", "fatal:", "FATAL:"] where words.hasPrefix(lead) {
            words = String(words.dropFirst(lead.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // What ChatProblem.said turns away, but for its 160 characters.
        let code = words.contains("{") || words.contains("}") || words.contains("stopped (") || words.hasPrefix("at ")
            || words.contains(".js:") || words.contains("    ") || ChatProblem.localStartupFailure(words)
        if problem.isEnvelope || code || words.filter(\.isLetter).count < 4 {
            return sentence(problem.title) + " " + problem.detail
        }
        if words.count > longest {
            var cut = words.prefix(longest)
            if let space = cut.lastIndex(where: \.isWhitespace) { cut = cut[..<space] }
            return cut.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;:"))) + "\u{2026}"
        }
        return sentence(words.prefix(1).uppercased() + words.dropFirst())
    }

    private static func sentence(_ words: String) -> String {
        guard let end = words.last else { return words }
        return ".!?\u{2026}".contains(end) ? words : words + "."
    }
}

// MARK: the orb's two places

/// Where the panel's one orb is, between the middle of an empty chat and the end of a conversation.
@MainActor
final class AlborOrbStage: ObservableObject {
    /// The middle slot of an empty chat, and the end slot of a conversation, in the pane's space.
    @Published var hero = CGRect.zero
    @Published var rest = CGRect.zero
    /// How far along the way from the one to the other (0 the middle, 1 the end).
    @Published var p = 0.0
    @Published var flying = false
    /// The chat's own screen is up over the conversation.
    @Published var info = false
    /// Where the end slot was last seen (not published: it moves with every scroll).
    var restLast = CGRect.zero
    private var generation = 0

    func chatChanged(from old: String?, to new: String?, still: Bool) {
        if still { flying = false; return }
        if old == nil, new != nil { glide(from: 0, to: 1) } else if old != nil, new == nil { glide(from: 1, to: 0) }
    }

    private func glide(from start: Double, to end: Double) {
        generation += 1
        let mine = generation
        if start == 1 { rest = restLast }
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) { flying = true; p = start }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60))
            guard mine == generation else { return }
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.75)) { p = end }
            try? await Task.sleep(for: .milliseconds(820))
            guard mine == generation else { return }
            flying = false
        }
    }
}

private struct AlborStageKey: EnvironmentKey { nonisolated(unsafe) static let defaultValue: AlborOrbStage? = nil }
extension EnvironmentValues {
    var alborStage: AlborOrbStage? {
        get { self[AlborStageKey.self] }
        set { self[AlborStageKey.self] = newValue }
    }
}

/// An empty chat: the orb's slot in the middle of the free space, "What are we doing?" under it, and Yab's own
/// suggestions (the page's actions, the ideas, mail's) kept where they were, over the field, the orb centred above them.
struct AlborEmptyHero: View {
    let browser: Browser
    @ObservedObject var stage: AlborOrbStage

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 20) {
                Color.clear
                    .frame(width: 104, height: 104)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(ChatPane.space)) } action: { stage.hero = $0 }
                Text("What are we doing?")
                    .chatFont(19, .semibold)
                    .tracking(-0.19)
                    .foregroundStyle(Palette.ink)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, 24)
            ChatSuggestions(browser: browser)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The orb while it is in the middle of an empty chat or on its way: drawn at 104 and scaled to where it is.
struct AlborFlyer: View {
    let browser: Browser
    @ObservedObject var stage: AlborOrbStage
    let chat: Chat?
    let live: Bool
    let asking: Bool

    var body: some View {
        let shown = (chat == nil || stage.flying) && stage.hero != .zero
        let a = stage.hero, b = stage.rest == .zero ? stage.hero : stage.rest
        let p = stage.p
        let x = a.minX + (b.minX - a.minX) * p
        let y = a.minY + (b.minY - a.minY) * p
        let scale = (a.width + (b.width - a.width) * p) / 104
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topLeading) {
                // Not drawn at all when it is not shown (and never at a zero scale: a hosting view cannot take it).
                if shown {
                    AlborLiveOrb(browser: browser, chat: chat, live: live, asking: asking, size: 104)
                        .frame(width: 104, height: 104)
                        .scaleEffect(max(0.05, scale), anchor: .topLeading)
                        .offset(x: x, y: y)
                }
            }
            .allowsHitTesting(false)
    }
}

/// The end of the conversation: the orb, 36 pt, and what it is doing (the live line's own words, so the two never
/// disagree; "Needs your OK" while asking; nothing when idle). When the last turn ended in an error the orb is
/// stuck, with why beside it and Try Again.
struct AlborEndRow: View {
    let browser: Browser
    let chat: Chat
    let live: Bool
    let turn: [ChatItem]
    @Environment(\.alborStage) private var stage
    @ObservedObject private var agents = Agents.shared
    @ObservedObject private var force = AlborOrbForce.shared
    @Environment(\.panelSizing) private var sizing // Albor host hook

    var body: some View {
        let session = agents.session(chat.id)
        // (The debug command's forced ask says it too, so it can be looked at without a real question.)
        let asking = ChatColumn.asking(chat, browser: browser) != nil || session?.permit != nil || force.state(for: browser) == .ask
        let failure = live || asking || !AlborLiveOrb.endsInError(chat) ? nil
            : turn.last { !$0.isThought }.map { AlborErrorText.reason($0.text, agent: AlborErrorText.agent(chat.cli)) }
        // A card that can fix the error stands under it (its own 14 pt above), while the error ends the chat.
        let card = failure == nil ? nil : turn.last { !$0.isThought }.flatMap { AlborHost.card(for: $0.id) }
        VStack(alignment: .leading, spacing: 0) {
        // Top aligned for a reason taller than the orb; a shorter one is centred beside it (its minHeight).
        HStack(alignment: failure == nil ? .center : .top, spacing: 10) {
            if let stage { Slot(stage: stage, browser: browser, chat: chat, live: live, asking: asking) } else {
                AlborLiveOrb(browser: browser, chat: chat, live: live, asking: asking, size: 36)
            }
            if let failure {
                reasonRow(failure, next: AlborHost.ranOut(failure) ? AlborHost.next(after: chat.cli) : nil)
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            } else {
                Group {
                    if asking {
                        Text("Needs your OK")
                    } else if live, session != nil {
                        ChatLiveWords(turn: turn)
                    } else if force.state(for: browser) == .think {
                        Text("Thinking")
                    }
                }
                .chatFont(13)
                .foregroundStyle(Palette.muted)
                .lineLimit(2)
                Spacer(minLength: 0)
            }
        }
        .frame(minHeight: 36)
        .padding(.leading, 0)
        if let card { AlborCardRow(card: card) }
        }
    }

    /// A plan that ran out: `next` goes on with the chat and answers the same words, on the button in Try Again's place.
    /// The reason, and Try Again after it on the same line or else under it. No button when the words can't be
    /// sent again as they went (ChatTranscript.retryable).
    @ViewBuilder private func reasonRow(_ reason: String, next: String? = nil) -> some View {
        let asked = turn.first { $0.kind == .asked && $0.name != "steer" } ?? turn.first { $0.kind == .asked }
        let sent = asked.flatMap { agents.session(chat.id)?.sent[$0.id] } ?? []
        let words = Text(reason)
            .chatFont(13)
            .foregroundStyle(Palette.muted)
        if let again = ChatTranscript.retryable(asked, sent: sent) {
            let button = Button {
                // The failed message is replaced; a second click before the row is gone sends nothing.
                let retry = { AlborHost.retry(chat.id, from: again.id, words: again.text, attachments: sent, browser: browser) }
                if let next { AlborHost.change(chat, to: ModelChoice(cli: next, model: nil, effort: nil), in: browser, then: retry) } else { retry() }
            } label: {
                Text(next.map { "Continue with \(AlborErrorText.agent($0))" } ?? "Try Again")
                    .chatFont(13)
                    .foregroundStyle(Palette.ink)
                    .padding(.vertical, 5)
                    .padding(.horizontal, 14)
                    .frame(minHeight: sizing?.large == true ? 36 : nil)
                    .background(Palette.ink.opacity(0.1), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(next.map { "Continue with \(AlborErrorText.agent($0))" } ?? "Try Again")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    words.textSelection(.enabled).lineLimit(1).fixedSize()
                    button.fixedSize()
                }
                VStack(alignment: .leading, spacing: 8) {
                    words.textSelection(.enabled).lineLimit(6).fixedSize(horizontal: false, vertical: true)
                    button
                }
            }
        } else {
            words.textSelection(.enabled).lineLimit(6).fixedSize(horizontal: false, vertical: true)
        }
    }

    private struct Slot: View {
        @ObservedObject var stage: AlborOrbStage
        let browser: Browser
        let chat: Chat
        let live: Bool
        let asking: Bool
        var body: some View {
            ZStack {
                if !stage.flying {
                    AlborLiveOrb(browser: browser, chat: chat, live: live, asking: asking, size: 36, running: !stage.info)
                }
            }
            .frame(width: 36, height: 36)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(ChatPane.space)) } action: { frame in
                stage.restLast = frame
                if stage.flying { stage.rest = frame }
            }
        }
    }
}
