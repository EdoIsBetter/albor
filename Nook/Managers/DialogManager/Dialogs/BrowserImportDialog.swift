// Licensed under GPL-3.0. See LICENSE.
//
//  BrowserImportDialog.swift
//  Nook
//
//  Created by Maciek Bagiński on 14/10/2025.
//
//

import AppKit
import NookDesign
import SwiftUI

struct BrowserImportDialog: DialogPresentable {
    @EnvironmentObject private var browserManager: BrowserManager
    let onCancel: () -> Void

    init(
        onCancel: @escaping () -> Void
    ) {
        self.onCancel = onCancel
    }

    func dialogHeader() -> DialogHeader {
        DialogHeader(
            icon: "square.and.arrow.down.on.square",
            title: "Import your essentials",
            subtitle: "Bring your spaces and tabs over from Arc or Dia."
        )
    }

    @ViewBuilder
    func dialogContent() -> some View {
        // Albor: Dia too (read from a running Dia through its AppleScript).
        Text("Arc: spaces, tabs, folders, favourites, extensions, Air Traffic Control rules and the last 30 days of archived tabs.\nDia: spaces with their names and colours, favorites, open tabs, bookmarks and history. Keep Dia open while it runs.")
            .font(NookDesign.Font.body)
            .foregroundStyle(.secondary)
    }

    func dialogFooter() -> DialogFooter {
        DialogFooter(
            rightButtons: [
                DialogButton(
                    text: "Maybe later",
                    variant: .secondary,
                    keyboardShortcut: .escape,
                    action: onCancel
                ),
                DialogButton(
                    text: "Import from Dia",
                    variant: .secondary,
                    action: handleDia
                ),
                DialogButton(
                    text: "Import from Arc",
                    variant: .primary,
                    keyboardShortcut: .return,
                    action: handleCreate
                )
            ]
        )
    }

    /// Albor: Dia's spaces, favourites, open tabs and history (AlborDiaImport).
    private func handleDia() {
        let manager = browserManager
        onCancel()
        Task {
            let summary = await manager.importDiaSpaces()
            let alert = NSAlert()
            alert.messageText = "Import from Dia"
            alert.informativeText = summary
            alert.runModal()
        }
    }

    private func handleCreate() {
        let manager = browserManager
        onCancel()
        if manager.nookSettings?.didImportFromArc == true {
            let again = NSAlert()
            again.messageText = "Import from Arc again?"
            again.informativeText = "Spaces from your last import stay, so you'll end up with two of each."
            again.addButton(withTitle: "Import Again")
            again.addButton(withTitle: "Cancel")
            guard again.runModal() == .alertFirstButtonReturn else { return }
        }
        Task {
            let alert = NSAlert()
            if let summary = await manager.importArcData() {
                alert.messageText = "Imported from Arc"
                alert.informativeText = summary
            } else {
                alert.messageText = "Couldn't import from Arc"
                alert.informativeText = "Albor didn't find any Arc spaces on this Mac."
            }
            alert.runModal()
            let choices = await manager.extensionChoices(includingArc: true)
            guard !choices.isEmpty else { return }
            manager.dialogManager.showDialog(
                ExtensionImportDialog(
                    choices: choices,
                    preview: { await manager.extensionManager?.consentPreview(of: $0) }
                ) { chosen in
                    manager.closeDialog()
                    manager.extensionManager?.install(chosen)
                },
                closesOnBackdropClick: false
            )
        }
    }
}

struct ExtensionImportDialog: DialogPresentable {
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

    func dialogHeader() -> DialogHeader {
        DialogHeader(
            icon: "puzzlepiece.extension",
            title: "Bring your extensions",
            subtitle: ExtensionChoiceList.subtitle(for: choices)
        )
    }

    func dialogContent() -> some View {
        ExtensionChoiceList(choices: choices, selection: $selection, preview: preview)
    }

    func dialogFooter() -> DialogFooter {
        DialogFooter(
            rightButtons: [
                DialogButton(text: "Skip", keyboardShortcut: .escape) { onDone([]) },
                DialogButton(text: selection.installTitle, variant: .primary) {
                    onDone(selection.chosen(from: choices))
                },
            ]
        )
    }
}

