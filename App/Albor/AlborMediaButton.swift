// Licensed under GPL-3.0. See LICENSE.
//
//  AlborMediaButton.swift
//  Albor
//
//  With tabs across the top there is no sidebar for the What's playing card, so a toolbar button
//  stands for it, shown only while the card would be, and a click opens the card.
//  `MediaControlsView` still decides what is playing, so the two layouts can't drift apart.
//

import NookDesign
import SwiftUI

struct AlborMediaButton: View {
    let color: Color

    var body: some View {
        MediaControlsView(presentation: .toolbar(color))
    }
}

/// The button's face: the card's own equaliser bars, and the card in a popover.
struct AlborMediaToolbarButton<Card: View>: View {
    let color: Color
    let playing: Bool
    @Binding var isOpen: Bool
    @ViewBuilder let card: Card

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button { isOpen.toggle() } label: {
            Label { Text("Now Playing") } icon: {
                AlborEqualizer(playing: playing && !reduceMotion && !NookDesign.Motion.isReduced, color: color)
                    .frame(width: 14, height: 11)
            }
        }
        .labelStyle(.iconOnly)
        .foregroundStyle(color)
        .buttonStyle(NookIconButtonStyleAlbor(on: isOpen, radius: TopBarMetrics.buttonRadius, side: TopBarMetrics.control))
        .alborHelp("Now Playing")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            card
                .padding(8)
                .frame(width: 280)
        }
        .transition(.scale(scale: 0.8).combined(with: .opacity))
    }
}
