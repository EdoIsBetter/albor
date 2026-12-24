// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPaletteFooter.swift
//  Albor
//
//  The address panel's footer, as in Dia: Go on the right. Brand v2: Go is the main action, in the
//  space colour (muted, white text). Gold stays for brand moments only. (Ask Albor removed 19 Dec
//  2026: Albor AI lives in the side panel.)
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
    let onGo: () -> Void
    @Environment(\.alborSpaceAccent) private var spaceAccent

    static let height: CGFloat = 30   // capsules; r15

    var body: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            Spacer(minLength: 0)

            Button(action: onGo) {
                HStack(spacing: NookDesign.Spacing.xs) {
                    Text("Go").font(NookDesign.Font.label)
                    AlborIcon(.cornerDownLeft, size: 12)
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
