import SwiftUI

struct SidebarView: View {
    @Environment(VMStore.self) private var store
    @State private var pendingDelete: VirtualMachine?
    @State private var renaming: VirtualMachine?
    @State private var cloning: VirtualMachine?

    var body: some View {
        @Bindable var store = store
        List(selection: $store.selection) {
            Section("Virtual Machines") {
                ForEach(store.vms) { vm in
                    VMRow(vm: vm, isBusy: store.busy.contains(vm.name))
                        .tag(SidebarItem.vm(vm.name))
                        .contextMenu { contextMenu(for: vm) }
                }
            }
            if !store.activities.isEmpty {
                Section("Activity") {
                    ForEach(store.activities) { activity in
                        ActivityRow(activity: activity)
                            .tag(SidebarItem.activity(activity.id))
                            .contextMenu {
                                if activity.status.isFinished {
                                    Button("Remove", systemImage: "xmark") { store.dismissActivity(activity) }
                                } else {
                                    Button("Cancel", systemImage: "stop.circle") { activity.cancel() }
                                }
                            }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            HostSummary()
                .padding(12)
        }
        .confirmationDialog(
            "Delete “\(pendingDelete?.name ?? "")”?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { vm in
            Button("Delete", role: .destructive) { store.delete(vm) }
        } message: { _ in
            Text("The VM's disk and configuration will be permanently removed.")
        }
        .sheet(item: $renaming) { vm in
            NameSheet(
                title: "Rename VM",
                message: "Choose a new name for “\(vm.name)”.",
                actionLabel: "Rename",
                name: vm.name,
                validate: store.validateNewName,
                onCommit: { store.rename(vm, to: $0) }
            )
        }
        .sheet(item: $cloning) { vm in
            NameSheet(
                title: "Clone VM",
                message: "Clones are APFS copy-on-write, so they are fast and share unchanged blocks with “\(vm.name)”.",
                actionLabel: "Clone",
                name: "\(vm.name)-clone",
                validate: store.validateNewName,
                onCommit: { store.clone(vm, as: $0) }
            )
        }
    }

    @ViewBuilder
    private func contextMenu(for vm: VirtualMachine) -> some View {
        if vm.state.isRunning {
            Button("Stop", systemImage: "stop.fill") { store.stop(vm) }
        } else {
            Button("Start", systemImage: "play.fill") { store.start(vm) }
        }
        Divider()
        Button("Clone…", systemImage: "plus.square.on.square") { cloning = vm }
            .disabled(vm.state.isRunning)
        Button("Rename…", systemImage: "pencil") { renaming = vm }
            .disabled(vm.state.isRunning)
        Button("Show in Finder", systemImage: "folder") { store.revealInFinder(vm) }
        Divider()
        Button("Delete…", systemImage: "trash", role: .destructive) { pendingDelete = vm }
            .disabled(vm.state.isRunning)
    }
}

private struct VMRow: View {
    let vm: VirtualMachine
    let isBusy: Bool

    var body: some View {
        HStack(spacing: 10) {
            OSGlyph(os: vm.os, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(vm.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(vm.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if isBusy {
                ProgressView().controlSize(.small)
            } else {
                Circle()
                    .fill(vm.state.color)
                    .frame(width: 8, height: 8)
                    .help(vm.state.label)
            }
        }
        .padding(.vertical, 3)
    }
}

private struct ActivityRow: View {
    let activity: Activity

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: activity.symbol)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(activity.title)
                    .lineLimit(1)
                if activity.status == .running {
                    if let progress = activity.progress {
                        ProgressView(value: progress).controlSize(.small)
                    } else {
                        ProgressView().progressViewStyle(.linear).controlSize(.small)
                    }
                } else {
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(statusColor)
                }
            }
        }
        .padding(.vertical, 3)
    }

    private var statusText: String {
        switch activity.status {
        case .running: "Running"
        case .succeeded: "Completed"
        case .failed: "Failed"
        case .cancelled: "Cancelled"
        }
    }

    private var statusColor: Color {
        switch activity.status {
        case .succeeded: .green
        case .failed: .red
        default: .secondary
        }
    }
}

/// Host capacity at a glance, shown at the foot of the sidebar.
private struct HostSummary: View {
    @Environment(VMStore.self) private var store

    var body: some View {
        HStack(spacing: 14) {
            stat("cpu", "\(ProcessInfo.processInfo.activeProcessorCount)")
            stat("memorychip", "\(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) GB")
            if let free = freeSpace {
                stat("internaldrive", "\(free / 1_000_000_000) GB free")
            }
        }
        .help("Host: CPU cores, memory, free space on the tart volume")
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular, in: .capsule)
    }

    private func stat(_ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .lineLimit(1)
    }

    private var freeSpace: Int64? {
        let url = store.tartHome ?? FileManager.default.homeDirectoryForCurrentUser
        let probe = FileManager.default.fileExists(atPath: url.path) ? url : FileManager.default.homeDirectoryForCurrentUser
        let values = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }
}
