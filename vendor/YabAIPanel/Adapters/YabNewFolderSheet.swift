// Adapted from Yab (Apache-2.0), Sources/Fast/ChatNewProjectSheet.swift and
// ProjectCircle in ChatProjectViews.swift, a9cdf04. See ../NOTICE.
//
// The AI page's New Project form, for Albor's notes folders: the same views and
// sizes, with what the browser supplied (the words, what can go in it)
// supplied by Albor. Icons in place of emoji, as there. No Instructions: nothing reads them in Notes.

import SwiftUI
import YabDesign

/// A project's circle: its icon in a dark ink on its color, light at the top; an emoji given before
/// still shows. Sizes and colors are ProjectCircle's in vendor/YabOriginal: change both.
public struct YabProjectCircle: View {
    let emoji: String
    let tint: String
    let size: CGFloat

    /// Project.tints, in their order.
    public static let tints = ["blue", "green", "orange", "purple", "pink", "yellow", "teal", "gray"]

    /// Projects.nextTint: the one after the last made.
    public static func next(after tint: String?) -> String {
        guard let tint, let at = tints.firstIndex(of: tint) else { return tints[0] }
        return tints[(at + 1) % tints.count]
    }

    /// AlborHost.well in vendor/YabOriginal, the same: a box in the form, see-through so it takes the space's colour.
    static let well = Color(nsColor: NSColor(name: nil) { look in
        NSColor(white: 0, alpha: look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 0.22 : 0.05)
    })

    public init(emoji: String, tint: String, size: CGFloat) {
        self.emoji = emoji
        self.tint = tint
        self.size = size
    }

    public var body: some View {
        face
            .frame(width: size, height: size)
            .background(Self.fill(tint), in: Circle())
    }

    @ViewBuilder private var face: some View {
        if let art = Self.art(emoji) {
            let side = Self.side(in: size)
            Image(nsImage: art).renderingMode(.template).resizable()
                .frame(width: side, height: side)
                .foregroundStyle(Self.color((Self.stops[tint] ?? Self.stops["blue"]!).2))
        } else {
            Text(emoji)
                .font(.system(size: (size * 0.5).rounded())) // design: the emoji half the circle, at every size
        }
    }

    /// "icon:<name>" as IconMarks draws it; nil for an emoji.
    static func art(_ face: String) -> NSImage? {
        guard face.hasPrefix("icon:") else { return nil }
        return IconMarks.art(String(face.dropFirst(5))) ?? IconMarks.art("folder")
    }

    /// Under half the circle, more in a small one, and an even gap round it so it sits in the middle.
    private static func side(in size: CGFloat) -> CGFloat {
        let side = (size * (size <= 20 ? 0.6 : 0.46)).rounded()
        return (size - side).truncatingRemainder(dividingBy: 2) == 0 ? side : side + 1
    }

    /// The two stops of a tint, as the concept draws them.
    static func fill(_ tint: String) -> LinearGradient {
        let (top, foot, _) = stops[tint] ?? stops["blue"]!
        return LinearGradient(colors: [color(top), color(foot)], startPoint: UnitPoint(x: 0.3, y: 0), endPoint: UnitPoint(x: 0.7, y: 1))
    }

    private static let stops: [String: (UInt32, UInt32, UInt32)] = [
        "blue": (0xC3CDE6, 0xACBAE0, 0x22315D), "green": (0xCADFD0, 0xB4D4BD, 0x225D34),
        "orange": (0xE8D0B0, 0xE4BE98, 0x5D3E22), "purple": (0xD7D2E9, 0xC4BCE2, 0x2E225D),
        "pink": (0xE9CED7, 0xE4BAC8, 0x5D2235), "yellow": (0xEDE3BA, 0xEAD99E, 0x5D4F22),
        "teal": (0xC4DFDE, 0xABD3D1, 0x225D5A), "gray": (0xD7D7D9, 0xC5C5C9, 0x3D3D43),
    ]

    private static func color(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}

/// × on glass and ✓ on the accent, its title between, over a big circle, a row
/// of icons for its face, its name, and what to put in it ticked.
public struct YabNewFolderSheet: View {
    /// Something that can go in it.
    public struct Item: Identifiable {
        public let id: String
        let title: String
        let symbol: String

        public init(id: String, title: String, symbol: String) {
            self.id = id
            self.title = title
            self.symbol = symbol
        }
    }

    public struct Made {
        public let name: String
        public let emoji: String
        public let tint: String
        public let items: [String]
    }

    let title: String
    let namePlaceholder: String
    let addTitle: String
    let items: [Item]
    let cancel: () -> Void
    let make: (Made) -> Void

    @State private var name = ""
    @State private var emoji = YabFolderFaces.all[0]
    @State private var tint: String
    @State private var picked: Set<String>
    /// The icon picker is out, as Change Icon's is for a folder.
    @State private var choosing = false
    @FocusState private var naming: Bool

    public init(title: String, namePlaceholder: String, addTitle: String, items: [Item], picked: Set<String>, tint: String,
                cancel: @escaping () -> Void, make: @escaping (Made) -> Void) {
        self.title = title
        self.namePlaceholder = namePlaceholder
        self.addTitle = addTitle
        self.items = items
        self.cancel = cancel
        self.make = make
        _tint = State(initialValue: tint)
        _picked = State(initialValue: picked)
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Albor: in the window's title band the scroll view reaches up under the bar and took its clicks.
            bar.zIndex(1)
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    Button { choosing = true } label: {
                        YabProjectCircle(emoji: emoji, tint: tint, size: 84)
                    }
                    .buttonStyle(.plain)
                    .help("Choose an icon")
                    .accessibilityLabel("Choose an icon")
                    .padding(.top, 2)
                    faces
                    TextField(namePlaceholder, text: $name)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15, weight: .semibold))
                        .focused($naming)
                        .onSubmit(create)
                        .padding(12)
                        .background(YabProjectCircle.well, in: RoundedRectangle(cornerRadius: Radius.floating, style: .continuous))
                        .padding(.horizontal, 12)
                        .padding(.top, 10)
                    if !items.isEmpty {
                        caption(addTitle)
                        // Lazy: a row is a button, and the name field takes
                        // the keyboard as the form comes, so SwiftUI walks
                        // every focusable row under it.
                        LazyVStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                if index > 0 {
                                    Rectangle().fill(Palette.hairline).frame(height: 0.5) // design: the group's row rule, under the words only
                                        .padding(.leading, 54) // design: the rule starts under the words, past the 32 face and its gaps
                                }
                                row(item)
                            }
                        }
                        .background(YabProjectCircle.well, in: RoundedRectangle(cornerRadius: Radius.floating, style: .continuous))
                        .clipShape(RoundedRectangle(cornerRadius: Radius.floating, style: .continuous))
                        .padding(.horizontal, 12)
                    }
                }
                .padding(.bottom, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(Palette.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // No ground of its own: it stands on the card the panels share, and what was there fades from behind it.
        .clipShape(RoundedRectangle(cornerRadius: Radius.surface))
        // Once it has landed. Taken while the form still grows, the keyboard left the words 4 pt off their
        // place in the field.
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { naming = true } }
        .onExitCommand(perform: cancel)
    }

    /// Cancel and Create as the chat head's buttons, round: × on Liquid
    /// Glass, ✓ white on the accent, the title in the middle of the bar.
    private var bar: some View {
        ZStack {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
            HStack {
                Button(action: cancel) { Symbol("xmark", size: 14) }
                    .buttonStyle(.yab(.glass, .large, icon: .round))
                    .focusable(false)
                    .accessibilityLabel("Cancel")
                    .help("Cancel")
                Spacer(minLength: 8)
                Button(action: create) { Symbol("checkmark", size: 15, weight: .semibold) }
                    .buttonStyle(.yab(.primary, .large, tint: .accentColor, icon: .round))
                    .focusable(false)
                    .accessibilityLabel("Create")
                    .help("Create")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 56)
    }

    /// The icons to pick from, the one picked ringed; a click on the
    /// picked one again changes its color. The last opens every icon,
    /// and wears one picked there.
    private var faces: some View {
        let quick = YabFolderFaces.all
        let own = quick.contains(emoji) ? nil : emoji
        return HStack(spacing: 6) {
            ForEach(quick, id: \.self) { face in
                Button {
                    if emoji == face { tint = YabProjectCircle.next(after: tint) } else { emoji = face }
                } label: {
                    faceTile(face, on: emoji == face)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(face.dropFirst(5).replacingOccurrences(of: "-", with: " "))
            }
            Button {
                choosing = true
            } label: {
                if let own {
                    faceTile(own, on: true)
                } else {
                    Symbol("ellipsis", size: 13, weight: .semibold)
                        .foregroundStyle(Palette.muted)
                        .frame(width: 34, height: 34)
                        .background(YabProjectCircle.well, in: Circle())
                        .contentShape(Circle())
                }
            }
            .buttonStyle(.plain)
            .help("All Icons")
            .accessibilityLabel("All Icons")
            .popover(isPresented: $choosing, arrowEdge: .bottom) {
                YabIconPicker(mark: emoji) { emoji = $0; choosing = false } close: { choosing = false }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    private func faceTile(_ face: String, on: Bool) -> some View {
        Group {
            if let art = YabProjectCircle.art(face) {
                Image(nsImage: art).renderingMode(.template).resizable()
                    .frame(width: 16, height: 16)
                    .foregroundStyle(Palette.muted)
            }
        }
            .frame(width: 34, height: 34)
            .background(YabProjectCircle.well, in: Circle())
            .overlay {
                if on { Circle().strokeBorder(Color.accentColor, lineWidth: 2) }
            }
            .contentShape(Circle())
    }

    private func caption(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 12))
            .foregroundStyle(Palette.faint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 6)
    }

    private func row(_ item: Item) -> some View {
        let on = picked.contains(item.id)
        return Button {
            if on { picked.remove(item.id) } else { picked.insert(item.id) }
        } label: {
            HStack(spacing: 10) {
                // ChatAvatar, without a site.
                ZStack {
                    Circle().fill(Palette.ink.opacity(0.08))
                    Symbol(item.symbol, size: 13).foregroundStyle(Palette.muted)
                }
                .frame(width: 32, height: 32)
                Text(item.title)
                    .font(.system(size: 13.5))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ZStack {
                    if on {
                        Circle().fill(Color.accentColor)
                        Symbol("checkmark", size: 10, weight: .bold)
                            .foregroundStyle(.white)
                    } else {
                        Circle().strokeBorder(Palette.hairline, lineWidth: 1.5) // design: an unticked check ring, as the iPhone draws one, not a card
                    }
                }
                .frame(width: 22, height: 22)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityValue(on ? "selected" : "")
    }

    private func create() {
        let words = name.trimmingCharacters(in: .whitespacesAndNewlines)
        make(Made(name: words.isEmpty ? title : String(words.prefix(80)), emoji: emoji, tint: tint,
                  items: items.map(\.id).filter(picked.contains)))
    }
}

/// The icons offered first.
private enum YabFolderFaces {
    static let all = ["icon:suitcase-work", "icon:home", "icon:book", "icon:airplane", "icon:code", "icon:color-palette"]
}
