// A microphone may hand over one channel or several: Ramble must hear the same words. Usage: scripts/albor/ramble-bench/channels/run <recording>
import AVFoundation
import Speech
/// The take as the built-in microphone hands it over: n channels, voice in the ones listed
func run(_ path: String, channels: UInt32, voice: [Int], interleaved: Bool = false) async throws -> String {
  let f = try AVAudioFile(forReading: URL(fileURLWithPath: path)); let mono = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))!; try f.read(into: mono)
  let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | channels)!
  let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: f.processingFormat.sampleRate, interleaved: interleaved, channelLayout: layout)
  guard let ears = await AlborRambleHearing.ready(for: Locale(identifier: "en-US")) else { return "no model" }
  try await ears.start { _ in }
  var at = 0; while at < Int(mono.frameLength) { let n = min(1024, Int(mono.frameLength) - at); let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 1024)!; b.frameLength = AVAudioFrameCount(n)
    for c in 0..<Int(channels) { for i in 0..<n { b.floatChannelData![c][i * b.stride] = voice.contains(c) ? mono.floatChannelData![0][at + i] : 0 } }
    ears.append(b); at += n }
  return try await ears.finish()
}
let p = CommandLine.arguments[1], one = try await run(p, channels: 1, voice: [0])
print("1 channel: \(one)")
var bad = one.isEmpty ? 1 : 0
func words(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }
for (n, voice, interleaved) in [(2, [0, 1], false), (2, [1], false), (3, [0, 1, 2], false), (3, [0], false), (3, [1, 2], false), (3, [0, 1, 2], true), (4, [0, 1, 2, 3], false)] as [(UInt32, [Int], Bool)] {
  let got = try await run(p, channels: n, voice: voice, interleaved: interleaved), same = words(got) == words(one)
  if !same { bad += 1 }
  print("\(same ? "✓" : "✗") \(n) channels, voice in \(voice.map { $0 + 1 })\(interleaved ? ", interleaved" : ""): \(got)")
}
print(bad == 0 ? "channels: all passed" : "channels: \(bad) failed")
