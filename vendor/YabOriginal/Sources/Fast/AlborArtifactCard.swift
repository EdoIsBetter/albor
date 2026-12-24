// Licensed under the Apache License, Version 2.0 (the Yab notice in this package applies).
//
//  AlborArtifactCard.swift
//  Albor host hook: the card of a page Albor's AI showed (`show_page`), ArtifactCard's still with
//  Albor's doings. The page, its picture and its files are Albor's: the card asks with
//  "AlborPanel.artifact" (AlborHost) and draws. A document of an online editor the AI typed in is the
//  same card with the service under the title, Open and Copy Link, and the site's icon where there is
//  no picture.

import AppKit
import SwiftUI

struct AlborArtifactCard: View {
    let browser: Browser
    let chat: String
    let ref: ArtifactRef
    @ObservedObject private var stills = AlborHost.Stills.shared
    @State private var image: NSImage?
    @State private var favicon: NSImage?
    private var isDocument: Bool { ref.id?.hasPrefix("doc-") == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            thumb
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ref.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    if let line = isDocument ? ref.icon : ref.seq > 1 ? "Version \(ref.seq)" : nil {
                        Text(line)
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.muted)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Button("Open") { act("open") }
                    .buttonStyle(.yab(.secondary, .small))
                    .focusable(false)
                Menu { actions } label: { Symbol("ellipsis", size: 14) }
                    .menuStyle(.button)
                    .buttonStyle(.yab(.quiet, .small, icon: .square))
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .focusable(false)
                    .accessibilityLabel("More")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .restingCardFrame()
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .onTapGesture { act("open") }
        .contextMenu { actions }
        .padding(.top, 4) // design: as ArtifactCard
        .task(id: "\(ref.id ?? "").\(ref.seq).\(chat).\(stills.changes)") {
            image = await ArtifactCard.load(AlborHost.picture(ref, chat: chat, in: browser))
            if image == nil, isDocument { favicon = AlborHost.favicon(ref, chat: chat, in: browser) }
        }
    }

    @ViewBuilder private var actions: some View {
        Button("Open") { act("open") }
        if isDocument {
            Button("Copy Link") { act("copy") }
        } else {
            Button("Show in Finder") { act("reveal") }
            Button("Save a Copy\u{2026}") { act("save") }
        }
    }

    private var thumb: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        return Palette.ink.opacity(image == nil ? 0.05 : 0)
            .frame(height: ArtifactCard.still)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .top) {
                if let image { Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill) }
            }
            .overlay {
                if image == nil, let favicon { Image(nsImage: favicon).resizable().interpolation(.high).frame(width: 32, height: 32) }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(Palette.hairline, lineWidth: 1)) // design: the still's ring, as ArtifactCard
    }

    private func act(_ action: String) { AlborHost.artifact(action, ref, chat: chat, in: browser) }
}
