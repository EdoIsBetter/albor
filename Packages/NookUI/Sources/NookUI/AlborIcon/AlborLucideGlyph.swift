// Licensed under GPL-3.0. See LICENSE.
//
//  AlborLucideGlyph.swift
//  NookUI
//
//  A still Lucide icon from its path data, drawn with AlborIcon's own parser and stroke (24 grid,
//  2 pt line, round caps), for the few glyphs that don't need an animation (widget headers).
//

import SwiftUI

public struct AlborLucideGlyph: View {
    let paths: [String]
    let size: CGFloat
    @Environment(\.alborIconStroke) private var gridStroke
    @Environment(\.alborIconLine) private var line
    private var stroke: CGFloat { line.map { $0 * 24 / size } ?? gridStroke }

    public init(_ paths: [String], size: CGFloat = 14) {
        self.paths = paths
        self.size = size
    }

    public var body: some View {
        // Drawn solid, then coloured once as a template: no darker spots where lines cross (owner, 12 Dec 2026), and no
        // square behind it in a popover (see AlborIcon.draw).
        Image(size: CGSize(width: size, height: size)) { gc in
            let k = size / 24
            gc.scaleBy(x: k, y: k)
            let style = StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round)
            for d in paths {
                gc.stroke(AlborSVGPath.path(for: AlborIconPart(d), morph: 0, ends: nil), with: .color(.black), style: style)
            }
        }
        .renderingMode(.template)
        .frame(width: size, height: size)
    }
}

/// Lucide 0.4x path data for the widgets' header glyphs.
public enum AlborLucide {
    public static let calendar = ["M8 2v4", "M16 2v4", "M5 4h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2z", "M3 10h18"]
    public static let book = ["M12 7v14", "M3 18a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h5a4 4 0 0 1 4 4 4 4 0 0 1 4-4h5a1 1 0 0 1 1 1v13a1 1 0 0 1-1 1h-6a3 3 0 0 0-3 3 3 3 0 0 0-3-3z"]
    public static let timer = ["M10 2h4", "M12 14l3-3", "M4 14a8 8 0 1 0 16 0a8 8 0 1 0-16 0"]
    public static let flag = ["M4 22V4a1 1 0 0 1 .4-.8A6 6 0 0 1 8 2c3 0 5 2 7.33 2q2 0 3.67-.8a1 1 0 0 1 1.4.9v10.53a1 1 0 0 1-.4.8A6 6 0 0 1 16 16c-3 0-5-2-8-2a8 8 0 0 0-4 1"]
    public static let clock = ["M2 12a10 10 0 1 0 20 0a10 10 0 1 0-20 0", "M12 6v6l4 2"]
    public static let chevronRight = ["M9 6l6 6-6 6"]
    public static let sunrise = ["M12 2v8", "M4.93 10.93l1.41 1.41", "M2 18h2", "M20 18h2", "M19.07 10.93l-1.41 1.41", "M22 22H2", "M8 6l4-4 4 4", "M16 18a4 4 0 0 0-8 0"]
    public static let sunset = ["M12 10V2", "M4.93 10.93l1.41 1.41", "M2 18h2", "M20 18h2", "M19.07 10.93l-1.41 1.41", "M22 22H2", "M16 6l-4 4-4-4", "M16 18a4 4 0 0 0-8 0"]
    public static let video = ["M16 13l5.223 3.482a.5.5 0 0 0 .777-.416V7.87a.5.5 0 0 0-.752-.432L16 10.5", "M4 6h10a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2z"]
    public static let umbrella = ["M22 12a10.06 10.06 1 0 0-20 0Z", "M12 12v8a2 2 0 0 0 4 0", "M12 2v1"]
}
