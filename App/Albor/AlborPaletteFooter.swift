// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPaletteFooter.swift
//  Albor
//
//  The address panel's footer, as in Dia: Ask Albor AI on the left (a toggle: on, Return asks the
//  assistant), Go on the right. Brand v2: Go is the main action, in the space colour (muted, white
//  text); Ask is a soft control, raised when on. Gold stays for brand moments only.
//

import SwiftUI
import NookSettings
import NookDesign
import NookUI

enum AlborBrand {
    /// Sunrise gold (#EEB048; #F2B95A on dark) and its ink (#2A1C05, 12.1:1 on gold).
    static func gold(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0xF2 / 255, green: 0xB9 / 255, blue: 0x5A / 255)
                        : Color(red: 0xEE / 255, green: 0xB0 / 255, blue: 0x48 / 255)
    }
    static let goldInk = Color(red: 0x2A / 255, green: 0x1C / 255, blue: 0x05 / 255)
}

struct AlborPaletteFooter: View {
    @Binding var askMode: Bool
    let onGo: () -> Void
    /// Albor: Ask with no agent connected opens the Ask page on its "Connect your agent" note.
    var onNeedsAgent: (() -> Void)? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.alborSpaceTint) private var spaceTint
    @Environment(\.alborSpaceAccent) private var spaceAccent
    @State private var askHover = false

    static let height: CGFloat = 30   // capsules; r15

    var body: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            if AlborFeatures.askAlbor {
            Button {
                if !askMode, !AlborAgent.isConnected, let onNeedsAgent { onNeedsAgent(); return }
                withAnimation(NookDesign.Motion.quick) { askMode.toggle() }
            } label: {
                // The icon is drawn through a blend mode and, inheriting the dimmed `.secondary` style, came out
                // as a grey box. It takes `.primary` itself and is dimmed with opacity.
                HStack(spacing: 6) {
                    AlborIcon(.sparkle, size: 14, filled: askMode)
                        .environment(\.alborIconHover, askHover)
                        .foregroundStyle(.primary)
                        .opacity(askMode ? 1 : 0.6)
                    Text("Ask Albor AI")
                }
                    .font(NookDesign.Font.body)
                    .padding(.horizontal, NookDesign.Spacing.lg)
                    .frame(height: Self.height)
                    .background {
                        let shape = Capsule(style: .continuous)
                        if askMode {
                            shape.fill(NookDesign.Surface.raised)
                                .overlay(shape.strokeBorder(NookDesign.Surface.hairline, lineWidth: NookDesign.Size.hairlineWidth))
                                .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
                        } else {
                            Color.clear.nookControlSurface(in: shape)
                        }
                    }
                    .foregroundStyle(askMode ? .primary : .secondary)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .onHover { askHover = $0 }
            .help("Ask Albor: your agent searches the web and writes the answer as a page")
            }

            Spacer(minLength: 0)

            Button(action: onGo) {
                HStack(spacing: NookDesign.Spacing.xs) {
                    Text(askMode ? "Ask" : "Go").font(NookDesign.Font.label)
                    Image(systemName: "return").font(.system(size: 11, weight: .semibold))
                }
                .padding(.horizontal, NookDesign.Spacing.lg)
                .frame(height: Self.height)
                .background(NookDesign.Surface.action(accent: spaceAccent), in: Capsule(style: .continuous))
                .foregroundStyle(NookDesign.Surface.onAction(accent: spaceAccent))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, NookDesign.Spacing.sm)
        .padding(.top, NookDesign.Spacing.sm)
    }
}
