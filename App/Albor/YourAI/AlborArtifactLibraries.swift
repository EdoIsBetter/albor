// Licensed under GPL-3.0. See LICENSE.
//
//  AlborArtifactLibraries.swift
//  Albor
//
//  The open-source libraries an artifact may ask for. An artifact runs with no network, so Albor
//  ships them (the ArtifactLibraries folder, licences beside them) and writes the ones asked for
//  into the document when it is served or saved, never into the stored html.
//

import Foundation

/// In the order they go into a document. The raw value is the name `show_page` takes.
enum AlborArtifactLibrary: String, CaseIterable {
    case chart, mermaid, katex, preact

    private var scripts: [String] {
        switch self {
        case .chart: ["chart.umd.min.js"]
        case .mermaid: ["mermaid.min.js"]
        case .katex: ["katex.min.js", "katex-auto-render.min.js"]
        case .preact: ["htm-preact-standalone.umd.js"]
        }
    }

    private var styles: [String] { self == .katex ? ["katex-inline.min.css"] : [] }

    private static func source(_ file: String) -> String? {
        Bundle.main.url(forResource: file, withExtension: nil).flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    /// `page` (the stored file: the policy's line, then the model's html) with the libraries between
    /// the two. Nil when one is missing from the app.
    static func inline(_ names: [String], into page: Data) -> Data? {
        let wanted = allCases.filter { names.contains($0.rawValue) }
        guard !wanted.isEmpty else { return page }
        guard let line = page.firstIndex(of: UInt8(ascii: "\n")) else { return nil }
        var blocks = ""
        for library in wanted {
            for file in library.styles {
                guard let css = source(file) else { return nil }
                blocks += "<style>" + css.replacingOccurrences(of: "</style", with: "<\\/style", options: .caseInsensitive) + "</style>\n"
            }
            for file in library.scripts {
                guard let js = source(file) else { return nil }
                blocks += "<script>" + js.replacingOccurrences(of: "</script", with: "<\\/script", options: .caseInsensitive) + "</script>\n"
            }
        }
        var document = Data(page[...line])
        document.append(Data(blocks.utf8))
        document.append(page[page.index(after: line)...])
        return document
    }
}
