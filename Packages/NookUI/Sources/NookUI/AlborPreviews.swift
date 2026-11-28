// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPreviews.swift
//  NookUI
//
//  Albor (28 Nov 2026): small drawings of the Albor window, so a choice shows what it changes
//  before you make it (onboarding, Settings › Appearance). Drawn in brand v2: the chrome is the
//  warm window neutral tinted by the space colour, the page a warm card, the chosen tab in the
//  space colour, the Dawn mark in gold on the page.
//

import SwiftUI
import NookDesign

public struct AlborWindowSketch: View {
    public enum Tabs: Hashable { case side, top }

    let tabs: Tabs
    var sidebarOnRight = false
    var favoritesBar = false
    var roomier = false
    var glass = false
    var tint: Color?

    public init(tabs: Tabs, sidebarOnRight: Bool = false, favoritesBar: Bool = false, roomier: Bool = false,
                glass: Bool = false, tint: Color? = nil) {
        self.tabs = tabs
        self.sidebarOnRight = sidebarOnRight
        self.favoritesBar = favoritesBar
        self.roomier = roomier
        self.glass = glass
        self.tint = tint
    }

    #if os(macOS)
    private var chrome: Color { NookDesign.Surface.chrome(tint: tint) }
    private var page: Color { Color(nsColor: NookDesign.Surface.alborSurface) }
    private var accent: Color { tint ?? Color(nsColor: NookDesign.Surface.alborNeutralTint) }
    #else
    private var chrome: Color { .gray }
    private var page: Color { .white }
    private var accent: Color { .accentColor }
    #endif

    public var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / 200   // drawn at 200 wide, scaled
            ZStack {
                if glass {
                    // The desktop behind, so glass reads as glass.
                    LinearGradient(colors: [.orange.opacity(0.7), .purple.opacity(0.6), .blue.opacity(0.7)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    chrome.opacity(0.55)
                } else {
                    chrome
                }
                Group {
                    if tabs == .top { topLayout(s) } else { sideLayout(s) }
                }
                .padding(6 * s)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10 * s, style: .continuous))
        }
        .aspectRatio(200 / 130, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func lights(_ s: CGFloat) -> some View {
        HStack(spacing: 2.5 * s) {
            Circle().fill(Color(red: 1, green: 0.37, blue: 0.34)).frame(width: 5 * s, height: 5 * s)
            Circle().fill(Color(red: 1, green: 0.74, blue: 0.18)).frame(width: 5 * s, height: 5 * s)
            Circle().fill(Color(red: 0.16, green: 0.78, blue: 0.25)).frame(width: 5 * s, height: 5 * s)
        }
    }

    private func tab(_ s: CGFloat, selected: Bool, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 3 * s, style: .continuous)
            .fill(selected ? accent.opacity(0.85) : Color.primary.opacity(0.13))
            .frame(height: height * s)
    }

    private func pageCard(_ s: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 6 * s, style: .continuous)
            .fill(page)
            .overlay {
                Image("AlborMark", bundle: .main)
                    .resizable()
                    .renderingMode(.template)
                    .foregroundStyle(Color(red: 0.89, green: 0.69, blue: 0.33))
                    .frame(width: 18 * s, height: 18 * s)
                    .opacity(0.9)
            }
    }

    private func sideLayout(_ s: CGFloat) -> some View {
        let rowHeight: CGFloat = roomier ? 11 : 8
        let sidebar = VStack(alignment: .leading, spacing: (roomier ? 4 : 3) * s) {
            lights(s).padding(.bottom, 3 * s)
            ForEach(0..<(roomier ? 5 : 6), id: \.self) { i in tab(s, selected: i == 1, height: rowHeight) }
            Spacer(minLength: 0)
        }
        .frame(width: 46 * s)
        return HStack(spacing: 6 * s) {
            if !sidebarOnRight { sidebar }
            pageCard(s)
            if sidebarOnRight { sidebar }
        }
    }

    private func topLayout(_ s: CGFloat) -> some View {
        VStack(spacing: 4 * s) {
            HStack(spacing: 3 * s) {
                lights(s).padding(.trailing, 3 * s)
                ForEach(0..<4, id: \.self) { i in tab(s, selected: i == 1, height: 10) }
            }
            if favoritesBar {
                HStack(spacing: 3 * s) {
                    ForEach(0..<5, id: \.self) { _ in
                        Capsule().fill(Color.primary.opacity(0.13)).frame(width: 16 * s, height: 5 * s)
                    }
                    Spacer(minLength: 0)
                }
            }
            pageCard(s)
        }
    }
}

/// A preview with its label, chosen by clicking. The chosen one gets a ring in the space colour.
public struct AlborPreviewChoice<Preview: View>: View {
    let label: String
    let selected: Bool
    var ring: Color
    let action: () -> Void
    @ViewBuilder let preview: () -> Preview
    @State private var hovering = false

    public init(_ label: String, selected: Bool, ring: Color = .accentColor, action: @escaping () -> Void,
                @ViewBuilder preview: @escaping () -> Preview) {
        self.label = label
        self.selected = selected
        self.ring = ring
        self.action = action
        self.preview = preview
    }

    public var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                preview()
                    .padding(3)
                    .overlay {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(selected ? ring : Color.primary.opacity(hovering ? 0.25 : 0.1),
                                          lineWidth: selected ? 2.5 : 1)
                    }
                Text(label)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? .primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .animation(.easeOut(duration: 0.12), value: selected)
    }
}
