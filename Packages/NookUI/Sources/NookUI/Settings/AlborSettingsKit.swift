// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSettingsKit.swift
//  NookUI
//
//  Albor (28 Nov 2026): the Settings page's rows. Each setting is one row in a rounded group:
//  an icon in a soft tile, the setting's name with one plain line under it, and its control on
//  the right (a switch, a segmented choice, a slider), or pictures to pick from under the text.
//  Groups sit under a small capitals header with its own icon.
//

import SwiftUI
import NookDesign

/// A titled group of rows: small capitals header, then the rows in one rounded card.
public struct AlborSettingsGroup<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: () -> Content

    public init(_ title: String, icon: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                Text(title.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(0.6)
            }
            .foregroundStyle(.secondary)
            .padding(.leading, 4)
            VStack(spacing: 0) {
                _VariadicView.Tree(AlborDividedRows()) { content() }
            }
            .background(NookDesign.Surface.fill.opacity(0.6), in: NookDesign.Radius.shape(16))
            .overlay(NookDesign.Radius.shape(16).strokeBorder(NookDesign.Surface.hairline, lineWidth: NookDesign.Size.hairlineWidth))
        }
    }
}

/// Puts a hairline between the rows of a group.
private struct AlborDividedRows: _VariadicView_MultiViewRoot {
    func body(children: _VariadicView.Children) -> some View {
        let last = children.last?.id
        ForEach(children) { child in
            child
            if child.id != last {
                Rectangle().fill(NookDesign.Surface.hairline).frame(height: NookDesign.Size.hairlineWidth)
                    .padding(.leading, 62)
            }
        }
    }
}

/// One setting: icon tile, name, one line of detail, and its control (trailing) or a wide
/// control under the text (pictures).
public struct AlborSettingRow<Trailing: View, Below: View>: View {
    let icon: String
    let title: String
    let detail: String?
    let info: String?
    @ViewBuilder let trailing: () -> Trailing
    @ViewBuilder let below: () -> Below

    public init(_ title: String, icon: String, detail: String? = nil, info: String? = nil,
                @ViewBuilder trailing: @escaping () -> Trailing,
                @ViewBuilder below: @escaping () -> Below) {
        self.icon = icon
        self.title = title
        self.detail = detail
        self.info = info
        self.trailing = trailing
        self.below = below
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 34, height: 34)
                    .background(NookDesign.Surface.fill, in: NookDesign.Radius.shape(10))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(title).font(.system(size: 13.5, weight: .semibold))
                        if let info {
                            Image(systemName: "info.circle")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .help(info)
                        }
                    }
                    if let detail {
                        Text(detail)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 12)
                trailing()
            }
            below()
                .padding(.leading, 48)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

extension AlborSettingRow where Below == EmptyView {
    public init(_ title: String, icon: String, detail: String? = nil, info: String? = nil,
                @ViewBuilder trailing: @escaping () -> Trailing) {
        self.init(title, icon: icon, detail: detail, info: info, trailing: trailing, below: { EmptyView() })
    }
}


/// A switch row.
public struct AlborToggleRow: View {
    let title: String
    let icon: String
    let detail: String?
    let info: String?
    @Binding var isOn: Bool

    public init(_ title: String, icon: String, detail: String? = nil, info: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.icon = icon
        self.detail = detail
        self.info = info
        self._isOn = isOn
    }

    public var body: some View {
        AlborSettingRow(title, icon: icon, detail: detail, info: info) {
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch)
        }
    }
}

/// A short segmented choice, the chosen segment raised (as in the screenshot's Frosted | Liquid).
public struct AlborSegmented<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value

    public init(_ options: [(Value, String)], selection: Binding<Value>) {
        self.options = options
        self._selection = selection
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { option in
                let selected = option.0 == selection
                Button { selection = option.0 } label: {
                    Text(option.1)
                        .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? .primary : .secondary)
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .background {
                            if selected {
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
        .background(NookDesign.Surface.fill, in: NookDesign.Radius.shape(10))
        .animation(NookDesign.Motion.quick, value: selection)
    }
}

/// A slider with words at both ends.
public struct AlborEndsSlider: View {
    let low: String
    let high: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1

    public init(_ low: String, _ high: String, value: Binding<Double>, range: ClosedRange<Double> = 0...1) {
        self.low = low
        self.high = high
        self._value = value
        self.range = range
    }

    public var body: some View {
        HStack(spacing: 8) {
            Text(low).font(.system(size: 11)).foregroundStyle(.secondary)
            Slider(value: $value, in: range).labelsHidden().frame(width: 150)
            Text(high).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}

/// The page's own picture of a page as a card or edge to edge.
public struct AlborCardSketch: View {
    let card: Bool
    public init(card: Bool) { self.card = card }

    public var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(NookDesign.Surface.fill)
            HStack(spacing: card ? 5 : 0) {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(0..<3, id: \.self) { _ in Capsule().fill(.secondary.opacity(0.5)).frame(width: 14, height: 2.5) }
                    Spacer(minLength: 0)
                }
                .padding(.top, 8)
                .padding(.leading, 7)
                .frame(width: 26)
                if card {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.black.opacity(0.55))
                        .padding(.vertical, 6).padding(.trailing, 6)
                } else {
                    Rectangle().fill(NookDesign.Surface.hairline).frame(width: 1)
                    Rectangle().fill(.clear)
                }
            }
        }
        .frame(width: 110, height: 72)
    }
}
