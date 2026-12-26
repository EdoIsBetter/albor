// Licensed under GPL-3.0. See LICENSE.
//
//  AlborMove.swift
//  Albor
//
//  Moving over from one browser: read it, choose, bring, then its passwords and sign-ins. The first screens and
//  the menu's import window (BrowserImportDialog) show the same move, each in its own look.
//

import AppKit
import NookDesign
import NookTabsCore
import NookUI
import NookWeb
import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable
final class AlborMove {
    enum SignIns: Equatable { case notAsked, working, done(String), refused, unreadable }

    var source: AlborFirstSource?
    private(set) var plan: [AlborLandingStep] = []
    var left: Set<String> = []   // the places not wanted
    private(set) var landed: AlborLanded?
    private(set) var signIns = SignIns.notAsked
    private(set) var passwordsSaved: Int?

    var name: String { source?.name ?? "" }
    var chosen: [AlborLandingStep] { plan.filter { !left.contains($0.id) } }

    /// Reads the browser. More than one place is a choice to show.
    func look(at source: AlborFirstSource, for browser: BrowserManager) async {
        (self.source, landed, signIns, passwordsSaved, left) = (source, nil, .notAsked, nil, [])
        let places = await source.read(for: browser)
        plan = browser.landingPlan(places, alone: places.count == 1)
    }

    /// Brings what is ticked. False when nothing came.
    func bring(into browser: BrowserManager) async -> Bool {
        guard let source, !chosen.isEmpty, var out = browser.land(chosen) else { return false }
        if source == .arc { await browser.landArcExtras(&out) }
        landed = out
        return true
    }

    var summary: String {
        guard let landed else { return "" }
        return landed.isEmpty ? "Everything in \(name) was already here." : landed.text
    }

    // MARK: Passwords and sign-ins

    /// macOS asks the person for the other browser's key. Each profile's sign-ins go to its own space only.
    func bringSignIns(into browser: BrowserManager) async {
        guard let source, let key = source.key, let landed, signIns != .working else { return }
        signIns = .working
        let root = source.root
        // Spaces that share logins share one store, so one of them is enough.
        var spaces: [String: UUID] = [:]
        for step in chosen where spaces[step.place.folder] == nil { spaces[step.place.folder] = landed.spaces[step.id] }
        let folders = Array(spaces.keys)
        let result = await Task.detached { Result { try AlborSignIns.read(root: root, service: key.service, account: key.account, folders: folders) } }.value
        switch result {
        case let .success(found):
            var sites = Set<String>()
            for (folder, cookies) in found.cookies {
                guard let space = spaces[folder], let store = browser.tabs.profile(forSpace: space)?.dataStore.httpCookieStore else { continue }
                func id(_ c: HTTPCookie) -> String { [c.name, c.domain, c.path].joined(separator: "\u{1F}") }
                let have = Set(await store.allCookies().map(id))   // what the space has stays
                for cookie in cookies where !have.contains(id(cookie)) {
                    await store.setCookie(cookie)
                    sites.insert(folder + cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")))
                }
            }
            let saved = AlborChromeImport.savePasswords(found.logins.map { ($0.origin, $0.user, $0.password) })
            let parts = [saved > 0 ? "\(saved.formatted()) password\(saved == 1 ? "" : "s")" : nil,
                         sites.isEmpty ? nil : "your sign-ins"].compactMap { $0 }
            let none = found.logins.isEmpty && found.cookies.values.allSatisfy(\.isEmpty)
            signIns = .done(none ? "\(name) had no passwords or sign-ins to bring."
                : parts.isEmpty ? "Your passwords and sign-ins were already here."
                : "Your spaces have " + parts.joined(separator: " and ") + ". A few sites may still ask you to sign in.")
        case .failure(AlborSignIns.Trouble.unreadable): signIns = .unreadable
        case .failure: signIns = .refused
        }
    }

    func choosePasswordsFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.message = "Choose the passwords file \(source == .safari ? "the Passwords app" : name) exported"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        passwordsSaved = AlborChromeImport.importPasswords(csv: url)
    }

    /// The line over the buttons once things are here, and the steps under it.
    var passwordLine: String? {
        if let passwordsSaved { return "\(passwordsSaved.formatted()) \(passwordsSaved == 1 ? "password is" : "passwords are") in your Mac’s keychain. You can delete the file now." }
        switch signIns {
        case .notAsked:
            if source?.key != nil {
                return "Bring your passwords and sign-ins too?\nmacOS asks for your Mac’s password to unlock them.\nAlbor never sees it."
            }
            return source?.passwordSteps == nil ? nil : "Passwords come from a file, if you want them."
        case .working: return "Waiting for macOS…"
        case let .done(text): return text
        case .refused: return source?.passwordSteps == nil ? "macOS kept them locked. You can try again." : "macOS kept them locked. Passwords can come from a file instead."
        case .unreadable: return "\(name)’s passwords and sign-ins couldn’t be read."
        }
    }

    var offersSignIns: Bool { source?.key != nil && passwordsSaved == nil && (signIns == .notAsked || signIns == .refused) }
    /// The file, where there is no other way or the other way failed.
    var fileSteps: [String]? {
        guard passwordsSaved == nil, let steps = source?.passwordSteps,
              source?.key == nil || signIns == .refused || signIns == .unreadable else { return nil }
        return steps + ["Choose it here, then delete it. Anyone who opens it can read it."]
    }
}

/// The places a browser holds and the space each becomes, all ticked.
struct AlborMoveList: View {
    @Bindable var move: AlborMove
    let ink: Color
    let soft: Color
    var row: Color?   // nil: Liquid Glass. The import window is glass itself, so its rows are a plain fill
    @EnvironmentObject private var browser: BrowserManager

    var body: some View {
        ScrollView {
            VStack(spacing: 8) { ForEach(move.plan) { item($0) } }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollClipDisabled(move.plan.count <= 5)   // all fit: leave the glass its soft shadow
        .frame(maxWidth: 520, maxHeight: min(CGFloat(move.plan.count) * 72 - 8, 352))
    }

    private func item(_ step: AlborLandingStep) -> some View {
        let on = !move.left.contains(step.id)
        return Button {
            if on { move.left.insert(step.id) } else { move.left.remove(step.id) }
        } label: {
            HStack(spacing: 12) {
                SpaceIcon(step.icon).foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(swatch(step.theme), in: NookDesign.Radius.shape(12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(step.place.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(ink).lineLimit(1)
                    Text(detail(step)).font(.system(size: 13)).foregroundStyle(soft).lineLimit(1)
                }
                Spacer(minLength: 8)
                AlborIcon(.check).foregroundStyle(.white)
                    .opacity(on ? 1 : 0)
                    .frame(width: 24, height: 24)
                    .background(on ? AlborFirst.action : ink.opacity(0.14), in: Circle())
            }
            .padding(12)
            .modifier(AlborMoveRow(fill: row, light: swatch(step.theme), lit: on))
            .contentShape(NookDesign.Radius.shape(NookDesign.Radius.xl))
            .opacity(on ? 1 : 0.76)
        }
        .buttonStyle(.plain)
        .animation(NookDesign.Motion.quick, value: on)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func swatch(_ theme: SpaceTheme) -> LinearGradient {
        // Deep enough for the white icon, whatever the colour.
        let colors = theme.points.map { Color(hex: SpaceTheme.accentColor($0).hex) }
            + (theme.second.map { [Color(hex: SpaceTheme.accentColor($0).hex)] } ?? [])
        return LinearGradient(colors: colors.count > 1 ? colors : colors + colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// "Joins your Work space · 12 tabs, 148 bookmarks"
    private func detail(_ step: AlborLandingStep) -> String {
        let place = step.place
        var parts: [String] = []
        switch step.target {
        case let .existing(id):
            let name = browser.tabs.space(id)?.name ?? place.name
            parts.append("Joins your \(name) space")
        case let .new(name): parts.append(name == place.name ? place.profileName.map { "New space, \($0)" } ?? "New space" : "New space, \(name)")
        }
        let tabs = place.tabCount
        if tabs > 0 { parts.append("\(tabs.formatted()) tab\(tabs == 1 ? "" : "s")") }
        else if !place.bookmarks.isEmpty { parts.append("\(place.bookmarks.count.formatted()) bookmark\(place.bookmarks.count == 1 ? "" : "s")") }
        return parts.joined(separator: " · ")
    }
}

private struct AlborMoveRow: ViewModifier {
    let fill: Color?
    let light: LinearGradient
    let lit: Bool
    func body(content: Content) -> some View {
        let shape = NookDesign.Radius.shape(NookDesign.Radius.xl)
        if let fill { content.background(fill, in: shape) } else {
            // The space's colour, scattered from its icon along the row.
            content.modifier(AlborFirstGlass(glass: lit ? 0.6 : 0.25, plain: 0.5, shape: shape) {
                light.frame(width: 220, height: 64).blur(radius: 48).opacity(lit ? 0.2 : 0)
                    .frame(maxWidth: .infinity, alignment: .leading).offset(x: -70)
            })
        }
    }
}
