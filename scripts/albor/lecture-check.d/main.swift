// Checks the lecture recorder on a file, with no microphone and no app. See ../lecture-check.
import AVFoundation
import Foundation

var bad = 0
func check(_ name: String, _ ok: Bool, _ detail: String = "") { print(ok ? "ok   " : "FAIL ", name, detail); if !ok { bad += 1 } }
final class Box<T>: @unchecked Sendable { private let l = NSLock(); private var v: T; init(_ v: T) { self.v = v }; func with<R>(_ f: (inout T) -> R) -> R { l.withLock { f(&v) } } }
func words(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init) }
/// Share of a's words also in b, in order.
func alike(_ a: [String], _ b: [String]) -> Double {
    var row = [Int](repeating: 0, count: b.count + 1)
    for x in a { var corner = 0; for j in b.indices { let up = row[j + 1]; row[j + 1] = x == b[j] ? corner + 1 : max(up, row[j]); corner = up } }
    return Double(row[b.count]) / Double(max(1, a.count))
}

// Paragraphs and times
var p = AlborLectureParagraphs()
check("first piece begins a paragraph", p.add(.init(text: "Hello there.", start: 7, end: 8), joined: true) == "\n**0:07** Hello there.")
check("the next one joins it", p.add(.init(text: " It rains.", start: 8.2, end: 9), joined: true) == " It rains.")
check("a silence begins a new one", p.add(.init(text: "Now", start: 3700, end: 3701), joined: true) == "\n**1:01:40** Now")
check("not in the middle of a sentence", p.add(.init(text: "then", start: 3710, end: 3711), joined: true) == " then")
check("typing after it begins a new one", p.add(.init(text: "this.", start: 3711, end: 3712), joined: false) == "\n**1:01:51** this.")
check("empty pieces add nothing", p.add(.init(text: "  ", start: 3713, end: 3714), joined: true) == nil)
check("reads a time back", AlborLectureParagraphs.seconds(at: "1:01:40 Now") == 3700 && AlborLectureParagraphs.seconds(at: "0:07 Hello") == 7)
check("no time in plain words", AlborLectureParagraphs.seconds(at: "Hello") == nil && AlborLectureParagraphs.seconds(at: "12 eggs") == nil)

// A recording: written in pieces as a microphone would, at `speed` times real time.
let args = CommandLine.arguments, source = URL(fileURLWithPath: args[1]), speed = Double(args[2])!, dir = URL(fileURLWithPath: args[3])
func record(_ url: URL, to name: String, from: Double = 0, breakAt: Double? = nil, stopAt: Double = .infinity) async throws -> (text: String, seconds: Double, pieces: [AlborLecturePiece], took: Double) {
    let input = try AVAudioFile(forReading: url), target = dir.appendingPathComponent(name)
    let out = try AlborLectureFile(url: target), convert = AlborLectureConverter(to: AlborLectureFile.format)
    let pieces = Box<[AlborLecturePiece]>([])
    let ears = try await AlborLectureEars.ready(for: Locale(identifier: "en_US"), from: from, heard: { x in pieces.with { $0.append(x) } }, live: { _ in })
    input.framePosition = AVAudioFramePosition(from * input.processingFormat.sampleRate)
    let t0 = Date(); var done = 0.0, broken = false
    while input.framePosition < input.length, done < stopAt {
        let b = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 4096)!
        try input.read(into: b); if b.frameLength == 0 { break }
        done += Double(b.frameLength) / input.processingFormat.sampleRate
        if let sound = convert.convert(b) { try out.write(sound); ears.append(sound) }
        if let breakAt, !broken, done > breakAt { broken = true; ears.breakNow() }
        let wait = done / speed + t0.timeIntervalSinceNow; if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
    }
    let seconds = out.seconds
    out.close(); await ears.finish()
    var paragraphs = AlborLectureParagraphs(), text = ""
    let all = pieces.with { $0 }
    for x in all { if let more = paragraphs.add(x, joined: true) { text += more } }
    return (text, seconds, all, Date().timeIntervalSince(t0))
}

let whole = try await record(source, to: "whole.aac")
try whole.text.write(to: dir.appendingPathComponent("whole.txt"), atomically: true, encoding: .utf8)
let reference = words(whole.pieces.map(\.text).joined(separator: " "))
let gaps = zip(whole.pieces, whole.pieces.dropFirst()).map { $1.start - $0.end }.max() ?? 0
print(String(format: "     %.0f min heard in %.0f s: %d words, %d paragraphs, longest hole %.0f s", whole.seconds / 60, whole.took, reference.count, whole.text.components(separatedBy: "\n").count - 1, gaps))
check("times never go back", zip(whole.pieces, whole.pieces.dropFirst()).allSatisfy { $1.start >= $0.start })
check("words up to the end", (whole.pieces.last?.end ?? 0) > whole.seconds - 15)
let size = (try FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent("whole.aac").path)[.size] as? Int) ?? 0
print(String(format: "     audio: %.0f MB an hour", Double(size) / 1e6 / whole.seconds * 3600))
let back = try AVAudioFile(forReading: dir.appendingPathComponent("whole.aac"))
check("audio is as long as the lecture", abs(Double(back.length) / back.processingFormat.sampleRate - whole.seconds) < 1)

// The model gives up half-way: nothing is lost, nothing comes twice.
let broken = try await record(source, to: "broken.aac", breakAt: min(200, whole.seconds / 2), stopAt: min(400, whole.seconds))
let same = words(broken.pieces.map(\.text).joined(separator: " ")), until = words(whole.pieces.filter { $0.end <= broken.seconds }.map(\.text).joined(separator: " "))
check("the model gives up half-way", alike(until, same) > 0.97 && Double(same.count) < Double(until.count) * 1.04, String(format: "%.1f%% of the words, %d for %d", alike(until, same) * 100, same.count, until.count))

// A crash: the file is cut off in the middle of a packet, and the rest is written down from there.
let cut = dir.appendingPathComponent("cut.aac")
let data = try Data(contentsOf: dir.appendingPathComponent("whole.aac")); try data.prefix(min(data.count, 1_800_000) * 9 / 10 - 7).write(to: cut)
let opened = try? AVAudioFile(forReading: cut)
check("a cut-off recording opens", (opened?.length ?? 0) > 0)
if let opened {
    let length = Double(opened.length) / opened.processingFormat.sampleRate, heardTo = max(0, length - 40)
    let rest = try await record(cut, to: "rest.aac", from: heardTo)
    let want = words(whole.pieces.filter { $0.start >= heardTo + 3 && $0.end <= length - 3 }.map(\.text).joined(separator: " "))
    check("the rest is written down after a crash", alike(want, words(rest.text)) > 0.9 && (rest.pieces.first?.start ?? 0) >= heardTo - 0.5, String(format: "%.0f%% of %d words", alike(want, words(rest.text)) * 100, want.count))
}

// Saved as an ordinary file, also over an older one.
let saved = dir.appendingPathComponent("saved.m4a")
try AlborLectureFile.export(dir.appendingPathComponent("whole.aac"), to: saved); try AlborLectureFile.export(dir.appendingPathComponent("whole.aac"), to: saved)
let m4a = try AVAudioFile(forReading: saved)
check("saved audio is whole", abs(Double(m4a.length) / m4a.processingFormat.sampleRate - whole.seconds) < 1)
print(bad == 0 ? "lecture-check: all passed" : "lecture-check: \(bad) FAILED"); exit(bad == 0 ? 0 : 1)
