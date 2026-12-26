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

/// Albor (owner, 26 Dec 2026): the same move as the first screens, from any browser on this Mac, any time.
struct BrowserImportDialog: DialogPresentable {
    @EnvironmentObject private var browserManager: BrowserManager
    let onCancel: () -> Void

    private enum Stage { case pick, locked, reading, choose, bringing, here, nothing }
    @State private var stage = Stage.pick
    @State private var move = AlborMove()
    @State private var installed = AlborFirstSource.installed

    init(onCancel: @escaping () -> Void) { self.onCancel = onCancel }

    func dialogHeader() -> DialogHeader {
        let name = move.name
        let (title, line): (String, String) = switch stage {
        case .pick: ("Import from another browser", "What you already have in Albor stays.")
        case .locked: ("macOS keeps \(name)’s files locked", "Turn on Albor under Full Disk Access, then open this window again.")
        case .reading: ("Looking at \(name)", move.source?.asksDia == true ? "macOS may ask if Albor can see its tabs." : "This takes a moment.")
        case .choose: ("Bring these over?", "Each one becomes a space, with its own tabs and colour.")
        case .bringing: ("Bringing your things over", "This takes a moment.")
        case .here: ("Your things are here", move.summary)
        case .nothing: ("Nothing came over from \(name)", "It may be empty, or macOS said no.")
        }
        return DialogHeader(icon: "square.and.arrow.down.on.square", title: title, subtitle: line)
    }

    @ViewBuilder
    func dialogContent() -> some View {
        switch stage {
        case .pick:
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(installed) { item in
                    Button { move.source = item } label: {
                        VStack(spacing: 8) {
                            if let icon = item.icon { Image(nsImage: icon).resizable().frame(width: 48, height: 48) }
                            Text(item.name).font(NookDesign.Font.body).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(move.source == item ? NookDesign.Surface.fillPressed : NookDesign.Surface.fill,
                                    in: NookDesign.Radius.shape(NookDesign.Radius.control))
                        .contentShape(NookDesign.Radius.shape(NookDesign.Radius.control))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(move.source == item ? .isSelected : [])
                }
            }
            .onAppear { move.source = move.source ?? installed.first }
        case .choose:
            AlborMoveList(move: move, ink: .primary, soft: .secondary, row: NookDesign.Surface.fill)
        case .reading, .bringing:
            ProgressView().controlSize(.small).frame(maxWidth: .infinity)
        case .here:
            if let line = move.passwordLine {
                VStack(alignment: .leading, spacing: 8) {
                    Text(line)
                    ForEach(Array((move.fileSteps ?? []).enumerated()), id: \.offset) { Text("\($0.offset + 1). \($0.element)").foregroundStyle(.secondary) }
                }
                .font(NookDesign.Font.body)
                .fixedSize(horizontal: false, vertical: true)
            }
        case .locked, .nothing: EmptyView()
        }
    }

    func dialogFooter() -> DialogFooter {
        let cancel = DialogButton(text: "Cancel", variant: .secondary, keyboardShortcut: .escape, action: onCancel)
        let buttons: [DialogButton] = switch stage {
        case .pick: [cancel, DialogButton(text: "Continue", variant: .primary, keyboardShortcut: .return, isEnabled: move.source != nil, action: look)]
        case .locked: [cancel, DialogButton(text: "Open System Settings", variant: .primary, keyboardShortcut: .return) {
            NSWorkspace.shared.open(AlborChromeImport.fullDiskAccessURL)
        }]
        case .reading, .bringing: []
        case .choose: [cancel, DialogButton(text: "Bring them over", variant: .primary, keyboardShortcut: .return, isEnabled: !move.chosen.isEmpty, action: bring)]
        case .nothing: [cancel, DialogButton(text: "Try again", variant: .primary, keyboardShortcut: .return, action: look)]
        case .here: hereButtons
        }
        return DialogFooter(rightButtons: buttons)
    }

    private var hereButtons: [DialogButton] {
        let ready = move.signIns != .working
        var out: [DialogButton] = []
        if move.offersSignIns {
            out.append(DialogButton(text: move.signIns == .refused ? "Try again" : "Bring them too", isEnabled: ready) {
                Task { await move.bringSignIns(into: browserManager) }
            })
        }
        if move.fileSteps != nil { out.append(DialogButton(text: "Choose the file…", isEnabled: ready) { move.choosePasswordsFile() }) }
        return out + [DialogButton(text: "Done", variant: .primary, keyboardShortcut: .return, isEnabled: ready, action: offerExtensions)]
    }

    private func look() {
        guard let source = move.source else { return }
        guard source.access != .blocked else { stage = .locked; return }
        stage = .reading
        Task {
            await move.look(at: source, for: browserManager)
            if move.plan.count > 1 { stage = .choose } else { bring() }
        }
    }

    private func bring() {
        stage = .bringing
        Task {
            try? await Task.sleep(for: .milliseconds(200))   // placing holds the main thread: let the words show first
            stage = await move.bring(into: browserManager) ? .here : .nothing
        }
    }

    private func offerExtensions() {
        let manager = browserManager, source = move.source
        onCancel()
        guard source?.isChromium == true else { return }
        Task {
            let choices = await manager.extensionChoices(from: source)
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

