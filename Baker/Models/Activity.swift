import Foundation

/// A rolling, capped log of output lines.
struct LogBuffer {
    struct Line: Identifiable, Hashable {
        let id: Int
        let text: String
        let isError: Bool
    }

    private(set) var lines: [Line] = []
    private var nextID = 0
    var limit = 2_000

    mutating func append(_ text: String, isError: Bool = false) {
        lines.append(Line(id: nextID, text: text, isError: isError))
        nextID += 1
        if lines.count > limit { lines.removeFirst(lines.count - limit) }
    }

    var plainText: String { lines.map(\.text).joined(separator: "\n") }
}

/// A long-running tart operation such as creating or cloning a VM.
@Observable
final class Activity: Identifiable {
    enum Status: Equatable {
        case running
        case succeeded
        case failed(String)
        case cancelled

        var isFinished: Bool { self != .running }
    }

    let id = UUID()
    let title: String
    let symbol: String
    let vmName: String?
    let startedAt = Date()
    private(set) var finishedAt: Date?
    private(set) var status: Status = .running
    private(set) var log = LogBuffer()
    /// 0...1 when tart reports a percentage.
    private(set) var progress: Double?
    private(set) var stage: String = "Starting…"
    var task: Task<Void, Never>?

    init(title: String, symbol: String, vmName: String?) {
        self.title = title
        self.symbol = symbol
        self.vmName = vmName
    }

    func ingest(_ line: String, isError: Bool = false) {
        if let match = line.firstMatch(of: /(\d{1,3}(?:\.\d+)?)\s?%/), let value = Double(match.1), value <= 100 {
            progress = value / 100
            // Progress bars redraw constantly; keep only the latest one in the log.
            if let last = log.lines.last, last.text.contains("%") {
                var trimmed = log
                trimmed.replaceLast(with: line)
                log = trimmed
                return
            }
        } else {
            stage = line
        }
        log.append(line, isError: isError)
    }

    func note(_ line: String) {
        stage = line
        log.append(line)
    }

    func finish(_ status: Status) {
        guard !self.status.isFinished else { return }
        self.status = status
        finishedAt = Date()
        switch status {
        case .succeeded:
            progress = 1
            stage = "Completed"
        case let .failed(message): stage = message
        case .cancelled: stage = "Cancelled"
        case .running: break
        }
    }

    func cancel() {
        task?.cancel()
    }
}

extension LogBuffer {
    mutating func replaceLast(with text: String) {
        guard let last = lines.popLast() else { return }
        lines.append(Line(id: last.id, text: text, isError: last.isError))
    }
}
