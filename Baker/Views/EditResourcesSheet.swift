import SwiftUI

struct EditResourcesSheet: View {
    let vm: VirtualMachine
    @Environment(VMStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var cpu: Int
    @State private var memoryGB: Int
    @State private var width: Int
    @State private var height: Int
    @State private var refit: Bool
    @State private var diskGB: Int

    private let hostCores = ProcessInfo.processInfo.activeProcessorCount
    private let hostMemoryGB = Int(ProcessInfo.processInfo.physicalMemory / 1_073_741_824)

    init(vm: VirtualMachine) {
        self.vm = vm
        _cpu = State(initialValue: max(vm.cpuCount, 1))
        _memoryGB = State(initialValue: max(vm.memoryMB / 1024, 1))
        _width = State(initialValue: vm.config?.display?.width ?? 1024)
        _height = State(initialValue: vm.config?.display?.height ?? 768)
        _refit = State(initialValue: vm.config?.displayRefit ?? false)
        _diskGB = State(initialValue: max(vm.diskGB, 1))
    }

    private var minCPU: Int { max(vm.config?.cpuCountMin ?? 1, 1) }
    private var minMemoryGB: Int { max(vm.memoryMinMB / 1024, 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                OSGlyph(os: vm.os, size: 40)
                VStack(alignment: .leading) {
                    Text("Edit Resources").font(.title2.bold())
                    Text(vm.name).foregroundStyle(.secondary)
                }
            }
            .padding([.horizontal, .top], 24)

            Form {
                Section("Compute") {
                    NumberStepperRow(
                        title: "CPU",
                        subtitle: "Minimum \(minCPU), this Mac has \(hostCores)",
                        value: $cpu,
                        range: minCPU...max(hostCores, minCPU),
                        unit: "cores"
                    )
                    NumberStepperRow(
                        title: "Memory",
                        subtitle: "Minimum \(minMemoryGB) GB, this Mac has \(hostMemoryGB) GB",
                        value: $memoryGB,
                        range: minMemoryGB...max(hostMemoryGB, minMemoryGB),
                        unit: "GB"
                    )
                }
                Section("Display") {
                    ResolutionRow(width: $width, height: $height, os: vm.os)
                    Toggle(isOn: $refit) {
                        Text("Fit display to window")
                        Text("Resizes the guest display when the VM window is resized")
                    }
                }
                Section {
                    NumberStepperRow(
                        title: "Disk size",
                        subtitle: "Currently \(vm.diskGB) GB",
                        value: $diskGB,
                        range: vm.diskGB...4096,
                        step: 10,
                        unit: "GB"
                    )
                } header: {
                    Text("Storage")
                } footer: {
                    SectionNote(text: vm.os == .darwin
                        ? "Disks can only grow. After resizing, expand the APFS container inside the guest (see tart.run/faq)."
                        : "Disks can only grow. After resizing, grow the partition and filesystem inside the guest.")
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .primaryActionStyle()
                Button("Apply") { apply() }
                    .keyboardShortcut(.defaultAction)
                    .primaryActionStyle()
            }
            .padding(24)
        }
        .frame(width: 540)
    }

    private func apply() {
        var changes = ResourceChanges()
        if cpu != vm.cpuCount { changes.cpuCount = cpu }
        if memoryGB * 1024 != vm.memoryMB { changes.memoryMB = memoryGB * 1024 }
        if width != vm.config?.display?.width || height != vm.config?.display?.height {
            changes.display = (width, height)
        }
        if refit != (vm.config?.displayRefit ?? false) { changes.displayRefit = refit }
        if diskGB > vm.diskGB { changes.diskSizeGB = diskGB }
        store.updateResources(vm, changes)
        dismiss()
    }
}
