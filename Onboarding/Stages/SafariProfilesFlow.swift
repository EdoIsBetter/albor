// Licensed under GPL-3.0. See LICENSE.
//
//  SafariProfilesFlow.swift
//  Albor
//
//  Onboarding's Safari step (owner, 12 Dec 2026), laid out as the Chrome step: Safari read
//  directly, every profile ticked to start, each becoming a space of its own. Without Full Disk
//  Access it says how to allow it, and the export-file route (SafariImportFlow) stays as a fallback.
//

import AppKit
import NookDesign
import SwiftUI
import UniformTypeIdentifiers

struct SafariProfilesFlow: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Binding var isLoading: Bool
    var onBack: () -> Void
    var onComplete: () -> Void

    private enum Phase { case choosing, exportFile, importing, done }
    @State private var phase: Phase = .choosing
    @State private var profiles: [AlborSafariImport.Profile] = []
    @State private var chosen: Set<Int64> = []
    @State private var bookmarks = true
    @State private var history = true
    @State private var tabs = true
    @State private var passwordsSaved: Int?
    @State private var blocked = false
    @State private var summary = ""

    var body: some View {
        if phase == .exportFile {
            SafariImportFlow(isLoading: $isLoading,
                             onBack: { withAnimation(.easeInOut(duration: 0.25)) { phase = .choosing } },
                             onComplete: onComplete)
        } else {
            VStack(spacing: 22) {
                Text("Move over from Safari")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                switch phase {
                case .choosing, .exportFile: choosing
                case .importing:
                    HStack(spacing: 10) {
                        RoundedSpinner(color: .white).frame(width: 16, height: 16)
                        Text("Bringing your things over…").foregroundStyle(.white.opacity(0.8))
                    }
                case .done:
                    VStack(spacing: 18) {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 34)).foregroundStyle(.white)
                        Text(summary).font(.system(size: 14)).foregroundStyle(.white.opacity(0.85))
                            .multilineTextAlignment(.center)
                        primary("Continue", action: onComplete)
                    }
                }
            }
            .frame(width: 420)
            .onAppear(perform: load)
        }
    }

    private func load() {
        blocked = AlborSafariImport.access() == .blocked
        profiles = blocked ? [] : AlborSafariImport.profiles()
        chosen = Set(profiles.map(\.rowID))
    }

    @ViewBuilder
    private var choosing: some View {
        if blocked {
            VStack(spacing: 16) {
                VStack(spacing: 8) {
                    Text("macOS is keeping Albor out of Safari's data")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    Text("In System Settings › Privacy & Security › Full Disk Access, turn on Albor. If it isn't listed, click + and choose Albor in Applications. Then quit and reopen Albor.")
                        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(18)
                .frame(maxWidth: .infinity)
                .background(.white.opacity(0.08), in: NookDesign.Radius.shape(NookDesign.Radius.lg))
                HStack(spacing: 12) {
                    primary("Open Privacy & Security") { NSWorkspace.shared.open(AlborChromeImport.fullDiskAccessURL) }
                    secondary("Try Again", action: load)
                    secondary("Back", action: onBack)
                }
                secondary("Use a Safari export file instead") {
                    withAnimation(.easeInOut(duration: 0.25)) { phase = .exportFile }
                }
            }
        } else if profiles.isEmpty {
            VStack(spacing: 16) {
                Text("Safari has nothing to bring over.").foregroundStyle(.white.opacity(0.8))
                secondary("Back", action: onBack)
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                if profiles.count > 1 {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Profiles").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                        Text("Each profile becomes a space of its own.")
                            .font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                        ForEach(profiles) { item in
                            Toggle(isOn: Binding(
                                get: { chosen.contains(item.rowID) },
                                set: { on in if on { chosen.insert(item.rowID) } else { chosen.remove(item.rowID) } })) {
                                HStack(spacing: 6) {
                                    if let symbol = item.symbol { Image(systemName: symbol) }
                                    Text(item.name)
                                }
                            }
                            .toggleStyle(.checkbox)
                            .foregroundStyle(.white)
                        }
                    }
                    Divider().overlay(.white.opacity(0.12))
                }
                toggle("Bookmarks", "Each profile's Favourites, and your other bookmarks in the first space", $bookmarks)
                toggle("History", "So the address bar suggests the sites you visit", $history)
                toggle("Tabs", AlborSafariImport.isRunning
                       ? "Tab groups and open tabs (macOS asks once to let Albor see them)"
                       : "Tab groups, and open tabs if Safari is open", $tabs)

                // Albor (owner, 12 Dec 2026): passwords as in the Chrome step, from the file the
                // Passwords app exports (Title, URL, Username, Password, Notes, OTPAuth).
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Passwords").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                        Spacer()
                        if let saved = passwordsSaved {
                            Text("\(saved) saved to your keychain").font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
                        } else {
                            Button("Choose file…", action: choosePasswords)
                                .buttonStyle(.plain)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(.white.opacity(0.18), in: Capsule())
                        }
                    }
                    Text("In the Passwords app: File › Export All Passwords to File. Then choose that file here. Delete the file afterwards.")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 4)
            }
            .padding(18)
            .background(.white.opacity(0.08), in: NookDesign.Radius.shape(NookDesign.Radius.lg))

            HStack(spacing: 12) {
                primary("Import", action: start)
                    .disabled(chosen.isEmpty || !(bookmarks || history || tabs))
                secondary("Back", action: onBack)
            }
        }
    }

    private func toggle(_ title: String, _ detail: String, _ isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                Text(detail).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch)
        }
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.black)
                .padding(.vertical, 12).padding(.horizontal, 24)
                .background(.white, in: NookDesign.Radius.shape(NookDesign.Radius.lg))
        }
        .buttonStyle(ScaleButtonStyle())
    }

    private func secondary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.8)).padding(12)
        }
        .buttonStyle(.plain)
    }

    private func choosePasswords() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.message = "Choose the passwords file the Passwords app exported"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        passwordsSaved = AlborChromeImport.importPasswords(csv: url)
    }

    private func start() {
        let picked = profiles.filter { chosen.contains($0.rowID) }
        guard !picked.isEmpty else { return }
        isLoading = true
        withAnimation(.easeInOut(duration: 0.25)) { phase = .importing }
        let wantOpen = tabs && AlborSafariImport.isRunning
        Task {
            let open = wantOpen ? AlborSafariImport.openTabs() : []
            var text = await browserManager.importSafariProfiles(picked, bookmarks: bookmarks, history: history,
                                                                 tabs: tabs, openTabs: open)
            if let saved = passwordsSaved, saved > 0 { text += " \(saved) passwords are in your keychain." }
            summary = text
            isLoading = false
            withAnimation(.easeInOut(duration: 0.25)) { phase = .done }
        }
    }
}
