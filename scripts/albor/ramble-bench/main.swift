// Ramble's benchmark: every locked case spoken to the real AlborRambleHearing and tidied by the real AlborRambleTidy.
// Run by scripts/albor/ramble-bench/run.
import AVFoundation
import Foundation

@MainActor final class AIService { var hasPlainProvider = false; func oneShot(system: String, user: String) async -> String? { nil } }

struct Case { let set, surface, kind, spoken: String; let wants: [String] }

func words(_ s: String) -> [String] {
    s.lowercased().replacingOccurrences(of: "’", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
}
/// Case, punctuation and spacing kept: what a person would have to correct. A search ignores its first capital and closing mark.
func plain(_ s: String, search: Bool) -> String {
    var t = s.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "“", with: "\"").replacingOccurrences(of: "”", with: "\"")
    t = t.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    if search { t = t.lowercased(); while let l = t.last, ".?!".contains(l) { t.removeLast() } }
    return t
}
/// "{a|b} c" as "a c" and "b c".
func expand(_ s: String) -> [String] {
    guard let open = s.firstIndex(of: "{"), let close = s[open...].firstIndex(of: "}") else { return [s] }
    return s[s.index(after: open)..<close].split(separator: "|", omittingEmptySubsequences: false).flatMap { expand(String(s[..<open]) + String($0) + String(s[s.index(after: close)...])) }
}
func distance(_ a: [String], _ b: [String]) -> Int {
    var row = Array(0...b.count)
    for i in 0..<a.count {
        var previous = row[0]; row[0] = i + 1
        for j in 0..<b.count { let old = row[j + 1]; row[j + 1] = min(old + 1, row[j] + 1, previous + (a[i] == b[j] ? 0 : 1)); previous = old }
    }
    return row[b.count]
}
final class Heard: @unchecked Sendable { var text = "" }

func hear(_ path: String) async throws -> String {
    // Many run side by side here and share one AI; the time one takes alone is measured apart.
    AlborRambleOnDevice.patience = Double(ProcessInfo.processInfo.environment["PATIENCE"] ?? "40")!
    guard #available(macOS 26, *), let ears = await AlborRambleHearing.ready(for: Locale(identifier: "en-US")) else { return "" }
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: path)), heard = Heard()
    try await ears.start { heard.text = $0 }
    // In the microphone's own small pieces.
    while file.framePosition < file.length {
        guard let piece = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024) else { break }
        try file.read(into: piece); if piece.frameLength == 0 { break }
        ears.append(piece)
    }
    let said = try await ears.finish()
    return said.isEmpty ? heard.text : said
}

Task { @MainActor in
    let args = CommandLine.arguments, set = args[1], audio = args[2], voices = args[3].split(separator: ",").map(String.init)
    let lines = try! String(contentsOfFile: args[4], encoding: .utf8).split(separator: "\n")
    var n = 0, exact = 0, sameWords = 0, errors = 0, total = 0, seconds = 0.0, kinds: [String: (Int, Int)] = [:], index = 0
    for line in lines where !line.hasPrefix("#") {
        index += 1
        let f = line.components(separatedBy: " | ")
        let c = Case(set: f[0], surface: f[1], kind: f[2], spoken: f[3], wants: f[4].components(separatedBy: " || ").flatMap(expand))
        guard c.set == set else { continue }
        for voice in voices {
            let path = "\(audio)/\(index)-\(voice).aiff", kept = path + "." + args[5] + ".txt"
            // What this version of the ears heard before is the same again.
            var heard = (try? String(contentsOfFile: kept, encoding: .utf8)) ?? ""
            if heard.isEmpty { heard = (try? await hear(path)) ?? ""; try? heard.write(toFile: kept, atomically: true, encoding: .utf8) }
            let start = Date()
            let out = await AlborRambleTidy.tidy(heard, surface: AlborRambleSurface(rawValue: c.surface)!, ai: AIService())
            seconds += Date().timeIntervalSince(start)
            let search = c.surface == "search", got = plain(out, search: search)
            let right = c.wants.contains { plain($0, search: search) == got }
            let best = c.wants.map { (distance(words(out), words($0)), words($0).count) }.min { $0.0 < $1.0 }!
            n += 1; errors += best.0; total += best.1; if right { exact += 1 }; if best.0 == 0 { sameWords += 1 }
            kinds[c.kind, default: (0, 0)].0 += right ? 1 : 0; kinds[c.kind, default: (0, 0)].1 += 1
            if !right { print("✗ \(index) \(c.kind) \(voice) (\(best.0) words off)\n   heard: \(heard)\n   typed: \(out.replacingOccurrences(of: "\n", with: "⏎"))") }
        }
    }
    print("\n\(set): no edit needed \(exact)/\(n) = \(exact * 100 / max(1, n))%   every word right \(sameWords * 100 / max(1, n))%   wrong words \(String(format: "%.1f", Double(errors) * 100 / Double(max(1, total))))%   tidy \(String(format: "%.2f", seconds / Double(max(1, n)))) s")
    print(kinds.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value.0)/\($0.value.1)" }.joined(separator: "  "))
    exit(0)
}
RunLoop.main.run()
