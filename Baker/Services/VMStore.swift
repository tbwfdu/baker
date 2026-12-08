import AppKit
import Foundation

enum SidebarItem: Hashable {
    case vm(String)
    case activity(UUID)
}

struct PresentableError: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

struct CreateRequest {
    enum IPSWSource: Hashable {
        case latest
        case file(URL)

        var argument: String {
            switch self {
            case .latest: "latest"
            case let .file(url): url.path
            }
        }
    }

    enum DiskFormat: String, CaseIterable, Identifiable {
        case asif, raw
        var id: String { rawValue }
        var label: String { self == .asif ? "ASIF (faster)" : "RAW (portable)" }
    }

    var name: String
    var os: GuestOS
    var ipsw: IPSWSource
    var installerISO: URL?
    var diskSizeGB: Int
    var diskFormat: DiskFormat
    var cpuCount: Int
    var memoryMB: Int
    var displayWidth: Int
    var displayHeight: Int
    var startAfterCreate: Bool
}

struct ResourceChanges {
    var cpuCount: Int?
    var memoryMB: Int?
    var display: (width: Int, height: Int)?
    var displayRefit: Bool?
    var diskSizeGB: Int?

    var arguments: [String] {
        var args: [String] = []
        if let cpuCount { args += ["--cpu", String(cpuCount)] }
        if let memoryMB { args += ["--memory", String(memoryMB)] }
        if let display { args += ["--display", "\(display.width)x\(display.height)"] }
        if let displayRefit { args.append(displayRefit ? "--display-refit" : "--no-display-refit") }
        if let diskSizeGB { args += ["--disk-size", String(diskSizeGB)] }
        return args
    }
}

@Observable
final class VMStore {
    private(set) var vms: [VirtualMachine] = []
    private(set) var activities: [Activity] = []
    private(set) var sessions: [String: RunSession] = [:]
    private(set) var busy: Set<String> = []
    private(set) var ipAddresses: [String: String] = [:]
    private(set) var tartVersion: String?
    private(set) var tartMissing = false
    private(set) var listError: String?
    private(set) var hasLoaded = false

    var selection: SidebarItem?
    var presentedError: PresentableError?
    var isPresentingCreate = false

    let runOptions = RunOptionsStore()
    private var monitorTask: Task<Void, Never>?
    private var environment: TartEnvironment?

    var cli: TartCLI? { environment.map(TartCLI.init) }
    var tartHome: URL? { environment?.home }

    var selectedVM: VirtualMachine? {
        guard case let .vm(name) = selection else { return nil }
        return vms.first { $0.name == name }
    }

    func vm(named name: String) -> VirtualMachine? {
        vms.first { $0.name == name }
    }

    // MARK: - Monitoring

    func startMonitoring() {
        guard monitorTask == nil else { return }
        reloadEnvironment()
        monitorTask = Task {
            while !Task.isCancelled {
                await refresh()
                let interval = max(UserDefaults.standard.double(forKey: "pollInterval"), 2)
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    func reloadEnvironment() {
        environment = TartEnvironment.resolve()
        tartMissing = environment == nil
        tartVersion = nil
        if let cli {
            Task { tartVersion = try? await cli.version() }
        }
    }

    func refresh() async {
        guard let cli else {
            tartMissing = true
            vms = []
            hasLoaded = true
            return
        }
        do {
            let entries = try await cli.list()
            let updated = entries
                .filter { $0.source == "local" }
                .map { VirtualMachine(entry: $0, config: cli.config(for: $0.name)) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            if updated != vms { vms = updated }
            listError = nil
            for vm in updated where !vm.state.isRunning && ipAddresses[vm.name] != nil {
                ipAddresses[vm.name] = nil
            }
        } catch {
            listError = error.localizedDescription
        }
        hasLoaded = true
        if case let .vm(name) = selection, vm(named: name) == nil, !busy.contains(name) {
            selection = vms.first.map { .vm($0.name) }
        }
    }

    // MARK: - Lifecycle

    func start(_ vm: VirtualMachine, recovery: Bool = false, displayOverride: RunOptions.DisplayMode? = nil) {
        guard let cli else { return present(TartError.notInstalled, title: "Cannot Start VM") }
        if let existing = sessions[vm.name], existing.isActive { return }
        let options = runOptions[vm.name]
        let args = options.arguments(name: vm.name, os: vm.os, recovery: recovery, displayOverride: displayOverride)
        let session = RunSession(
            vmName: vm.name,
            arguments: args,
            displayMode: displayOverride ?? options.display,
            suspendable: options.suspendable
        )
        do {
            try session.start(cli: cli) { [weak self] session in
                self?.sessionEnded(session)
            }
        } catch {
            return present(error, title: "Could Not Start \(vm.name)")
        }
        sessions[vm.name] = session
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            await refresh()
            if displayOverride ?? options.display != .window { resolveIP(for: vm.name, wait: 60) }
        }
    }

    private func sessionEnded(_ session: RunSession) {
        let runtime = Date().timeIntervalSince(session.startedAt)
        if let status = session.exitStatus, status != 0, runtime < 15 {
            let tail = session.log.lines.suffix(6).map(\.text).joined(separator: "\n")
            presentedError = PresentableError(title: "\(session.vmName) Stopped Unexpectedly", message: tail)
        }
        Task { await refresh() }
    }

    func stop(_ vm: VirtualMachine) {
        perform(vm.name, "Could Not Stop \(vm.name)") { cli in
            try await cli.run(["stop", vm.name])
        }
    }

    func forceStop(_ vm: VirtualMachine) {
        if let session = sessions[vm.name], session.isActive {
            session.forceTerminate()
        } else {
            perform(vm.name, "Could Not Stop \(vm.name)") { cli in
                try await cli.run(["stop", vm.name, "--timeout", "0"])
            }
        }
    }

    func suspend(_ vm: VirtualMachine) {
        perform(vm.name, "Could Not Suspend \(vm.name)") { cli in
            try await cli.run(["suspend", vm.name])
        }
    }

    func delete(_ vm: VirtualMachine) {
        perform(vm.name, "Could Not Delete \(vm.name)") { [weak self] cli in
            try await cli.run(["delete", vm.name])
            self?.runOptions.remove(vm.name)
            self?.sessions[vm.name] = nil
        }
    }

    func rename(_ vm: VirtualMachine, to newName: String) {
        perform(vm.name, "Could Not Rename \(vm.name)") { [weak self] cli in
            try await cli.run(["rename", vm.name, newName])
            self?.runOptions.rename(vm.name, to: newName)
            self?.selection = .vm(newName)
        }
    }

    func clone(_ vm: VirtualMachine, as newName: String) {
        runActivity(title: "Clone \(vm.name) → \(newName)", symbol: "plus.square.on.square", vmName: newName) { [weak self] cli, activity in
            activity.note("Cloning \(vm.name) (APFS copy-on-write)…")
            try await cli.run(["clone", vm.name, newName]) { _, line in
                Task { @MainActor in activity.ingest(line) }
            }
            self?.runOptions.copy(vm.name, to: newName)
        }
    }

    func updateResources(_ vm: VirtualMachine, _ changes: ResourceChanges) {
        let args = changes.arguments
        guard !args.isEmpty else { return }
        perform(vm.name, "Could Not Update \(vm.name)") { cli in
            try await cli.run(["set", vm.name] + args)
        }
    }

    func randomizeMAC(_ vm: VirtualMachine) {
        perform(vm.name, "Could Not Change MAC Address") { cli in
            try await cli.run(["set", vm.name, "--random-mac"])
        }
    }

    func randomizeSerial(_ vm: VirtualMachine) {
        perform(vm.name, "Could Not Change Serial Number") { cli in
            try await cli.run(["set", vm.name, "--random-serial"])
        }
    }

    func resolveIP(for name: String, wait: Int = 0) {
        guard let cli else { return }
        let resolver = runOptions[name].network.ipResolver
        Task {
            if let ip = try? await cli.ip(name, wait: wait, resolver: resolver), !ip.isEmpty {
                ipAddresses[name] = ip
            }
        }
    }

    func revealInFinder(_ vm: VirtualMachine) {
        guard let environment else { return }
        NSWorkspace.shared.activateFileViewerSelecting([environment.vmDirectory(vm.name)])
    }

    // MARK: - Create

    func create(_ request: CreateRequest) {
        runActivity(title: "Create \(request.name)", symbol: request.os.symbol, vmName: request.name) { [weak self] cli, activity in
            var args = ["create", request.name, "--disk-size", String(request.diskSizeGB), "--disk-format", request.diskFormat.rawValue]
            switch request.os {
            case .linux:
                args.append("--linux")
            case .darwin:
                args += ["--from-ipsw", request.ipsw.argument]
                if request.ipsw == .latest {
                    activity.note("Fetching the latest supported macOS restore image. This can take a while…")
                }
            }
            activity.note("$ tart " + args.joined(separator: " "))
            try await cli.run(args) { channel, line in
                Task { @MainActor in activity.ingest(line, isError: channel == .stderr) }
            }

            activity.note("Configuring \(request.cpuCount) CPU, \(Format.memory(mb: request.memoryMB)), \(request.displayWidth)×\(request.displayHeight) display…")
            let set = ResourceChanges(
                cpuCount: request.cpuCount,
                memoryMB: request.memoryMB,
                display: (request.displayWidth, request.displayHeight)
            )
            try await cli.run(["set", request.name] + set.arguments)

            if let iso = request.installerISO {
                self?.runOptions[request.name].disks = [
                    .init(path: iso.path, readOnly: true, isInstaller: true),
                ]
                activity.note("Attached installer \(iso.lastPathComponent). Detach it once the OS is installed.")
            }
            if request.os == .darwin {
                // The Setup Assistant needs a display; VZ VNC also works, but the window is simplest.
                self?.runOptions[request.name].display = .window
            }
        } onSuccess: { [weak self] in
            guard let self else { return }
            selection = .vm(request.name)
            if request.startAfterCreate, let vm = vm(named: request.name) { start(vm) }
        }
    }

    func validateNewName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return "Enter a name." }
        if trimmed.contains("/") || trimmed.contains(":") { return "Names cannot contain “/” or “:”." }
        if trimmed.contains(" ") { return "Use dashes instead of spaces." }
        if vms.contains(where: { $0.name == trimmed }) { return "A VM named “\(trimmed)” already exists." }
        return nil
    }

    func dismissActivity(_ activity: Activity) {
        guard activity.status.isFinished else { return }
        activities.removeAll { $0.id == activity.id }
        if selection == .activity(activity.id) { selection = vms.first.map { .vm($0.name) } }
    }

    // MARK: - Helpers

    func present(_ error: any Error, title: String) {
        presentedError = PresentableError(title: title, message: error.localizedDescription)
    }

    private func perform(_ name: String, _ title: String, _ operation: @escaping @MainActor (TartCLI) async throws -> Void) {
        guard let cli else { return present(TartError.notInstalled, title: title) }
        busy.insert(name)
        Task {
            do {
                try await operation(cli)
            } catch {
                present(error, title: title)
            }
            busy.remove(name)
            await refresh()
        }
    }

    private func runActivity(
        title: String,
        symbol: String,
        vmName: String?,
        _ work: @escaping @MainActor (TartCLI, Activity) async throws -> Void,
        onSuccess: (@MainActor () -> Void)? = nil
    ) {
        guard let cli else { return present(TartError.notInstalled, title: title) }
        let activity = Activity(title: title, symbol: symbol, vmName: vmName)
        activities.insert(activity, at: 0)
        selection = .activity(activity.id)
        if let vmName { busy.insert(vmName) }
        activity.task = Task {
            do {
                try await work(cli, activity)
                activity.finish(.succeeded)
            } catch is CancellationError {
                activity.finish(.cancelled)
            } catch {
                activity.finish(Task.isCancelled ? .cancelled : .failed(error.localizedDescription))
            }
            if let vmName { busy.remove(vmName) }
            await refresh()
            if activity.status == .succeeded {
                onSuccess?()
                NSApp.requestUserAttention(.informationalRequest)
            }
        }
    }
}
