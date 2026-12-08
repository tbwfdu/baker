import UniformTypeIdentifiers
import SwiftUI

struct CreateVMSheet: View {
    @Environment(VMStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var os: GuestOS = .darwin
    @State private var name = ""
    @State private var useLatestIPSW = false
    @State private var ipswFile: URL?
    @State private var isoFile: URL?
    @State private var diskGB = 80
    @State private var diskFormat: CreateRequest.DiskFormat = .asif
    @State private var cpu = 4
    @State private var memoryGB = 8
    @State private var width = 1440
    @State private var height = 900
    @State private var startAfterCreate = true

    private let hostCores = ProcessInfo.processInfo.activeProcessorCount
    private let hostMemoryGB = Int(ProcessInfo.processInfo.physicalMemory / 1_073_741_824)

    private var nameError: String? { store.validateNewName(name) }

    private var sourceError: String? {
        switch os {
        case .darwin: (useLatestIPSW || ipswFile != nil) ? nil : "Choose an IPSW restore image."
        case .linux: isoFile == nil ? "Choose an installer ISO." : nil
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Form {
                Section {
                    TextField("Name", text: $name, prompt: Text(os == .darwin ? "macos-tahoe" : "ubuntu-24-04"))
                } header: {
                    Text("General")
                } footer: {
                    if let nameError, !name.isEmpty {
                        SectionNote(text: nameError, isWarning: true)
                    } else {
                        SectionNote(text: "Letters, numbers and dashes. This is the name tart uses on the command line.")
                    }
                }

                if os == .darwin { macOSSource } else { linuxSource }

                Section("Resources") {
                    NumberStepperRow(
                        title: "CPU",
                        subtitle: "This Mac has \(hostCores) cores",
                        value: $cpu,
                        range: 1...max(hostCores, 1),
                        unit: "cores"
                    )
                    NumberStepperRow(
                        title: "Memory",
                        subtitle: "This Mac has \(hostMemoryGB) GB",
                        value: $memoryGB,
                        range: 1...max(hostMemoryGB, 1),
                        unit: "GB"
                    )
                    ResolutionRow(width: $width, height: $height, os: os)
                }

                Section {
                    NumberStepperRow(
                        title: "Disk size",
                        subtitle: "Sparse: only used space is allocated",
                        value: $diskGB,
                        range: 20...4096,
                        step: 10,
                        unit: "GB"
                    )
                    Picker("Disk format", selection: $diskFormat) {
                        ForEach(CreateRequest.DiskFormat.allCases) { Text($0.label).tag($0) }
                    }
                } header: {
                    Text("Storage")
                } footer: {
                    SectionNote(text: "Disks can be grown later, but never shrunk.")
                }

                Section {
                    Toggle(isOn: $startAfterCreate) {
                        Text(os == .darwin ? "Start when ready" : "Boot installer when ready")
                        Text(os == .darwin ? "Opens the VM window for Setup Assistant" : "Opens the VM window with the ISO attached")
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            footer
        }
        .frame(width: 580, height: 780)
        .onChange(of: os) { _, newValue in applyDefaults(for: newValue) }
    }

    // MARK: Sections

    private var header: some View {
        VStack(spacing: 14) {
            Text("New Virtual Machine")
                .font(.title2.bold())
            Picker("Guest OS", selection: $os.animation(.smooth)) {
                ForEach(GuestOS.allCases) { option in
                    Label(option.displayName, systemImage: option.symbol).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 280)
            .controlSize(.large)
        }
        .padding(.top, 24)
        .padding(.bottom, 8)
    }

    private var macOSSource: some View {
        Section {
            Picker("Source", selection: $useLatestIPSW) {
                Text("Local IPSW file").tag(false)
                Text("Latest supported (download)").tag(true)
            }
            if !useLatestIPSW {
                FileChooserRow(
                    title: "IPSW file",
                    url: $ipswFile,
                    panelTitle: "Choose IPSW Restore Image",
                    types: Panels.ipswTypes
                )
            }
        } header: {
            Text("Restore Image")
        } footer: {
            SectionNote(text: useLatestIPSW
                ? "Tart downloads the newest IPSW this Mac supports (about 15 GB) and caches it."
                : "The guest's macOS version can't be newer than this Mac's.")
        }
    }

    private var linuxSource: some View {
        Section {
            FileChooserRow(
                title: "Installer ISO",
                url: $isoFile,
                panelTitle: "Choose Linux Installer ISO",
                types: Panels.isoTypes
            )
        } header: {
            Text("Installer")
        } footer: {
            SectionNote(text: "Use an arm64 (aarch64) ISO. It's attached read-only; detach it after installation.")
        }
    }

    private var footer: some View {
        HStack {
            if let error = sourceError {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Cancel", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
                .primaryActionStyle()
            Button("Create") { create() }
                .keyboardShortcut(.defaultAction)
                .primaryActionStyle()
                .disabled(nameError != nil || sourceError != nil)
        }
        .controlSize(.large)
        .padding(24)
    }

    // MARK: Actions

    private func applyDefaults(for os: GuestOS) {
        switch os {
        case .darwin:
            diskGB = max(diskGB, 80)
            memoryGB = min(8, hostMemoryGB)
            (width, height) = (1440, 900)
        case .linux:
            if diskGB == 80 { diskGB = 50 }
            memoryGB = min(4, hostMemoryGB)
            (width, height) = (1280, 800)
        }
    }

    private func create() {
        let request = CreateRequest(
            name: name.trimmingCharacters(in: .whitespaces),
            os: os,
            ipsw: useLatestIPSW ? .latest : .file(ipswFile ?? URL(fileURLWithPath: "/")),
            installerISO: os == .linux ? isoFile : nil,
            diskSizeGB: diskGB,
            diskFormat: diskFormat,
            cpuCount: cpu,
            memoryMB: memoryGB * 1024,
            displayWidth: width,
            displayHeight: height,
            startAfterCreate: startAfterCreate
        )
        store.create(request)
        dismiss()
    }
}
