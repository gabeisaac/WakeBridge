import Foundation
import Testing
@testable import WakeBridgeCore

struct StoreTests {
    @Test func firstLaunchStartsEmpty() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = Store(directory: directory)
        let first = store.load()
        #expect(first.devices.isEmpty)
        #expect(first.settings.host == "")
        #expect(first.settings.sshUser == "")
        #expect(!first.settings.showDockIcon)
        #expect(!first.settings.launchAtLogin)
        #expect(!first.settings.refreshOnMenuOpen)

        let second = store.load()
        #expect(second.devices.isEmpty)

        let raw = try String(contentsOf: store.fileURL, encoding: .utf8)
        #expect(raw.contains("\"user\" : \"\""))
        #expect(!raw.contains("bridge.example"))
    }

    @Test func emptyDeviceListStaysEmpty() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = Store(directory: directory)
        _ = store.load()
        try store.save(PersistedState(devices: [], settings: BridgeSettings()))
        let loaded = store.load()
        #expect(loaded.devices.isEmpty)
    }

    @Test func roundTripPreservesEdits() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = Store(directory: directory)
        var settings = BridgeSettings()
        settings.sshKeyPath = "/Users/example/.ssh/id_ed25519"
        settings.showDockIcon = true
        let device = Device(
            name: "Office",
            macAddress: "aa:bb:cc:dd:ee:ff",
            ipAddress: "192.168.0.50",
            broadcastAddress: "192.168.0.255",
            timeoutSeconds: 30
        )
        try store.save(PersistedState(devices: [device], settings: settings))
        #expect(store.load() == PersistedState(devices: [device], settings: settings))
    }

    @Test func olderStoreWithoutMenuRefreshStaysOff() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = Store(directory: directory)
        let json = """
        {"devices":[],"settings":{"host":"bridge.example","launchAtLogin":false,"showDockIcon":false,"sshKeyPath":"","user":"wake"}}
        """
        try json.write(to: store.fileURL, atomically: true, encoding: .utf8)
        let loaded = store.load()
        #expect(loaded.settings.host == "bridge.example")
        #expect(!loaded.settings.refreshOnMenuOpen)
        #expect(loaded.settings.hasSavedLogin == false)
    }

    @Test func corruptFileIsReplacedWithTheSeed() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = Store(directory: directory)
        try "{".write(to: store.fileURL, atomically: true, encoding: .utf8)
        let loaded = store.load()
        #expect(loaded.devices.isEmpty)
        let badURL = directory.appendingPathComponent("store.json.bad")
        #expect(FileManager.default.fileExists(atPath: badURL.path))
    }

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WakeBridgeStore-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
