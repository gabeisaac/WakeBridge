import Foundation

// The same symbols Parcel and Fob use for a computer.

public enum DeviceIcon: String, CaseIterable, Identifiable, Sendable {
    public enum Group: String, CaseIterable, Sendable {
        case devices = "Devices"
        case general = "General"
        case power = "Power"
        case files = "Files"
        case network = "Network"
        case time = "Time and people"
    }

    case pc = "desktopcomputer"
    case laptop = "laptopcomputer"
    case macMini = "macmini"
    case studio = "macstudio"
    case server = "server.rack"
    case display = "display"
    case phone = "iphone"
    case tablet = "ipad"
    case mac = "apple.logo"
    case linux = "fob.linux"
    case windows = "fob.windows"
    case nas = "internaldrive"
    case printer = "printer"
    case keyboard = "keyboard"
    case terminal = "terminal"
    case command = "command"
    case code = "chevron.left.forwardslash.chevron.right"
    case gear = "gearshape"
    case tools = "wrench.and.screwdriver"
    case hammer = "hammer"
    case search = "magnifyingglass"
    case info = "info.circle"
    case done = "checkmark.circle"
    case bell = "bell"
    case flag = "flag"
    case star = "star"
    case heart = "heart"
    case tag = "tag"
    case look = "eye"
    case debug = "ladybug"
    case light = "lightbulb"
    case alert = "exclamationmark.triangle"
    case power = "power"
    case restart = "arrow.clockwise"
    case bolt = "bolt"
    case play = "play"
    case pause = "pause"
    case stop = "stop"
    case moon = "moon"
    case sun = "sun.max"
    case lock = "lock"
    case unlock = "lock.open"
    case key = "key"
    case shield = "shield"
    case drive = "externaldrive"
    case folder = "folder"
    case document = "doc.text"
    case archive = "archivebox"
    case download = "tray.and.arrow.down"
    case share = "square.and.arrow.up"
    case trash = "trash"
    case copy = "doc.on.doc"
    case package = "shippingbox"
    case usage = "chart.bar"
    case memory = "memorychip"
    case processor = "cpu"
    case network = "network"
    case wifi = "wifi"
    case web = "globe"
    case link = "link"
    case radio = "antenna.radiowaves.left.and.right"
    case mail = "envelope"
    case send = "paperplane"
    case cloud = "cloud"
    case sync = "arrow.triangle.2.circlepath"
    case person = "person"
    case people = "person.2"
    case clock = "clock"
    case calendar = "calendar"
    case home = "house"
    case building = "building.2"
    case camera = "camera"
    case sound = "speaker.wave.2"
    case battery = "battery.100"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pc: return "PC"
        case .laptop: return "Laptop"
        case .macMini: return "Mac mini"
        case .studio: return "Studio"
        case .server: return "Server"
        case .display: return "Display"
        case .phone: return "iPhone"
        case .tablet: return "iPad"
        case .mac: return "macOS"
        case .linux: return "Linux"
        case .windows: return "Windows"
        case .nas: return "NAS"
        case .printer: return "Printer"
        case .keyboard: return "Keyboard"
        case .terminal: return "Terminal"
        case .command: return "Command"
        case .code: return "Code"
        case .gear: return "Settings"
        case .tools: return "Tools"
        case .hammer: return "Build"
        case .search: return "Search"
        case .info: return "Info"
        case .done: return "Done"
        case .bell: return "Bell"
        case .flag: return "Flag"
        case .star: return "Star"
        case .heart: return "Heart"
        case .tag: return "Tag"
        case .look: return "Who"
        case .debug: return "Debug"
        case .light: return "Light"
        case .alert: return "Alert"
        case .power: return "Power"
        case .restart: return "Restart"
        case .bolt: return "Bolt"
        case .play: return "Play"
        case .pause: return "Pause"
        case .stop: return "Stop"
        case .moon: return "Sleep"
        case .sun: return "Day"
        case .lock: return "Lock"
        case .unlock: return "Unlock"
        case .key: return "Key"
        case .shield: return "Shield"
        case .drive: return "Drive"
        case .folder: return "Folder"
        case .document: return "Document"
        case .archive: return "Archive"
        case .download: return "Download"
        case .share: return "Share"
        case .trash: return "Trash"
        case .copy: return "Copy"
        case .package: return "Package"
        case .usage: return "Usage"
        case .memory: return "Memory"
        case .processor: return "Processor"
        case .network: return "Network"
        case .wifi: return "Wi-Fi"
        case .web: return "Web"
        case .link: return "Link"
        case .radio: return "Radio"
        case .mail: return "Mail"
        case .send: return "Send"
        case .cloud: return "Cloud"
        case .sync: return "Sync"
        case .person: return "Person"
        case .people: return "People"
        case .clock: return "Clock"
        case .calendar: return "Calendar"
        case .home: return "Home"
        case .building: return "Building"
        case .camera: return "Camera"
        case .sound: return "Sound"
        case .battery: return "Battery"
        }
    }

    public var group: Group {
        switch self {
        case .pc, .laptop, .macMini, .studio, .server, .display, .phone, .tablet, .mac, .linux, .windows, .nas, .printer, .keyboard:
            return .devices
        case .terminal, .command, .code, .gear, .tools, .hammer, .search, .info, .done, .bell, .flag, .star, .heart, .tag, .look, .debug, .light, .alert:
            return .general
        case .power, .restart, .bolt, .play, .pause, .stop, .moon, .sun, .lock, .unlock, .key, .shield:
            return .power
        case .drive, .folder, .document, .archive, .download, .share, .trash, .copy, .package, .usage, .memory, .processor:
            return .files
        case .network, .wifi, .web, .link, .radio, .mail, .send, .cloud, .sync:
            return .network
        case .person, .people, .clock, .calendar, .home, .building, .camera, .sound, .battery:
            return .time
        }
    }

    public static func resolve(_ stored: String) -> DeviceIcon {
        allCases.first { $0.rawValue == stored } ?? .pc
    }

    public static func symbol(for stored: String) -> String {
        resolve(stored).rawValue
    }

    public static func title(for stored: String) -> String {
        resolve(stored).title
    }
}
