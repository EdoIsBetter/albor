// Licensed under GPL-3.0. See LICENSE.
//
//  AlborNotesFolderForm.swift
//  Albor
//
//  New Folder in Notes is the AI page's New Project form (owner, 22 Dec 2026), over the whole column as
//  there: YabNewFolderSheet, with the notes to put in it. Made, it opens.
//

import SwiftUI
import NookUI
import AlborYabPanel

struct AlborNotesFolderForm: View {
    let ui: AlborWindowUI
    /// The notes ticked as it opens (Move to Folder › New Folder…).
    let picked: Set<String>

    var body: some View {
        let store = AlborNotesStore.shared
        // Those in no folder yet, newest first.
        let loose = store.notes
            .filter { !$0.isBlank && ((!$0.archived && store.folder($0.folder) == nil) || picked.contains($0.id)) }
            .sorted { $0.updated > $1.updated }
        YabNewFolderSheet(title: "New Folder", namePlaceholder: "Folder Name", addTitle: "Add notes",
                          items: loose.map { .init(id: $0.id, title: $0.title, symbol: "doc.text") },
                          picked: picked, tint: YabProjectCircle.next(after: store.folders.last { $0.tint != nil }?.tint)) {
            ui.notesFolderForm = nil
        } make: { made in
            let folder = store.createFolder(made.name, emoji: made.emoji, tint: made.tint)
            made.items.forEach { store.move($0, toFolder: folder.id) }
            ui.notesFolderForm = nil
            ui.notesFolder = folder.id
            ui.notesListOpen = true
        }
        // The Mac's own accent, as on the AI page, not the space's.
        .tint(Color(nsColor: .controlAccentColor))
        .accentColor(Color(nsColor: .controlAccentColor))
    }
}
