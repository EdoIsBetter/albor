// Adapted from Yab (Apache-2.0), Sources/Fast/ChatColumn.swift,
// ChatComposer.swift and ChatMotion.swift, a9cdf04. See ../NOTICE.
//
// The browser-specific inputs are supplied by Albor. The source files under
// Sources/Fast are kept as the upstream baseline.

import AppKit
import SwiftUI
import YabDesign

// ChatLook. Width is owned by Albor's per-window panel state.
public enum YabPanelLook {
    public static let turnsInset: CGFloat = 12
    public static let fieldInset: CGFloat = 20
    public static let normal: CGFloat = 380
    public static let least: CGFloat = 320
    public static let most: CGFloat = 620
}

public struct YabChatColumn<Conversation: View, History: View>: View {
    public let historyShown: Bool
    @ViewBuilder public var conversation: () -> Conversation
    @ViewBuilder public var history: () -> History
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.colorSchemeContrast) private var contrast

    public init(historyShown: Bool, @ViewBuilder conversation: @escaping () -> Conversation,
                @ViewBuilder history: @escaping () -> History) {
        self.historyShown = historyShown
        self.conversation = conversation
        self.history = history
    }

    public var body: some View {
        // ChatColumn. Each screen keeps its own focus and scroll state while the other is in front.
        ZStack(alignment: .top) {
            history()
                .opacity(historyShown ? 1 : 0)
                .allowsHitTesting(historyShown)
                .accessibilityHidden(!historyShown)
                .zIndex(0)
            conversation()
                .opacity(historyShown ? 0 : 1)
                .allowsHitTesting(!historyShown)
                .accessibilityHidden(historyShown)
                .zIndex(1)
        }
        .coordinateSpace(.named("chat.cards"))
        .foregroundStyle(Palette.ink)
        .clipShape(RoundedRectangle(cornerRadius: Radius.surface, style: .continuous))
        .background {
            // ChatColumnGround. Albor supplies the window's existing space color behind this veil.
            let shape = RoundedRectangle(cornerRadius: Radius.surface, style: .continuous)
            if solid {
                HUD.plate(Radius.surface, surface: .page)
            } else {
                shape.fill(Palette.ground.opacity(0.55))
                    .overlay(shape.strokeBorder(contrast == .increased ? Palette.ink.opacity(0.45) : Palette.hairline,
                                                lineWidth: 1))
            }
        }
    }
}

public struct YabChatPane<Head: View, Turns: View, Foot: View>: View {
    let showingTurns: Bool
    @ViewBuilder let head: () -> Head
    @ViewBuilder let turns: () -> Turns
    @ViewBuilder let composer: () -> Foot
    @State private var foot: CGFloat = 0

    public init(showingTurns: Bool, @ViewBuilder head: @escaping () -> Head, @ViewBuilder turns: @escaping () -> Turns,
                @ViewBuilder composer: @escaping () -> Foot) {
        self.showingTurns = showingTurns
        self.head = head
        self.turns = turns
        self.composer = composer
    }

    public var body: some View {
        // ChatPane. The field floats over the turns' foot, which fade under it.
        ZStack(alignment: .bottom) {
            turns()
                .frame(maxHeight: .infinity)
                .padding(.bottom, foot)
                .transition(.opacity.combined(with: .offset(y: 6)))
            composer()
                .background(alignment: .bottom) {
                    YabChatHeadVeil.veil(from: .bottom, to: .top)
                        .padding(.top, -24)
                        .opacity(showingTurns ? 1 : 0)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { foot = $0 }
        }
        .safeAreaInset(edge: .top, spacing: 0) { head() }
        .coordinateSpace(.named("chat.pane"))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

public struct YabChatHead<Identity: View, Leading: View, Trailing: View>: View {
    @ViewBuilder let identity: () -> Identity
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    public init(@ViewBuilder identity: @escaping () -> Identity, @ViewBuilder leading: @escaping () -> Leading,
                @ViewBuilder trailing: @escaping () -> Trailing) {
        self.identity = identity
        self.leading = leading
        self.trailing = trailing
    }

    public var body: some View {
        // ChatHead.conversation. The two sides of the head stand level with the face.
        ZStack(alignment: .top) {
            HStack(spacing: 0) {
                leading()
                Spacer(minLength: 0)
                trailing()
            }
            .padding(.horizontal, 12)
            .padding(.top, Self.top + (Self.face - ButtonSize.large.height) / 2)

            identity()
                .padding(.horizontal, 12 + 2 * ButtonSize.large.height + 6 + 8)
                .padding(.top, Self.top)
        }
        .frame(height: Self.height, alignment: .top)
    }

    private static var top: CGFloat { 16 }
    private static var face: CGFloat { 44 }
    private static var overlap: CGFloat { 6 }
    private static var name: CGFloat { 44 }
    private static var bottom: CGFloat { 8 }
    private static var height: CGFloat { top + face - overlap + name + bottom }
}

public struct YabChatComposer<Input: View, Leading: View, Trailing: View, Shelf: View>: View {
    let words: String
    let hasShelf: Bool
    let hasContext: Bool
    let extraControlWidth: CGFloat
    let textScale: CGFloat
    let dropping: Bool
    let focus: () -> Void
    @ViewBuilder let input: () -> Input
    @ViewBuilder let plus: () -> Leading
    @ViewBuilder let button: () -> Trailing
    @ViewBuilder let shelf: () -> Shelf
    @State private var width = YabPanelLook.normal
    @Environment(\.accessibilityReduceMotion) private var still

    public init(words: String, hasShelf: Bool, hasContext: Bool, extraControlWidth: CGFloat, textScale: CGFloat,
                dropping: Bool, focus: @escaping () -> Void,
                @ViewBuilder input: @escaping () -> Input, @ViewBuilder leading: @escaping () -> Leading,
                @ViewBuilder trailing: @escaping () -> Trailing, @ViewBuilder shelf: @escaping () -> Shelf) {
        self.words = words
        self.hasShelf = hasShelf
        self.hasContext = hasContext
        self.extraControlWidth = extraControlWidth
        self.textScale = textScale
        self.dropping = dropping
        self.focus = focus
        self.input = input
        self.plus = leading
        self.button = trailing
        self.shelf = shelf
    }

    private var long: Bool {
        if hasContext || hasShelf || words.contains("\n") { return true }
        guard !words.isEmpty else { return false }
        let font = NSFont.systemFont(ofSize: 13.5 * textScale)
        let wordsWidth = (words as NSString).size(withAttributes: [.font: font]).width
        let room = width - 2 * YabPanelLook.fieldInset - 14 - 26 - 18 - 30 - 12 - extraControlWidth
        return wordsWidth > room
    }

    public var body: some View {
        // ChatComposer.field. The words keep their place when the field opens up.
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        VStack(alignment: .leading, spacing: long ? 10 : 8) {
            if hasShelf { shelf() }
            HStack(alignment: .center, spacing: 6) {
                if !long { plus() }
                input()
                if !long { button() }
            }
            if long {
                HStack(spacing: 6) {
                    plus()
                    Spacer(minLength: 0)
                    button()
                }
                .padding(.leading, -6)
            }
        }
        .padding(.leading, long ? 16 : 8)
        .padding(.trailing, 8)
        .padding(.top, hasShelf ? 10 : long ? 12 : 8)
        .padding(.bottom, 8)
        .frame(minHeight: 40)
        .background { YabFieldGlass(shape: shape) }
        .overlay {
            if dropping { shape.strokeBorder(Color.accentColor, lineWidth: 2) }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: focus)
        .animation(still ? nil : Motion.chatQuick, value: long)
        .padding(.horizontal, YabPanelLook.fieldInset)
        .padding(.bottom, 10)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

private enum YabChatHeadVeil {
    static func veil(from start: UnitPoint, to end: UnitPoint) -> some View {
        Rectangle()
            .fill(.thinMaterial)
            .overlay(Palette.ground.opacity(0.72))
            .mask {
                LinearGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black.opacity(0.85), location: 0.2),
                    .init(color: .black.opacity(0.5), location: 0.45),
                    .init(color: .black.opacity(0.18), location: 0.7),
                    .init(color: .black.opacity(0.04), location: 0.88),
                    .init(color: .clear, location: 1)
                ], startPoint: start, endPoint: end)
            }
            .allowsHitTesting(false)
    }
}

public struct YabFieldGlass<S: InsettableShape>: View {
    let shape: S
    var lifted = false
    var interactive = false
    var head = false
    @Environment(\.colorSchemeContrast) private var contrast

    public init(shape: S, lifted: Bool = false, interactive: Bool = false, head: Bool = false) {
        self.shape = shape
        self.lifted = lifted
        self.interactive = interactive
        self.head = head
    }
    @Environment(\.accessibilityReduceTransparency) private var solid

    public var body: some View {
        Group {
            if #available(macOS 26.0, *), !solid {
                // What floats over the rows (⌘K's list) has a material under
                // its glass, as the box has: glass alone let the rows and
                // the page read through its own words.
                ZStack {
                    if lifted { shape.fill(.regularMaterial) }
                    if head {
                        Color.clear.yabGlass(.regular.tint(Palette.ground.opacity(0.7)), role: .head, in: shape)
                    } else {
                        Color.clear.yabGlass(interactive ? .regular.interactive() : .regular, role: lifted ? .card : .control, in: shape)
                    }
                }
            } else {
                ZStack {
                    shape.fill(Palette.wash.opacity(lifted ? 1 : 0.8))
                    if !solid { shape.fill(.ultraThinMaterial) }
                }
                .overlay(shape.strokeBorder(Palette.hairline, lineWidth: 1)) // design: glass, not a card: the wash and a card's hairline under it
            }
        }
        .overlay {
            if contrast == .increased { shape.strokeBorder(Palette.ink.opacity(0.6), lineWidth: 1) }
        }
        .shadow(color: .black.opacity(lifted ? 0.14 : 0), radius: 24, y: 8) // design: the card's own shadow (floatingFrame), for the list that floats
    }
}

public struct YabMessageBubble: Shape {
    var mine: Bool
    var tail = true

    public init(mine: Bool, tail: Bool = true) {
        self.mine = mine
        self.tail = tail
    }
    /// Room kept beside a bubble for its tail: none, it hangs under.
    static let tailRoom: CGFloat = 0
    public static let tailDrop: CGFloat = 5
    /// Where the agent's words stand in from the turns' edge: the bubble's
    /// 12. The turn's own rows (Worked for, a step, the answer's buttons)
    /// stand on this line too; cards and plates of its stand on the
    /// bubbles' body.
    static let words: CGFloat = tailRoom + 12

    public func path(in rect: CGRect) -> Path {
        let width = rect.width, height = rect.height, edge = width
        var path = Path(roundedRect: CGRect(x: 0, y: 0, width: edge, height: height),
                        cornerRadius: min(Radius.window, height / 2), style: .continuous)
        if tail {
            // The hook from the body's foot corner, curling down to a point
            // `tailDrop` under it and just inside its edge (the iPhone's).
            let drop = Self.tailDrop
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: edge + x, y: height + y) }
            var hook = Path()
            hook.move(to: at(-22, -2))
            hook.addCurve(to: at(-1, drop), control1: at(-13, 1.5), control2: at(-6, drop))
            hook.addCurve(to: at(-2.5, -12), control1: at(-1.5, drop - 6), control2: at(-2.5, -5))
            hook.closeSubpath()
            path = path.union(hook)
        }
        let turned = mine ? CGAffineTransform.identity : CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: width, ty: 0)
        return path.applying(turned.concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY)))
    }
}
