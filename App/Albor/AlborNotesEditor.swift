// Licensed under GPL-3.0. See LICENSE.
//
//  AlborNotesEditor.swift
//  Albor
//
//  The note's text (owner, 23 Dec 2026): title, heading, quote, lists you can tick, bold and the rest, and a
//  size of its own. The storage carries two attributes of ours (what kind of line, which traits); every font,
//  colour and indent is worked out from those and the text, so pasted looks never stay.
//

import AppKit
import SwiftUI

private extension NSAttributedString.Key {
    static let noteKind = Self("albor.note.kind")
    static let noteTraits = Self("albor.note.traits")
}

/// What the Aa panel shows and presses.
@MainActor @Observable
final class AlborNoteEditor {
    static let zoomKey = "albor.notes.zoom"
    static let zooms: ClosedRange<Double> = 0.7...2.5

    fileprivate(set) var kind: AlborNoteKind?
    fileprivate(set) var traits: AlborNoteTraits = []
    fileprivate(set) var list: AlborNoteList?
    private(set) var zoom: Double
    @ObservationIgnored weak var view: AlborNoteTextView?

    init() {
        let saved = UserDefaults.standard.double(forKey: Self.zoomKey)
        zoom = saved == 0 ? 1 : min(max(saved, Self.zooms.lowerBound), Self.zooms.upperBound)
    }

    func setZoom(_ new: Double) {
        zoom = min(max(new, Self.zooms.lowerBound), Self.zooms.upperBound)
        UserDefaults.standard.set(zoom, forKey: Self.zoomKey)
        view?.zoom = zoom
    }
    /// The next tenth up or down.
    func step(_ by: Int) { setZoom(((zoom * 10).rounded() + Double(by)) / 10) }

    func set(_ kind: AlborNoteKind?) { view?.setKind(kind); focus() }
    func toggle(_ trait: AlborNoteTraits) { view?.toggle(trait); focus() }
    func toggle(_ list: AlborNoteList) { view?.toggle(list); focus() }
    func focus() { if let view { view.window?.makeFirstResponder(view) } }

    /// Ramble's words, at the end of the note, when the cursor isn't in it.
    func append(_ markdown: String) {
        guard let view else { return }
        view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
        view.insertMarkdown((view.string.isEmpty || view.string.hasSuffix("\n") ? "" : "\n") + markdown)
    }
}

struct AlborNoteTextEditor: NSViewRepresentable {
    let editor: AlborNoteEditor
    let text: String
    let runs: [AlborNoteRun]
    let placeholder: String
    let accent: NSColor
    /// From the column's sides to the words.
    let inset: CGFloat
    /// The note it shows, for words that come in from a lecture.
    var note: String?
    /// A click on a lecture's time.
    var played: ((Double) -> Bool)?
    /// False for a transcript: read and copied, not typed in.
    var editable = true
    let changed: (String, [AlborNoteRun]) -> Void
    @Environment(\.colorScheme) private var scheme

    func makeNSView(context: Context) -> NSScrollView {
        let view = AlborNoteTextView.make()
        view.textContainerInset = NSSize(width: inset, height: 4)
        view.zoom = editor.zoom
        view.editor = editor
        editor.view = view
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        // The last line can always be scrolled clear of the format bar.
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets.bottom = AlborNoteFormatBar.foot
        scroll.documentView = view
        apply(to: scroll)
        view.load(text, runs)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        apply(to: scroll)
        guard let view = scroll.documentView as? AlborNoteTextView else { return }
        // Changed from outside: another window, or an AI.
        if view.reported.text != text || view.reported.runs != runs { view.load(text, runs) }
    }

    private func apply(to scroll: NSScrollView) {
        scroll.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        guard let view = scroll.documentView as? AlborNoteTextView else { return }
        view.changed = changed
        view.isEditable = editable
        view.isContinuousSpellCheckingEnabled = editable
        view.setAccessibilityLabel(editable ? "Note" : "Transcript")
        view.note = note
        view.played = played
        view.accent = accent
        view.placeholder = placeholder
    }
}

final class AlborNoteTextView: NSTextView {
    weak var editor: AlborNoteEditor?
    var changed: ((String, [AlborNoteRun]) -> Void)?
    var placeholder = ""
    /// The words Ramble is hearing, drawn faintly where they will go. They are not in the note until they are final.
    var heard = "" { didSet { if heard != oldValue { placeHeard() } } }
    private var heardDrawing: (words: NSAttributedString, rect: NSRect)?
    var accent = NSColor.controlAccentColor { didSet { if accent != oldValue { needsDisplay = true } } }
    var zoom: Double = 1 { didSet { if zoom != oldValue { restyle(); needsDisplay = true } } }
    /// What the store was last told, or gave.
    private(set) var reported: (text: String, runs: [AlborNoteRun]) = ("", [])
    private let undos = UndoManager()
    fileprivate var played: ((Double) -> Bool)?
    fileprivate var note: String? { didSet { if note != oldValue { listen() } } }
    private var listening: (any NSObjectProtocol)?

    static func make() -> AlborNoteTextView {
        let storage = NSTextStorage(), layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        let view = AlborNoteTextView(frame: .zero, textContainer: container)
        view.drawsBackground = false
        view.isRichText = true
        view.importsGraphics = false
        view.usesFontPanel = false
        view.usesRuler = false
        view.allowsUndo = true
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = .width
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.isContinuousSpellCheckingEnabled = true
        view.setAccessibilityLabel("Note")
        return view
    }

    private func listen() {
        if let listening { NotificationCenter.default.removeObserver(listening) }
        listening = note.map { id in
            NotificationCenter.default.addObserver(forName: AlborNotesStore.extended, object: nil, queue: nil) { [weak self] said in
                guard said.object as? String == id, let words = said.userInfo?["words"] as? String else { return }
                let bold = said.userInfo?["bold"] as? NSRange
                MainActor.assumeIsolated { self?.extend(words, bold: bold) }
            }
        }
    }

    deinit { if let listening { NotificationCenter.default.removeObserver(listening) } }

    /// A lecture's next words. The cursor, what is selected and Undo stay as they are; the end stays in view if it was.
    private func extend(_ words: String, bold: NSRange?) {
        guard let storage = textStorage else { return }
        let atEnd = visibleRect.maxY >= bounds.maxY - 40, selection = selectedRange()
        let piece = NSMutableAttributedString(string: words, attributes: look(nil, [], list: nil))
        if let bold { piece.setAttributes(look(nil, .bold, list: nil), range: bold) }
        storage.append(piece)
        setSelectedRange(selection)
        reported = (string, readRuns())
        needsDisplay = true
        if atEnd, enclosingScrollView != nil { DispatchQueue.main.async { [weak self] in self.map { $0.scroll(NSPoint(x: 0, y: $0.bounds.maxY)) } } }
    }

    override var undoManager: UndoManager? { undos }
    @objc func undo(_ sender: Any?) { undos.undo() }
    @objc func redo(_ sender: Any?) { undos.redo() }

    // MARK: Text in and out

    private var words: NSString { string as NSString }

    func load(_ text: String, _ runs: [AlborNoteRun]) {
        let caret = selectedRange()
        let full = NSMutableAttributedString(string: text)
        for run in runs {
            let range = NSIntersectionRange(NSRange(location: max(0, run.at), length: max(0, run.count)), NSRange(location: 0, length: full.length))
            guard range.length > 0 else { continue }
            full.addAttributes(Self.marks(run.kind, run.traits), range: range)
        }
        textStorage?.setAttributedString(full)
        undos.removeAllActions()
        restyle()
        reported = (text, runs)
        setSelectedRange(NSRange(location: min(caret.location, full.length), length: 0))
        if full.length == 0 { typingAttributes = look(nil, [], list: nil) }
        needsDisplay = true
        updateState()
    }

    private func readRuns() -> [AlborNoteRun] {
        guard let storage = textStorage else { return [] }
        var runs: [AlborNoteRun] = []
        storage.enumerateAttributes(in: NSRange(location: 0, length: storage.length)) { attributes, range, _ in
            let kind = Self.kind(attributes), traits = Self.traits(attributes)
            guard kind != nil || !traits.isEmpty else { return }
            if let last = runs.last, last.at + last.count == range.location, last.kind == kind, last.traits == traits {
                runs[runs.count - 1].count += range.length
            } else {
                runs.append(AlborNoteRun(at: range.location, count: range.length, kind: kind, traits: traits))
            }
        }
        return runs
    }

    override func didChangeText() {
        super.didChangeText()
        guard !hasMarkedText() else { return }
        restyle()
        reported = (string, readRuns())
        changed?(reported.text, reported.runs)
        needsDisplay = true
        updateState()
    }

    // MARK: Looks

    private static func marks(_ kind: AlborNoteKind?, _ traits: AlborNoteTraits) -> [NSAttributedString.Key: Any] {
        var out: [NSAttributedString.Key: Any] = [:]
        if let kind { out[.noteKind] = kind.rawValue }
        if !traits.isEmpty { out[.noteTraits] = traits.rawValue }
        return out
    }
    private static func kind(_ a: [NSAttributedString.Key: Any]) -> AlborNoteKind? {
        (a[.noteKind] as? String).flatMap(AlborNoteKind.init)
    }
    private static func traits(_ a: [NSAttributedString.Key: Any]) -> AlborNoteTraits {
        AlborNoteTraits(rawValue: a[.noteTraits] as? Int ?? 0)
    }

    private var step: CGFloat { 22 * zoom }

    private func look(_ kind: AlborNoteKind?, _ traits: AlborNoteTraits, list: AlborNoteList.Start?) -> [NSAttributedString.Key: Any] {
        let size: CGFloat, weight: NSFont.Weight
        switch kind {
        case .title: (size, weight) = (20, .bold)
        case .heading: (size, weight) = (16, .semibold)
        default: (size, weight) = (14, traits.contains(.bold) ? .bold : .regular)
        }
        var font = NSFont.systemFont(ofSize: size * zoom, weight: weight)
        if traits.contains(.italic) {
            font = NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.italic)), size: 0) ?? font
        }
        let lines = NSMutableParagraphStyle()
        let height = (size * 1.4 * zoom).rounded()
        lines.minimumLineHeight = height
        lines.maximumLineHeight = height
        lines.paragraphSpacing = (kind == .title ? 6 : 4) * zoom
        if kind == .heading { lines.paragraphSpacingBefore = 8 * zoom }
        if kind == .quote { lines.firstLineHeadIndent = 12 * zoom; lines.headIndent = 12 * zoom }
        lines.defaultTabInterval = step
        lines.tabStops = (1...12).map { NSTextTab(textAlignment: .left, location: step * CGFloat($0)) }
        if let list { lines.headIndent = step * CGFloat(list.level + 1) }
        let done = list?.list == .check(true)
        var out = Self.marks(kind, traits)
        out[.font] = font
        out[.paragraphStyle] = lines
        out[.foregroundColor] = kind == .quote || done ? NSColor.secondaryLabelColor : NSColor.labelColor
        if traits.contains(.underline) { out[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if traits.contains(.strike) { out[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return out
    }

    private func eachLine(in range: NSRange? = nil, _ body: (NSRange, String) -> Void) {
        let words = self.words
        let whole = words.paragraphRange(for: range ?? NSRange(location: 0, length: words.length))
        var at = whole.location
        while at < NSMaxRange(whole) {
            let line = words.paragraphRange(for: NSRange(location: at, length: 0))
            body(line, words.substring(with: line))
            at = NSMaxRange(line)
        }
    }

    /// Every line looks as its kind, its mark and its traits say. Only what differs is touched.
    private func restyle() {
        guard let storage = textStorage else { return }
        var ticks: [NSRange] = []
        storage.beginEditing()
        eachLine { range, line in
            let start = AlborNoteList.start(of: line)
            // A line is one kind throughout: its first character's. A list item is always body text.
            let kind = start == nil ? Self.kind(storage.attributes(at: range.location, effectiveRange: nil)) : nil
            storage.enumerateAttributes(in: range) { now, part, _ in
                let want = look(kind, Self.traits(now), list: start)
                if !(now as NSDictionary).isEqual(want) { storage.setAttributes(want, range: part) }
            }
            if case .check? = start?.list, let start { ticks.append(NSRange(location: range.location + start.level, length: 1)) }
        }
        storage.endEditing()
        // The box is drawn over its character, which stays in the text (and in a copy of it).
        for tick in ticks { layoutManager?.addTemporaryAttribute(.foregroundColor, value: NSColor.clear, forCharacterRange: tick) }
        typingAttributes = look(Self.kind(typingAttributes), Self.traits(typingAttributes), list: start(at: selectedRange().location))
    }

    private func line(at location: Int) -> NSRange { words.paragraphRange(for: NSRange(location: min(location, words.length), length: 0)) }
    private func start(at location: Int) -> AlborNoteList.Start? { AlborNoteList.start(of: words.substring(with: line(at: location))) }

    private func updateState() {
        guard let editor, let storage = textStorage else { return }
        let range = selectedRange()
        var traits = Self.traits(typingAttributes)
        if range.length > 0 {
            traits = [.bold, .italic, .underline, .strike]
            storage.enumerateAttributes(in: range) { a, _, _ in traits.formIntersection(Self.traits(a)) }
        }
        let line = line(at: range.location)
        let kind = line.length > 0 ? Self.kind(storage.attributes(at: line.location, effectiveRange: nil)) : Self.kind(typingAttributes)
        let list = start(at: range.location)?.list
        if editor.kind != kind { editor.kind = kind }
        if editor.traits != traits { editor.traits = traits }
        if editor.list != list { editor.list = list }
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        guard !stillSelecting else { return }
        // The empty last line has no letters to say its kind, and would take the title's or heading's above it.
        let caret = selectedRange()
        if caret.length == 0, words.length > 0, line(at: caret.location).length == 0, [.title, .heading].contains(Self.kind(typingAttributes)) {
            typingAttributes = look(nil, Self.traits(typingAttributes), list: nil)
        }
        updateState()
    }

    // MARK: Changing looks

    func toggle(_ trait: AlborNoteTraits) {
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage else {
            typingAttributes = look(Self.kind(typingAttributes), Self.traits(typingAttributes).symmetricDifference(trait), list: start(at: range.location))
            updateState()
            return
        }
        var all = true
        storage.enumerateAttributes(in: range) { a, _, _ in if !Self.traits(a).contains(trait) { all = false } }
        guard shouldChangeText(in: range, replacementString: nil) else { return }
        storage.enumerateAttributes(in: range) { a, part, _ in
            let new = all ? Self.traits(a).subtracting(trait) : Self.traits(a).union(trait)
            storage.addAttribute(.noteTraits, value: new.rawValue, range: part)
        }
        didChangeText()
    }

    func setKind(_ kind: AlborNoteKind?) {
        guard let storage = textStorage else { return }
        undos.beginUndoGrouping()
        defer { undos.endUndoGrouping() }
        if kind != nil { replaceStarts { _ in nil } }
        let range = words.paragraphRange(for: selectedRange())
        typingAttributes = look(kind, Self.traits(typingAttributes), list: nil)
        guard range.length > 0, shouldChangeText(in: range, replacementString: nil) else { updateState(); return }
        if let kind { storage.addAttribute(.noteKind, value: kind.rawValue, range: range) } else { storage.removeAttribute(.noteKind, range: range) }
        didChangeText()
    }

    func toggle(_ list: AlborNoteList) {
        var all = true, any = false
        eachLine(in: selectedRange()) { _, line in any = true; if !list.isLike(AlborNoteList.start(of: line)?.list) { all = false } }
        let off = all && any
        undos.beginUndoGrouping()
        defer { undos.endUndoGrouping() }
        if !off { setKind(nil) }
        replaceStarts { off ? nil : (AlborNoteList.start(of: $0)?.level ?? 0, list) }
        renumber()
    }

    /// Gives each selected line another list mark, or none.
    private func replaceStarts(_ new: (String) -> (Int, AlborNoteList)?) {
        var edits: [(NSRange, String)] = []
        let selection = selectedRange()
        eachLine(in: selection) { range, line in
            let old = NSRange(location: range.location, length: AlborNoteList.start(of: line)?.length ?? 0)
            edits.append((old, new(line).map { String(repeating: "\t", count: $0.0) + $0.1.mark + "\t" } ?? ""))
        }
        if edits.isEmpty, let made = new("") {   // the empty last line
            edits = [(NSRange(location: selection.location, length: 0), String(repeating: "\t", count: made.0) + made.1.mark + "\t")]
        }
        var start = selection.location, end = NSMaxRange(selection)
        for (range, mark) in edits {
            let more = (mark as NSString).length - range.length
            if range.location <= selection.location { start = max(range.location, start + more) }
            end += more
        }
        for (range, mark) in edits.reversed() where words.substring(with: range) != mark { replace(range, mark) }
        setSelectedRange(NSRange(location: min(start, words.length), length: max(0, min(end, words.length) - min(start, words.length))))
    }

    /// Plain text in place of `range`, as one step Undo takes back.
    private func replace(_ range: NSRange, _ new: String, kind: AlborNoteKind? = nil) {
        guard shouldChangeText(in: range, replacementString: new) else { return }
        textStorage?.replaceCharacters(in: range, with: NSAttributedString(string: new, attributes: Self.marks(kind, [])))
        didChangeText()
    }

    /// Numbers run on from the first of their list.
    private func renumber() {
        var last: [Int: Int] = [:], edits: [(NSRange, String)] = []
        eachLine { range, line in
            guard let start = AlborNoteList.start(of: line) else { last = [:]; return }
            last = last.filter { $0.key <= start.level }
            guard case .number(let n) = start.list else { last[start.level] = nil; return }
            let want = last[start.level].map { $0 + 1 } ?? n
            last[start.level] = want
            if want != n { edits.append((NSRange(location: range.location + start.level, length: "\(n)".count), "\(want)")) }
        }
        guard !edits.isEmpty else { return }
        var caret = selectedRange()
        for (range, number) in edits.reversed() {
            replace(range, number)
            if range.location < caret.location { caret.location += number.count - range.length }
        }
        setSelectedRange(caret)
    }

    // MARK: Typing

    private static let shorthand: [String: AlborNoteList] = ["-": .bullet, "*": .bullet, "[]": .check(false), "[ ]": .check(false), "- [ ]": .check(false)]

    override func insertText(_ string: Any, replacementRange: NSRange) {
        let typed = string as? String ?? (string as? NSAttributedString)?.string ?? ""
        // Ramble and dictation type whole passages, lists included.
        if typed.contains("\n") || (typed.count > 2 && typed.hasPrefix("- ")) { insertMarkdown(typed); return }
        super.insertText(string, replacementRange: replacementRange)
        guard typed == " ", !hasMarkedText() else { return }
        // "- ", "1. ", "[] ", "# ", "## " and "> " at the start of a line.
        let caret = selectedRange().location, line = line(at: caret)
        guard caret > line.location, Self.kind(typingAttributes) == nil, start(at: caret) == nil else { return }
        let head = NSRange(location: line.location, length: caret - line.location)
        let said = words.substring(with: head).dropLast()
        if let list = Self.shorthand[String(said)] ?? (said.hasSuffix(".") ? Int(said.dropLast()).map(AlborNoteList.number) : nil) {
            breakUndoCoalescing()
            replace(head, list.mark + "\t")
            renumber()
        } else if let kind: AlborNoteKind = ["#": .title, "##": .heading, ">": .quote][String(said)] {
            breakUndoCoalescing()
            replace(head, "")
            setKind(kind)
        }
    }

    func insertMarkdown(_ markdown: String) {
        let (text, runs) = AlborNoteMarkdown.read(markdown)
        let piece = NSMutableAttributedString(string: text)
        for run in runs { piece.addAttributes(Self.marks(run.kind, run.traits), range: NSRange(location: run.at, length: run.count)) }
        insert(piece)
    }

    private func insert(_ piece: NSAttributedString) {
        let range = selectedRange()
        guard shouldChangeText(in: range, replacementString: piece.string) else { return }
        textStorage?.replaceCharacters(in: range, with: piece)
        setSelectedRange(NSRange(location: range.location + piece.length, length: 0))
        didChangeText()
        scrollRangeToVisible(selectedRange())
    }

    override func insertNewline(_ sender: Any?) {
        let caret = selectedRange(), line = line(at: caret.location)
        guard caret.length == 0 else { super.insertNewline(sender); return }
        if let start = start(at: caret.location), caret.location >= line.location + start.length {
            let empty = AlborNoteList.plain(words.substring(with: line)).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if empty {   // Return on an empty item: out one level, or out of the list
                if start.level > 0 { insertBacktab(sender) } else { replaceStarts { _ in nil } }
                return
            }
            let next: AlborNoteList = switch start.list {
            case .number(let n): .number(n + 1)
            case .check: .check(false)
            case .bullet: .bullet
            }
            super.insertNewline(sender)
            let at = selectedRange()
            replace(at, String(repeating: "\t", count: start.level) + next.mark + "\t")
            renumber()
            return
        }
        let kind = Self.kind(typingAttributes)
        let atEnd = words.substring(with: NSRange(location: caret.location, length: NSMaxRange(line) - caret.location)).trimmingCharacters(in: .newlines).isEmpty
        let emptyLine = atEnd && caret.location == line.location
        if kind == .quote, emptyLine { setKind(nil); return }
        super.insertNewline(sender)
        // After a title or heading comes body text.
        if atEnd, kind == .title || kind == .heading { setKind(nil) }
    }

    override func deleteBackward(_ sender: Any?) {
        let caret = selectedRange(), line = line(at: caret.location)
        if caret.length == 0 {
            if let start = start(at: caret.location), caret.location == line.location + start.length {
                replaceStarts { _ in nil }
                renumber()
                return
            }
            if caret.location == line.location, Self.kind(typingAttributes) != nil, editor?.kind != nil { setKind(nil); return }
        }
        super.deleteBackward(sender)
    }

    override func insertTab(_ sender: Any?) {
        guard start(at: selectedRange().location) != nil else { super.insertTab(sender); return }
        shift(1)
    }

    override func insertBacktab(_ sender: Any?) {
        guard start(at: selectedRange().location) != nil else { super.insertBacktab(sender); return }
        shift(-1)
    }

    private func shift(_ by: Int) {
        replaceStarts { line in
            AlborNoteList.start(of: line).map { start in
                let level = min(max(start.level + by, 0), 6)
                // One level in, numbers begin again.
                if case .number = start.list, level > start.level { return (level, .number(1)) }
                return (level, start.list)
            }
        }
        renumber()
    }

    /// The keys that are the note's while the cursor is in it, before the browser's own (page zoom among them).
    func takesKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        guard let key = event.charactersIgnoringModifiers?.lowercased() else { return false }
        if flags == .command || flags == [.command, .shift] {
            switch key {
            case "=", "+": editor?.step(1); return true
            case "-" where flags == .command: editor?.step(-1); return true
            case "0" where flags == .command: editor?.setZoom(1); return true
            case "x" where flags.contains(.shift): toggle(.strike); return true
            default: break
            }
        }
        guard flags == .command else { return false }
        switch key {
        case "b": toggle(.bold)
        case "i": toggle(.italic)
        case "u": toggle(.underline)
        default: return false
        }
        return true
    }

    override func magnify(with event: NSEvent) { editor?.setZoom(zoom * (1 + event.magnification)) }

    // MARK: Copy and paste

    /// Bold, italic, underline, strikethrough and lists come along; fonts, sizes and colours don't.
    override func paste(_ sender: Any?) {
        guard let data = NSPasteboard.general.data(forType: .rtf), let rich = NSAttributedString(rtf: data, documentAttributes: nil) else {
            pasteAsPlainText(sender); return
        }
        let piece = NSMutableAttributedString(string: rich.string)
        rich.enumerateAttributes(in: NSRange(location: 0, length: rich.length)) { a, range, _ in
            var traits: AlborNoteTraits = []
            let font = (a[.font] as? NSFont)?.fontDescriptor.symbolicTraits ?? []
            if font.contains(.bold) { traits.insert(.bold) }
            if font.contains(.italic) { traits.insert(.italic) }
            if (a[.underlineStyle] as? Int ?? 0) != 0, a[.link] == nil { traits.insert(.underline) }
            if (a[.strikethroughStyle] as? Int ?? 0) != 0 { traits.insert(.strike) }
            piece.addAttributes(Self.marks(nil, traits), range: range)
        }
        // Rich text puts a tab before every list mark, the first level's too.
        let text = piece.string as NSString
        var at = text.length
        while at > 0 {
            let line = text.paragraphRange(for: NSRange(location: at - 1, length: 0))
            if let start = AlborNoteList.start(of: text.substring(with: line)), start.level > 0 {
                piece.deleteCharacters(in: NSRange(location: line.location, length: 1))
            }
            at = line.location
        }
        piece.mutableString.replaceOccurrences(of: "\u{fffc}", with: "", range: NSRange(location: 0, length: piece.length))
        insert(piece)
    }

    override func pasteAsPlainText(_ sender: Any?) {
        guard let text = NSPasteboard.general.string(forType: .string) else { return }
        insert(NSAttributedString(string: text, attributes: Self.marks(nil, Self.traits(typingAttributes))))
    }

    /// A copy leaves the panel's own ink behind: white words would vanish on a white page.
    override func writeSelection(to pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == .rtf, let part = textStorage?.attributedSubstring(from: selectedRange()) else { return super.writeSelection(to: pboard, type: type) }
        let copy = NSMutableAttributedString(attributedString: part)
        let whole = NSRange(location: 0, length: copy.length)
        copy.removeAttribute(.foregroundColor, range: whole)
        guard let data = copy.rtf(from: whole) else { return false }
        return pboard.setData(data, forType: .rtf)
    }

    // MARK: Words being heard

    /// After the cursor when it is at the end; from the middle of a note, on lines of their own under the cursor's, with the
    /// rest of the note moved down for as long as it lasts.
    private func placeHeard() {
        guard let layout = layoutManager, let container = textContainer else { return }
        container.exclusionPaths = []
        heardDrawing = nil
        defer { needsDisplay = true }
        guard !heard.isEmpty else { minSize = .zero; sizeToFit(); return }
        layout.ensureLayout(for: container)
        let length = words.length, focused = window?.firstResponder === self
        let at = focused ? NSMaxRange(selectedRange()) : length
        var look = typingAttributes
        look[.foregroundColor] = NSColor.labelColor.withAlphaComponent(0.5)
        let style = ((look[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
        var top: CGFloat = 0
        if at < length {
            top = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: at), effectiveRange: nil).maxY
        } else if length > 0, string.hasSuffix("\n") {
            top = layout.extraLineFragmentRect.minY
        } else if length > 0 {
            let last = layout.glyphIndexForCharacter(at: length - 1), row = layout.lineFragmentRect(forGlyphAt: last, effectiveRange: nil)
            if focused {
                top = row.minY
                let space = string.last == " " ? 0 : (" " as NSString).size(withAttributes: look).width
                style.firstLineHeadIndent = layout.boundingRect(forGlyphRange: NSRange(location: last, length: 1), in: container).maxX + space
            } else { top = row.maxY + style.paragraphSpacing } // `append` begins a line.
        }
        look[.paragraphStyle] = style
        let words = NSAttributedString(string: heard, attributes: look)
        let height = ceil(words.boundingRect(with: NSSize(width: container.size.width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading]).height)
        let rect = NSRect(x: 0, y: top, width: container.size.width, height: height)
        heardDrawing = (words, rect)
        if at < length { container.exclusionPaths = [NSBezierPath(rect: NSRect(x: 0, y: top + 0.5, width: rect.width, height: height + style.paragraphSpacing - 0.5))] }
        minSize.height = rect.maxY + 2 * textContainerInset.height
        sizeToFit()
        scrollToVisible(rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y))
    }

    // MARK: Boxes, quotes, placeholder

    private func box(for line: NSRange, _ start: AlborNoteList.Start) -> NSRect? {
        guard case .check = start.list, let layout = layoutManager else { return nil }
        let glyph = layout.glyphIndexForCharacter(at: line.location + start.level)
        let row = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let side = 15 * zoom
        // The words sit low in their line: the box stands on the middle of their small letters.
        let height = 14 * 1.4 * zoom
        return NSRect(x: textContainerOrigin.x + row.minX + step * CGFloat(start.level),
                      y: textContainerOrigin.y + row.minY + (height - side) / 2 + zoom, width: side, height: side)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if let (words, rect) = heardDrawing {
            words.draw(with: rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y), options: [.usesLineFragmentOrigin, .usesFontLeading])
        }
        guard let layout = layoutManager, let container = textContainer, let storage = textStorage else { return }
        if storage.length == 0 {
            guard heardDrawing == nil else { return }
            var look = typingAttributes
            look[.foregroundColor] = NSColor.tertiaryLabelColor
            (placeholder as NSString).draw(in: NSRect(x: textContainerOrigin.x, y: textContainerOrigin.y, width: container.size.width, height: 200), withAttributes: look)
            return
        }
        let seen = layout.characterRange(forGlyphRange: layout.glyphRange(forBoundingRect: dirtyRect.offsetBy(dx: -textContainerOrigin.x, dy: -textContainerOrigin.y), in: container), actualGlyphRange: nil)
        eachLine(in: seen) { range, line in
            if let start = AlborNoteList.start(of: line), let box = box(for: range, start) {
                drawBox(box, done: start.list == .check(true))
            } else if Self.kind(storage.attributes(at: range.location, effectiveRange: nil)) == .quote {
                let rows = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil), in: container)
                NSColor.tertiaryLabelColor.setFill()
                NSBezierPath(roundedRect: NSRect(x: textContainerOrigin.x, y: textContainerOrigin.y + rows.minY, width: 2 * zoom, height: rows.height), xRadius: zoom, yRadius: zoom).fill()
            }
        }
    }

    private func drawBox(_ rect: NSRect, done: Bool) {
        let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 0.75 * zoom, dy: 0.75 * zoom))
        ring.lineWidth = 1.5 * zoom
        guard done else { NSColor.tertiaryLabelColor.setStroke(); ring.stroke(); return }
        accent.setFill()
        NSBezierPath(ovalIn: rect).fill()
        let tick = NSBezierPath()
        tick.move(to: NSPoint(x: rect.minX + rect.width * 0.28, y: rect.minY + rect.height * 0.52))
        tick.line(to: NSPoint(x: rect.minX + rect.width * 0.44, y: rect.minY + rect.height * 0.68))
        tick.line(to: NSPoint(x: rect.minX + rect.width * 0.72, y: rect.minY + rect.height * 0.35))
        tick.lineWidth = 1.6 * zoom
        tick.lineCapStyle = .round
        tick.lineJoinStyle = .round
        let c = accent.usingColorSpace(.sRGB)
        let light = c.map { 0.299 * $0.redComponent + 0.587 * $0.greenComponent + 0.114 * $0.blueComponent > 0.62 } ?? false
        (light ? NSColor.black : NSColor.white).setStroke()
        tick.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        if let layout = layoutManager, let container = textContainer, words.length > 0 {
            let point = convert(event.locationInWindow, from: nil)
            let at = layout.characterIndex(for: NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y), in: container, fractionOfDistanceBetweenInsertionPoints: nil)
            let line = line(at: at)
            if let start = AlborNoteList.start(of: words.substring(with: line)), case .check(let done) = start.list,
               let box = box(for: line, start), box.insetBy(dx: -4, dy: -4).contains(point) {
                let caret = selectedRange()
                replace(NSRange(location: line.location + start.level, length: 1), AlborNoteList.check(!done).mark)
                setSelectedRange(caret)
                return
            }
            // A lecture's time, bold at the start of its line: heard again from there.
            if event.clickCount == 1, at - line.location < 9, let storage = textStorage, at < storage.length,
               Self.traits(storage.attributes(at: at, effectiveRange: nil)).contains(.bold), point.x < 90 * zoom,
               let seconds = AlborLectureParagraphs.seconds(at: words.substring(with: line)), played?(seconds) == true { return }
        }
        super.mouseDown(with: event)
    }
}
