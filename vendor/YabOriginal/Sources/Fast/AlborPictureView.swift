// Licensed under the Apache License, Version 2.0 (the Yab notice in this package applies).
//
//  AlborPictureView.swift
//  Albor host hook: a picture the AI made, in the chat where it was made: at most 300 by 300, its own
//  proportions, a hairline, no card. A click or Space looks at it in Quick Look (the turn's pictures a
//  ← → away), a drag takes it out, and the line's buttons stand under it and in its menu.

import AppKit
import SwiftUI

struct AlborPictureView: View {
    let browser: Browser
    /// The line's id, for its buttons.
    let item: String
    let path: String
    /// The turn's pictures, in order.
    let group: [String]
    @ObservedObject private var lines = AlborHost.Lines.shared
    @State private var image: NSImage?
    @FocusState private var focused: Bool
    static let most: CGFloat = 300

    var body: some View {
        if let size = Self.pixels(path) {
            let buttons = AlborHost.line(for: item)?.buttons ?? []
            let scale = min(1, Self.most / size.width, Self.most / size.height)
            VStack(alignment: .leading, spacing: 8) {
                picture(size, scale: scale, buttons: buttons)
                if !buttons.isEmpty {
                    WrapRow(spacing: 8) { ForEach(buttons.indices, id: \.self) { AlborLineButtonView(button: buttons[$0]) } }
                }
            }
        } else {
            Text("Picture moved or deleted")
                .chatFont(12.5)
                .foregroundStyle(Palette.muted)
        }
    }

    private func picture(_ size: CGSize, scale: CGFloat, buttons: [AlborHost.LineButton]) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return Group {
            if let image { Image(nsImage: image).resizable() } else { Palette.ink.opacity(0.05) }
        }
        .aspectRatio(size.width / size.height, contentMode: .fit)
        .frame(maxWidth: size.width * scale, maxHeight: size.height * scale)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Palette.hairline, lineWidth: 1))
        .contentShape(shape)
        .onTapGesture(perform: look)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.space) {
            look()
            return .handled
        }
        .onDrag { NSItemProvider(contentsOf: URL(fileURLWithPath: path)) ?? NSItemProvider() }
        .contextMenu { ForEach(buttons.indices, id: \.self) { Button(buttons[$0].title, action: buttons[$0].run) } }
        .accessibilityElement()
        .accessibilityLabel("Picture")
        .accessibilityAddTraits([.isImage, .isButton])
        .accessibilityAction(.default, look)
        .task(id: path) { image = await Self.load(path) }
    }

    private func look() { AlborHost.look(path, of: group.isEmpty ? [path] : group, in: browser) }

    /// Its size in pixels, from the file's header alone; nil when it is gone.
    static func pixels(_ path: String) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let found = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = found[kCGImagePropertyPixelWidth] as? Int, let height = found[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        return CGSize(width: width, height: height)
    }

    /// Read small off the main thread: twice the most it is ever drawn at.
    private static func load(_ path: String) async -> NSImage? {
        await Task.detached(priority: .utility) { () -> NSImage? in
            guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                            kCGImageSourceCreateThumbnailWithTransform: true,
                                            kCGImageSourceThumbnailMaxPixelSize: 600]
            guard let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            return NSImage(cgImage: small, size: NSSize(width: small.width / 2, height: small.height / 2))
        }.value
    }
}
