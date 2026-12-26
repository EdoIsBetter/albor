// Licensed under GPL-3.0. See LICENSE.
//
//  AlborTranslateRules.swift
//  Nook
//
//  What the person chose for good in the translate card (owner, 25 Dec 2026): languages to always
//  translate, with the language to translate them into, and languages and sites never to offer for.
//  Changed in the card and in Settings › General › Translation.
//

import Foundation
import Observation

@MainActor
@Observable
public final class AlborTranslateRules {
    public static let shared = AlborTranslateRules()

    private enum Key {
        static let always = "albor.translate.always"
        static let neverLanguages = "albor.translate.neverLanguages"
        static let neverSites = "albor.translate.neverSites"
    }

    /// Language code to the code it is translated into: ["fr": "en"].
    public private(set) var always: [String: String]
    public private(set) var neverLanguages: [String]
    /// Hosts without www. A rule covers the site's subdomains too.
    public private(set) var neverSites: [String]

    @ObservationIgnored private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        always = store.dictionary(forKey: Key.always) as? [String: String] ?? [:]
        neverLanguages = store.stringArray(forKey: Key.neverLanguages) ?? []
        neverSites = store.stringArray(forKey: Key.neverSites) ?? []
    }

    public var isEmpty: Bool { always.isEmpty && neverLanguages.isEmpty && neverSites.isEmpty }

    // MARK: - Asking

    /// What this language is always translated into, if anything.
    public func alwaysTarget(for source: Locale.Language) -> Locale.Language? {
        always[Self.code(source)].map { Locale.Language(identifier: $0) }
    }

    public func isNever(_ source: Locale.Language) -> Bool { neverLanguages.contains(Self.code(source)) }

    public func isNever(site url: URL) -> Bool {
        let host = Self.site(url)
        return neverSites.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    // MARK: - Changing

    public func setAlways(_ source: Locale.Language, into target: Locale.Language) {
        always[Self.code(source)] = Self.code(target)
        neverLanguages.removeAll { $0 == Self.code(source) }
        keep()
    }

    public func removeAlways(_ code: String) { always[code] = nil; keep() }

    public func setNever(_ source: Locale.Language) {
        let code = Self.code(source)
        always[code] = nil
        if !neverLanguages.contains(code) { neverLanguages.append(code) }
        keep()
    }

    public func removeNever(language code: String) { neverLanguages.removeAll { $0 == code }; keep() }

    public func setNever(site url: URL) {
        let site = Self.site(url)
        guard !site.isEmpty, !neverSites.contains(site) else { return }
        neverSites.append(site)
        keep()
    }

    public func removeNever(site: String) { neverSites.removeAll { $0 == site }; keep() }

    private func keep() {
        store.set(always, forKey: Key.always)
        store.set(neverLanguages, forKey: Key.neverLanguages)
        store.set(neverSites, forKey: Key.neverSites)
    }

    // MARK: - Names

    /// One code per written language: "fr" for fr-CA, "zh-Hant" for zh-TW.
    public nonisolated static func code(_ language: Locale.Language) -> String {
        AlborTranslateModels.code(for: language) ?? language.minimalIdentifier
    }

    /// "French"; Chinese says which writing it is.
    public nonisolated static func name(_ language: Locale.Language) -> String { name(code: code(language)) }

    public nonisolated static func name(code: String) -> String {
        Locale.current.localizedString(forIdentifier: code) ?? code
    }

    /// The page's host without www.
    public nonisolated static func site(_ url: URL) -> String {
        let host = url.host()?.lowercased() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// The same site, or one a subdomain of the other: lemonde.fr and sport.lemonde.fr.
    nonisolated static func sameSite(_ a: String, _ b: String) -> Bool {
        !a.isEmpty && !b.isEmpty && (a == b || a.hasSuffix("." + b) || b.hasSuffix("." + a))
    }
}
