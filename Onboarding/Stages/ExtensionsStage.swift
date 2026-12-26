// Licensed under GPL-3.0. See LICENSE.
//
//  ExtensionsStage.swift
//  Nook
//

import NookDesign
import SwiftUI

struct ExtensionsStage: View {
    let choices: [ExtensionChoice]
    let preview: @MainActor (ExtensionOffer) async -> ExtensionConsentPreview?
    let onDone: ([ExtensionOffer]) -> Void

    @State private var selection: ExtensionSelection

    init(
        choices: [ExtensionChoice],
        preview: @escaping @MainActor (ExtensionOffer) async -> ExtensionConsentPreview?,
        onDone: @escaping ([ExtensionOffer]) -> Void
    ) {
        self.choices = choices
        self.preview = preview
        self.onDone = onDone
        _selection = State(initialValue: ExtensionSelection(choices))
    }

    var body: some View {
        // Albor: the first screens' look (AlborFirstLook).
        AlborFirstPage(title: "Bring your extensions.", line: ExtensionChoiceList.subtitle(for: choices)) {
            VStack(spacing: 24) {
                ExtensionChoiceList(choices: choices, selection: $selection, preview: preview)
                    .padding(20)
                    .frame(width: 440)
                    .background(.white.opacity(0.6), in: NookDesign.Radius.shape(NookDesign.Radius.xxl))
                HStack(spacing: 8) {
                    Button(selection.installTitle) { onDone(selection.chosen(from: choices)) }
                        .buttonStyle(AlborFirstButtonStyle()).keyboardShortcut(.defaultAction)
                    Button("Skip") { onDone([]) }.buttonStyle(AlborFirstButtonStyle(main: false))
                }
            }
        }
    }
}
