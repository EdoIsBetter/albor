// Licensed under the Apache License, Version 2.0 (the Yab notice in this package applies).
//
//  AlborChatType.swift
//  Albor host hook: Settings > AI's accessibility switches inside the panel (keys, ranges and defaults are
//  Albor's: App/Albor/AlborAIAccess.swift; the two modules cannot import each other, so the names are
//  repeated here). Text size and Bold make the chat's fonts; Larger buttons is handed to the button style
//  (YabDesign PanelSizing). With AlborHost.isOn false, and at the defaults, everything is as Yab drew it.

import AppKit
import SwiftUI

enum AlborChatType {
    static let scaleKey = "albor.ai.textScale"
    static let boldKey = "albor.ai.boldText"
    static let largeKey = "albor.ai.largeButtons"
    static let escKey = "albor.ai.escCloses"
    static let focusKey = "albor.ai.focusOnOpen"

    /// The text size in force: 0.85...2, 1 when missing, and always 1 outside Albor.
    static func scale(_ stored: Double) -> CGFloat {
        guard AlborHost.isOn, stored != 0 else { return 1 }
        return CGFloat(min(max(stored, 0.85), 2.0))
    }
    static var scale: CGFloat { scale(UserDefaults.standard.double(forKey: scaleKey)) }
    static var bold: Bool { AlborHost.isOn && UserDefaults.standard.bool(forKey: boldKey) }
    static var large: Bool { AlborHost.isOn && UserDefaults.standard.bool(forKey: largeKey) }
    static var escCloses: Bool { startsOn(escKey) }
    static var focusOnOpen: Bool { startsOn(focusKey) }
    private static func startsOn(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) == nil || UserDefaults.standard.bool(forKey: key)
    }

    /// `weight`, one step heavier with Bold on (AlborAIAccess.heavier's steps).
    static func weight(_ weight: Font.Weight, bold: Bool = AlborChatType.bold) -> Font.Weight {
        guard bold else { return weight }
        switch weight {
        case .ultraLight, .thin, .light: return .regular
        case .regular: return .semibold
        case .medium, .semibold: return .bold
        default: return .heavy
        }
    }

    static func font(_ size: CGFloat, _ weight: Font.Weight, design: Font.Design, scale: CGFloat, bold: Bool) -> Font {
        let heavy = Self.weight(weight, bold: bold)
        if heavy == .regular, design == .default { return .system(size: size * scale) }
        return .system(size: size * scale, weight: heavy, design: design)
    }

    /// The same font for measuring words (ChatComposer.long).
    static func nsFont(_ size: CGFloat) -> NSFont {
        bold ? .systemFont(ofSize: size * scale, weight: .semibold) : .systemFont(ofSize: size * scale)
    }

    /// A fixed height holding words: it grows with bigger text, and never shrinks.
    static func grown(_ height: CGFloat) -> CGFloat { height * max(1, scale) }
}

/// Held by a view that works out fonts or heights in its own body, so a change of the settings redraws it.
/// Always equal to another, so an Equatable view may hold one.
struct AlborTypeWatch: DynamicProperty, Equatable {
    @AppStorage(AlborChatType.scaleKey) private var stored = 1.0
    @AppStorage(AlborChatType.boldKey) private var heavy = false

    var scale: CGFloat { AlborChatType.scale(stored) }
    var bold: Bool { AlborHost.isOn && heavy }

    static func == (lhs: AlborTypeWatch, rhs: AlborTypeWatch) -> Bool { true }
}

private struct ChatFont: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight
    let design: Font.Design
    let most: CGFloat
    private var type = AlborTypeWatch()

    init(size: CGFloat, weight: Font.Weight, design: Font.Design, most: CGFloat) {
        self.most = most
        self.size = size
        self.weight = weight
        self.design = design
    }

    func body(content: Content) -> some View {
        content.font(AlborChatType.font(size, weight, design: design, scale: min(type.scale, most), bold: type.bold))
    }
}

private struct ChatLineSpacing: ViewModifier {
    let spacing: CGFloat
    private var type = AlborTypeWatch()

    init(spacing: CGFloat) { self.spacing = spacing }

    func body(content: Content) -> some View { content.lineSpacing(spacing * type.scale) }
}

private struct ChatHeight: ViewModifier {
    let height: CGFloat
    let alignment: Alignment
    private var type = AlborTypeWatch()

    init(height: CGFloat, alignment: Alignment) {
        self.height = height
        self.alignment = alignment
    }

    func body(content: Content) -> some View { content.frame(height: height * max(1, type.scale), alignment: alignment) }
}

/// Larger buttons, text size and Bold for the panel's own buttons (YabButtonStyle, Symbol). Set at each of
/// the panel's hosting roots only, so nothing outside the panel changes.
private struct PanelSizingRoot: ViewModifier {
    @AppStorage(AlborChatType.largeKey) private var large = false
    private var type = AlborTypeWatch()

    func body(content: Content) -> some View {
        content.environment(\.panelSizing, AlborHost.isOn ? PanelSizing(large: large, textScale: type.scale, bold: type.bold) : nil)
    }
}

extension View {
    /// The chat's text: `size` scaled by the text-size setting, heavier with Bold on.
    /// `most` stops it growing sooner, for words in a bar of one height.
    func chatFont(_ size: CGFloat, _ weight: Font.Weight = .regular, design: Font.Design = .default, most: CGFloat = 2) -> some View {
        modifier(ChatFont(size: size, weight: weight, design: design, most: most))
    }
    func chatLineSpacing(_ spacing: CGFloat) -> some View { modifier(ChatLineSpacing(spacing: spacing)) }
    /// A fixed height holding words, grown with bigger text.
    func chatHeight(_ height: CGFloat, alignment: Alignment = .center) -> some View {
        modifier(ChatHeight(height: height, alignment: alignment))
    }
    func alborPanelSizing() -> some View { modifier(PanelSizingRoot()) }
}
