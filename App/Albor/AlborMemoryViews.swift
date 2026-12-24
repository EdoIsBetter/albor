// Licensed under GPL-3.0. See LICENSE.
//
//  AlborMemoryViews.swift
//  Albor
//
//  Settings › AI › Memory: the switch, the notes grouped by kind, edit, Forget one, Forget everything, Show in
//  Finder. Adapted from Yab (Apache-2.0): Sources/Fast/MemorySettings.swift. See THIRD_PARTY_NOTICES.md.
//

import SwiftUI
import NookDesign
import NookUI
import NookWeb

struct AlborMemorySection: View {
    @AppStorage(AlborMemory.key) private var on = true
    @EnvironmentObject private var browserManager: BrowserManager
    @State private var notes: [AlborMemoryNote] = []
    @State private var editing: AlborMemoryNote?

    var body: some View {
        Section {
            Toggle(isOn: $on) {
                VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                    Text("Memory").font(NookDesign.Font.body)
                    Text("Your AI remembers what you tell it, as notes on this Mac. You see each one in the chat and can forget it.")
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Memory")
        } footer: {
            Text("With memory on, Your AI reads the notes and they are sent with your messages to the company behind your plan (Anthropic, OpenAI or Google). Albor AI, on this Mac, reads only “About you”. Private windows never use memory. Turning it off keeps the notes.")
        }
        .onAppear(perform: reload)

        ForEach(AlborMemory.groups, id: \.self) { group in
            let rows = notes.filter { $0.group == group }
            if !rows.isEmpty {
                Section(group) {
                    ForEach(rows) { note in
                        HStack(spacing: NookDesign.Spacing.md) {
                            Button { editing = note } label: {
                                VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                                    Text(note.title).font(NookDesign.Font.body)
                                    Text(note.preview).font(NookDesign.Font.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(note.title). \(note.preview). Edit")
                            Button("Forget\u{2026}") { confirmForget(note) }
                                .controlSize(.small)
                                .accessibilityLabel("Forget \(note.title)")
                        }
                    }
                }
            }
        }

        Section {
            Button("Show in Finder") { AlborMemory.showInFinder() }
            Button("Forget everything\u{2026}", role: .destructive, action: confirmForgetAll)
        }
        .sheet(item: $editing, onDismiss: reload) { note in AlborMemoryEditor(note: note) }
    }

    private func reload() { notes = AlborMemory.notes() }

    private func confirmForget(_ note: AlborMemoryNote) {
        let isNote = note.path == "USER.md" || note.path == "MEMORY.md"
        browserManager.dialogManager.showDialog {
            StandardDialog(
                header: {
                    DialogHeader(icon: "trash.fill", title: "Forget \u{201C}\(note.title)\u{201D}?",
                                 subtitle: isNote ? "The note is emptied. This can't be undone." : "The note is deleted for good. This can't be undone.")
                },
                content: { EmptyView() },
                footer: {
                    DialogFooter(rightButtons: [
                        DialogButton(text: "Cancel", variant: .secondary, action: { browserManager.dialogManager.closeDialog() }),
                        DialogButton(text: "Forget", iconName: "trash", variant: .primary, action: {
                            AlborMemory.forget(page: note.path)
                            browserManager.dialogManager.closeDialog()
                            reload()
                        }),
                    ])
                }
            )
        }
    }

    private func confirmForgetAll() {
        browserManager.dialogManager.showDialog {
            StandardDialog(
                header: {
                    DialogHeader(icon: "trash.fill", title: "Forget Everything?",
                                 subtitle: "Every note, and the daily log, is deleted for good. This can't be undone.")
                },
                content: { EmptyView() },
                footer: {
                    DialogFooter(rightButtons: [
                        DialogButton(text: "Cancel", variant: .secondary, action: { browserManager.dialogManager.closeDialog() }),
                        DialogButton(text: "Forget Everything", iconName: "trash", variant: .primary, action: {
                            AlborMemory.forgetEverything()
                            browserManager.dialogManager.closeDialog()
                            reload()
                        }),
                    ])
                }
            )
        }
    }
}

/// A note in a plain Markdown editor.
struct AlborMemoryEditor: View {
    let note: AlborMemoryNote
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.md) {
            Text(note.title).font(NookDesign.Font.label)
            TextEditor(text: $text)
                .font(.system(.body, design: .monospaced))
                .frame(minWidth: 420, minHeight: 260)
                .accessibilityLabel("\(note.title), Markdown")
            if let problem { Text(problem).font(NookDesign.Font.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    problem = AlborMemory.save(note.path, text)
                    if problem == nil { dismiss() }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .onAppear { text = AlborMemory.read(note.path) ?? "" }
    }
}
