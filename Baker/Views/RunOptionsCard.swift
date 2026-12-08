import SwiftUI
import SystemConfiguration

struct RunOptionsCard: View {
    let vm: VirtualMachine
    /// Chosen by the parent from the available width; measuring here would feed back into itself.
    let isWide: Bool
    @Environment(VMStore.self) private var store

    private var options: Binding<RunOptions> {
        Binding(
            get: { store.runOptions[vm.name] },
            set: { store.runOptions[vm.name] = $0 }
        )
    }

    var body: some View {
        GlassCard(title: "Run Options", systemImage: "slider.horizontal.3") {
            if vm.state.isRunning {
                Text("Changes apply on next start")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } content: {
            let layout = isWide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 28))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
            layout {
                displayAndNetwork
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                Divider()
                sharingAndDevices
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    // MARK: Display & network

    private var displayAndNetwork: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Display").font(.subheadline.weight(.semibold))
                Picker("Display", selection: options.display) {
                    ForEach(RunOptions.DisplayMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(options.wrappedValue.display.help)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Networking").font(.subheadline.weight(.semibold))
                Picker("Networking", selection: options.network) {
                    ForEach(RunOptions.NetworkMode.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .fixedSize()

                switch options.wrappedValue.network {
                case .bridged:
                    Picker("Interface", selection: options.bridgedInterface) {
                        ForEach(NetworkInterfaces.bridgeable(including: options.wrappedValue.bridgedInterface)) { iface in
                            Text(iface.label).tag(iface.bsdName)
                        }
                    }
                    .fixedSize()
                    Text("IP lookup uses the ARP table, so the guest must generate some traffic first.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .softnet:
                    TextField("Allow CIDRs (optional), e.g. 192.168.0.0/24", text: options.softnetAllow)
                        .textFieldStyle(.roundedBorder)
                    Text("Softnet isolates the VM to globally routable addresses unless CIDRs are allowed. Requires the softnet binary.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .hostOnly:
                    Text("The VM can only talk to the host.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .shared:
                    EmptyView()
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Devices").font(.subheadline.weight(.semibold))
                Toggle("Clipboard sharing", isOn: options.clipboard)
                    .help(vm.os == .linux ? "Requires spice-vdagent in the guest." : "Requires tart-guest-agent in the guest.")
                Toggle("Audio", isOn: options.audio)
                    .disabled(options.wrappedValue.suspendable)
                Toggle("Nested virtualization", isOn: options.nested)
                Toggle("Suspendable (disables audio and entropy devices)", isOn: options.suspendable)
                Toggle("Capture system keys (⌘-Tab etc.)", isOn: options.captureSystemKeys)
                if vm.os == .linux {
                    HStack {
                        Toggle("Rosetta, tag", isOn: options.rosetta)
                        TextField("rosetta", text: options.rosettaTag)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 110)
                            .disabled(!options.wrappedValue.rosetta)
                    }
                }
            }
            .toggleStyle(.checkbox)
        }
    }

    // MARK: Shared folders

    private var sharingAndDevices: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Shared Folders").font(.subheadline.weight(.semibold))
                Spacer()
                Button("Add Folder", systemImage: "folder.badge.plus") {
                    if let url = Panels.chooseFile(title: "Share Folder with VM", types: [], directories: true) {
                        store.runOptions[vm.name].sharedDirectories.append(
                            .init(name: url.lastPathComponent, path: url.path)
                        )
                    }
                }
                .cardActionStyle()
            }

            let dirs = options.wrappedValue.sharedDirectories
            if dirs.isEmpty {
                Text("No shared folders.")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
            } else {
                ForEach(dirs) { dir in
                    SharedFolderRow(vmName: vm.name, id: dir.id)
                }
            }
            Text(vm.os == .darwin
                ? "macOS guests mount shares automatically at /Volumes/My Shared Files."
                : "Linux guests: mount -t virtiofs com.apple.virtio-fs.automount /mnt/shared (or the custom tag).")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct SharedFolderRow: View {
    let vmName: String
    let id: UUID
    @Environment(VMStore.self) private var store

    private var dir: Binding<RunOptions.SharedDirectory> {
        Binding {
            store.runOptions[vmName].sharedDirectories.first { $0.id == id }
                ?? .init(name: "", path: "")
        } set: { newValue in
            guard let index = store.runOptions[vmName].sharedDirectories.firstIndex(where: { $0.id == id }) else { return }
            store.runOptions[vmName].sharedDirectories[index] = newValue
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Toggle("Enabled", isOn: dir.enabled)
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                Image(systemName: "folder.fill").foregroundStyle(.secondary)
                Text(dir.wrappedValue.path)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .help(dir.wrappedValue.path)
                Spacer()
                Button {
                    store.runOptions[vmName].sharedDirectories.removeAll { $0.id == id }
                } label: {
                    Image(systemName: "minus.circle.fill")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                TextField("Name", text: dir.name)
                    .frame(width: 120)
                TextField("Mount tag (optional)", text: dir.tag)
                Toggle("Read-only", isOn: dir.readOnly)
                    .toggleStyle(.checkbox)
            }
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
            .padding(.leading, 26)
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
    }
}

// MARK: - Host interfaces

struct NetworkInterfaceInfo: Identifiable, Hashable {
    var bsdName: String
    var displayName: String
    var id: String { bsdName }
    var label: String { displayName == bsdName ? bsdName : "\(displayName) (\(bsdName))" }
}

enum NetworkInterfaces {
    static func bridgeable(including current: String) -> [NetworkInterfaceInfo] {
        var result: [NetworkInterfaceInfo] = []
        if let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] {
            for iface in all {
                guard let bsd = SCNetworkInterfaceGetBSDName(iface) as String? else { continue }
                let name = (SCNetworkInterfaceGetLocalizedDisplayName(iface) as String?) ?? bsd
                result.append(NetworkInterfaceInfo(bsdName: bsd, displayName: name))
            }
        }
        if !current.isEmpty, !result.contains(where: { $0.bsdName == current }) {
            result.insert(NetworkInterfaceInfo(bsdName: current, displayName: current), at: 0)
        }
        return result
    }
}
