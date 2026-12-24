// Adapted from Yab (Apache-2.0), Sources/Fast/IconPicker.swift, a9cdf04. See ../NOTICE.
//
// Its Change Icon picker with the icons alone, as the AI page's New Project has it: a search over
// IconMarks' icons, eight to a row. YabIconMarks.swift beside this is a link to the AI page's own table.

import SwiftUI
import YabDesign

public struct YabIconPicker: View {
    let mark: String
    let pick: (String) -> Void
    let close: () -> Void

    @State private var words = ""
    /// The square the arrows are on, once one has been pressed.
    @State private var at: Int?
    @FocusState private var typing: Bool

    public init(mark: String, pick: @escaping (String) -> Void, close: @escaping () -> Void) {
        self.mark = mark
        self.pick = pick
        self.close = close
    }

    private static let across = 8
    private static let side: CGFloat = 32

    public var body: some View {
        let items = IconMarks.names(matching: words)
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                field(items)
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .padding(.bottom, 8)
                ScrollView(.vertical) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.side), spacing: 0), count: Self.across), alignment: .leading, spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element) { index, item in
                            Cell(item: item, current: item == mark, at: at == index) { pick(item) }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
                }
                .frame(height: 209)
                .onChange(of: at) { _, now in
                    guard let now, items.indices.contains(now) else { return }
                    proxy.scrollTo(items[now], anchor: nil)
                }
            }
            .frame(width: CGFloat(Self.across) * Self.side + 24)
        }
        .onChange(of: words) { at = nil }
        .onAppear { typing = true }
    }

    private func field(_ items: [String]) -> some View {
        HStack(spacing: 6) {
            Symbol("magnifyingglass", size: 10.5).foregroundStyle(Palette.muted)
            TextField("", text: $words, prompt: Text("Search\u{2026}").foregroundStyle(Palette.muted))
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($typing)
                .onKeyPress(keys: [.downArrow, .upArrow, .leftArrow, .rightArrow, .return, .escape], phases: .down) { press in
                    guard press.modifiers.isEmpty else { return .ignored }
                    switch press.key {
                    case .return:
                        if items.indices.contains(at ?? 0) { pick(items[at ?? 0]) }
                    case .escape:
                        if words.isEmpty { close() } else { words = "" }
                    case .downArrow:
                        move(at == nil ? 0 : Self.across, in: items.count)
                    default:
                        guard at != nil else { return .ignored }
                        move(press.key == .upArrow ? -Self.across : press.key == .leftArrow ? -1 : 1, in: items.count)
                    }
                    return .handled
                }
        }
        .padding(.horizontal, 10)
        .frame(height: ButtonSize.regular.height)
        .background(RoundedRectangle(cornerRadius: 8).fill(Palette.ground)) // design: shared picker search input follows the approved 8 pt folder field
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.hairline, lineWidth: 1)) // design: search input border, not a card
    }

    private func move(_ step: Int, in count: Int) {
        guard count > 0 else { return }
        at = min(max((at ?? 0) + step, 0), count - 1)
    }

    /// An icon, lit while the pointer is on it; the one on now a step grayer, and the arrows' one ringed.
    private struct Cell: View {
        let item: String
        let current: Bool
        let at: Bool
        let pick: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: pick) {
                Group {
                    if let image = YabProjectCircle.art(item) {
                        Image(nsImage: image).renderingMode(.template).resizable()
                            .frame(width: 18, height: 18)
                            .foregroundStyle(Palette.ink)
                    }
                }
                .frame(width: YabIconPicker.side, height: YabIconPicker.side)
                .background(
                    RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                        .fill(Palette.ink.opacity(current ? 0.1 : hovering ? 0.06 : 0))
                )
                .overlay {
                    if at {
                        RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 2)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.9))
            .accessibilityLabel(item.dropFirst(5).replacingOccurrences(of: "-", with: " "))
            .onHover { hovering = $0 }
        }
    }
}
