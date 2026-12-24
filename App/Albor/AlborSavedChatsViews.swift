// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSavedChatsViews.swift
//  Albor
//
//  The list of saved chats inside the AI panel (owner, 20 Dec 2026): the header's Chats button swaps the
//  panel's body to it. Pinned first, then the newest; Archived under a toggle; right-click a row for
//  Pin, Rename, Archive, Delete. Adapted from Yab (Apache-2.0): ChatColumn.swift `ChatHistory`,
//  `ChatHistoryCard` and its context menu (pin, rename, archive, delete with a question first).
//

import AppKit
import SwiftUI
import NookDesign
import NookUI
import NookWeb

struct AlborSavedChatsView<Header: View>: View {
    let header: Header
    let window: UUID
    let panel: Int

    @Environment(AIService.self) private var aiService
    @EnvironmentObject private var browserManager: BrowserManager
    private let ui = AlborAIDisplay()
    @State private var query = ""
    private var store: AlborSavedChats { .shared }
    private var state: AlborChatListState { AlborChatListState.of(window, panel: panel) }

    private var searching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var results: [AlborSavedChat] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let chats = store.all
        guard !term.isEmpty else { return chats }
        return chats.filter { chat in
            chat.title.localizedStandardContains(term) || chat.label.localizedStandardContains(term) ||
                chat.messages.contains { $0.content.localizedStandardContains(term) } ||
                chat.entries.contains { $0.text.localizedStandardContains(term) }
        }
    }

    private var active: [AlborSavedChat] { AlborSavedChat.listed(results.filter { !$0.isArchived }) }
    private var archived: [AlborSavedChat] { AlborSavedChat.listed(results.filter(\.isArchived)) }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(ui.secondary)
                    TextField("Search Chats", text: $query)
                        .textFieldStyle(.plain)
                        .font(ui.font(13.5))
                    if !query.isEmpty {
                        Button("Clear Search", systemImage: "xmark.circle.fill") { query = "" }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.plain)
                    }
                }
                .padding(10)
                .background { AlborAIFieldGlass(shape: RoundedRectangle(cornerRadius: 16)) }
                .padding(.horizontal, AlborAIColumn.fieldInset)
                .padding(.bottom, 8)
                if active.isEmpty && archived.isEmpty {
                    Text(searching ? "No matching chats" : "No saved chats")
                        .font(ui.font(12, .medium))
                        .foregroundStyle(ui.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity)
                        .padding(20)
                }
                ForEach(active) { row($0) }
                if !archived.isEmpty {
                    Button {
                        withAnimation(ui.reduceMotion ? nil : AlborAIColumn.quick) { state.showArchived.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: state.showArchived || searching ? "chevron.down" : "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .frame(width: 12)
                            Text("Archived (\(archived.count))").font(ui.font(12, .semibold))
                            Spacer()
                        }
                        .foregroundStyle(ui.secondary)
                        .padding(.horizontal, 12)
                        .padding(.top, 10)
                        .padding(.bottom, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Archived chats, \(archived.count)")
                    .accessibilityValue(state.showArchived || searching ? "Shown" : "Hidden")
                    .disabled(searching)
                    if state.showArchived || searching { ForEach(archived) { row($0) } }
                }
                if let note = state.note {
                    Label(note, systemImage: "info.circle")
                        .font(ui.font(11, .medium))
                        .foregroundStyle(ui.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(NookDesign.Surface.fill, in: NookDesign.Radius.shape(NookDesign.Radius.sm))
                        .padding(.top, 6)
                }
            }
            .padding(.vertical, 8)
        }
        .safeAreaInset(edge: .top) { header }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Rows

    private func row(_ chat: AlborSavedChat) -> some View {
        let date = Self.when(chat.updated)
        let spoken = "\(chat.title), \(chat.label), \(date)" + (chat.pinned ? ", pinned" : "")
        return Button { open(chat) } label: { rowLabel(chat, date: date) }
            .buttonStyle(.plain)
            .accessibilityLabel(spoken)
            .accessibilityHint("Opens this chat")
            .contextMenu { menu(chat) }
            .accessibilityAction(named: chat.pinned ? "Unpin" : "Pin") { store.pin(chat.id, !chat.pinned) }
            .accessibilityAction(named: "Rename") { rename(chat) }
            .accessibilityAction(named: chat.isArchived ? "Unarchive" : "Archive") { store.archive(chat.id, !chat.isArchived) }
            .accessibilityAction(named: "Delete") { delete(chat) }
    }

    private func rowLabel(_ chat: AlborSavedChat, date: String) -> some View {
        let name = chat.title.isEmpty ? "Untitled chat" : chat.title
        let preview = chat.isAlbor ? chat.messages.last?.content
            : chat.entries.last { $0.kind == "answer" || $0.kind == "user" }?.text
        return AlborYabChatListRowBody(title: name, when: date, working: false, preview: preview ?? chat.label,
                                     unread: false, pinned: chat.pinned) {
            AlborAIProviderFace(symbol: chat.isAlbor ? "laptopcomputer" : nil)
        }
    }

    /// Read as it is now, not as the row was drawn (Yab's row menu).
    @ViewBuilder
    private func menu(_ chat: AlborSavedChat) -> some View {
        let pinned = store.chat(chat.id)?.pinned ?? chat.pinned
        Button(pinned ? "Unpin" : "Pin", systemImage: pinned ? "pin.slash" : "pin") { store.pin(chat.id, !pinned) }
        Button("Rename…", systemImage: "pencil") { rename(chat) }
        if chat.isArchived {
            Button("Unarchive", systemImage: "tray.and.arrow.up") { store.archive(chat.id, false) }
        } else {
            Button("Archive", systemImage: "archivebox") { store.archive(chat.id, true) }
        }
        Divider()
        Button("Delete…", systemImage: "trash", role: .destructive) { delete(chat) }
    }

    private static func when(_ date: Date) -> String { AlborChatDates.when(date) }

    // MARK: Actions

    private func rename(_ chat: AlborSavedChat) {
        let current = store.chat(chat.id)?.title ?? chat.title
        if let name = AlborBookmarkPrompt.ask(title: "Rename Chat", value: current) { store.rename(chat.id, name) }
    }

    private func delete(_ chat: AlborSavedChat) {
        browserManager.dialogManager.showDialog {
            StandardDialog(
                header: {
                    DialogHeader(icon: "trash.fill", title: "Delete This Chat?",
                                 subtitle: "“\(chat.title)” will be deleted for good. This can't be undone.")
                },
                content: { EmptyView() },
                footer: {
                    DialogFooter(rightButtons: [
                        DialogButton(text: "Cancel", variant: .secondary, action: { browserManager.dialogManager.closeDialog() }),
                        DialogButton(text: "Delete", iconName: "trash", variant: .primary, action: {
                            store.remove(chat.id)
                            browserManager.dialogManager.closeDialog()
                        }),
                    ])
                }
            )
        }
    }

    /// Opens the chat in this panel. A chat open in the other panel isn't opened twice: a note says so.
    private func open(_ chat: AlborSavedChat) {
        state.note = nil
        let defaults = UserDefaults.standard
        if chat.isAlbor {
            // Albor AI shows in one panel: the first, or the second when the first is on Your AI.
            let firstIsYours = AlborAISource.isYours(defaults.string(forKey: AlborAISource.key) ?? "albor")
            guard panel == 0 || firstIsYours else {
                state.note = "Albor AI is open in the other panel. Open this chat there."
                return
            }
            if aiService.chatID != chat.id, !aiService.open(chat) {
                state.note = "Albor AI is still answering. Open this chat when it is done."
                return
            }
            defaults.set("albor", forKey: AlborAISource.key(panel))
        } else {
            if let held = AlborClaudeChats.holder(of: chat.id), !(held.window == window && held.panel == panel) {
                let shown = AlborAISource.isYours(defaults.string(forKey: AlborAISource.key(held.panel)) ?? (held.panel == 0 ? "albor" : "yours"))
                    && AlborPanelLayout.of(held.window).panels.contains(held.panel)
                if shown {
                    state.note = "That chat is open in another panel."
                    return
                }
                // Held by a panel nobody can see: it lets go (its chat stays saved) so the file has one owner.
                AlborClaudeChats.of(held.window, panel: held.panel).clear()
            }
            AlborClaudeChats.of(window, panel: panel).open(chat)
            defaults.set(chat.plan ?? AlborPlan.claude.id, forKey: AlborAISource.planKey(panel))
            defaults.set("yours", forKey: AlborAISource.key(panel))
        }
        state.showing = false
    }
}

/// "3 days ago" for a chat's row.
@MainActor
private enum AlborChatDates {
    private static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()

    static func when(_ date: Date) -> String {
        Date().timeIntervalSince(date) < 60 ? "just now" : relative.localizedString(for: date, relativeTo: Date())
    }
}
