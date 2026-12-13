// Licensed under GPL-3.0. See LICENSE.
//
//  Quarantine.swift
//  NookWeb
//
//  Marks a file Nook wrote from the web, so Gatekeeper checks it before it opens.
//

import Foundation

/// Sets the quarantine tag and verifies it on the same regular file without following a final symlink.
public func setQuarantineAttribute(on fileURL: URL) -> Bool {
    guard fileURL.isFileURL else { return false }
    let value = "0083;\(String(format: "%08x", Int(Date().timeIntervalSince1970)));Albor;\(UUID().uuidString)"
    let data = Data(value.utf8)
    return fileURL.withUnsafeFileSystemRepresentation { path in
        guard let path else { return false }
        let fd = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else { return false }
        let key = "com.apple.quarantine"
        let result = data.withUnsafeBytes { fsetxattr(fd, key, $0.baseAddress, $0.count, 0, 0) }
        guard result == 0 else { return false }
        var check = Data(count: data.count)
        let count = check.withUnsafeMutableBytes { fgetxattr(fd, key, $0.baseAddress, $0.count, 0, 0) }
        return count == data.count && check == data
    }
}
