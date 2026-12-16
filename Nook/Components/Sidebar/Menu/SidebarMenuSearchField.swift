// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarMenuSearchField.swift
//  Nook
//

import SwiftUI
import NookDesign
import NookUI

/// The history and downloads search field: a filled squircle the height of the sidebar's controls.
struct SidebarMenuSearchField: View {
    let prompt: LocalizedStringKey
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: NookDesign.Spacing.sm) {
            AlborIcon(.search)  // Albor: the animated set
                .font(NookDesign.Font.body)
                .foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .font(NookDesign.Font.secondary)
                .foregroundStyle(.primary)
                .focused($isFocused)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(NookDesign.Font.secondary)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, NookDesign.Spacing.lg)
        .frame(height: NookDesign.Size.chromeControl)
        .frame(maxWidth: .infinity)
        .contentShape(NookDesign.Radius.shape(NookDesign.Radius.md))
        .onTapGesture { isFocused = true }
        .nookControlSurface(in: NookDesign.Radius.shape(NookDesign.Radius.md))
    }
}

extension View {
    /// Albor (owner, 16 Dec 2026): in the right side panel a list fades out as it reaches the search row, so
    /// its text never meets the controls above it. Off (the full Library page) it is left alone.
    @ViewBuilder
    func alborTopFade(_ on: Bool) -> some View {
        if on {
            // The list starts as far down as the fade is tall, so at rest the first row is whole.
            contentMargins(.top, 20, for: .scrollContent)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.35), location: 0.45),
                                           .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 20)
                    Color.black
                }
            }
        } else {
            self
        }
    }
}

