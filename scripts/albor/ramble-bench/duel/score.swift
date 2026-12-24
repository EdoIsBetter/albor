Task { @MainActor in
    let folder = CommandLine.arguments[1], lines = try! String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8).split(separator: "\n").filter { !$0.hasPrefix("#") }
    // Same meaning: every word right, whatever the commas, list marks or number style.
    func loose(_ s: String) -> [String] {
        let small = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "forty": 40, "fifty": 50]
        let t = s.replacingOccurrences(of: "€150", with: "150 euros").replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: #"(?m)(^|\s)[1-9]\.\s"#, with: " ", options: .regularExpression)
        return words(t).filter { !["first", "second", "third"].contains($0) }.map { small[$0].map(String.init) ?? $0 }
    }
    var tally = ["Ramble": (0, 0, 0, 0), "Flow": (0, 0, 0, 0)], n = 0
    for (i, line) in lines.enumerated() {
        let f = line.components(separatedBy: " | "), wants = f[4].components(separatedBy: " || ").flatMap(expand), search = f[1] == "search"
        guard let flow = try? String(contentsOfFile: "\(folder)/\(i + 1).flow.txt", encoding: .utf8) else { continue }
        n += 1
        let heard = (try? await hear("\(folder)/\(i + 1).wav")) ?? ""
        let ramble = await AlborRambleTidy.tidy(heard, surface: AlborRambleSurface(rawValue: f[1])!, ai: AIService())
        print("\n\(i + 1) \(f[2]): \(f[3])\n   Ramble heard: \(heard)")
        for (name, out) in [("Ramble", ramble), ("Flow", flow)] {
            let got = plain(out, search: search), exact = wants.contains { plain($0, search: search) == got }, same = wants.contains { loose($0) == loose(out) }
            let best = wants.map { (distance(loose(out), loose($0)), loose($0).count) }.min { $0.0 < $1.0 }!
            let t = tally[name]!; tally[name] = (t.0 + (exact ? 1 : 0), t.1 + (same ? 1 : 0), t.2 + best.0, t.3 + best.1)
            print("   \(exact ? "✓" : same ? "~" : "✗") \(name): \(out.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: "⏎"))")
        }
    }
    print("\n\(n) sentences")
    for name in ["Ramble", "Flow"] { let t = tally[name]!; print("\(name): no edit needed \(t.0)/\(n)   every word right \(t.1)/\(n)   wrong words \(String(format: "%.1f", Double(t.2) * 100 / Double(max(1, t.3))))%") }
    exit(0)
}
RunLoop.main.run()
