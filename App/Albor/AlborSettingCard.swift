// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSettingCard.swift
//  Albor
//
//  A setting shown in the chat as the real control (owner decision, 20 Dec 2026): Albor AI
//  answers "how do I put tabs in the sidebar?" with the switch itself, which changes the same
//  preference as Settings, and an "Open in Settings" button that lands on the row.
//  Entries come from AlborSettingsIndex.
//

import SwiftUI
import NookDesign
import NookSettings
import NookUI
import NookWeb

/// How a live card looks: today's in the old panel, or the quiet one of the Yab panel's chat
/// (docs/albor/design/panel-layout.html, `.card`).
enum AlborCardStyle {
    case panel, chat
}

extension EnvironmentValues {
    @Entry var alborCardStyle = AlborCardStyle.panel
}

/// The chat style's box: full width, a flat fill, no shadow, and an edge only with Increase Contrast.
struct AlborChatCardBox: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            // Light: the system's half-strength secondary words are under 4.5:1 on this grey. Dark is the default.
            .foregroundStyle(.primary, scheme == .dark ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color(white: 0.28)))
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(scheme == .dark ? Color(.sRGB, red: 0x2a / 255, green: 0x2b / 255, blue: 0x2e / 255)
                                        : Color(.sRGB, red: 0xda / 255, green: 0xdb / 255, blue: 0xdf / 255),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            // Increase Contrast: an edge, as the old panel's box has.
            .overlay {
                if contrast == .increased {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.5), lineWidth: 1)
                }
            }
    }
}

/// One setting as a compact card for the sidebar's width.
struct AlborSettingCard: View {
    let id: String
    var style = AlborCardStyle.panel
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(TabsController.self) private var tabs
    @State private var hoveringLink = false
    private let ui = AlborAIDisplay()

    var body: some View {
        if let entry = AlborSettingsIndex.entry(id) {
            if style == .chat {
                chatCard(entry).environment(\.alborCardStyle, .chat)
            } else {
                card(entry)
            }
        }
    }

    /// The control (or the title), the detail, then the way to the page.
    private func chatCard(_ entry: AlborSettingEntry) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if case .link = entry.control {
                Text(entry.title).font(ui.font(13.5, .semibold)).fixedSize(horizontal: false, vertical: true)
            } else {
                control(entry)
            }
            if let text = entry.detail {
                Text(text)
                    .font(ui.font(12.5))
                    .lineSpacing(2)
                    .foregroundStyle(ui.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            Button { open(entry) } label: {
                HStack(spacing: 4) {
                    Text("\(entry.section.name) settings")
                        .font(ui.font(12.5))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9 * ui.textScale, weight: .semibold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(hoveringLink ? AnyShapeStyle(.primary) : ui.secondary)
                // A hit area of 24 pt or more that takes no room in the card.
                .padding(.vertical, 5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hoveringLink = $0 }
            .padding(.vertical, -5)
            .padding(.top, 10)
            .accessibilityLabel("Open \(entry.title) in Settings")
        }
        .modifier(AlborChatCardBox())
        .accessibilityElement(children: .contain)
    }

    private func open(_ entry: AlborSettingEntry) {
        AlborSettingsTab.open(in: windowState, tabs: tabs, page: entry.section, pane: entry.pane, rowTitle: entry.rowTitle)
    }

    private func card(_ entry: AlborSettingEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                AlborIcon(entry.section.alborIcon, size: 11)
                Text(entry.section.name).font(NookDesign.Font.caption)
            }
            .foregroundStyle(.secondary)

            if case .link = entry.control {
                Text(entry.title).font(NookDesign.Font.label).fixedSize(horizontal: false, vertical: true)
                detail(entry)
            } else {
                control(entry)
                detail(entry)
            }

            Button {
                open(entry)
            } label: {
                Text("Open in Settings")
                    .font(NookDesign.Font.caption)
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(NookDesign.Surface.fill, in: Capsule(style: .circular))
                    .contentShape(Capsule(style: .circular))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(entry.title) in Settings")
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nookControlSurface(in: NookDesign.Radius.shape(NookDesign.Radius.lg))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func detail(_ entry: AlborSettingEntry) -> some View {
        if let text = entry.detail {
            Text(text)
                .font(NookDesign.Font.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func control(_ entry: AlborSettingEntry) -> some View {
        switch entry.control {
        case let .toggle(key, def, inverted):
            AlborCardToggle(title: entry.title, key: key, defaultValue: def, inverted: inverted)
        case let .serviceToggle(path):
            AlborCardServiceToggle(title: entry.title, path: path)
        case let .choice(key, def, options):
            AlborCardChoice(title: entry.title, key: key, defaultValue: def, options: options)
        case let .choiceInt(key, def, options):
            AlborCardChoiceInt(title: entry.title, key: key, defaultValue: def, options: options)
        case let .choiceBool(key, def, options):
            AlborCardChoiceBool(title: entry.title, key: key, defaultValue: def, options: options)
        case let .serviceChoice(get, set, options):
            AlborCardServiceChoice(title: entry.title, get: get, set: set, options: options)
        case .link:
            EmptyView()
        }
    }
}

// MARK: - Controls
// @AppStorage needs its key when the view is made, so each kind is a small view that takes it.

/// The title on the left, the switch on the right.
private struct AlborCardSwitchRow: View {
    let title: String
    @Binding var isOn: Bool
    @Environment(\.alborCardStyle) private var style
    private let ui = AlborAIDisplay()

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(title).font(style == .chat ? ui.font(13.5, .semibold) : NookDesign.Font.label)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}

private struct AlborCardToggle: View {
    let title: String
    let inverted: Bool
    @AppStorage private var stored: Bool

    init(title: String, key: String, defaultValue: Bool, inverted: Bool) {
        self.title = title
        self.inverted = inverted
        _stored = AppStorage(wrappedValue: defaultValue, key)
    }

    var body: some View {
        AlborCardSwitchRow(title: title, isOn: Binding(get: { stored != inverted }, set: { stored = $0 != inverted }))
    }
}

private struct AlborCardServiceToggle: View {
    let title: String
    let path: ReferenceWritableKeyPath<NookSettingsService, Bool>
    @Environment(\.nookSettings) private var settings

    var body: some View {
        AlborCardSwitchRow(title: title, isOn: Binding(get: { settings[keyPath: path] }, set: { settings[keyPath: path] = $0 }))
    }
}

/// A short choice: segments when they fit the card, a menu when not.
private struct AlborCardPicker<Value: Hashable>: View {
    let title: String
    let options: [(Value, String)]
    @Binding var selection: Value
    @Environment(\.alborCardStyle) private var style
    private let ui = AlborAIDisplay()

    var body: some View {
        VStack(alignment: .leading, spacing: style == .chat ? 10 : 6) {
            Text(title).font(style == .chat ? ui.font(13.5, .semibold) : NookDesign.Font.label)
                .fixedSize(horizontal: false, vertical: true)
            if options.count <= 3, options.reduce(0, { $0 + $1.1.count }) <= 28 {
                if style == .chat {
                    // The narrow card: the menu when the segments would not fit.
                    ViewThatFits(in: .horizontal) {
                        AlborSegmented(options, selection: $selection, quiet: true).fixedSize()
                        menu
                    }
                } else {
                    AlborSegmented(options, selection: $selection)
                }
            } else if style == .chat {
                menu
            } else {
                menu.fixedSize()
            }
        }
    }

    private var menu: some View {
        Picker(title, selection: $selection) {
            ForEach(options.indices, id: \.self) { Text(options[$0].1).tag(options[$0].0) }
        }
        .labelsHidden()
    }
}

private struct AlborCardChoice: View {
    let title: String
    let options: [(value: String, label: String)]
    @AppStorage private var stored: String

    init(title: String, key: String, defaultValue: String, options: [(value: String, label: String)]) {
        self.title = title
        self.options = options
        _stored = AppStorage(wrappedValue: defaultValue, key)
    }

    var body: some View {
        AlborCardPicker(title: title, options: options.map { ($0.value, $0.label) }, selection: $stored)
    }
}

private struct AlborCardChoiceInt: View {
    let title: String
    let options: [(Int, String)]
    @AppStorage private var stored: Int

    init(title: String, key: String, defaultValue: Int, options: [(Int, String)]) {
        self.title = title
        self.options = options
        _stored = AppStorage(wrappedValue: defaultValue, key)
    }

    var body: some View {
        AlborCardPicker(title: title, options: options, selection: $stored)
    }
}

private struct AlborCardChoiceBool: View {
    let title: String
    let options: [(Bool, String)]
    @AppStorage private var stored: Bool

    init(title: String, key: String, defaultValue: Bool, options: [(Bool, String)]) {
        self.title = title
        self.options = options
        _stored = AppStorage(wrappedValue: defaultValue, key)
    }

    var body: some View {
        AlborCardPicker(title: title, options: options, selection: $stored)
    }
}

private struct AlborCardServiceChoice: View {
    let title: String
    let get: @MainActor (NookSettingsService) -> String
    let set: @MainActor (NookSettingsService, String) -> Void
    let options: [(value: String, label: String)]
    @Environment(\.nookSettings) private var settings

    var body: some View {
        AlborCardPicker(title: title, options: options.map { ($0.value, $0.label) },
                        selection: Binding(get: { get(settings) }, set: { set(settings, $0) }))
    }
}
