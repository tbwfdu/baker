import SwiftUI

struct VMDetailView: View {
    let vm: VirtualMachine
    @Environment(VMStore.self) private var store
    @Namespace private var glass
    @State private var editingResources = false
    @State private var renaming: VirtualMachine?
    @State private var cloning: VirtualMachine?
    @State private var confirmDelete = false
    @State private var availableWidth: CGFloat = 0

    private var session: RunSession? { store.sessions[vm.name] }
    private var isBusy: Bool { store.busy.contains(vm.name) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if store.runOptions[vm.name].installerAttached {
                    InstallerBanner(vm: vm)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 18, alignment: .top)], spacing: 18) {
                    ResourcesCard(vm: vm, onEdit: { editingResources = true })
                    NetworkCard(vm: vm)
                    StorageCard(vm: vm)
                }
                RunOptionsCard(vm: vm, isWide: availableWidth >= 1080)
                if let session {
                    ConsoleCard(session: session)
                }
            }
            .padding(24)
            .frame(maxWidth: 1200)
            .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
        .navigationTitle(vm.name)
        .navigationSubtitle(vm.summary)
        .sheet(isPresented: $editingResources) {
            EditResourcesSheet(vm: vm)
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
        .confirmationDialog("Delete “\(vm.name)”?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { store.delete(vm) }
        } message: {
            Text("The VM's disk and configuration will be permanently removed.")
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 18) {
            OSGlyph(os: vm.os, size: 64)
            VStack(alignment: .leading, spacing: 6) {
                Text(vm.name)
                    .font(.largeTitle.bold())
                    .lineLimit(1)
                HStack(spacing: 10) {
                    StatusBadge(state: vm.state, isBusy: isBusy)
                    Text("\(vm.os.displayName) · \(vm.config?.arch ?? "arm64")")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let accessed = vm.accessed {
                        Text("Last used \(accessed, format: .relative(presentation: .named))")
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 12)
            controls
        }
        .padding(22)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
    }

    private var controls: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                if vm.state.isRunning {
                    Button(role: .destructive) {
                        store.stop(vm)
                    } label: {
                        Label("Stop", systemImage: "stop.fill")
                    }
                    .primaryActionStyle()
                    .glassEffectID("primary", in: glass)
                    .help("Gracefully shut down the guest")

                    if session?.suspendable ?? store.runOptions[vm.name].suspendable {
                        Button {
                            store.suspend(vm)
                        } label: {
                            Label("Suspend", systemImage: "pause.fill")
                        }
                        .primaryActionStyle()
                        .glassEffectID("secondary", in: glass)
                    }
                } else {
                    Button {
                        store.start(vm)
                    } label: {
                        Label(vm.state == .suspended ? "Resume" : "Start", systemImage: "play.fill")
                    }
                    .primaryActionStyle()
                    .glassEffectID("primary", in: glass)
                }

                Menu {
                    if vm.state.isRunning {
                        Button("Force Stop", systemImage: "xmark.octagon") { store.forceStop(vm) }
                        Divider()
                    } else {
                        if vm.os == .darwin {
                            Button("Start in Recovery Mode", systemImage: "lifepreserver") {
                                store.start(vm, recovery: true)
                            }
                        }
                        Button("Start Headless", systemImage: "eye.slash") {
                            store.start(vm, displayOverride: .headless)
                        }
                        Button("Start with VZ VNC", systemImage: "display") {
                            store.start(vm, displayOverride: .vncExperimental)
                        }
                        Divider()
                    }
                    Button("Clone…", systemImage: "plus.square.on.square") { cloning = vm }
                        .disabled(vm.state.isRunning)
                    Button("Rename…", systemImage: "pencil") { renaming = vm }
                        .disabled(vm.state.isRunning)
                    Button("Show in Finder", systemImage: "folder") { store.revealInFinder(vm) }
                    Divider()
                    Button("Delete…", systemImage: "trash", role: .destructive) { confirmDelete = true }
                        .disabled(vm.state.isRunning)
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 18)
                }
                .menuIndicator(.hidden)
                .menuStyle(.button)
                .primaryActionStyle()
                .glassEffectID("more", in: glass)
            }
            .controlSize(.large)
            .disabled(isBusy)
        }
        .animation(.smooth(duration: 0.35), value: vm.state)
    }
}

// MARK: - Installer banner

private struct InstallerBanner: View {
    let vm: VirtualMachine
    @Environment(VMStore.self) private var store

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "opticaldisc.fill")
                .font(.title2)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Installer attached").font(.headline)
                Text("The VM boots from the installer ISO. Once the OS is installed and the VM is shut down, detach it to boot from the disk.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Detach Installer", systemImage: "eject") {
                store.runOptions[vm.name].disks.removeAll { $0.isInstaller }
            }
            .cardActionStyle()
            .disabled(vm.state.isRunning)
        }
        .padding(18)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }
}

// MARK: - Resources

private struct ResourcesCard: View {
    let vm: VirtualMachine
    let onEdit: () -> Void

    var body: some View {
        GlassCard(title: "Resources", systemImage: "cpu") {
            Button("Edit", systemImage: "slider.horizontal.3", action: onEdit)
                .cardActionStyle()
                .disabled(vm.state.isRunning)
                .help(vm.state.isRunning ? "Stop the VM to change its resources" : "Change CPU, memory, display and disk size")
        } content: {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                InfoRow("CPU", cpuText)
                InfoRow("Memory", memoryText)
                InfoRow("Display", displayText)
                InfoRow("Architecture", vm.config?.arch ?? "Data unavailable")
            }
        }
    }

    private var cpuText: String {
        guard vm.cpuCount > 0 else { return "Data unavailable" }
        let min = vm.config?.cpuCountMin.map { " (min \($0))" } ?? ""
        return "\(vm.cpuCount) cores\(min)"
    }

    private var memoryText: String {
        guard vm.memoryMB > 0 else { return "Data unavailable" }
        let min = vm.memoryMinMB > 0 ? " (min \(Format.memory(mb: vm.memoryMinMB)))" : ""
        return Format.memory(mb: vm.memoryMB) + min
    }

    private var displayText: String {
        guard let display = vm.config?.display else { return "Data unavailable" }
        let refit = (vm.config?.displayRefit ?? false) ? " · auto-fit" : ""
        return "\(display.width)×\(display.height)\(display.unit.map { " \($0)" } ?? "")\(refit)"
    }
}

// MARK: - Network

private struct NetworkCard: View {
    let vm: VirtualMachine
    @Environment(VMStore.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        let options = store.runOptions[vm.name]
        let ip = store.ipAddresses[vm.name]
        GlassCard(title: "Network", systemImage: "network") {
            Menu {
                Button("Generate New MAC Address") { store.randomizeMAC(vm) }
                if vm.os == .darwin {
                    Button("Generate New Serial Number") { store.randomizeSerial(vm) }
                }
            } label: {
                Label("Regenerate", systemImage: "dice")
            }
            .menuIndicator(.hidden)
            .menuStyle(.button)
            .cardActionStyle()
            .disabled(vm.state.isRunning)
            .help("Regenerate hardware identifiers (VM must be stopped)")
        } content: {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                InfoRow("Mode", options.network == .bridged ? "Bridged (\(options.bridgedInterface))" : options.network.label)
                InfoRow("MAC", vm.config?.macAddress ?? "Data unavailable")
                InfoRow("IP address") {
                    if let ip {
                        Text(ip).monospaced()
                    } else if vm.state.isRunning {
                        Button("Resolve", systemImage: "magnifyingglass") { store.resolveIP(for: vm.name, wait: 10) }
                            .cardActionStyle()
                    } else {
                        Text("Not running").foregroundStyle(.tertiary)
                    }
                }
            }
            if let ip {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button("Copy IP", systemImage: "doc.on.doc") { Clipboard.copy(ip) }
                        Button("Screen Sharing", systemImage: "rectangle.on.rectangle") {
                            if let url = URL(string: "vnc://\(ip)") { openURL(url) }
                        }
                        Button("Copy SSH", systemImage: "terminal") { Clipboard.copy("ssh \(ip)") }
                    }
                    .cardActionStyle()
                }
            }
        }
        .task(id: vm.state) {
            if vm.state.isRunning, store.ipAddresses[vm.name] == nil {
                store.resolveIP(for: vm.name)
            }
        }
    }
}

// MARK: - Storage

private struct StorageCard: View {
    let vm: VirtualMachine
    @Environment(VMStore.self) private var store

    var body: some View {
        @Bindable var runOptions = store.runOptions
        GlassCard(title: "Storage", systemImage: "internaldrive") {
            Button("Attach", systemImage: "plus") {
                if let url = Panels.chooseFile(title: "Attach Disk Image", types: []) {
                    runOptions[vm.name].disks.append(.init(path: url.path, readOnly: url.pathExtension.lowercased() == "iso"))
                }
            }
            .cardActionStyle()
            .help("Attach an extra disk image or ISO on next start")
        } content: {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                InfoRow("Capacity", "\(vm.diskGB) GB")
                InfoRow("On disk", Format.gigabytes(vm.sizeOnDiskGB))
                InfoRow("Format", (vm.config?.diskFormat ?? "raw").uppercased())
            }
            let disks = runOptions[vm.name].disks
            if !disks.isEmpty {
                Divider()
                ForEach(disks) { disk in
                    HStack(spacing: 8) {
                        Image(systemName: disk.isInstaller ? "opticaldisc" : "externaldrive")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(disk.fileName).lineLimit(1).truncationMode(.middle)
                            Text(disk.readOnly ? "Read-only" : "Read-write")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("Enabled", isOn: binding(for: disk.id, \.enabled))
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .labelsHidden()
                        Button {
                            runOptions[vm.name].disks.removeAll { $0.id == disk.id }
                        } label: {
                            Image(systemName: "minus.circle.fill")
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                    }
                    .help(disk.path)
                }
            }
        }
    }

    private func binding(for id: UUID, _ keyPath: WritableKeyPath<RunOptions.AttachedDisk, Bool>) -> Binding<Bool> {
        Binding {
            store.runOptions[vm.name].disks.first { $0.id == id }?[keyPath: keyPath] ?? false
        } set: { value in
            guard let index = store.runOptions[vm.name].disks.firstIndex(where: { $0.id == id }) else { return }
            store.runOptions[vm.name].disks[index][keyPath: keyPath] = value
        }
    }
}

// MARK: - Console

private struct ConsoleCard: View {
    let session: RunSession

    var body: some View {
        GlassCard(title: "tart run", systemImage: "apple.terminal") {
            HStack(spacing: 8) {
                if session.isActive {
                    Label("Live", systemImage: "dot.radiowaves.left.and.right")
                        .font(.caption)
                        .foregroundStyle(.green)
                } else if let status = session.exitStatus {
                    Text("Exited (\(status))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Copy", systemImage: "doc.on.doc") {
                    Clipboard.copy(session.log.plainText)
                }
                .cardActionStyle()
            }
        } content: {
            LogView(lines: session.log.lines, minHeight: 160)
                .frame(maxHeight: 260)
        }
    }
}
