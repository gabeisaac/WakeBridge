import Foundation

public final class Store: @unchecked Sendable {
    public let fileURL: URL

    public init(directory: URL? = nil) {
        let folder = directory ?? Self.defaultDirectory
        fileURL = folder.appendingPathComponent("store.json")
    }

    public static var defaultDirectory: URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WakeBridge", isDirectory: true)
    }

    public func load() -> PersistedState {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: fileURL.path) else {
            let empty = PersistedState(devices: [], settings: .init())
            try? save(empty)
            return empty
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoded = try JSONDecoder().decode(PersistedState.self, from: data)
            let adopted = BridgeList.adopt(devices: decoded.devices, bridges: decoded.bridges, settings: decoded.settings)
            guard adopted.changed else { return decoded }
            let state = PersistedState(devices: adopted.devices, settings: decoded.settings, bridges: adopted.bridges)
            try? save(state)
            return state
        } catch {
            let badURL = fileURL.deletingLastPathComponent().appendingPathComponent("store.json.bad")
            try? fileManager.removeItem(at: badURL)
            try? fileManager.moveItem(at: fileURL, to: badURL)
            let empty = PersistedState(devices: [], settings: .init())
            try? save(empty)
            return empty
        }
    }

    public func save(_ state: PersistedState) throws {
        let folder = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(state)
        try data.write(to: fileURL, options: .atomic)
    }
}
