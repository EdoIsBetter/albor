// Licensed under GPL-3.0. See LICENSE.
//
//  AlborSafariPlaces.swift
//  Albor
//
//  Safari's, Arc's and Dia's things in the shape every import shares (AlborPlaces.swift).
//

import AppKit
import Foundation

extension AlborSafariImport {
    /// Each Safari profile a place: its colour and symbol, its tab groups as folders, its open tabs, its history and
    /// its Favourites. Files only.
    static func places(since cutoff: Date) -> [AlborPlace] {
        var found = profiles()
        if found.isEmpty {   // a Safari from before profiles
            found = [Profile(rowID: 0, name: "Personal", isDefault: true, serverID: nil, externalUUID: nil, colorHex: nil, symbol: nil, favoritesFolder: nil)]
        }
        let marks = bookmarks(for: found)
        return found.map { profile in
            let key = "safari:" + (profile.isDefault ? "default" : profile.serverID ?? profile.externalUUID ?? "\(profile.rowID)")
            let saved = tabs(profile)
            func nodes(_ urls: [String]) -> [AlborPlaceNode] { urls.filter(alborIsWeb).map { .tab(url: $0, title: nil, name: nil) } }
            var place = AlborPlace(id: key, name: profile.name, logins: key, folder: key)
            place.look.colors = [profile.colorHex].compactMap { $0 }
            place.icon = profile.symbol
            place.pinned = saved.groups.map { .folder(title: $0.name, color: nil, children: nodes($0.urls)) }
            place.open = nodes(saved.open)
            place.bookmarks = marks[profile.rowID] ?? []
            place.history = history(profile).filter { $0.date > cutoff }
            return place
        }
    }

    /// A Safari export's folder: one place, its Favourites on the bar.
    static func place(from export: SafariImportResult) -> AlborPlace {
        var place = AlborPlace(id: "safari:default", name: "Personal", logins: "safari:default", folder: "safari:default")
        place.bookmarks = export.bookmarks.filter { alborIsWeb($0.url) }.map {
            let top = ["Favorites", "Favourites", ""].contains($0.folder ?? "")
            return ChromeBookmark(title: $0.title, url: $0.url, folder: top ? nil : $0.folder, onBar: top)
        }
        place.history = export.history.filter { alborIsWeb($0.url) }.map { AlborVisit(url: $0.url, title: $0.title, date: $0.visitDate) }
        return place
    }
}

extension ArcImportResult {
    /// Each Arc space a place. Arc shows a profile's favourites in each of its spaces, so each gets them; the
    /// profile's bookmarks and history come with its first.
    func places(root: URL, since cutoff: Date) -> [AlborPlace] {
        func nodes(_ from: [ArcNode]) -> [AlborPlaceNode] {
            from.compactMap { node in
                switch node {
                case let .tab(url, title, custom): alborIsWeb(url) ? .tab(url: url, title: title, name: custom) : nil
                case let .folder(title, children): .folder(title: title, color: nil, children: nodes(children))
                }
            }
        }
        var seen = Set<String>()
        let several = Set(spaces.map(\.profile)).count > 1
        return spaces.map { space in
            let folder = space.profile == "default" ? "Default" : space.profile
            var place = AlborPlace(id: "arc:\(space.id)", name: space.title.isEmpty ? "Space" : space.title,
                                   profileName: several ? profileNames[space.profile] : nil,
                                   logins: "arc:\(space.profile)", folder: folder, isProfile: false)
            place.look = AlborPlaceLook(colors: space.colors.isEmpty ? [space.accentHex].compactMap { $0 } : space.colors,
                                        grain: space.grain, texture: space.texture)
            place.icon = space.emoji
            place.favorites = nodes(favorites[space.profile] ?? [])
            place.pinned = nodes(space.pinned)
            place.open = nodes(space.unpinned)
            if seen.insert(folder).inserted {
                let profile = ChromeProfile(directory: folder, name: folder)
                place.bookmarks = AlborChromium.bookmarks(profile, root: root)
                place.history = AlborChromium.history(profile, root: root, since: cutoff)
            }
            return place
        }
    }
}

extension AlborDiaImport {
    /// Dia's spaces, asked of Dia itself, then what its files hold for each. Nil when Dia couldn't be asked.
    @MainActor static func places(since cutoff: Date) async -> [AlborPlace]? {
        guard let spaces = spaces() else { return nil }
        return await Task.detached {
            spaces.enumerated().map { index, dia in
                let key = "dia:" + (dia.directory ?? "\(index)")
                var place = AlborPlace(id: key, name: dia.name, logins: key, folder: dia.directory ?? "")
                func nodes(_ pinned: Bool) -> [AlborPlaceNode] {
                    dia.tabs.filter { $0.pinned == pinned && alborIsWeb($0.url) }.map { .tab(url: $0.url, title: $0.title.isEmpty ? nil : $0.title, name: nil) }
                }
                place.look.colors = [dia.colorHex].compactMap { $0 }
                place.favorites = nodes(true)
                place.open = nodes(false)
                if let directory = dia.directory {
                    let profile = ChromeProfile(directory: directory, name: dia.name)
                    place.bookmarks = AlborChromium.bookmarks(profile, root: AlborChromeImport.diaRoot)
                    place.history = AlborChromium.history(profile, root: AlborChromeImport.diaRoot, since: cutoff)
                }
                return place
            }
        }.value
    }
}
