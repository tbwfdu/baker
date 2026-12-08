import Foundation

/// A `tart run` process started by Baker. VMs started elsewhere show as running
/// (via `tart list`) but have no session.
@Observable
final class RunSession {
    let vmName: String
    let arguments: [String]
    let startedAt = Date()
    let displayMode: RunOptions.DisplayMode
    let suspendable: Bool
    private(set) var log = LogBuffer()
    private(set) var exitStatus: Int32?
    private var handle: ProcessHandle?

    var isActive: Bool { exitStatus == nil }

    init(vmName: String, arguments: [String], displayMode: RunOptions.DisplayMode, suspendable: Bool) {
        self.vmName = vmName
        self.arguments = arguments
        self.displayMode = displayMode
        self.suspendable = suspendable
    }

    func start(cli: TartCLI, onExit: @escaping @MainActor (RunSession) -> Void) throws {
        log.append("$ tart " + (["run"] + arguments).joined(separator: " "))
        let handle = cli.makeHandle(["run"] + arguments) { [weak self] channel, line in
            Task { @MainActor in self?.log.append(line, isError: channel == .stderr) }
        }
        try handle.start()
        self.handle = handle
        Task {
            let output = await handle.wait()
            self.exitStatus = output.status
            self.log.append("tart run exited with status \(output.status)")
            self.handle = nil
            onExit(self)
        }
    }

    /// Kills the `tart run` process, which hard-stops the VM.
    func forceTerminate() {
        handle?.terminate()
    }
}
