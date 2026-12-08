import Foundation
import Synchronization

/// Result of a finished child process.
nonisolated struct ProcessOutput: Sendable {
    var status: Int32
    var stdout: String
    var stderr: String
}

nonisolated enum OutputChannel: Sendable {
    case stdout
    case stderr
}

/// Wraps `Process`, streaming stdout/stderr line by line (splitting on both `\n` and `\r`
/// so progress bars arrive as discrete updates) and allowing callers to await completion.
nonisolated final class ProcessHandle: @unchecked Sendable {
    typealias LineHandler = @Sendable (OutputChannel, String) -> Void

    private struct State {
        var stdout = Data()
        var stderr = Data()
        var pendingOut = Data()
        var pendingErr = Data()
        var openStreams = 2
        var status: Int32?
        var result: ProcessOutput?
        var waiters: [CheckedContinuation<ProcessOutput, Never>] = []
    }

    private let process = Process()
    private let outPipe = Pipe()
    private let errPipe = Pipe()
    private let state = Mutex(State())
    private let onLine: LineHandler?

    init(executable: URL, arguments: [String], environment: [String: String], onLine: LineHandler? = nil) {
        self.onLine = onLine
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = outPipe
        process.standardError = errPipe
    }

    var processIdentifier: Int32 { process.processIdentifier }
    var isRunning: Bool { process.isRunning }

    func start() throws {
        outPipe.fileHandleForReading.readabilityHandler = { [self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                didReachEOF(.stdout)
            } else {
                didRead(data, from: .stdout)
            }
        }
        errPipe.fileHandleForReading.readabilityHandler = { [self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                didReachEOF(.stderr)
            } else {
                didRead(data, from: .stderr)
            }
        }
        process.terminationHandler = { [self] proc in
            didTerminate(proc.terminationStatus)
        }
        do {
            try process.run()
        } catch {
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            throw error
        }
    }

    /// Sends SIGTERM.
    func terminate() {
        if process.isRunning { process.terminate() }
    }

    /// Sends SIGINT (what Ctrl-C would do in a terminal).
    func interrupt() {
        if process.isRunning { process.interrupt() }
    }

    func wait() async -> ProcessOutput {
        await withCheckedContinuation { continuation in
            let ready: ProcessOutput? = state.withLock { state in
                if let result = state.result { return result }
                state.waiters.append(continuation)
                return nil
            }
            if let ready { continuation.resume(returning: ready) }
        }
    }

    // MARK: - Private

    private func didRead(_ data: Data, from channel: OutputChannel) {
        let lines: [String] = state.withLock { state in
            switch channel {
            case .stdout:
                state.stdout.append(data)
                state.pendingOut.append(data)
                return Self.extractLines(&state.pendingOut)
            case .stderr:
                state.stderr.append(data)
                state.pendingErr.append(data)
                return Self.extractLines(&state.pendingErr)
            }
        }
        emit(lines, channel)
    }

    private func didReachEOF(_ channel: OutputChannel) {
        var remainder: String?
        let finished: (ProcessOutput, [CheckedContinuation<ProcessOutput, Never>])? = state.withLock { state in
            let pending = channel == .stdout ? state.pendingOut : state.pendingErr
            if !pending.isEmpty { remainder = String(decoding: pending, as: UTF8.self) }
            if channel == .stdout { state.pendingOut = Data() } else { state.pendingErr = Data() }
            state.openStreams -= 1
            return Self.finishIfReady(&state)
        }
        if let remainder { emit([remainder], channel) }
        resume(finished)
    }

    private func didTerminate(_ status: Int32) {
        let finished = state.withLock { state in
            state.status = status
            return Self.finishIfReady(&state)
        }
        resume(finished)
    }

    private func emit(_ lines: [String], _ channel: OutputChannel) {
        guard let onLine else { return }
        for line in lines {
            let clean = Self.stripANSI(line).trimmingCharacters(in: .whitespaces)
            if !clean.isEmpty { onLine(channel, clean) }
        }
    }

    private func resume(_ finished: (ProcessOutput, [CheckedContinuation<ProcessOutput, Never>])?) {
        guard let (result, waiters) = finished else { return }
        for waiter in waiters { waiter.resume(returning: result) }
    }

    private static func finishIfReady(_ state: inout State) -> (ProcessOutput, [CheckedContinuation<ProcessOutput, Never>])? {
        guard state.result == nil, state.openStreams <= 0, let status = state.status else { return nil }
        let result = ProcessOutput(
            status: status,
            stdout: String(decoding: state.stdout, as: UTF8.self),
            stderr: String(decoding: state.stderr, as: UTF8.self)
        )
        state.result = result
        let waiters = state.waiters
        state.waiters = []
        return (result, waiters)
    }

    private static func extractLines(_ pending: inout Data) -> [String] {
        var lines: [String] = []
        var start = pending.startIndex
        var index = pending.startIndex
        while index < pending.endIndex {
            let byte = pending[index]
            if byte == 0x0A || byte == 0x0D {
                if start < index {
                    lines.append(String(decoding: pending[start..<index], as: UTF8.self))
                }
                start = pending.index(after: index)
            }
            index = pending.index(after: index)
        }
        pending = Data(pending[start...])
        return lines
    }

    private static func stripANSI(_ line: String) -> String {
        line.replacing(/\u{1B}\[[0-9;?]*[A-Za-z]/, with: "")
    }
}
