import SwiftUI

struct ContentView: View {
    @Environment(VMStore.self) private var store

    var body: some View {
        @Bindable var store = store
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 230, ideal: 260, max: 340)
        } detail: {
            DetailRouter()
                .navigationSplitViewColumnWidth(min: 680, ideal: 900)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await store.refresh() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .help("Refresh the VM list")
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) {
                Button {
                    store.isPresentingCreate = true
                } label: {
                    Label("New VM", systemImage: "plus")
                }
                .disabled(store.tartMissing)
                .help("Create a virtual machine from an IPSW or Linux ISO")
            }
        }
        .sheet(isPresented: $store.isPresentingCreate) {
            CreateVMSheet()
        }
        .alert(
            store.presentedError?.title ?? "",
            isPresented: Binding(
                get: { store.presentedError != nil },
                set: { if !$0 { store.presentedError = nil } }
            ),
            presenting: store.presentedError
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error.message)
        }
    }
}

private struct DetailRouter: View {
    @Environment(VMStore.self) private var store

    var body: some View {
        switch store.selection {
        case let .vm(name):
            if let vm = store.vm(named: name) {
                VMDetailView(vm: vm)
                    .id(vm.name)
            } else {
                placeholder
            }
        case let .activity(id):
            if let activity = store.activities.first(where: { $0.id == id }) {
                ActivityDetailView(activity: activity)
            } else {
                placeholder
            }
        case nil:
            placeholder
        }
    }

    @ViewBuilder
    private var placeholder: some View {
        ZStack {
            if store.tartMissing {
                ContentUnavailableView {
                    Label("Tart Not Found", systemImage: "exclamationmark.triangle")
                } description: {
                    Text("Baker drives the tart CLI. Install it with Homebrew (brew install cirruslabs/cli/tart), or point Baker at it in Settings.")
                } actions: {
                    SettingsLink { Text("Open Settings") }
                        .primaryActionStyle()
                }
            } else if !store.hasLoaded {
                ProgressView()
            } else if store.vms.isEmpty {
                ContentUnavailableView {
                    Label("No Virtual Machines", systemImage: "macwindow.badge.plus")
                } description: {
                    Text("Create a macOS VM from an IPSW restore image, or a Linux VM from an installer ISO.")
                } actions: {
                    Button("New Virtual Machine…") { store.isPresentingCreate = true }
                        .primaryActionStyle()
                }
            } else {
                ContentUnavailableView("Select a Virtual Machine", systemImage: "sidebar.left")
            }
        }
    }
}
