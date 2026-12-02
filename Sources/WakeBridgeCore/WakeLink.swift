import Foundation

/// `wakebridge://wake/Office-PC` names a saved device. The app still wakes it over SSH.
public enum WakeLink {
    public static func target(in url: URL) -> String? {
        guard url.scheme?.lowercased() == "wakebridge" else { return nil }
        guard url.host?.lowercased() == "wake" else { return nil }
        let raw = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let name = raw.removingPercentEncoding ?? raw
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
