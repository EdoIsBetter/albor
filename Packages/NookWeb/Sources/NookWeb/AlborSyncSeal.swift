// Licensed under GPL-3.0. See LICENSE.
#if os(macOS)
import CryptoKit
import Darwin
import Foundation
import NookSettings
import Security

struct AlborSyncSeal: Codable {
    enum Failure: Error { case invalid, replay, locked }
    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789".utf8)
    private let secret: Data
    let code: String

    private init(secret: Data, code: String) {
        self.secret = secret
        self.code = code
    }

    private static func random() -> Data {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    static func generate() -> Self {
        // Each character uses five independent random bits. The data key is separate.
        let bytes = random().prefix(24).map { alphabet[Int($0 & 31)] }
        return Self(secret: random(), code: String(decoding: bytes, as: UTF8.self))
    }

    var displayCode: String {
        stride(from: 0, to: 24, by: 4).map { String(code.dropFirst($0).prefix(4)) }.joined(separator: "-")
    }

    var identifier: String { Data(SHA256.hash(data: secret)).base64EncodedString() }

    private static func derive(_ input: Data, salt: Data, info: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: input), salt: salt,
                              info: Data(info.utf8), outputByteCount: 32)
    }

    func wrap() throws -> Data {
        let header = Data([2]) + Self.random()
        let key = Self.derive(Data(code.utf8), salt: header, info: "albor-sync-wrap-v2")
        return header + (try ChaChaPoly.seal(secret, using: key, authenticating: header).combined)
    }

    static func join(_ data: Data, code input: String) throws -> Self {
        let code = input.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        guard code.utf8.count == 24, code.utf8.allSatisfy(alphabet.contains),
              data.count == 93, data.first == 2 else { throw Failure.invalid }
        let header = data.prefix(33)
        let key = derive(Data(code.utf8), salt: header, info: "albor-sync-wrap-v2")
        let bytes = try ChaChaPoly.open(ChaChaPoly.SealedBox(combined: data.dropFirst(33)),
                                       using: key, authenticating: header)
        return Self(secret: bytes, code: code)
    }

    private func key(_ mac: String) -> SymmetricKey {
        Self.derive(secret, salt: Data(mac.utf8), info: "albor-sync-v2")
    }

    func seal(_ data: Data, mac: String, counter: UInt64, kind: String = "snapshot") throws -> Data {
        guard counter > 0 else { throw Failure.invalid }
        let header = Data([2]) + withUnsafeBytes(of: counter.bigEndian) { Data($0) }
        let aad = header + Data("\(mac)\0\(kind)".utf8)
        return header + (try ChaChaPoly.seal(data, using: key(mac), authenticating: aad).combined)
    }

    func open(_ data: Data, mac: String, after: UInt64, kind: String = "snapshot") throws -> (Data, UInt64) {
        guard data.count >= 37, data.first == 2 else { throw Failure.invalid }
        let header = data.prefix(9)
        let aad = header + Data("\(mac)\0\(kind)".utf8)
        let bytes = try ChaChaPoly.open(ChaChaPoly.SealedBox(combined: data.dropFirst(9)),
                                       using: key(mac), authenticating: aad)
        let counter = header.dropFirst().reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        guard counter > 0, counter >= after else { throw Failure.replay }
        return (bytes, counter)
    }

    // Only regular files in the selected directory. Never follow links to other local files.
    static func read(_ url: URL, limit: Int = 32 * 1024 * 1024) throws -> Data {
        let fd = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw Failure.invalid }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, st.st_size <= limit,
              let data = try handle.read(upToCount: limit + 1), data.count == st.st_size else { throw Failure.invalid }
        return data
    }
}

@MainActor
struct AlborSyncVault {
    var load: (String) throws -> AlborSyncSeal
    var save: (AlborSyncSeal) throws -> Void
    private static func query(_ id: String) throws -> [String: Any] {
        guard !AlborKeychainGate.isHeld, let bundle = Bundle.main.bundleIdentifier else {
            throw AlborSyncSeal.Failure.locked
        }
        return [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: bundle + ".sync.v2",
                kSecAttrAccount as String: id, kSecAttrSynchronizable as String: false]
    }

    static let keychain = Self(load: { id in
        var item = try query(id)
        item[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { throw AlborSyncSeal.Failure.locked }
        let seal = try JSONDecoder().decode(AlborSyncSeal.self, from: data)
        guard seal.identifier == id else { throw AlborSyncSeal.Failure.invalid }
        return seal
    }, save: { seal in
        var item = try query(seal.identifier)
        item[kSecValueData as String] = try JSONEncoder().encode(seal)
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecDuplicateItem else { throw AlborSyncSeal.Failure.locked }
    })
}
#endif
