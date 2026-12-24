// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSelectionSettings.swift
//  Albor
//
//  Settings › AI › Selection commands: the list (on/off, which AI, drag to reorder), Add Command…, edit and
//  delete for the person's own, reset for the built-in ones, and "Translate to". Adapted from Yab
//  (Apache-2.0): CommandSettings.swift and QuickActionSettings.swift (the list and the command editor).
//  See THIRD_PARTY_NOTICES.md.
//

import NookDesign
import SwiftUI

struct AlborSelectionSettingsSection: View {
    @State private var commands: [AlborSelectionCommand] = AlborSelectionStore.load()
    @State private var editing: Draft?
    @AppStorage(AlborSelectionStore.translateKey) private var translateTo = ""

    struct Draft: Identifiable {
        var id: String { command.id }
        var command: AlborSelectionCommand
        var isNew: Bool
    }

    var body: some View {
        Section {
            ForEach(commands) { command in row(command) }
            HStack {
                Button("Add Command\u{2026}") {
                    editing = Draft(command: AlborSelectionCommand(id: UUID().uuidString, name: "", prompt: "",
                                                                    executor: AlborSelectionCommand.mac, custom: true), isNew: true)
                }
                Spacer()
                Button("Reset Built-in Commands") { resetBuiltIns() }
            }
            Picker(selection: $translateTo) {
                ForEach(AlborSelectionStore.translateChoices, id: \.code) { Text($0.name).tag($0.code) }
            } label: {
                VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                    Text("Translate to").font(NookDesign.Font.body)
                    Text("Automatic uses your Mac's language, or English when the text is already in it")
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Selection commands")
        } footer: {
            Text("Select text on a page and right-click: Albor AI lists these. In a text box, rewriting commands replace the text and you can undo it; elsewhere the answer shows in a card. Albor AI runs on this Mac. Your AI uses your Claude or ChatGPT plan, so the selected text goes to its company; it never runs in private windows. Nothing is sent from password fields.")
        }
        .sheet(item: $editing) { draft in
            AlborSelectionEditor(draft: draft) { saved in
                if let at = commands.firstIndex(where: { $0.id == saved.id }) { commands[at] = saved } else { commands.append(saved) }
                save()
                editing = nil
            } cancel: { editing = nil }
        }
        .onReceive(NotificationCenter.default.publisher(for: .alborSelectionCommandsChanged)) { _ in
            let fresh = AlborSelectionStore.load()
            if fresh != commands { commands = fresh }
        }
    }

    private func row(_ command: AlborSelectionCommand) -> some View {
        HStack(spacing: NookDesign.Spacing.md) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Toggle(isOn: Binding(get: { command.enabled }, set: { value in change(command.id) { $0.enabled = value } })) {
                Text(command.menuTitle).font(NookDesign.Font.body)
            }
            Picker("AI", selection: Binding(get: { command.executor },
                                            set: { value in change(command.id) { $0.executor = value } })) {
                Text("Albor AI").tag(AlborSelectionCommand.mac)
                Text("Your AI").tag(AlborSelectionCommand.agent)
            }
            .labelsHidden()
            .fixedSize()
            .accessibilityLabel("AI for \(command.menuTitle)")
            if command.custom {
                Button { editing = Draft(command: command, isNew: false) } label: { Image(systemName: "pencil") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Edit \(command.menuTitle)")
                Button { commands.removeAll { $0.id == command.id }; save() } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Delete \(command.menuTitle)")
            }
        }
        .draggable(command.id)
        .dropDestination(for: String.self) { ids, _ in
            guard let moved = ids.first, moved != command.id,
                  let from = commands.firstIndex(where: { $0.id == moved }),
                  let to = commands.firstIndex(where: { $0.id == command.id }) else { return false }
            let item = commands.remove(at: from)
            commands.insert(item, at: to)
            save()
            return true
        }
        .contextMenu {
            if let at = commands.firstIndex(where: { $0.id == command.id }) {
                Button("Move Up") { move(at, by: -1) }.disabled(at == 0)
                Button("Move Down") { move(at, by: 1) }.disabled(at == commands.count - 1)
            }
        }
    }

    /// A small helper so the bindings read as one line.
    private func change(_ id: String, _ edit: @escaping (inout AlborSelectionCommand) -> Void) {
        guard let at = commands.firstIndex(where: { $0.id == id }) else { return }
        edit(&commands[at])
        save()
    }

    private func move(_ at: Int, by step: Int) {
        let to = at + step
        guard commands.indices.contains(to) else { return }
        commands.swapAt(at, to)
        save()
    }

    private func resetBuiltIns() {
        let own = commands.filter(\.custom)
        commands = AlborSelectionCommand.builtIn + own
        save()
    }

    private func save() { AlborSelectionStore.save(commands) }
}

/// Name, prompt, which AI, and what to do with the result.
private struct AlborSelectionEditor: View {
    @State var draft: AlborSelectionSettingsSection.Draft
    let save: (AlborSelectionCommand) -> Void
    let cancel: () -> Void

    private var ready: Bool {
        !draft.command.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !draft.command.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
            Text(draft.isNew ? "Add Command" : "Edit Command").font(NookDesign.Font.body.weight(.semibold))
            TextField("Name", text: $draft.command.name)
                .textFieldStyle(.roundedBorder)
            VStack(alignment: .leading, spacing: NookDesign.Spacing.xs) {
                Text("Instructions").font(NookDesign.Font.caption).foregroundStyle(.secondary)
                TextEditor(text: $draft.command.prompt)
                    .font(NookDesign.Font.body)
                    .frame(minHeight: 90)
                    .overlay(RoundedRectangle(cornerRadius: NookDesign.Radius.sm).strokeBorder(NookDesign.Surface.hairline))
                Text("What to do with the selected text. Use {language} for your Mac's language. The AI is told to return only the result.")
                    .font(NookDesign.Font.caption)
                    .foregroundStyle(.secondary)
            }
            Picker("AI", selection: $draft.command.executor) {
                Text("Albor AI").tag(AlborSelectionCommand.mac)
                Text("Your AI").tag(AlborSelectionCommand.agent)
            }
            Picker("Result", selection: $draft.command.result) {
                Text("Replace in text boxes").tag(AlborSelectionCommand.replace)
                Text("Always show a card").tag(AlborSelectionCommand.card)
            }
            HStack {
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button("Save") {
                    var saved = draft.command
                    saved.name = saved.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    saved.custom = true
                    save(saved)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!ready)
            }
        }
        .padding(NookDesign.Spacing.xl)
        .frame(width: 420)
    }
}
