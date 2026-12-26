// Licensed under GPL-3.0. See LICENSE.
//
//  AlborTranslateModels.swift
//  Nook
//
//  The language models for Albor's translation engine (Mozilla's Bergamot, MPL-2.0). Mozilla
//  publishes them through its translation registry; a pair is downloaded from Mozilla's CDN the
//  first time it is needed, checked against the registry's SHA-256 and kept for good. Most pairs
//  go through English, so a pair needs one or two models.
//

import CryptoKit
import Foundation

/// One language pair ready to be loaded into the engine: the models to chain, English in the
/// middle when no direct model exists.
struct AlborTranslatePlan: Sendable, Equatable {
    struct File: Sendable, Equatable {
        let kind: String        // model, lex, vocab, srcvocab, trgvocab
        let name: String
        let location: String    // on the CDN
        let hash: String
        let size: Int
    }

    struct Step: Sendable, Equatable {
        let from: String
        let to: String
        let version: String
        let files: [File]
        /// Where the step's files live under the models folder.
        var folder: String { "\(from)-\(to)/\(version)" }
    }

    let source: String
    let target: String
    let steps: [Step]

    var id: String { steps.map { "\($0.from)-\($0.to)@\($0.version)" }.joined(separator: "+") }
    var totalBytes: Int { steps.flatMap(\.files).map(\.size).reduce(0, +) }

    /// What the engine's page needs: file names relative to the models folder.
    var engineSteps: [[String: Any]] {
        steps.map { step in
            var files: [String: String] = [:]
            for file in step.files { files[file.kind] = "\(step.folder)/\(file.name)" }
            return ["from": step.from, "to": step.to, "files": files]
        }
    }
}

actor AlborTranslateModels {
    static let shared = AlborTranslateModels()

    private static let registryURL = URL(string: "https://firefox.settings.services.mozilla.com/v1/buckets/main/collections/translations-models/records")!
    private static let cdnURL = URL(string: "https://firefox-settings-attachments.cdn.mozilla.net/")!
    private static let registryMaxAge: TimeInterval = 7 * 24 * 3600

    private struct Registry: Decodable {
        struct Record: Decodable {
            struct Attachment: Decodable { let hash: String; let size: Int; let location: String }
            let fromLang: String?
            let toLang: String?
            let fileType: String?
            let name: String?
            let version: String?
            let attachment: Attachment?
        }
        let data: [Record]
    }

    /// "from>to" -> version -> files.
    private var catalogue: [String: [String: [AlborTranslatePlan.File]]]?

    // MARK: - Folders

    /// The folder for Albor's translation files, inside the app's own Application Support folder.
    nonisolated static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "Nook", isDirectory: true)
            .appendingPathComponent("AlborTranslate", isDirectory: true)
    }

    nonisolated static var modelsFolder: URL { folder.appendingPathComponent("models", isDirectory: true) }

    // MARK: - Language codes

    /// Mozilla's code for a language, or nil when it names none.
    nonisolated static func code(for language: Locale.Language) -> String? {
        guard let base = language.languageCode?.identifier else { return nil }
        switch base {
        case "zh":
            let script = language.script?.identifier ?? Locale.Language(identifier: language.maximalIdentifier).script?.identifier
            return script == "Hant" ? "zh-Hant" : "zh-Hans"
        case "no": return "nb"
        case "iw": return "he"
        case "in": return "id"
        case "fil": return "tl"
        default: return base
        }
    }

    // MARK: - Registry

    private func loadCatalogue() async -> [String: [String: [AlborTranslatePlan.File]]]? {
        if let catalogue { return catalogue }
        let cache = Self.folder.appendingPathComponent("registry.json")
        let age = (try? cache.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            .map { Date().timeIntervalSince($0) }
        var data: Data?
        if age == nil || age! > Self.registryMaxAge {
            var request = URLRequest(url: Self.registryURL, timeoutInterval: 15)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            if let (fetched, response) = try? await URLSession.shared.data(for: request),
               (response as? HTTPURLResponse)?.statusCode == 200,
               (try? JSONDecoder().decode(Registry.self, from: fetched)) != nil {
                data = fetched
                try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
                try? fetched.write(to: cache, options: .atomic)
            }
        }
        if data == nil { data = try? Data(contentsOf: cache) }
        guard let data, let registry = try? JSONDecoder().decode(Registry.self, from: data) else { return nil }

        var built: [String: [String: [AlborTranslatePlan.File]]] = [:]
        for record in registry.data {
            guard let from = record.fromLang, let to = record.toLang, let kind = record.fileType,
                  let name = record.name, let version = record.version, let attachment = record.attachment,
                  version.allSatisfy({ $0.isNumber || $0 == "." })
            else { continue }
            built["\(from)>\(to)", default: [:]][version, default: []].append(
                AlborTranslatePlan.File(kind: kind, name: name, location: attachment.location, hash: attachment.hash, size: attachment.size)
            )
        }
        catalogue = built
        return built
    }

    /// The newest complete model set for one direction.
    private func step(from: String, to: String, in catalogue: [String: [String: [AlborTranslatePlan.File]]]) -> AlborTranslatePlan.Step? {
        guard let versions = catalogue["\(from)>\(to)"] else { return nil }
        for version in versions.keys.sorted(by: { $0.compare($1, options: .numeric) == .orderedDescending }) {
            let files = versions[version] ?? []
            let kinds = Set(files.map(\.kind))
            guard kinds.contains("model"), kinds.contains("vocab") || (kinds.contains("srcvocab") && kinds.contains("trgvocab"))
            else { continue }
            let wanted = files.filter { ["model", "lex", "vocab", "srcvocab", "trgvocab"].contains($0.kind) }
            return AlborTranslatePlan.Step(from: from, to: to, version: version, files: wanted)
        }
        return nil
    }

    /// How to translate one language into another with Albor's engine, or nil when its models
    /// don't cover the pair (the caller then uses the system's translator).
    func plan(from source: Locale.Language, to target: Locale.Language) async -> AlborTranslatePlan? {
        guard let from = Self.code(for: source), let to = Self.code(for: target), from != to,
              let catalogue = await loadCatalogue()
        else { return nil }
        if let direct = step(from: from, to: to, in: catalogue) {
            return AlborTranslatePlan(source: from, target: to, steps: [direct])
        }
        guard from != "en", to != "en",
              let first = step(from: from, to: "en", in: catalogue),
              let second = step(from: "en", to: to, in: catalogue)
        else { return nil }
        return AlborTranslatePlan(source: from, target: to, steps: [first, second])
    }

    /// The codes of the languages this one can be translated into with Albor's engine.
    func targets(from source: Locale.Language) async -> Set<String> {
        guard let from = Self.code(for: source), let catalogue = await loadCatalogue() else { return [] }
        let direct = catalogue.keys.compactMap { pair -> String? in
            let codes = pair.split(separator: ">").map(String.init)
            guard codes.count == 2, step(from: codes[0], to: codes[1], in: catalogue) != nil else { return nil }
            return codes[0] == from || codes[0] == "en" ? pair : nil
        }
        let own = Set(direct.filter { $0.hasPrefix(from + ">") }.map { String($0.dropFirst(from.count + 1)) })
        // Every other pair goes through English.
        guard from == "en" || own.contains("en") else { return own }
        return own.union(direct.filter { $0.hasPrefix("en>") }.map { String($0.dropFirst(3)) }).subtracting([from])
    }

    // MARK: - Download

    private func localURL(_ step: AlborTranslatePlan.Step, _ file: AlborTranslatePlan.File) -> URL {
        Self.modelsFolder.appendingPathComponent(step.folder, isDirectory: true).appendingPathComponent(file.name)
    }

    func isDownloaded(_ plan: AlborTranslatePlan) -> Bool {
        plan.steps.allSatisfy { step in
            step.files.allSatisfy { file in
                let size = (try? localURL(step, file).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1
                return size == file.size
            }
        }
    }

    /// Fetches what the plan is missing. `progress` runs with 0...1 over the whole plan.
    func download(_ plan: AlborTranslatePlan, progress: @escaping @Sendable (Double) -> Void) async throws {
        let missing = plan.steps.flatMap { step in
            step.files.map { (step, $0) }
        }.filter { step, file in
            ((try? localURL(step, file).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1) != file.size
        }
        let total = Double(max(1, missing.reduce(0) { $0 + $1.1.size }))
        var finished = 0.0
        progress(0)
        for (step, file) in missing {
            try Task.checkCancellation()
            let destination = localURL(step, file)
            let base = finished
            let temporary = try await Self.fetch(file, progress: { fraction in
                progress((base + fraction * Double(file.size)) / total)
            })
            defer { try? FileManager.default.removeItem(at: temporary) }
            guard try Self.sha256(of: temporary) == file.hash else { throw AlborTranslateError.corruptDownload(file.name) }
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temporary, to: destination)
            finished += Double(file.size)
            progress(finished / total)
        }
    }

    private static func fetch(_ file: AlborTranslatePlan.File, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let url = cdnURL.appendingPathComponent(file.location)
        let box = TaskBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                let task = URLSession.shared.downloadTask(with: URLRequest(url: url, timeoutInterval: 60)) { location, response, error in
                    box.observation = nil
                    if let error { continuation.resume(throwing: error); return }
                    guard let location, (response as? HTTPURLResponse)?.statusCode == 200 else {
                        continuation.resume(throwing: AlborTranslateError.downloadFailed(file.name))
                        return
                    }
                    // The system deletes the file when this closure returns: move it first.
                    let kept = FileManager.default.temporaryDirectory.appendingPathComponent("albor-translate-\(UUID().uuidString)")
                    do {
                        try FileManager.default.moveItem(at: location, to: kept)
                        continuation.resume(returning: kept)
                    } catch { continuation.resume(throwing: error) }
                }
                box.task = task
                box.observation = task.progress.observe(\.fractionCompleted) { value, _ in progress(value.fractionCompleted) }
                task.resume()
            }
        } onCancel: {
            box.task?.cancel()
        }
    }

    private final class TaskBox: @unchecked Sendable {
        var task: URLSessionTask?
        var observation: NSKeyValueObservation?
    }

    private static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

enum AlborTranslateError: Error, LocalizedError {
    case downloadFailed(String)
    case corruptDownload(String)
    case engineFailed(String)

    var errorDescription: String? {
        switch self {
        case .downloadFailed(let name): "Could not download the language file \(name)."
        case .corruptDownload(let name): "The language file \(name) did not match its checksum."
        case .engineFailed(let message): "The translation engine failed: \(message)"
        }
    }
}
