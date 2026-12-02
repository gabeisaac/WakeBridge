import Foundation

/// A public key WakeBridge is willing to place in a remote command.
public enum KeyMaterial {
    public static func isInstallablePublicKey(_ line: String) -> Bool {
        wholeMatch(publicKeyRegex, line)
    }

    /// Remote shell command. `publicKeyLine` must already pass `isInstallablePublicKey`.
    public static func authorizedKeysCommand(publicKeyLine: String) -> String {
        """
        umask 077; mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh" && touch "$HOME/.ssh/authorized_keys" && chmod 600 "$HOME/.ssh/authorized_keys" && grep -qxF '\(publicKeyLine)' "$HOME/.ssh/authorized_keys" || printf '%s\n' '\(publicKeyLine)' >> "$HOME/.ssh/authorized_keys"
        """
    }

    private static let publicKeyPattern =
        #"^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp256|ecdsa-sha2-nistp384|ecdsa-sha2-nistp521) [A-Za-z0-9+/]+=*( [A-Za-z0-9@._-]{1,64})?$"#

    private static let publicKeyRegex = try! NSRegularExpression(pattern: publicKeyPattern)

    private static func wholeMatch(_ regex: NSRegularExpression, _ value: String) -> Bool {
        let range = NSRange(value.startIndex..., in: value)
        guard let match = regex.firstMatch(in: value, options: [], range: range) else { return false }
        return match.range == range
    }
}

public enum KeyLoginError: Error, Equatable, CustomStringConvertible {
    case couldNotCreateKey
    case couldNotReadKey

    public var description: String {
        switch self {
        case .couldNotCreateKey:
            return "Couldn't create an SSH key."
        case .couldNotReadKey:
            return "Couldn't read the new SSH key."
        }
    }
}

/// A passphrase-free key that belongs to WakeBridge, created on demand.
public enum ManagedKey {
    public static let fileName = "id_ed25519"

    #if os(macOS)
    public static func loadOrCreate(in directory: URL) throws -> (privateKeyPath: String, publicKeyLine: String) {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let privateURL = directory.appendingPathComponent(fileName)
        let publicURL = privateURL.appendingPathExtension("pub")
        if !FileManager.default.fileExists(atPath: privateURL.path) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
            process.arguments = ["-q", "-t", "ed25519", "-f", privateURL.path, "-N", "", "-C", "wakebridge"]
            process.standardInput = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw KeyLoginError.couldNotCreateKey }
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: privateURL.path)
        let text = try String(contentsOf: publicURL, encoding: .utf8)
        guard let line = text.split(whereSeparator: \.isNewline).first.map(String.init),
              KeyMaterial.isInstallablePublicKey(line) else {
            throw KeyLoginError.couldNotReadKey
        }
        return (privateURL.path, line)
    }
    #endif
}
