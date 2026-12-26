// Licensed under GPL-3.0. See LICENSE.
//
//  AlborCoachGallery.swift
//  Albor
//
//  DEBUG only: every teaching card on one page, with when it comes, so the owner can read them all
//  (26 Dec 2026). It lies over the tab http://localhost:8797/list; /try/<card> there stages one card's own trigger (AlborCoach.stage).
//

#if DEBUG
import SwiftUI
import NookDesign
import NookUI
import NookWeb

struct AlborCoachGalleryPage: View {
    static func isList(_ url: URL?) -> Bool { url?.host == "localhost" && url?.port == 8797 && url?.path() == "/list" }

    @Environment(BrowserWindowState.self) private var windowState

    private static let lessons: [(AlborCoachKind, String)] = [
        (.peek, "The first time Peek opens: Option-click, or a link to another site from a pinned tab or favourite."),
        (.split, "The first time two pages are side by side."),
        (.spaces, "When they make their second space."),
        (.notes, "The first time Notes opens."),
        (.ramble, "After the first time they talk instead of typing."),
        (.ai, "The first time Albor AI opens."),
        (.lecture, "The first recording, when it is not a call."),
        (.call, "The first recording, when it is a call. They see this or the one before, not both."),
    ]
    private static let tips: [(AlborCoachKind, String)] = [
        (.pillTip, "The first tip, after four minutes of browsing."),
        (.tabCardTip, "The next day, if nothing below fits better."),
        (.wideTip, "The day after that, if nothing below fits better."),
        (.splitTip, "From day two: they go back and forth between the same two tabs four times in three minutes."),
        (.favouritesTip, "From day two: they opened the same site on three different days and have no favourites."),
        (.spaceTip, "From day two: more than twelve tabs in their only space."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 48) {
                section("When they first use something", "Each shows once, the first time.", Self.lessons)
                section("One tip a day at most", "Never if they already use it. Closing one is for good.", Self.tips)
            }
            .padding(40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func section(_ title: String, _ line: String, _ cards: [(AlborCoachKind, String)]) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 24, weight: .bold))
                Text(line).font(.system(size: 14)).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: AlborCoachCard.width, maximum: AlborCoachCard.width), spacing: 32, alignment: .top)],
                      alignment: .leading, spacing: 40) {
                ForEach(cards, id: \.0) { kind, when in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(when).font(.system(size: 13)).foregroundStyle(.secondary)
                            .frame(height: 52, alignment: .bottomLeading)
                        AlborCoachCard(kind: kind)
                        Button("Show it in its place") { AlborCoach.shared.debug("coach:" + kind.rawValue, in: windowState) }
                            .controlSize(.small)
                    }
                }
            }
        }
    }
}
#endif
