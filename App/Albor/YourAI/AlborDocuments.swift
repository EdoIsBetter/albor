// Licensed under GPL-3.0. See LICENSE.
//
//  AlborDocuments.swift
//  Albor
//
//  The card of a document Your AI changed in an online editor (AlborEditors says which addresses are
//  one). The chat keeps it as an artifact line with an id "doc-…", so it is placed, saved and replayed
//  as artifacts are. Here: Application Support/<bundle id>/Documents/<chat>/<id>/meta.json and v<n>.png,
//  the picture of the tab as that turn left it. A picture holds the person's words: it stays beside the
//  chat, is never logged and never sent to the AI. Private windows: the tools don't act there, nothing
//  is kept.
//

import AppKit
import CryptoKit
import Foundation
import NookWeb
import WebKit

/// A document the running turn typed in.
struct AlborDocumentTouch {
    let document: AlborEditorDocument
    let title: String
    weak var webView: WKWebView?
}

@MainActor
final class AlborDocuments {
    static let shared = AlborDocuments()

    struct Meta: Codable { var address: String; var versions: [Int] }

    nonisolated static var root: URL {
        AlborArtifacts.root.deletingLastPathComponent().appendingPathComponent("Documents", isDirectory: true)
    }

    nonisolated static func isDocument(_ id: String) -> Bool {
        id.hasPrefix("doc-") && id.count == 16 && id.dropFirst(4).allSatisfy(\.isHexDigit)
    }

    /// The same document is always the same id, so a chat has one card for it.
    private static func id(_ document: AlborEditorDocument) -> String {
        "doc-" + SHA256.hash(data: Data(document.identity.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    private func folder(chat: String) -> URL? {
        // AlborArtifactKey's check of a chat's id: no path is built from anything else.
        AlborArtifactKey(chat: chat, id: "art-000000000000").map { Self.root.appendingPathComponent($0.chat, isDirectory: true) }
    }

    private func folder(chat: String, id: String) -> URL? {
        Self.isDocument(id) ? folder(chat: chat)?.appendingPathComponent(id, isDirectory: true) : nil
    }

    private func picture(_ folder: URL, _ version: Int) -> URL { folder.appendingPathComponent("v\(version).png") }

    private func meta(_ folder: URL) -> Meta? {
        (try? Data(contentsOf: folder.appendingPathComponent("meta.json"))).flatMap { try? JSONDecoder().decode(Meta.self, from: $0) }
    }

    private func write(_ meta: Meta, _ folder: URL) -> Bool {
        guard let data = try? JSONEncoder().encode(meta) else { return false }
        return (try? data.write(to: folder.appendingPathComponent("meta.json"), options: .atomic)) != nil
    }

    func address(chat: String, id: String) -> URL? {
        folder(chat: chat, id: id).flatMap { meta($0) }.flatMap { URL(string: $0.address) }
    }

    /// "Google Docs", from the stored address.
    func service(chat: String, id: String) -> String {
        address(chat: chat, id: id).flatMap(AlborEditors.document)?.service ?? "Document"
    }

    /// The turn ended: the next version of this document's card, with the last picture until a new one is
    /// taken. Its number, or nil when it couldn't be written.
    func add(_ document: AlborEditorDocument, chat: String) -> (id: String, version: Int)? {
        let id = Self.id(document)
        guard let folder = folder(chat: chat, id: id) else { return nil }
        var meta = meta(folder) ?? Meta(address: "", versions: [])
        let last = meta.versions.last
        let n = (last ?? 0) + 1
        meta.address = document.address.absoluteString
        meta.versions.append(n)
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
              write(meta, folder) else { return nil }
        if let last { try? FileManager.default.copyItem(at: picture(folder, last), to: picture(folder, n)) }
        return (id, n)
    }

    /// The picture of the tab's visible part, only while it shows that very document on screen: a tab not
    /// painted keeps the last picture, never a wrong one.
    func take(_ touch: AlborDocumentTouch, chat: String, id: String, version: Int) {
        Task { @MainActor [weak webView = touch.webView] in
            try? await Task.sleep(for: .milliseconds(600))   // the editor draws what was just typed
            @MainActor func showing() -> Bool {
                guard let webView, webView.window != nil, !webView.isHiddenOrHasHiddenAncestor, !webView.visibleRect.isEmpty else { return false }
                return webView.url.flatMap(AlborEditors.document)?.identity == touch.document.identity
            }
            guard showing(), let webView else { return }
            let config = WKSnapshotConfiguration()
            // The document, not the editor's toolbars, when it can be told apart.
            let area = await AlborTyping.documentRect(webView)
            if let area { config.rect = area }
            // In points; the picture comes back at the backing scale, 2x at most on a Mac.
            config.snapshotWidth = NSNumber(value: Double(min(area?.width ?? webView.bounds.width, 700)))
            config.afterScreenUpdates = true
            guard let image = try? await webView.takeSnapshot(configuration: config), showing(),
                  let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { return }
            keep(png, chat: chat, id: id, version: version)
        }
    }

    /// Writes a version's picture, unless the chat or that version has gone meanwhile.
    func keep(_ png: Data, chat: String, id: String, version: Int) {
        guard let folder = folder(chat: chat, id: id), meta(folder)?.versions.contains(version) == true,
              (try? png.write(to: picture(folder, version), options: .atomic)) != nil else { return }
        AlborArtifacts.shared.pictured()
    }

    func forget(chat: String) {
        if let folder = folder(chat: chat) { try? FileManager.default.removeItem(at: folder) }
    }

    func branch(from chat: String, to new: String) {
        guard let from = folder(chat: chat), let to = folder(chat: new),
              FileManager.default.fileExists(atPath: from.path), !FileManager.default.fileExists(atPath: to.path) else { return }
        try? FileManager.default.copyItem(at: from, to: to)
    }

    /// As AlborArtifacts.trim: the versions made by lines that left the chat go.
    func trim(chat: String, removed: [AlborChatEntry], kept: [AlborChatEntry]) {
        for id in Set(removed.compactMap { AlborArtifacts.reference($0)?.id }) {
            guard let folder = folder(chat: chat, id: id), var meta = meta(folder) else { continue }
            let newest = kept.compactMap { AlborArtifacts.reference($0) }.filter { $0.id == id }.map(\.version).max() ?? 0
            if newest == 0 {
                try? FileManager.default.removeItem(at: folder)
                continue
            }
            for n in meta.versions where n > newest { try? FileManager.default.removeItem(at: picture(folder, n)) }
            meta.versions.removeAll { $0 > newest }
            _ = write(meta, folder)
        }
    }

    // MARK: - The card's doings (from the panel)

    func perform(_ info: [AnyHashable: Any], action: String, chat: String, id: String, version: Int,
                 state: BrowserWindowState, browserManager: BrowserManager) {
        switch action {
        case "picture":
            guard let folder = folder(chat: chat, id: id) else { return }
            (info["reply"] as? @MainActor (URL) -> Void)?(picture(folder, version))
        case "favicon":
            guard let url = address(chat: chat, id: id) else { return }
            (info["reply"] as? @MainActor (NSImage?) -> Void)?(FaviconCache.shared.image(forPage: url) ?? FaviconCache.shared.imageFromDiskSync(forPage: url))
        case "open":
            // The tab that still shows it, else its address in a new one.
            guard let url = address(chat: chat, id: id), let document = AlborEditors.document(url) else { return }
            let tabs = browserManager.tabs
            if let item = tabs.displayOrder(in: state).first(where: {
                (tabs.session(for: $0)?.url ?? tabs.item($0)?.url).flatMap(AlborEditors.document)?.identity == document.identity
            }) {
                tabs.select(item, in: state)
            } else {
                _ = tabs.open(url: url, in: state, placement: .newTab)
            }
        case "copy":
            guard let url = address(chat: chat, id: id) else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.absoluteString, forType: .string)
        default:
            break
        }
    }

    #if DEBUG
    /// A made-up page for the test card: a title bar and lines of "text".
    static func madeUpPicture() -> Data? {
        let width = 1328, height = 800
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0.2, alpha: 1))
        context.fill(CGRect(x: 240, y: height - 140, width: 420, height: 40))
        context.setFillColor(CGColor(gray: 0.75, alpha: 1))
        for line in 0..<14 { context.fill(CGRect(x: 240, y: height - 230 - line * 40, width: line % 5 == 4 ? 460 : 850, height: 16)) }
        return context.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }
    #endif
}
