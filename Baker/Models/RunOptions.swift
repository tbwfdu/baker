import Foundation

/// Per-VM settings that map onto `tart run` flags. Tart itself does not persist these,
/// so Baker stores them and rebuilds the command line on every start.
nonisolated struct RunOptions: Codable, Hashable, Sendable {
    enum DisplayMode: String, Codable, CaseIterable, Identifiable, Sendable {
        case window, vnc, vncExperimental, headless
        var id: String { rawValue }
        var label: String {
            switch self {
            case .window: "Window"
            case .vnc: "Screen Sharing"
            case .vncExperimental: "VZ VNC"
            case .headless: "Headless"
            }
        }
        var help: String {
            switch self {
            case .window: "Tart's built-in VM window."
            case .vnc: "Connect via Screen Sharing. Remote Login must be enabled in the guest."
            case .vncExperimental: "Virtualization.framework VNC server. Works during macOS installation and in recovery."
            case .headless: "No UI. Reach the VM over SSH or VNC using its IP."
            }
        }
    }

    enum NetworkMode: String, Codable, CaseIterable, Identifiable, Sendable {
        case shared, bridged, softnet, hostOnly
        var id: String { rawValue }
        var label: String {
            switch self {
            case .shared: "Shared (NAT)"
            case .bridged: "Bridged"
            case .softnet: "Softnet (isolated)"
            case .hostOnly: "Host only"
            }
        }
        /// Resolver that works for `tart ip` with this network mode.
        var ipResolver: String { self == .bridged ? "arp" : "dhcp" }
    }

    struct AttachedDisk: Codable, Hashable, Identifiable, Sendable {
        var id = UUID()
        var path: String
        var readOnly: Bool
        var enabled = true
        /// Marks an OS installer ISO attached by the create wizard.
        var isInstaller = false

        var fileName: String { URL(fileURLWithPath: path).lastPathComponent }
        var argument: String { readOnly ? "\(path):ro" : path }
    }

    struct SharedDirectory: Codable, Hashable, Identifiable, Sendable {
        var id = UUID()
        var name: String
        var path: String
        var readOnly = false
        var tag = ""
        var enabled = true

        var argument: String {
            var options: [String] = []
            if readOnly { options.append("ro") }
            let trimmedTag = tag.trimmingCharacters(in: .whitespaces)
            if !trimmedTag.isEmpty { options.append("tag=\(trimmedTag)") }
            let trimmedName = name.trimmingCharacters(in: .whitespaces)
            var value = trimmedName.isEmpty ? path : "\(trimmedName):\(path)"
            if !options.isEmpty { value += ":" + options.joined(separator: ",") }
            return value
        }
    }

    var display: DisplayMode = .window
    var network: NetworkMode = .shared
    var bridgedInterface = "en0"
    var softnetAllow = ""
    var disks: [AttachedDisk] = []
    var sharedDirectories: [SharedDirectory] = []
    var clipboard = true
    var audio = true
    var nested = false
    var suspendable = false
    var captureSystemKeys = false
    var rosetta = false
    var rosettaTag = "rosetta"

    var installerAttached: Bool { disks.contains { $0.isInstaller && $0.enabled } }

    /// Arguments for `tart run`, excluding the leading `run`.
    func arguments(name: String, os: GuestOS, recovery: Bool = false, displayOverride: DisplayMode? = nil) -> [String] {
        var args: [String] = []
        switch displayOverride ?? display {
        case .window: break
        case .vnc: args.append("--vnc")
        case .vncExperimental: args.append("--vnc-experimental")
        case .headless: args.append("--no-graphics")
        }
        switch network {
        case .shared: break
        case .bridged: args.append("--net-bridged=\(bridgedInterface)")
        case .softnet:
            let allow = softnetAllow.trimmingCharacters(in: .whitespaces)
            args.append(allow.isEmpty ? "--net-softnet" : "--net-softnet-allow=\(allow)")
        case .hostOnly: args.append("--net-host")
        }
        for disk in disks where disk.enabled { args.append("--disk=\(disk.argument)") }
        for dir in sharedDirectories where dir.enabled { args.append("--dir=\(dir.argument)") }
        if os == .linux, rosetta { args.append("--rosetta=\(rosettaTag)") }
        if nested { args.append("--nested") }
        if !clipboard { args.append("--no-clipboard") }
        if !audio || suspendable { args.append("--no-audio") }
        if suspendable { args.append("--suspendable") }
        if captureSystemKeys { args.append("--capture-system-keys") }
        if recovery, os == .darwin { args.append("--recovery") }
        args.append(name)
        return args
    }
}

/// Persists `RunOptions` per VM name in Application Support.
@Observable
final class RunOptionsStore {
    private(set) var all: [String: RunOptions] = [:]
    private let fileURL: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Baker", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        fileURL = support.appending(path: "run-options.json")
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([String: RunOptions].self, from: data) {
            all = decoded
        }
    }

    subscript(name: String) -> RunOptions {
        get { all[name] ?? RunOptions() }
        set {
            all[name] = newValue
            save()
        }
    }

    func rename(_ old: String, to new: String) {
        guard let value = all.removeValue(forKey: old) else { return }
        all[new] = value
        save()
    }

    func copy(_ source: String, to destination: String) {
        guard var value = all[source] else { return }
        value.disks = value.disks.filter { !$0.isInstaller }
        all[destination] = value
        save()
    }

    func remove(_ name: String) {
        all.removeValue(forKey: name)
        save()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(all) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
