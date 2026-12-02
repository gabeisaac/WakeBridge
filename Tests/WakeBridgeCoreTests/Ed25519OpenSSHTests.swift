import CryptoKit
import Foundation
import Testing
@testable import WakeBridgeCore

struct Ed25519OpenSSHTests {
    @Test func roundTripMatchesOpenSSH() throws {
        let key = Curve25519.Signing.PrivateKey()
        let pem = Ed25519OpenSSH.privateKeyPEM(key, comment: "wakebridge")
        let parsed = try Ed25519OpenSSH.privateKey(fromPEM: pem)
        #expect(parsed.rawRepresentation == key.rawRepresentation)

        let line = Ed25519OpenSSH.publicKeyLine(key, comment: "wakebridge")
        #expect(KeyMaterial.isInstallablePublicKey(line))

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("wakebridge-key-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("id_ed25519")
        try Data(pem.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
        process.arguments = ["-y", "-f", file.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        #expect(process.terminationStatus == 0)
        #expect(output.contains(line.split(separator: " ")[1]))
    }
}
