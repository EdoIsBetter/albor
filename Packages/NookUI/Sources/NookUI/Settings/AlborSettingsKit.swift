// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSettingsKit.swift
//  NookUI
//
//  Albor (owner, 22 Dec 2026): how every Settings page is drawn. A page is an ordinary Form of
//  Sections; `AlborSettingsFormStyle` lays them out as plain cards under a short heading, so no page
//  can look different. A setting is one row: its name, a line under it only when the name isn't
//  enough, and its control on the right.
//
//  A row made with an `AlborPref…` view also carries its name, so the search field can show the real,
//  working row, and "Open in Settings" can scroll to it.
//

import SwiftUI
import Observation
import NookDesign

/// Which Settings row to scroll to and light up (Albor AI's "Open in Settings"). A page's rows
/// carry `AlborSettingsFocus.rowID(title)` as their id, so the page can scroll to one; the row
/// whose title is `highlighted` shows a soft accent wash for a moment.
@MainActor @Observable
public final class AlborSettingsFocus {
    public static let shared = AlborSettingsFocus()

    /// The row last asked for; the page scrolls to it. Cleared by `consume` once the page has scrolled.
    public private(set) var rowTitle: String?
    /// Counts requests, so asking for the same row twice scrolls twice.
    public private(set) var token = 0
    /// The row showing the wash right now.
    public private(set) var highlighted: String?
    private var clearing: Task<Void, Never>?

    public static func rowID(_ title: String) -> String { "albor.settingRow." + title }

    /// The page has scrolled; a later visit to it must not scroll again.
    public func consume() { rowTitle = nil }

    /// Asks the open Settings page to scroll to the row titled `rowTitle` and light it up.
    public func request(rowTitle: String) {
        self.rowTitle = rowTitle
        token += 1
        highlighted = rowTitle
        clearing?.cancel()
        clearing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled else { return }
            self?.highlighted = nil
        }
    }
}

// MARK: - Finding rows

public extension ContainerValues {
    /// The setting's name, on every row the search field can show.
    @Entry var alborSetting: String?
    /// More words for the same row, beyond the settings list's own.
    @Entry var alborSettingFind: String = ""
}

public extension EnvironmentValues {
    /// What is typed in "Find a setting"; empty shows the page as it is.
    @Entry var alborSettingsQuery = ""
    /// The page being drawn, for the line above a search result.
    @Entry var alborSettingsPageName = ""
    /// One column of cards, or two side by side.
    @Entry var alborSettingsColumns = 1
    /// Other words for each setting, by its name (AlborSettingsIndex, in the app).
    @Entry var alborSettingsWords: [String: String] = [:]
    /// Opens a page inside the section, such as the saved passwords.
    @Entry var alborOpenSettingsPane: (AlborSettingsPane) -> Void = { _ in }
}

/// Pages shown in place of a section, with a way back.
public enum AlborSettingsPane: String, Hashable, CaseIterable {
    case cookies, cache, siteData, passwords, filters, youTube, downloadSites, linkRules, shortcuts, memory, selection, aiServices, translation
}

/// How many rows a search found, so the page can say when there are none.
public struct AlborSettingsFoundKey: PreferenceKey {
    public static let defaultValue = 0
    public static func reduce(value: inout Int, nextValue: () -> Int) { value += nextValue() }
}

public enum AlborSettingsFind {
    /// Every word typed is in the row's words, whole or in part ("pass" finds passwords).
    public static func matches(_ query: String, _ words: String) -> Bool {
        let words = words.lowercased()
        return query.lowercased().split(whereSeparator: \.isWhitespace).allSatisfy { words.contains($0) }
    }
}

// MARK: - The page

/// Cards of rows under short headings, for any Form in Settings.
public struct AlborSettingsFormStyle: FormStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        AlborSettingsSections(content: configuration.content)
    }
}

public extension View {
    /// Albor's Settings look on the Mac; the system's grouped Form on iPhone.
    @ViewBuilder
    func alborSettingsForm() -> some View {
        #if os(macOS)
        formStyle(AlborSettingsFormStyle())
            .toggleStyle(AlborSettingsToggleStyle())
            .buttonStyle(AlborSettingsButtonStyle())
            .labeledContentStyle(AlborSettingsLabeledStyle())
        #else
        formStyle(.grouped)
        #endif
    }
}

/// Groups in two columns, read down the first and then the second: split where the two come out most even.
private struct AlborSettingsColumns: Layout {
    let spacing: CGFloat

    /// The last plan, kept until the groups change: SwiftUI asks many times over in one pass, and measuring
    /// every group each time held up the click that opened the page.
    struct Cache { var width: CGFloat?, column: CGFloat = 0, heights: [CGFloat] = [], split = 0 }
    func makeCache(subviews: Subviews) -> Cache { Cache() }
    func updateCache(_ cache: inout Cache, subviews: Subviews) { cache = Cache() }

    private func plan(_ width: CGFloat, _ subviews: Subviews, _ cache: inout Cache) -> Cache {
        if cache.width == width { return cache }
        // One group alone takes the whole width.
        let column = subviews.count < 2 ? width : (width - AlborSettingsMetrics.columnGap) / 2
        let heights = subviews.map { $0.sizeThatFits(.init(width: column, height: nil)).height }
        let split = subviews.count < 2 ? subviews.count
            : (1..<subviews.count).min { tallest(heights, $0) < tallest(heights, $1) } ?? 1
        cache = Cache(width: width, column: column, heights: heights, split: split)
        return cache
    }

    private func total(_ heights: ArraySlice<CGFloat>) -> CGFloat {
        heights.reduce(0, +) + spacing * CGFloat(max(0, heights.count - 1))
    }

    private func tallest(_ heights: [CGFloat], _ split: Int) -> CGFloat { max(total(heights[..<split]), total(heights[split...])) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: AlborSettingsMetrics.twoFrom, height: 0)).width
        guard width.isFinite else { return CGSize(width: AlborSettingsMetrics.twoFrom, height: 0) }
        let plan = plan(width, subviews, &cache)
        return CGSize(width: width, height: tallest(plan.heights, plan.split))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let plan = plan(bounds.width, subviews, &cache)
        var y = bounds.minY
        for (index, subview) in subviews.enumerated() {
            if index == plan.split { y = bounds.minY }
            let x = bounds.minX + (index < plan.split ? 0 : plan.column + AlborSettingsMetrics.columnGap)
            subview.place(at: CGPoint(x: x, y: y), proposal: .init(width: plan.column, height: plan.heights[index]))
            y += plan.heights[index] + spacing
        }
    }
}

private struct AlborSettingsSections<Content: View>: View {
    let content: Content
    @Environment(\.alborSettingsQuery) private var query
    @Environment(\.alborSettingsPageName) private var pageName
    @Environment(\.alborSettingsWords) private var words
    @Environment(\.alborSettingsColumns) private var columns

    private func isShown(_ row: Subview) -> Bool {
        guard !query.isEmpty else { return true }
        guard let name = row.containerValues.alborSetting else { return false }
        return AlborSettingsFind.matches(query, [name, row.containerValues.alborSettingFind, words[name] ?? "", pageName].joined(separator: " "))
    }

    var body: some View {
        let searching = !query.isEmpty
        let layout = columns == 2 && !searching ? AnyLayout(AlborSettingsColumns(spacing: 28)) : AnyLayout(VStackLayout(alignment: .leading, spacing: searching ? 0 : 28))
        layout {
            ForEach(sections: content) { section in
                let rows = section.content.filter(isShown)
                if !rows.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        if searching {
                            HStack(spacing: 4) {
                                Text(pageName)
                                if !section.header.isEmpty {
                                    Text("\u{203A}")
                                    section.header
                                }
                            }
                            .font(NookDesign.Font.secondary)
                            .foregroundStyle(.secondary)
                            .padding(.leading, AlborSettingsMetrics.inset)
                        } else if !section.header.isEmpty {
                            section.header
                                .font(NookDesign.Font.title)
                                .padding(.leading, AlborSettingsMetrics.inset)
                                .accessibilityAddTraits(.isHeader)
                        }
                        AlborSettingsCard(rows: rows)
                        if !searching, !section.footer.isEmpty {
                            section.footer
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, AlborSettingsMetrics.inset)
                        }
                    }
                    // Each group carries its own gap in a search, so sections with nothing found leave none.
                    .padding(.bottom, searching ? 20 : 0)
                    .preference(key: AlborSettingsFoundKey.self, value: searching ? rows.count : 0)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

public enum AlborSettingsMetrics {
    /// Text starts here inside a card, and headings line up with it.
    public static let inset: CGFloat = 14
    public static let rowHeight: CGFloat = 44
    public static let rowPadding: CGFloat = 9
    /// The widest a page's cards get.
    public static let width: CGFloat = 760
    /// Two columns of cards in a wide window (owner, 23 Dec 2026: a narrow strip left both sides empty): from this
    /// much room, up to this much, and the gap between them.
    public static let twoFrom: CGFloat = 1060
    public static let twoWidth: CGFloat = 1300
    public static let columnGap: CGFloat = 20
    /// The page, and the cards that stand on it a step lighter (owner, 22 Dec 2026, after the Mac's System
    /// Settings: one grey for both looked flat).
    public static let page = NookDesign.Surface.windowBackground
    public static let card = Color(nsColor: NSColor(name: "AlborSettingsCard") { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(srgbRed: 0x2B / 255, green: 0x2B / 255, blue: 0x2B / 255, alpha: 1) : .white
    })
}

private struct AlborSettingsCard: View {
    let rows: [Subview]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                let lit = row.containerValues.alborSetting.map { $0 == AlborSettingsFocus.shared.highlighted } ?? false
                row
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, AlborSettingsMetrics.inset)
                    .padding(.vertical, AlborSettingsMetrics.rowPadding)
                    .frame(minHeight: AlborSettingsMetrics.rowHeight)
                    // After minHeight, which alone lets a row shrink below what it holds (pictures slid under the next row).
                    .fixedSize(horizontal: false, vertical: true)
                    .background(.tint.opacity(lit ? 0.16 : 0))
                    .animation(NookDesign.Motion.quick, value: lit)
                    .overlay(alignment: .top) {
                        if row.id != rows.first?.id {
                            Rectangle().fill(NookDesign.Surface.hairline).frame(height: NookDesign.Size.hairlineWidth)
                                .padding(.horizontal, AlborSettingsMetrics.inset)
                        }
                    }
            }
        }
        .alborSettingsCard()
    }
}

public extension View {
    /// The ground a group of settings stands on: lighter than the page, with no line round it.
    func alborSettingsCard() -> some View {
        background(AlborSettingsMetrics.card)
            .clipShape(NookDesign.Radius.shape(NookDesign.Radius.lg))
    }
}

// MARK: - A section's header

/// What a section opens with, as the Mac's panes do: its picture, how things stand in a few words, and
/// sometimes one thing to do.
public struct AlborSettingsHeader<Picture: View, Trailing: View>: View {
    let title: String
    let line: String
    @ViewBuilder let picture: () -> Picture
    @ViewBuilder let trailing: () -> Trailing

    public init(_ title: String, _ line: String, @ViewBuilder picture: @escaping () -> Picture,
                @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }) {
        self.title = title
        self.line = line
        self.picture = picture
        self.trailing = trailing
    }

    public var body: some View {
        HStack(spacing: 16) {
            picture().accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(NookDesign.Font.titleLarge).accessibilityAddTraits(.isHeader)
                Text(line).font(NookDesign.Font.bodyRegular).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing().fixedSize()
        }
        .buttonStyle(AlborSettingsButtonStyle())
        .padding(16)
        .alborSettingsCard()
        .padding(.bottom, 28)
    }
}

/// The section's own symbol in a soft tile of the space's colour.
public struct AlborSettingsTile: View {
    let icon: AlborIconName
    public init(_ icon: AlborIconName) { self.icon = icon }

    public var body: some View {
        AlborIcon(icon, size: 26, filled: true, animated: false)
            .foregroundStyle(.tint)
            .frame(width: 52, height: 52)
            .background(.tint.opacity(0.18), in: NookDesign.Radius.shape(NookDesign.Radius.lg))
    }
}

// MARK: - Controls

extension View {
    /// What a control in Settings is made of (owner, 23 Dec 2026): a touch of ink under Liquid Glass that answers the
    /// pointer. Behind the label, never round it, so words and icons keep plain colours. Only the ink before macOS 26, or with
    /// Liquid Glass off: these lie on solid cards, where frost would show nothing.
    func alborSettingsGlass(_ ink: Double, in shape: RoundedRectangle) -> some View {
        modifier(AlborSettingsGlass(ink: ink, shape: shape))
    }
}

private struct AlborSettingsGlass: ViewModifier {
    let ink: Double
    let shape: RoundedRectangle
    @Environment(\.colorScheme) private var scheme
    @AppStorage(AlborGlass.onKey) private var glass = true

    func body(content: Content) -> some View {
        if #available(macOS 26, *), glass {
            // Glass brightens what is under it: good in dark, but on a white card it bleached the button away,
            // so in light the ink lies on the glass instead.
            let light = scheme == .light
            content
                .background(Color.primary.opacity(light ? ink : 0), in: shape)
                .background { Color.clear.glassEffect(.regular.interactive(), in: shape) }
                .background(Color.primary.opacity(light ? 0 : ink), in: shape)
        } else {
            content.background(Color.primary.opacity(ink), in: shape)
        }
    }
}

/// A quiet filled button that still reads as one in a window behind others.
public struct AlborSettingsButtonStyle: ButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var enabled
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(NookDesign.Font.bodyRegular)
                .foregroundStyle(configuration.role == .destructive ? AnyShapeStyle(NookDesign.Surface.bad) : AnyShapeStyle(.primary))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(minHeight: 26)
                .alborSettingsGlass(configuration.isPressed ? 0.16 : hovering && enabled ? 0.11 : 0.07,
                                    in: NookDesign.Radius.shape(NookDesign.Radius.sm))
                .contentShape(Rectangle())
                .opacity(enabled ? 1 : 0.4)
                .onHover { hovering = $0 }
                .animation(NookDesign.Motion.hover(hovering), value: hovering)
        }
    }
}

/// A menu of choices as the Mac's System Settings shows one: the choice in plain words, and a small badge with the arrows.
public struct AlborSettingsPopup<Value: Hashable>: View {
    let title: String
    let options: [(Value, String)]
    @Binding var selection: Value

    public init(_ title: String, _ options: [(Value, String)], selection: Binding<Value>) {
        self.title = title
        self.options = options
        self._selection = selection
    }

    public var body: some View {
        let chosen = options.first { $0.0 == selection }?.1 ?? ""
        Menu {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 8) {
                Text(chosen)
                AlborIcon(.chevronsUpDown, size: 12, animated: false)
                    .frame(width: 20, height: 20)
                    .alborSettingsGlass(0.08, in: NookDesign.Radius.shape(NookDesign.Radius.sm))
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(PopupStyle())
        .fixedSize()
        .accessibilityLabel(title)
        .accessibilityValue(chosen)
    }

    /// Bare until the pointer is on it; its badge keeps the right edge the switches have.
    private struct PopupStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }
        private struct Face: View {
            let configuration: ButtonStyleConfiguration
            @State private var hovering = false
            var body: some View {
                configuration.label
                    .font(NookDesign.Font.bodyRegular)
                    .foregroundStyle(.primary)
                    .padding(.vertical, 3)
                    .padding(.leading, 10)
                    .padding(.trailing, 3)
                    .background(Color.primary.opacity(configuration.isPressed ? 0.12 : hovering ? 0.07 : 0),
                                in: NookDesign.Radius.shape(NookDesign.Radius.sm + 3))
                    .padding(.trailing, -3)
                    .contentShape(Rectangle())
                    .onHover { hovering = $0 }
                    .animation(NookDesign.Motion.hover(hovering), value: hovering)
            }
        }
    }
}

#if os(macOS)
/// The name on the left, the switch at the far right.
public struct AlborSettingsToggleStyle: ToggleStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration) }

    private struct Row: View {
        let configuration: ToggleStyleConfiguration
        @Environment(\.labelsVisibility) private var labels

        var body: some View {
            HStack(spacing: 16) {
                if labels != .hidden {
                    configuration.label
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityHidden(true)
                }
                Toggle(configuration).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
        }
    }
}

public struct AlborSettingsLabeledStyle: LabeledContentStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 16) {
            configuration.label.frame(maxWidth: .infinity, alignment: .leading)
            configuration.content
        }
    }
}

// MARK: - Rows

/// One setting: its name, a line under it when the name isn't enough, its control on the right, and
/// pictures or swatches under the text.
public struct AlborPrefRow<Trailing: View, Below: View>: View {
    let title: String
    let detail: String?
    let find: String
    @ViewBuilder let trailing: () -> Trailing
    @ViewBuilder let below: () -> Below
    @Environment(\.isEnabled) private var enabled

    public init(_ title: String, detail: String? = nil, find: String = "",
                @ViewBuilder trailing: @escaping () -> Trailing, @ViewBuilder below: @escaping () -> Below) {
        self.title = title
        self.detail = detail
        self.find = find
        self.trailing = trailing
        self.below = below
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(NookDesign.Font.bodyRegular)
                    if let detail {
                        Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                // A switched-off control greys itself; its words have to be told.
                .opacity(enabled ? 1 : 0.4)
                // The control keeps its size; in a narrow page the words wrap instead.
                trailing().fixedSize()
            }
            below()
        }
        .id(AlborSettingsFocus.rowID(title))
        .containerValue(\.alborSetting, title)
        .containerValue(\.alborSettingFind, [detail ?? "", find].joined(separator: " "))
    }
}

extension AlborPrefRow where Below == EmptyView {
    public init(_ title: String, detail: String? = nil, find: String = "", @ViewBuilder trailing: @escaping () -> Trailing) {
        self.init(title, detail: detail, find: find, trailing: trailing, below: { EmptyView() })
    }
}

public struct AlborPrefToggle: View {
    let title: String
    let detail: String?
    let find: String
    @Binding var isOn: Bool

    public init(_ title: String, detail: String? = nil, find: String = "", isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        self.find = find
        self._isOn = isOn
    }

    public var body: some View {
        AlborPrefRow(title, detail: detail, find: find) {
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}

/// A choice from a menu.
public struct AlborPrefPicker<Value: Hashable>: View {
    let title: String
    let detail: String?
    let find: String
    let options: [(Value, String)]
    @Binding var selection: Value

    public init(_ title: String, detail: String? = nil, find: String = "", _ options: [(Value, String)], selection: Binding<Value>) {
        self.title = title
        self.detail = detail
        self.find = find
        self.options = options
        self._selection = selection
    }

    public var body: some View {
        AlborPrefRow(title, detail: detail, find: ([find] + options.map(\.1)).joined(separator: " ")) {
            AlborSettingsPopup(title, options, selection: $selection)
        }
    }
}

/// A short choice, all of it in view.
public struct AlborPrefSegments<Value: Hashable>: View {
    let title: String
    let detail: String?
    let find: String
    let options: [(Value, String)]
    @Binding var selection: Value

    public init(_ title: String, detail: String? = nil, find: String = "", _ options: [(Value, String)], selection: Binding<Value>) {
        self.title = title
        self.detail = detail
        self.find = find
        self.options = options
        self._selection = selection
    }

    public var body: some View {
        AlborPrefRow(title, detail: detail, find: ([find] + options.map(\.1)).joined(separator: " ")) {
            AlborSegmented(options, selection: $selection, quiet: true, glass: true)
        }
    }
}

/// Something to do or to open.
public struct AlborPrefButton: View {
    let title: String
    let detail: String?
    let find: String
    let value: String?
    let button: String
    let action: () -> Void

    public init(_ title: String, detail: String? = nil, find: String = "", value: String? = nil, _ button: String, action: @escaping () -> Void) {
        self.title = title
        self.detail = detail
        self.find = find
        self.value = value
        self.button = button
        self.action = action
    }

    public var body: some View {
        AlborPrefRow(title, detail: detail, find: find) {
            HStack(spacing: 10) {
                if let value { Text(value).foregroundStyle(.secondary).lineLimit(1) }
                Button(button, action: action).accessibilityLabel("\(button) \(title)")
            }
        }
    }
}

/// A row that opens a page inside the section.
public struct AlborPrefPaneButton: View {
    let title: String
    let detail: String?
    let find: String
    let button: String
    let pane: AlborSettingsPane
    @Environment(\.alborOpenSettingsPane) private var open

    public init(_ title: String, detail: String? = nil, find: String = "", _ button: String = "Show\u{2026}", pane: AlborSettingsPane) {
        self.title = title
        self.detail = detail
        self.find = find
        self.button = button
        self.pane = pane
    }

    public var body: some View {
        AlborPrefButton(title, detail: detail, find: find, button) { open(pane) }
    }
}
#endif

/// A short segmented choice, the chosen segment raised .
public struct AlborSegmented<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    /// A flat track and chosen segment in tints of the text colour, for a filled card.
    let quiet: Bool
    /// The chosen segment in Liquid Glass, for Settings.
    let glass: Bool
    @Environment(\.colorScheme) private var scheme

    public init(_ options: [(Value, String)], selection: Binding<Value>, quiet: Bool = false, glass: Bool = false) {
        self.options = options
        self._selection = selection
        self.quiet = quiet
        self.glass = glass
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { option in
                let selected = option.0 == selection
                Button { selection = option.0 } label: {
                    Text(option.1)
                        .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                        // On a light card the system's secondary is under 4.5:1.
                        .foregroundStyle(selected ? AnyShapeStyle(.primary)
                                         : quiet && scheme == .light ? AnyShapeStyle(Color(white: 0.28)) : AnyShapeStyle(.secondary))
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .background {
                            if selected, glass {
                                Color.clear.alborSettingsGlass(0.12, in: NookDesign.Radius.shape(8))
                            } else if selected, quiet {
                                NookDesign.Radius.shape(8).fill(Color.primary.opacity(0.14))
                            } else if selected {
                                NookDesign.Radius.shape(8).fill(NookDesign.Surface.raised)
                                    .shadow(color: .black.opacity(0.15), radius: 1, y: 0.5)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(quiet ? AnyShapeStyle(Color.primary.opacity(0.06)) : AnyShapeStyle(NookDesign.Surface.fill),
                    in: NookDesign.Radius.shape(10))
        .animation(NookDesign.Motion.quick, value: selection)
    }
}
