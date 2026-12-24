// Licensed under GPL-3.0. See LICENSE.
//
//  AlborExtensionAddress.swift
//  NookWeb
//
//  A Chrome extension's page saved before Albor moved Chrome extensions to chrome-extension://<id>/
//  (a restored tab, a bookmark): webkit-extension://ext-<hex of the id>/… opens at the new address.
//  The rest of the move is App/Albor/AlborExtensionOrigin.swift. Idea from Search's Extensions.current (MIT).
//

import Foundation

public enum AlborExtensionAddress {
    public static func current(_ url: URL) -> URL {
        guard url.scheme?.lowercased() == "webkit-extension", let host = url.host?.lowercased(), host.hasPrefix("ext-"),
              let id = id(fromFormerHost: host), isChromeID(id),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.scheme = "chrome-extension"
        parts.host = id
        return parts.url ?? url
    }

    /// A Chrome Web Store id: 32 letters a to p.
    public static func isChromeID(_ id: String) -> Bool {
        id.count == 32 && id.allSatisfy { ("a"..."p").contains($0) }
    }

    private static func id(fromFormerHost host: String) -> String? {
        let hex = Array(host.dropFirst(4))
        guard !hex.isEmpty, hex.count % 2 == 0 else { return nil }
        var bytes: [UInt8] = []
        for i in stride(from: 0, to: hex.count, by: 2) {
            guard let byte = UInt8(String(hex[i...i + 1]), radix: 16) else { return nil }
            bytes.append(byte)
        }
        return String(bytes: bytes, encoding: .utf8)
    }
}
