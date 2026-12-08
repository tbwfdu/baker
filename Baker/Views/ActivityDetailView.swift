import SwiftUI

struct ActivityDetailView: View {
    let activity: Activity
    @Environment(VMStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 16) {
                Image(systemName: activity.symbol)
                    .font(.system(size: 26, weight: .semibold))
                    .frame(width: 56, height: 56)
                    .glassEffect(.regular, in: .circle)
                VStack(alignment: .leading, spacing: 4) {
                    Text(activity.title).font(.title.bold())
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(elapsedText(now: context.date))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        if activity.status == .running {
                            Button("Cancel", systemImage: "stop.fill", role: .destructive) { activity.cancel() }
                                .primaryActionStyle()
                        } else {
                            if activity.status == .succeeded, let name = activity.vmName, store.vm(named: name) != nil {
                                Button("Open \(name)", systemImage: "arrow.right.circle.fill") {
                                    store.selection = .vm(name)
                                }
                                .primaryActionStyle()
                            }
                            Button("Dismiss", systemImage: "xmark") { store.dismissActivity(activity) }
                                .primaryActionStyle()
                        }
                    }
                    .controlSize(.large)
                }
            }
            .padding(22)
            .glassEffect(.regular, in: .rect(cornerRadius: 28))

            VStack(alignment: .leading, spacing: 10) {
                Text(activity.stage)
                    .font(.callout)
                    .foregroundStyle(statusTint == .red ? .red : .secondary)
                    .lineLimit(3)
                    .textSelection(.enabled)
                if activity.status == .running {
                    if let progress = activity.progress {
                        ProgressView(value: progress) {
                            EmptyView()
                        } currentValueLabel: {
                            Text(progress, format: .percent.precision(.fractionLength(0)))
                        }
                    } else {
                        ProgressView().progressViewStyle(.linear)
                    }
                }
            }
            .padding(20)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))

            GlassCard(title: "Output", systemImage: "apple.terminal") {
                Button("Copy", systemImage: "doc.on.doc") { Clipboard.copy(activity.log.plainText) }
                    .cardActionStyle()
            } content: {
                LogView(lines: activity.log.lines)
            }
        }
        .padding(24)
        .navigationTitle(activity.title)
    }

    private var statusTint: Color {
        switch activity.status {
        case .running: .blue
        case .succeeded: .green
        case .failed: .red
        case .cancelled: .gray
        }
    }

    private func elapsedText(now: Date) -> String {
        let end = activity.finishedAt ?? now
        let elapsed = Duration.seconds(end.timeIntervalSince(activity.startedAt))
        let formatted = elapsed.formatted(.time(pattern: .hourMinuteSecond))
        switch activity.status {
        case .running: return "Running for \(formatted)"
        case .succeeded: return "Finished in \(formatted)"
        case .failed: return "Failed after \(formatted)"
        case .cancelled: return "Cancelled after \(formatted)"
        }
    }
}
