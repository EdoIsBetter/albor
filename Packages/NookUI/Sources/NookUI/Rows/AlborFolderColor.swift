// Licensed under GPL-3.0. See LICENSE.
//
//  AlborFolderColor.swift
//  Albor
//
//  Colour-coded folders: a colour per folder, kept beside Nook's tab store (keyed by the
//  folder's id in UserDefaults) so the upstream model and its persistence stay untouched.
//  Palette: muted, warm-leaning hues that sit beside the brand's gold without competing with
//  it. Gold itself is left out: it is the one accent per region.
//

import AppKit
import SwiftUI

public enum AlborFolderColor: String, CaseIterable, Codable, Sendable {
    case red, orange, green, teal, blue, purple, pink, graphite

    public var name: String {
        switch self {
        case .red: "Red"
        case .orange: "Orange"
        case .green: "Green"
        case .teal: "Teal"
        case .blue: "Blue"
        case .purple: "Purple"
        case .pink: "Pink"
        case .graphite: "Graphite"
        }
    }

    public var nsColor: NSColor {
        switch self {
        case .red: NSColor(srgbRed: 0xE2 / 255, green: 0x5F / 255, blue: 0x55 / 255, alpha: 1)
        case .orange: NSColor(srgbRed: 0xE8 / 255, green: 0x8C / 255, blue: 0x45 / 255, alpha: 1)
        case .green: NSColor(srgbRed: 0x5F / 255, green: 0xAE / 255, blue: 0x6E / 255, alpha: 1)
        case .teal: NSColor(srgbRed: 0x47 / 255, green: 0xA6 / 255, blue: 0xA4 / 255, alpha: 1)
        case .blue: NSColor(srgbRed: 0x55 / 255, green: 0x89 / 255, blue: 0xEA / 255, alpha: 1)
        case .purple: NSColor(srgbRed: 0x98 / 255, green: 0x78 / 255, blue: 0xDE / 255, alpha: 1)
        case .pink: NSColor(srgbRed: 0xDE / 255, green: 0x74 / 255, blue: 0xA6 / 255, alpha: 1)
        case .graphite: NSColor(srgbRed: 0x8A / 255, green: 0x8A / 255, blue: 0x8A / 255, alpha: 1)  // neutral (owner, 13 Dec 2026; was warm #8C8882)
        }
    }

    public var color: Color { Color(nsColor: nsColor) }

    /// A 12 pt dot for menus: not a template, so the menu keeps its colour.
    public var swatch: NSImage {
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            nsColor.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
            NSColor.black.withAlphaComponent(0.15).setStroke()
            let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 0.75, dy: 0.75))
            ring.lineWidth = 0.5
            ring.stroke()
            return true
        }
        image.isTemplate = false
        return image
    }
}

@MainActor @Observable
public final class AlborFolderColors {
    public static let shared = AlborFolderColors()
    private static let key = "albor.folderColors"

    private var colors: [UUID: AlborFolderColor]

    private init() {
        let raw = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: String] ?? [:]
        colors = Dictionary(uniqueKeysWithValues: raw.compactMap { key, value in
            guard let id = UUID(uuidString: key), let color = AlborFolderColor(rawValue: value) else { return nil }
            return (id, color)
        })
    }

    public func color(for folder: UUID) -> AlborFolderColor? { colors[folder] }

    public func set(_ color: AlborFolderColor?, for folder: UUID) {
        colors[folder] = color
        let raw = Dictionary(uniqueKeysWithValues: colors.map { ($0.key.uuidString, $0.value.rawValue) })
        UserDefaults.standard.set(raw, forKey: Self.key)
    }
}

/// The folder menu's Colour submenu.
struct AlborFolderColorMenu: View {
    let folder: UUID
    private var store: AlborFolderColors { .shared }

    var body: some View {
        Menu {
            // An inline picker: the menu draws the checkmark on the current one.
            Picker("Colour", selection: Binding(get: { store.color(for: folder) }, set: { store.set($0, for: folder) })) {
                Text("Space Colour").tag(AlborFolderColor?.none)
                Divider()
                ForEach(AlborFolderColor.allCases, id: \.self) { color in
                    Label { Text(color.name) } icon: { Image(nsImage: color.swatch) }
                        .tag(AlborFolderColor?.some(color))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Label("Colour", systemImage: "paintpalette")
        }
    }
}

extension AlborFolderColor {
    /// The folder colour closest to one from another browser: by hue, or graphite for a grey.
    public static func nearest(hex: String) -> AlborFolderColor? {
        guard hex.count == 7, let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        let picked = NSColor(srgbRed: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: 1)
        if picked.saturationComponent < 0.15 { return .graphite }
        func distance(_ color: AlborFolderColor) -> CGFloat {
            let gap = abs(color.nsColor.hueComponent - picked.hueComponent)
            return min(gap, 1 - gap)
        }
        return allCases.filter { $0 != .graphite }.min { distance($0) < distance($1) }
    }
}
