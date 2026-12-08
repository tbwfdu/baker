import SwiftUI

@main
struct BakerApp: App {
    @State private var store = VMStore()

    init() {
        UserDefaults.standard.register(defaults: ["pollInterval": 3.0])
    }

    var body: some Scene {
        WindowGroup("Baker", id: "main") {
            ContentView()
                .environment(store)
                .frame(minWidth: 960, minHeight: 640)
                .task { store.startMonitoring() }
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Virtual Machine…") { store.isPresentingCreate = true }
                    .keyboardShortcut("n")
                    .disabled(store.tartMissing)
            }
            CommandGroup(after: .toolbar) {
                Button("Refresh") { Task { await store.refresh() } }
                    .keyboardShortcut("r")
            }
        }

        Settings {
            SettingsView()
                .environment(store)
        }
    }
}
