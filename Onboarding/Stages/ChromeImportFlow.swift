// Licensed under GPL-3.0. See LICENSE.
//
//  ChromeImportFlow.swift
//  Albor
//
//  Onboarding's Chrome step (28 Nov 2026): tick the profiles (all by default; with several, each
//  becomes a space), tick what comes over (bookmarks, history, open tabs), optionally add the
//  passwords file Chrome exports, then import.
//

import AppKit
import NookDesign
import SwiftUI
import UniformTypeIdentifiers

struct ChromeImportFlow: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Binding var isLoading: Bool
    var onBack: () -> Void
    var onComplete: () -> Void

    private enum Phase { case choosing, importing, done }
    @State private var phase: Phase = .choosing
    @State private var profiles: [ChromeProfile] = []
    /// Albor (owner, 4 Dec 2026): any number of profiles, all ticked to start.
    @State private var chosen: Set<String> = []
    @State private var bookmarks = true
    @State private var history = true
    @State private var tabs = true
    @State private var passwordsSaved: Int?
    /// Albor: macOS is keeping Albor out of Chrome's files (see AlborChromeImport.access).
    @State private var blocked = false
    @State private var summary = ""

    var body: some View {
        VStack(spacing: 22) {
            Text("Move over from Chrome")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
            switch phase {
            case .choosing: choosing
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

    private func load() {
        blocked = AlborChromeImport.access() == .blocked
        profiles = blocked ? [] : AlborChromeImport.profiles()
        chosen = Set(profiles.map(\.directory))
    }

    @ViewBuilder
    private var choosing: some View {
        if blocked {
            VStack(spacing: 16) {
                VStack(spacing: 8) {
                    Text("macOS is keeping Albor out of Chrome's data")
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
            }
        } else if profiles.isEmpty {
            VStack(spacing: 16) {
                Text("Chrome isn't on this Mac.").foregroundStyle(.white.opacity(0.8))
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
                            Toggle(item.name, isOn: Binding(
                                get: { chosen.contains(item.directory) },
                                set: { on in if on { chosen.insert(item.directory) } else { chosen.remove(item.directory) } }))
                                .toggleStyle(.checkbox)
                                .foregroundStyle(.white)
                        }
                    }
                    Divider().overlay(.white.opacity(0.12))
                }
                toggle("Bookmarks", "Your bookmarks and their folders, as bookmarks", $bookmarks)
                toggle("History", "So the address bar suggests the sites you visit", $history)
                toggle("Open tabs", AlborChromeImport.isRunning
                       ? "Your Chrome windows' tabs (macOS asks once to let Albor see them)"
                       : "Open Chrome first to bring its tabs over", $tabs)
                    .disabled(!AlborChromeImport.isRunning)
                    .opacity(AlborChromeImport.isRunning ? 1 : 0.5)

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
                    Text("In Chrome: Settings › Passwords and autofill › Google Password Manager › Settings › Export passwords. Then choose that file here. Delete the file afterwards.")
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
                    .disabled(chosen.isEmpty || !(bookmarks || history || (tabs && AlborChromeImport.isRunning)))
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
        panel.message = "Choose the passwords file Chrome exported"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        passwordsSaved = AlborChromeImport.importPasswords(csv: url)
    }

    private func start() {
        let picked = profiles.filter { chosen.contains($0.directory) }   // in Chrome's order, Default first
        guard !picked.isEmpty else { return }
        isLoading = true
        withAnimation(.easeInOut(duration: 0.25)) { phase = .importing }
        let wantTabs = tabs && AlborChromeImport.isRunning
        Task {
            let openTabs = wantTabs ? AlborChromeImport.openTabs() : []
            var text = await browserManager.importChromeProfiles(picked, bookmarks: bookmarks, history: history, openTabs: openTabs)
            if let saved = passwordsSaved, saved > 0 { text += " \(saved) passwords are in your keychain." }
            summary = text
            isLoading = false
            withAnimation(.easeInOut(duration: 0.25)) { phase = .done }
        }
    }
}
