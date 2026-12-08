import SwiftUI

struct SettingsView: View {
    @Environment(VMStore.self) private var store
    @AppStorage(TartEnvironment.executableKey) private var executablePath = ""
    @AppStorage(TartEnvironment.homeKey) private var homePath = ""
    @AppStorage("pollInterval") private var pollInterval = 3.0

    var body: some View {
        Form {
            Section {
                LabeledContent("Status") {
                    if store.tartMissing {
                        Label("Not found", systemImage: "xmark.octagon.fill").foregroundStyle(.red)
                    } else {
                        Label(store.tartVersion.map { "tart \($0)" } ?? "Found", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                    }
                }
                HStack {
                    TextField("Executable", text: $executablePath, prompt: Text("Auto-detect (/opt/homebrew/bin/tart)"))
                    Button("Choose…", systemImage: "folder") {
                        if let url = Panels.chooseFile(title: "Locate tart", types: []) {
                            executablePath = url.path
                        }
                    }
                    .cardActionStyle()
                }
                HStack {
                    TextField("TART_HOME", text: $homePath, prompt: Text("Default (~/.tart)"))
                    Button("Choose…", systemImage: "folder") {
                        if let url = Panels.chooseFile(title: "Choose TART_HOME", types: [], directories: true) {
                            homePath = url.path
                        }
                    }
                    .cardActionStyle()
                }
            } header: {
                Text("Tart")
            } footer: {
                Text("Install with: brew install cirruslabs/cli/tart")
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Section("Refresh") {
                Picker("Poll VM state every", selection: $pollInterval) {
                    Text("2 seconds").tag(2.0)
                    Text("3 seconds").tag(3.0)
                    Text("5 seconds").tag(5.0)
                    Text("10 seconds").tag(10.0)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .onChange(of: executablePath) { reload() }
        .onChange(of: homePath) { reload() }
    }

    private func reload() {
        store.reloadEnvironment()
        Task { await store.refresh() }
    }
}
