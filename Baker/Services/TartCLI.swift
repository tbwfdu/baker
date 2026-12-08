import Foundation

nonisolated enum TartError: LocalizedError, Sendable {
    case notInstalled
    case failed(command: String, status: Int32, message: String)
    case invalidOutput(String)

    var errorDescription: String? {
        switch self {
        case .notInstalled:
            "The tart CLI could not be found. Install it with Homebrew or set its path in Settings."
        case let .failed(command, status, message):
            message.isEmpty ? "`tart \(command)` exited with status \(status)." : message
        case let .invalidOutput(detail):
            "Unexpected output from tart: \(detail)"
        }
    }
}

/// Where tart lives and which home directory it uses.
nonisolated struct TartEnvironment: Sendable {
    static let executableKey = "tartExecutablePath"
    static let homeKey = "tartHomePath"

    static let candidatePaths = [
        "/opt/homebrew/bin/tart",
        "/usr/local/bin/tart",
        "/Applications/tart.app/Contents/MacOS/tart",
    ]

    var executable: URL
    var home: URL
    var processEnvironment: [String: String]

    /// Reads user overrides from defaults, falls back to the standard Homebrew locations.
    static func resolve(defaults: UserDefaults = .standard) -> TartEnvironment? {
        let fileManager = FileManager.default
        let override = defaults.string(forKey: executableKey)?.trimmingCharacters(in: .whitespaces) ?? ""
        let paths = override.isEmpty ? candidatePaths : [NSString(string: override).expandingTildeInPath]
        guard let path = paths.first(where: { fileManager.isExecutableFile(atPath: $0) }) else { return nil }

        var env = ProcessInfo.processInfo.environment
        // GUI apps get a minimal PATH; tart needs to find helpers such as softnet.
        let extraPath = [URL(fileURLWithPath: path).deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin"]
        env["PATH"] = (extraPath + [env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"]).joined(separator: ":")

        let homeOverride = defaults.string(forKey: homeKey)?.trimmingCharacters(in: .whitespaces) ?? ""
        let home: URL
        if !homeOverride.isEmpty {
            home = URL(fileURLWithPath: NSString(string: homeOverride).expandingTildeInPath, isDirectory: true)
            env["TART_HOME"] = home.path
        } else if let fromEnv = env["TART_HOME"], !fromEnv.isEmpty {
            home = URL(fileURLWithPath: fromEnv, isDirectory: true)
        } else {
            home = fileManager.homeDirectoryForCurrentUser.appending(path: ".tart", directoryHint: .isDirectory)
        }
        return TartEnvironment(executable: URL(fileURLWithPath: path), home: home, processEnvironment: env)
    }

    func vmDirectory(_ name: String) -> URL {
        home.appending(path: "vms", directoryHint: .isDirectory).appending(path: name, directoryHint: .isDirectory)
    }
}

/// Thin async wrapper over the `tart` command line tool.
nonisolated struct TartCLI: Sendable {
    let environment: TartEnvironment

    func makeHandle(_ arguments: [String], onLine: ProcessHandle.LineHandler? = nil) -> ProcessHandle {
        ProcessHandle(
            executable: environment.executable,
            arguments: arguments,
            environment: environment.processEnvironment,
            onLine: onLine
        )
    }

    /// Runs a tart command to completion. Throws if it exits non-zero. Cancelling the
    /// calling task terminates the child process.
    @discardableResult
    func run(_ arguments: [String], onLine: ProcessHandle.LineHandler? = nil) async throws -> ProcessOutput {
        let handle = makeHandle(arguments, onLine: onLine)
        try handle.start()
        let output = await withTaskCancellationHandler {
            await handle.wait()
        } onCancel: {
            handle.terminate()
        }
        try Task.checkCancellation()
        guard output.status == 0 else {
            let message = [output.stderr, output.stdout]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? ""
            throw TartError.failed(command: arguments.first ?? "", status: output.status, message: message)
        }
        return output
    }

    func version() async throws -> String {
        try await run(["--version"]).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func list() async throws -> [TartListEntry] {
        let output = try await run(["list", "--source", "local", "--format", "json"])
        let data = Data(output.stdout.utf8)
        do {
            return try JSONDecoder().decode([TartListEntry].self, from: data)
        } catch {
            throw TartError.invalidOutput(error.localizedDescription)
        }
    }

    func ip(_ name: String, wait: Int, resolver: String) async throws -> String {
        let output = try await run(["ip", name, "--wait", String(wait), "--resolver", resolver])
        return output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Reads the VM's config.json directly. This avoids `tart get`, which also bumps the
    /// VM's last-accessed time on every poll.
    func config(for name: String) -> VMConfig? {
        let url = environment.vmDirectory(name).appending(path: "config.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(VMConfig.self, from: data)
    }
}
