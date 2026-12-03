import Foundation

public enum DevicePhase: Equatable, Sendable {
    case unknown
    case working(String)
    case online(String)
    case failed(String)
    case stopped

    public var detail: String {
        switch self {
        case .unknown:
            return "Not checked"
        case .working(let message), .online(let message), .failed(let message):
            return message
        case .stopped:
            return WakeCopy.stopped
        }
    }

    public var isWorking: Bool {
        if case .working = self { return true }
        return false
    }

    public var isOnline: Bool {
        if case .online = self { return true }
        return false
    }

    public var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }

    public var accessibilityLabel: String {
        switch self {
        case .unknown:
            return "Status unknown"
        case .working:
            return "Waking"
        case .online:
            return "Online"
        case .failed:
            return "Failed"
        case .stopped:
            return "Stopped"
        }
    }
}

public enum WakeCopy {
    public static let checking = "Checking…"
    public static let sending = "Sending wake…"
    public static let couldNotRunSSH = "Could not run ssh"
    public static let stopped = "Stopped. A wake packet may already have been sent."
    public static let wakeOnLanMissing = "wakeonlan is not installed on the bridge"

    public static func waiting(_ name: String) -> String {
        "Waiting for \(name)…"
    }

    public static func alreadyOnline(_ time: String) -> String {
        "Already online \(time)"
    }

    public static func online(_ time: String) -> String {
        "Online \(time)"
    }

    public static func offline(_ time: String) -> String {
        "Offline \(time)"
    }

    public static func noResponse(_ seconds: Int) -> String {
        "No response after \(seconds) seconds"
    }

    public static func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: date)
    }
}
