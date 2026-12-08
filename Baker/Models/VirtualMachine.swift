import Foundation

nonisolated enum GuestOS: String, Codable, Sendable, CaseIterable, Identifiable {
    case darwin
    case linux

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .darwin: "macOS"
        case .linux: "Linux"
        }
    }

    var symbol: String {
        switch self {
        case .darwin: "apple.logo"
        case .linux: "terminal.fill"
        }
    }
}

nonisolated enum VMState: Hashable, Sendable {
    case running
    case stopped
    case suspended
    case other(String)

    init(raw: String, running: Bool) {
        switch raw.lowercased() {
        case "running": self = .running
        case "stopped": self = running ? .running : .stopped
        case "suspended": self = .suspended
        default: self = running ? .running : .other(raw)
        }
    }

    var label: String {
        switch self {
        case .running: "Running"
        case .stopped: "Stopped"
        case .suspended: "Suspended"
        case let .other(raw): raw.capitalized
        }
    }

    var isRunning: Bool { self == .running }
}

/// One row of `tart list --format json`.
nonisolated struct TartListEntry: Decodable, Sendable {
    var name: String
    var source: String
    var state: String
    var running: Bool
    var diskGB: Int
    var sizeGB: Double
    var accessed: String?

    private enum CodingKeys: String, CodingKey {
        case name = "Name", source = "Source", state = "State", running = "Running"
        case disk = "Disk", size = "Size", accessed = "Accessed"
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        source = (try? c.decode(String.self, forKey: .source)) ?? "local"
        running = (try? c.decode(Bool.self, forKey: .running)) ?? false
        state = (try? c.decode(String.self, forKey: .state)) ?? (running ? "running" : "stopped")
        diskGB = Self.number(c, .disk).map { Int($0) } ?? 0
        sizeGB = Self.number(c, .size) ?? 0
        accessed = try? c.decode(String.self, forKey: .accessed)
    }

    private static func number(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Double? {
        if let v = try? c.decode(Double.self, forKey: key) { return v }
        if let s = try? c.decode(String.self, forKey: key) { return Double(s) }
        return nil
    }
}

/// The subset of a VM's `config.json` that Baker reads.
nonisolated struct VMConfig: Decodable, Hashable, Sendable {
    nonisolated struct Display: Decodable, Hashable, Sendable {
        var width: Int
        var height: Int
        var unit: String?
    }

    var os: GuestOS?
    var arch: String?
    var cpuCount: Int?
    var cpuCountMin: Int?
    var memorySize: UInt64?
    var memorySizeMin: UInt64?
    var display: Display?
    var displayRefit: Bool?
    var macAddress: String?
    var diskFormat: String?
}

nonisolated struct VirtualMachine: Identifiable, Hashable, Sendable {
    var name: String
    var state: VMState
    var diskGB: Int
    var sizeOnDiskGB: Double
    var accessed: Date?
    var config: VMConfig?

    var id: String { name }
    var os: GuestOS { config?.os ?? .linux }
    var cpuCount: Int { config?.cpuCount ?? 0 }
    var memoryMB: Int { Int((config?.memorySize ?? 0) / 1_048_576) }
    var memoryMinMB: Int { Int((config?.memorySizeMin ?? 0) / 1_048_576) }

    init(entry: TartListEntry, config: VMConfig?) {
        name = entry.name
        state = VMState(raw: entry.state, running: entry.running)
        diskGB = entry.diskGB
        sizeOnDiskGB = entry.sizeGB
        accessed = entry.accessed.flatMap { try? Date($0, strategy: .iso8601) }
        self.config = config
    }

    var summary: String {
        var parts = [os.displayName]
        if cpuCount > 0 { parts.append("\(cpuCount) CPU") }
        if memoryMB > 0 { parts.append(Format.memory(mb: memoryMB)) }
        return parts.joined(separator: " · ")
    }
}

nonisolated enum Format {
    static func memory(mb: Int) -> String {
        if mb >= 1024, mb % 1024 == 0 { return "\(mb / 1024) GB" }
        if mb >= 1024 { return String(format: "%.1f GB", Double(mb) / 1024) }
        return "\(mb) MB"
    }

    static func gigabytes(_ value: Double) -> String {
        value.rounded() == value ? "\(Int(value)) GB" : String(format: "%.1f GB", value)
    }

    static func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }
}
