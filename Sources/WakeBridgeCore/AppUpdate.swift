import Foundation

public enum AppUpdateError: Error, Equatable {
    case noRelease
    case invalidRelease
}

public struct AppRelease: Equatable, Sendable {
    public var version: String
    public var assetURL: URL

    public init(version: String, assetURL: URL) {
        self.version = version
        self.assetURL = assetURL
    }
}

public enum UpdateCadence {
    /// A normal check, used while the app stays open.
    public static let day: TimeInterval = 24 * 60 * 60
    /// After a check cannot reach GitHub. A later success waits a day again.
    public static let retryAfterFailure: TimeInterval = 60 * 60

    public static func nextDelay(succeeded: Bool) -> TimeInterval {
        succeeded ? day : retryAfterFailure
    }

    public static func isDue(lastCheck: Date?, lastSucceeded: Bool, now: Date) -> Bool {
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= nextDelay(succeeded: lastSucceeded)
    }
}

public enum AppUpdate {
    public static let macAssetName = "WakeBridge-mac.zip"
    public static let metadataURL = URL(string: "https://api.github.com/repos/gabeisaac/WakeBridge/releases/latest")!

    /// True when `remote` is a newer stable version than `current`. `1.0` and `1.0.0` are the same version.
    public static func isNewer(_ remote: String, than current: String) -> Bool {
        guard let remoteParts = components(remote), let currentParts = components(current) else { return false }
        let count = max(remoteParts.count, currentParts.count)
        for index in 0..<count {
            let remotePart = index < remoteParts.count ? remoteParts[index] : 0
            let currentPart = index < currentParts.count ? currentParts[index] : 0
            if remotePart != currentPart { return remotePart > currentPart }
        }
        return false
    }

    public static func sameVersion(_ left: String, _ right: String) -> Bool {
        guard let leftParts = components(left), let rightParts = components(right) else { return false }
        let count = max(leftParts.count, rightParts.count)
        for index in 0..<count {
            let leftPart = index < leftParts.count ? leftParts[index] : 0
            let rightPart = index < rightParts.count ? rightParts[index] : 0
            if leftPart != rightPart { return false }
        }
        return true
    }

    public static func allowsMetadataHost(_ host: String) -> Bool {
        host.lowercased() == "api.github.com"
    }

    public static func allowsDownloadHost(_ host: String) -> Bool {
        switch host.lowercased() {
        case "github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com":
            return true
        default:
            return false
        }
    }

    /// Reads the latest GitHub release and returns the Mac zip when the release is stable.
    public static func macRelease(from data: Data) throws -> AppRelease {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AppUpdateError.invalidRelease
        }
        if (root["draft"] as? Bool) == true || (root["prerelease"] as? Bool) == true {
            throw AppUpdateError.noRelease
        }
        guard let tag = (root["tag_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              let version = normalizedVersion(tag) else {
            throw AppUpdateError.invalidRelease
        }
        guard let assets = root["assets"] as? [[String: Any]] else {
            throw AppUpdateError.noRelease
        }
        for asset in assets {
            guard (asset["name"] as? String) == macAssetName,
                  let raw = asset["browser_download_url"] as? String,
                  let url = acceptedAssetURL(raw, tag: tag) else {
                continue
            }
            return AppRelease(version: version, assetURL: url)
        }
        throw AppUpdateError.noRelease
    }

    static func components(_ version: String) -> [Int]? {
        guard let version = normalizedVersion(version) else { return nil }
        let parts = version.split(separator: ".").compactMap { Int($0) }
        guard !parts.isEmpty else { return nil }
        return parts
    }

    static func normalizedVersion(_ raw: String?) -> String? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        if text.first == "v" || text.first == "V" { text.removeFirst() }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(parts.count) else { return nil }
        for part in parts {
            guard !part.isEmpty, part.allSatisfy(\.isNumber) else { return nil }
            if part.count > 1, part.hasPrefix("0") { return nil }
        }
        return text
    }

    static func acceptedAssetURL(_ raw: String, tag: String) -> URL? {
        guard let url = URL(string: raw),
              url.scheme == "https",
              url.host?.lowercased() == "github.com",
              url.user == nil,
              url.password == nil,
              url.query == nil else {
            return nil
        }
        let parts = url.path.split(separator: "/").map(String.init)
        guard parts.count == 6,
              parts[0] == "gabeisaac",
              parts[1] == "WakeBridge",
              parts[2] == "releases",
              parts[3] == "download",
              parts[4] == tag,
              parts[5] == macAssetName else {
            return nil
        }
        return url
    }
}
