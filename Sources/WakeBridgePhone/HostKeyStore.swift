import CryptoKit
import Foundation
import NIOSSH

enum HostKeyTrustError: Error, CustomStringConvertible {
    case unknown
    case changed
    case unreadable

    var description: String {
        switch self {
        case .unknown, .unreadable:
            return "Host key verification failed"
        case .changed:
            return "REMOTE HOST IDENTIFICATION HAS CHANGED"
        }
    }
}

/// The bridge host key, saved inside the app. This replaces `~/.ssh/known_hosts` on the iPhone.
final class HostKeyStore: @unchecked Sendable {
    private let fileURL: URL
    private let lock = NSLock()

    init(directory: URL) {
        fileURL = directory.appendingPathComponent("known_hosts")
    }

    func forget(_ host: String) {
        lock.lock()
        defer { lock.unlock() }
        var lines = load()
        lines.removeValue(forKey: host)
        save(lines)
    }

    func evaluate(host: String, key: NIOSSHPublicKey, acceptNew: Bool) -> Result<Void, HostKeyTrustError> {
        lock.lock()
        defer { lock.unlock() }
        let lines = load()
        if let saved = lines[host] {
            guard let stored = try? NIOSSHPublicKey(openSSHPublicKey: saved) else {
                return .failure(.unreadable)
            }
            return stored == key ? .success(()) : .failure(.changed)
        }
        guard acceptNew else { return .failure(.unknown) }
        guard let line = HostKeyLine.openSSH(for: key) else { return .failure(.unreadable) }
        var updated = lines
        updated[host] = line
        save(updated)
        return .success(())
    }

    private func load() -> [String: String] {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [:] }
        var lines: [String: String] = [:]
        for raw in text.split(whereSeparator: \.isNewline) {
            let parts = raw.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard parts.count == 2 else { continue }
            lines[String(parts[0])] = String(parts[1])
        }
        return lines
    }

    private func save(_ lines: [String: String]) {
        let text = lines.keys.sorted().map { "\($0) \(lines[$0] ?? "")" }.joined(separator: "\n")
        let folder = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: fileURL, options: .atomic)
    }
}

enum HostKeyLine {
    static func openSSH(for key: NIOSSHPublicKey) -> String? {
        if let raw = first(Curve25519.Signing.PublicKey.self, in: key) {
            let blob = Ed25519OpenSSH.wire(Data("ssh-ed25519".utf8)) + Ed25519OpenSSH.wire(raw.rawRepresentation)
            return "ssh-ed25519 \(blob.base64EncodedString())"
        }
        if let raw = first(P256.Signing.PublicKey.self, in: key) {
            return ecdsa("ecdsa-sha2-nistp256", curve: "nistp256", point: raw.x963Representation)
        }
        if let raw = first(P384.Signing.PublicKey.self, in: key) {
            return ecdsa("ecdsa-sha2-nistp384", curve: "nistp384", point: raw.x963Representation)
        }
        if let raw = first(P521.Signing.PublicKey.self, in: key) {
            return ecdsa("ecdsa-sha2-nistp521", curve: "nistp521", point: raw.x963Representation)
        }
        return nil
    }

    private static func ecdsa(_ type: String, curve: String, point: Data) -> String {
        let blob = Ed25519OpenSSH.wire(Data(type.utf8))
            + Ed25519OpenSSH.wire(Data(curve.utf8))
            + Ed25519OpenSSH.wire(point)
        return "\(type) \(blob.base64EncodedString())"
    }

    private static func first<T>(_ type: T.Type, in value: Any, depth: Int = 0) -> T? {
        if depth > 6 { return nil }
        if let found = value as? T { return found }
        for child in Mirror(reflecting: value).children {
            if let found = first(T.self, in: child.value, depth: depth + 1) {
                return found
            }
        }
        return nil
    }
}
