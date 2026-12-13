// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPasswordViews.swift
//  Albor
//
//  The window's side of saved passwords (see NookWeb/AlborForms.swift): the "Save password?" card
//  under the toolbar, the account list under a focused sign-in field, and Settings › Passwords.
//  Brand v2: thick glass for pop-ups, soft controls, the main action in the space colour.
//

import AppKit
import SwiftUI
import NookDesign
import NookSettings
import NookUI
import NookWeb

enum AlborPasswordMetrics {
    static let cardWidth: CGFloat = 320
    static let cardPadding: CGFloat = 16
    /// 8 below the page card's top edge, 8 in from its right: page top 54 + 8, window gap 12 + 8.
    static let cardTop: CGFloat = AlborLayout.pageTop + 8
    static let cardTrailing: CGFloat = NookDesign.Chrome.pageInset + 8
    static let pickerMinWidth: CGFloat = 240
    static let pickerRow: CGFloat = 36
    static let pickerGap: CGFloat = 4
}

/// Both pop-ups, for the window they belong to.
struct AlborPasswordOverlays: View {
    @Environment(BrowserWindowState.self) private var windowState
    private var state: AlborFormsState { .shared }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let save = state.pendingSave, save.window === windowState.window {
                AlborSavePasswordCard(save: save)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, AlborPasswordMetrics.cardTop)
                    .padding(.trailing, AlborPasswordMetrics.cardTrailing)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if let picker = state.picker, picker.window === windowState.window {
                GeometryReader { geo in
                    let origin = geo.frame(in: .global).origin
                    AlborAccountPicker(picker: picker)
                        .offset(x: picker.anchor.minX - origin.x,
                                y: picker.anchor.maxY + AlborPasswordMetrics.pickerGap - origin.y)
                }
            }
        }
        .animation(NookDesign.Motion.standard, value: state.pendingSave)
    }
}

struct AlborSavePasswordCard: View {
    let save: AlborFormsState.PendingSave
    private var state: AlborFormsState { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                AlborIcon(.lock, size: 18)
                    .frame(width: 32, height: 32)
                    .nookControlSurface(in: NookDesign.Radius.shape(10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(save.isUpdate ? "Update password?" : "Save password?")
                        .font(.system(size: 13, weight: .semibold))
                    Text(save.account.isEmpty ? save.host : "\(save.account) · \(save.host)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                // No Return or Esc here: those keys belong to the page you're on.
                Button("Not now") { state.dismissSave() }
                    .buttonStyle(AlborSecondaryButtonStyle())
                Button(save.isUpdate ? "Update" : "Save") { state.save() }
                    .buttonStyle(AlborPrimaryButtonStyle())
            }
            HStack {
                Button("Never for this site") { state.neverForSite() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text("Kept in your keychain")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)   // was tertiary: too faint on the glass (owner, 12 Dec 2026)
            }
        }
        .padding(AlborPasswordMetrics.cardPadding)
        .frame(width: AlborPasswordMetrics.cardWidth)
        .nookFloatingSurface(in: NookDesign.Radius.shape(NookDesign.Radius.page), thick: true)
        .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
    }
}

struct AlborAccountPicker: View {
    let picker: AlborFormsState.Picker
    @EnvironmentObject private var browserManager: BrowserManager
    private var state: AlborFormsState { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(picker.logins) { login in
                AlborPickerRow(icon: .lock, title: login.account.isEmpty ? "(no username)" : login.account, detail: login.host) {
                    state.fill(login)
                }
            }
            Rectangle().fill(NookDesign.Surface.hairline).frame(height: NookDesign.Size.hairlineWidth).padding(.vertical, 4)
            AlborPickerRow(icon: .gear, title: "Manage passwords…", detail: nil) {
                state.dismissPicker()
                browserManager.openSettings(tab: .passwords)
            }
        }
        .padding(4)
        .frame(width: max(picker.anchor.width, AlborPasswordMetrics.pickerMinWidth))
        .nookFloatingSurface(in: NookDesign.Radius.shape(12), thick: true)
        .shadow(color: .black.opacity(0.16), radius: 12, y: 4)
        .onHover { state.pickerHovered = $0 }
    }
}

private struct AlborPickerRow: View {
    let icon: AlborIconName
    let title: String
    let detail: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                AlborIcon(icon, size: 14).foregroundStyle(.secondary)
                    .environment(\.alborIconHover, hovering)
                Text(title).font(.system(size: 13)).lineLimit(1)
                Spacer(minLength: 8)
                if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
            }
            .padding(.horizontal, 10)
            .frame(height: AlborPasswordMetrics.pickerRow)
            .background(hovering ? NookDesign.Surface.fill : .clear, in: NookDesign.Radius.shape(8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Settings › Passwords

struct AlborPasswordsSettingsView: View {
    @AppStorage(AlborPrefs.Key.offerToSavePasswords) private var offerSave = true
    @AppStorage(AlborPrefs.Key.fillSignIns) private var fill = true
    @AppStorage(AlborPrefs.Key.touchIDBeforeFilling) private var touchID = true
    @State private var logins: [AlborLogin] = []
    @State private var query = ""
    @State private var revealed: [String: String] = [:]
    @State private var never: [String] = []

    private var shown: [AlborLogin] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty ? logins : logins.filter { $0.host.contains(q) || $0.account.lowercased().contains(q) }
    }

    var body: some View {
        Form {
            Section {
                Toggle("Offer to save passwords", isOn: $offerSave)
                Toggle("Fill in sign-ins", isOn: $fill)
                Toggle("Ask for Touch ID before filling", isOn: Binding(
                    get: { touchID },
                    set: { enabled in
                        if enabled { touchID = true; return }
                        Task { @MainActor in
                            if await AlborFormsState.authenticate(reason: "turn off verification before filling passwords") {
                                touchID = false
                            }
                        }
                    }
                ))
            } footer: {
                Text("Passwords are kept in your Mac's keychain, never in a private window. Click a sign-in box and your accounts for the site hang from it.")
            }

            Section {
                TextField("Search sites and accounts", text: $query)
                if shown.isEmpty {
                    Text(logins.isEmpty ? "Nothing saved yet. Sign in somewhere and choose Save." : "Nothing matches.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(shown) { login in row(login) }
                }
            } header: {
                Text(logins.count == 1 ? "1 password" : "\(logins.count) passwords")
            }

            if !never.isEmpty {
                Section("Never saved for") {
                    ForEach(never, id: \.self) { site in
                        LabeledContent(site) {
                            Button("Remove") {
                                never.removeAll { $0 == site }
                                AlborPrefs.neverSaveSites = never
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: reload)
    }

    private func row(_ login: AlborLogin) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(login.host).font(.system(size: 13, weight: .medium))
                Text(login.account.isEmpty ? "(no username)" : login.account).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let password = revealed[login.id] {
                Text(password).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
            }
            Button(revealed[login.id] == nil ? "Show" : "Hide") { toggleReveal(login) }
            Button("Copy") { copy(login) }
            Button(role: .destructive) {
                AlborPasswordStore.delete(login)
                reload()
            } label: { Text("Delete") }
        }
    }

    private func reload() {
        logins = AlborPasswordStore.all()
        never = AlborPrefs.neverSaveSites
    }

    private func toggleReveal(_ login: AlborLogin) {
        if revealed[login.id] != nil { revealed[login.id] = nil; return }
        Task { @MainActor in
            guard await AlborFormsState.authenticate(reason: "show your password for \(login.host)") else { return }
            revealed[login.id] = AlborPasswordStore.password(for: login)
            // Never longer than it takes to read it.
            try? await Task.sleep(for: .seconds(20))
            revealed[login.id] = nil
        }
    }

    private func copy(_ login: AlborLogin) {
        Task { @MainActor in
            guard await AlborFormsState.authenticate(reason: "copy your password for \(login.host)"),
                  let password = AlborPasswordStore.password(for: login) else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(password, forType: .string)
        }
    }
}
