// Licensed under GPL-3.0. See LICENSE.

import CryptoKit
import Darwin
import Foundation
import Observation
import NookDesign
import NookUI
import SwiftUI

@MainActor @Observable
final class AlborBrowserControlStatus {
    static let shared = AlborBrowserControlStatus()
    var running = false
    var failed = false
}

/// One listener lifetime. Only CryptoKit compares the fixed-size authenticators.
struct AlborControlAccess {
    private let signingKey = SymmetricKey(size: .bits256)
    private let verifier: HMAC<SHA256>.MAC
    private let port: UInt16
    private let file: URL
    private var failures: [ContinuousClock.Instant] = []

    init(file: URL, port: UInt16) throws {
        self.file = file
        self.port = port
        let random = SymmetricKey(size: .bits256)
        let token = random.withUnsafeBytes { Data($0).base64EncodedString() }
        verifier = HMAC<SHA256>.authenticationCode(for: Data("Bearer \(token)".utf8), using: signingKey)
        let folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let temporary = folder.appendingPathComponent(".control-" + UUID().uuidString)
        let fd = open(temporary.path, O_WRONLY | O_CLOEXEC | O_NOFOLLOW | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(fd) }
        let bytes = Data(token.utf8)
        guard bytes.withUnsafeBytes({ Darwin.write(fd, $0.baseAddress, $0.count) }) == bytes.count,
              rename(temporary.path, file.path) == 0 else {
            unlink(temporary.path)
            throw CocoaError(.fileWriteUnknown)
        }
    }

    func invalidate() throws {
        guard unlink(file.path) == 0 || errno == ENOENT else { throw CocoaError(.fileWriteNoPermission) }
    }

    mutating func rejection(headers: [String: String], now: ContinuousClock.Instant = .now) -> Int? {
        // Local native clients need no Origin. Reject even null and empty browser origins.
        guard headers["origin"] == nil, let host = headers["host"]?.lowercased(),
              host == "127.0.0.1:\(port)" || host == "localhost:\(port)" else { return 403 }
        failures.removeAll { $0.duration(to: now) >= .seconds(60) }
        guard failures.count < 10 else { return 429 }
        let presented = Data((headers["authorization"] ?? "").utf8)
        guard HMAC<SHA256>.isValidAuthenticationCode(verifier, authenticating: presented, using: signingKey) else {
            failures.append(now)
            return 401
        }
        return nil
    }
}

struct AlborControlIndicator: View {
    @EnvironmentObject private var browserManager: BrowserManager

    var body: some View {
        if AlborBrowserControlStatus.shared.running {
            Button {
                browserManager.openSettings(tab: .developer)
            } label: {
                AlborIcon(.code)
                    .frame(width: 16, height: 16)
                    .foregroundStyle(NookDesign.Surface.caution)
                    .frame(width: 32, height: 28)
                    .background(NookDesign.Surface.caution.opacity(0.14), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Browser control is on")
            .accessibilityLabel("Browser control is on")
            .accessibilityHint("Open Developer settings")
        }
    }
}
