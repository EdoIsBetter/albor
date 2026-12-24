// Licensed under GPL-3.0. See LICENSE.
//
//  AlborPictures.swift
//  Albor
//
//  Pictures ChatGPT made (Codex's image generation). Each is copied into Albor's own folder,
//  Application Support/<bundle id>/Pictures/<chat>/, so it outlives Codex's copy and goes with the chat.
//  Only a file Codex's own item names, inside this session's generated_images folder, or the bytes the
//  item carries, and only a real PNG, JPEG or WebP. Where one was saved to is kept beside it (.saved).
//  Nothing of a picture is logged.
//

import AppKit
import Foundation

@MainActor
enum AlborPictures {
    nonisolated static let limit = 30 << 20

    static var root: URL {
        AlborArtifacts.root.deletingLastPathComponent().appendingPathComponent("Pictures", isDirectory: true)
    }

    private static func folder(_ chat: String) -> URL? {
        guard !chat.isEmpty, chat.count <= 64, chat.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return nil }
        return root.appendingPathComponent(chat, isDirectory: true)
    }

    /// The kept picture of a chat by its line's name, "Picture 1a2b3c.png".
    static func file(_ chat: String, _ name: String?) -> URL? {
        guard let name, name.hasPrefix("Picture "), !name.contains("/"), let folder = folder(chat) else { return nil }
        return folder.appendingPathComponent(name)
    }

    /// Copies a picture in. `folders` are where Codex keeps this session's pictures; `savedPath` counts only
    /// inside one of them. The kept file's name, or nil when there is no picture Albor takes.
    static func keep(chat: String, savedPath: String?, base64: String?, folders: [URL]) -> String? {
        var data = savedPath.flatMap { read($0, in: folders) }
        if data == nil, let base64, base64.utf8.count <= limit / 3 * 4 + 4 { data = Data(base64Encoded: base64) }
        guard let data, data.count <= limit, let ending = ending(data), let folder = folder(chat) else { return nil }
        let name = "Picture " + UUID().uuidString.suffix(6).lowercased() + "." + ending
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appendingPathComponent(name), options: .atomic)
        } catch { return nil }
        return name
    }

    /// The bytes of a plain file that sits directly in one of `folders`: no links, at most `limit`.
    private static func read(_ path: String, in folders: [URL]) -> Data? {
        guard path.hasPrefix("/") else { return nil }
        let url = URL(fileURLWithPath: path)
        let parent = url.deletingLastPathComponent()
        var info = stat()
        guard lstat(parent.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return nil }
        let real = AlborFileTools.real(parent)
        guard folders.contains(where: { AlborFileTools.real($0) == real }) else { return nil }
        let fd = Darwin.open(real + "/" + url.lastPathComponent, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size > 0, info.st_size <= limit else { return nil }
        return try? handle.read(upToCount: limit)
    }

    /// The file ending its first bytes say it has: PNG, JPEG or WebP.
    private static func ending(_ data: Data) -> String? {
        let head = [UInt8](data.prefix(12))
        if head.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return "png" }
        if head.starts(with: [0xFF, 0xD8, 0xFF]) { return "jpg" }
        if head.count == 12, head.starts(with: Array("RIFF".utf8)), Array(head[8...]) == Array("WEBP".utf8) { return "webp" }
        return nil
    }

    // MARK: - The line's buttons

    private static func note(_ chat: String, _ name: String) -> URL? { file(chat, name)?.appendingPathExtension("saved") }

    /// Where the person saved it, while that file is still there.
    static func saved(_ chat: String, _ name: String) -> String? {
        guard let note = note(chat, name), let path = try? String(contentsOf: note, encoding: .utf8),
              FileManager.default.fileExists(atPath: path) else { return nil }
        return path
    }

    /// Into Downloads › Albor › <chat>, as the file tools save. `question` is the chat's first, which names the folder.
    static func save(_ chat: String, _ name: String, question: String) -> Bool {
        guard let file = file(chat, name), let note = note(chat, name), let data = try? Data(contentsOf: file),
              let saved = AlborFileTools.savePicture(data, ending: file.pathExtension, question: question) else { return false }
        try? Data(saved.path.utf8).write(to: note, options: .atomic)
        return true
    }

    static func copy(_ chat: String, _ name: String) {
        guard let file = file(chat, name), let image = NSImage(contentsOf: file) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
    }

    // MARK: - With the chat

    /// The chat is gone.
    static func forget(chat: String) {
        if let folder = folder(chat) { try? FileManager.default.removeItem(at: folder) }
    }

    /// A chat branched: the new one gets its own copy.
    static func branch(from chat: String, to new: String) {
        guard let from = folder(chat), let to = folder(new),
              FileManager.default.fileExists(atPath: from.path), !FileManager.default.fileExists(atPath: to.path) else { return }
        try? FileManager.default.copyItem(at: from, to: to)
    }

    /// Lines left the chat (rewind, edit, try again): their pictures go.
    static func trim(chat: String, removed: [AlborChatEntry], kept: [AlborChatEntry]) {
        let still = Set(kept.filter { $0.kind == .picture }.compactMap(\.path))
        for entry in removed where entry.kind == .picture && !still.contains(entry.path ?? "") {
            guard let name = entry.path, let file = file(chat, name), let note = note(chat, name) else { continue }
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: note)
        }
    }
}
