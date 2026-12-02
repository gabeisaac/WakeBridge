import CryptoKit
import Foundation

/// An unencrypted OpenSSH ed25519 key. The iPhone has no `ssh-keygen`, so it writes this format itself.
public enum Ed25519OpenSSH {
    public static func privateKeyPEM(
        _ key: Curve25519.Signing.PrivateKey,
        comment: String = "wakebridge"
    ) -> String {
        let encoded = body(for: key, comment: comment).base64EncodedString(
            options: [.lineLength64Characters, .endLineWithLineFeed]
        )
        return "-----BEGIN OPENSSH PRIVATE KEY-----\n\(encoded)\n-----END OPENSSH PRIVATE KEY-----\n"
    }

    public static func publicKeyLine(
        _ key: Curve25519.Signing.PrivateKey,
        comment: String = "wakebridge"
    ) -> String {
        let blob = wire(Data("ssh-ed25519".utf8)) + wire(key.publicKey.rawRepresentation)
        return "ssh-ed25519 \(blob.base64EncodedString()) \(comment)"
    }

    public static func privateKey(fromPEM pem: String) throws -> Curve25519.Signing.PrivateKey {
        guard let begin = pem.range(of: "-----BEGIN OPENSSH PRIVATE KEY-----"),
              let end = pem.range(of: "-----END OPENSSH PRIVATE KEY-----"),
              begin.upperBound <= end.lowerBound else {
            throw KeyLoginError.couldNotReadKey
        }
        let payload = pem[begin.upperBound..<end.lowerBound]
            .filter { !$0.isWhitespace && !$0.isNewline }
        guard let data = Data(base64Encoded: String(payload)) else {
            throw KeyLoginError.couldNotReadKey
        }
        var cursor = Cursor(data)
        let magic = Data("openssh-key-v1".utf8)
        guard cursor.take(magic.count) == magic, cursor.take(1) == Data([0]) else {
            throw KeyLoginError.couldNotReadKey
        }
        guard cursor.string() == "none", cursor.string() == "none" else {
            throw KeyLoginError.couldNotReadKey
        }
        _ = try cursor.blob()
        guard cursor.uint32() == 1 else { throw KeyLoginError.couldNotReadKey }
        _ = try cursor.blob()
        var secret = Cursor(try cursor.blob())
        guard let check = secret.uint32(), secret.uint32() == check else {
            throw KeyLoginError.couldNotReadKey
        }
        guard secret.string() == "ssh-ed25519" else { throw KeyLoginError.couldNotReadKey }
        let publicKey = try secret.blob()
        let privateKey = try secret.blob()
        guard privateKey.count == 64, privateKey.prefix(32).count == 32 else {
            throw KeyLoginError.couldNotReadKey
        }
        let seed = privateKey.prefix(32)
        let key = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
        guard key.publicKey.rawRepresentation == publicKey else {
            throw KeyLoginError.couldNotReadKey
        }
        return key
    }

    public static func wire(_ payload: Data) -> Data {
        var data = Data()
        var length = UInt32(payload.count).bigEndian
        withUnsafeBytes(of: &length) { data.append(contentsOf: $0) }
        data.append(payload)
        return data
    }

    private static func body(for key: Curve25519.Signing.PrivateKey, comment: String) -> Data {
        var data = Data("openssh-key-v1".utf8)
        data.append(0)
        data.append(wire(Data("none".utf8)))
        data.append(wire(Data("none".utf8)))
        data.append(wire(Data()))
        data.append(uint32(1))
        let publicBlob = wire(Data("ssh-ed25519".utf8)) + wire(key.publicKey.rawRepresentation)
        data.append(wire(publicBlob))

        var secret = Data()
        let check = UInt32.random(in: .min ... .max)
        secret.append(uint32(check))
        secret.append(uint32(check))
        secret.append(wire(Data("ssh-ed25519".utf8)))
        secret.append(wire(key.publicKey.rawRepresentation))
        secret.append(wire(key.rawRepresentation + key.publicKey.rawRepresentation))
        secret.append(wire(Data(comment.utf8)))
        let remainder = secret.count % 8
        if remainder != 0 {
            for byte in 1...(8 - remainder) {
                secret.append(UInt8(byte))
            }
        }
        data.append(wire(secret))
        return data
    }

    private static func uint32(_ value: UInt32) -> Data {
        var big = value.bigEndian
        return withUnsafeBytes(of: &big) { Data($0) }
    }

    private struct Cursor {
        private let data: Data
        private var index: Int

        init(_ data: Data) {
            self.data = data
            index = 0
        }

        mutating func take(_ count: Int) -> Data? {
            guard index + count <= data.count else { return nil }
            let slice = data[index..<(index + count)]
            index += count
            return Data(slice)
        }

        mutating func uint32() -> UInt32? {
            guard let bytes = take(4), bytes.count == 4 else { return nil }
            return bytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        }

        mutating func blob() throws -> Data {
            guard let length = uint32(), let bytes = take(Int(length)) else {
                throw KeyLoginError.couldNotReadKey
            }
            return bytes
        }

        mutating func string() -> String? {
            guard let length = uint32(), let bytes = take(Int(length)) else { return nil }
            return String(data: bytes, encoding: .utf8)
        }
    }
}
