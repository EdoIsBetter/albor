// Licensed under GPL-3.0. See LICENSE.
//
//  AlborTabUndoButton.swift
//  Albor
//
//  Undo under an Albor AI reply that reorganised tabs. It shows while that reorganisation is
//  still the latest one TabOrganizerManager can undo.
//

import SwiftUI
import NookDesign

struct AlborTabUndoButton: View {
    let undoID: UUID?
    @EnvironmentObject private var browserManager: BrowserManager
    @Environment(TabOrganizerManager.self) private var organizer

    var body: some View {
        if let undoID, organizer.undoID == undoID {
            Button {
                organizer.undoLastOrganization(using: browserManager.tabs)
            } label: {
                Label("Undo tab changes", systemImage: "arrow.uturn.backward")
                    .font(NookDesign.Font.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(NookDesign.Surface.hairline, in: NookDesign.Radius.shape(NookDesign.Radius.sm))
            }
            .buttonStyle(.plain)
            .help("Put the tabs back as they were")
        }
    }
}
