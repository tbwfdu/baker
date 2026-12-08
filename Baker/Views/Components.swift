import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Glass card

/// A titled Liquid Glass panel used throughout the detail view.
struct GlassCard<Accessory: View, Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Label(title, systemImage: systemImage)
                    .font(.headline)
                    .labelStyle(.titleAndIcon)
                Spacer(minLength: 8)
                accessory
            }
            content
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }
}

extension GlassCard where Accessory == EmptyView {
    init(title: String, systemImage: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.accessory = EmptyView()
        self.content = content()
    }
}

/// Label/value row for cards.
struct InfoRow<Value: View>: View {
    let label: String
    let value: Value

    init(_ label: String, @ViewBuilder value: () -> Value) {
        self.label = label
        self.value = value()
    }

    var body: some View {
        GridRow {
            Text(label)
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.leading)
            value
                .gridColumnAlignment(.leading)
                .textSelection(.enabled)
        }
    }
}

extension InfoRow where Value == Text {
    init(_ label: String, _ value: String) {
        self.label = label
        self.value = Text(value).monospacedDigit()
    }
}

// MARK: - Status

extension VMState {
    var color: Color {
        switch self {
        case .running: .green
        case .stopped: .secondary
        case .suspended: .orange
        case .other: .yellow
        }
    }
}

struct StatusBadge: View {
    let state: VMState
    var isBusy = false

    var body: some View {
        HStack(spacing: 6) {
            if isBusy {
                ProgressView().controlSize(.mini)
            } else {
                Circle()
                    .fill(state.color)
                    .frame(width: 8, height: 8)
            }
            Text(isBusy ? "Working…" : state.label)
                .font(.callout.weight(.medium))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: .capsule)
    }
}

struct OSGlyph: View {
    let os: GuestOS
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: os.symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: size, height: size)
            .glassEffect(.regular, in: .rect(cornerRadius: size * 0.28))
    }
}

// MARK: - Log view

struct LogView: View {
    let lines: [LogBuffer.Line]
    var minHeight: CGFloat = 180

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(lines) { line in
                        Text(line.text)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(line.isError ? AnyShapeStyle(.orange) : AnyShapeStyle(.primary))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(line.id)
                    }
                }
                .textSelection(.enabled)
                .padding(12)
            }
            .frame(minHeight: minHeight)
            .background(.black.opacity(0.18), in: .rect(cornerRadius: 14))
            .onChange(of: lines.last?.id) { _, last in
                guard let last else { return }
                proxy.scrollTo(last, anchor: .bottom)
            }
            .overlay {
                if lines.isEmpty {
                    Text("No output yet")
                        .font(.callout)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }
}

// MARK: - Helpers

enum Panels {
    static func chooseFile(title: String, types: [UTType], directories: Bool = false) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = !directories
        panel.canChooseDirectories = directories
        panel.canCreateDirectories = directories
        panel.allowsMultipleSelection = false
        if !types.isEmpty { panel.allowedContentTypes = types }
        return panel.runModal() == .OK ? panel.url : nil
    }

    static var isoTypes: [UTType] {
        [UTType(filenameExtension: "iso"), UTType(filenameExtension: "img"), .diskImage].compactMap { $0 }
    }

    static var ipswTypes: [UTType] {
        [UTType(filenameExtension: "ipsw")].compactMap { $0 }
    }
}

enum Clipboard {
    static func copy(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }
}

/// Simple single-field sheet used for rename and clone.
struct NameSheet: View {
    let title: String
    let message: String
    let actionLabel: String
    @State var name: String
    let validate: (String) -> String?
    let onCommit: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let error = validate(name)
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title2.bold())
            Text(message).foregroundStyle(.secondary)
            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit { commit(error) }
            if let error, !name.isEmpty {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .primaryActionStyle()
                Button(actionLabel) { commit(error) }
                    .keyboardShortcut(.defaultAction)
                    .primaryActionStyle()
                    .disabled(error != nil)
            }
        }
        .padding(24)
        .frame(width: 420)
    }

    private func commit(_ error: String?) {
        guard error == nil else { return }
        onCommit(name.trimmingCharacters(in: .whitespaces))
        dismiss()
    }
}

// MARK: - Button styles

extension View {
    /// Primary actions: VM and activity headers, sheet footers, empty states.
    func primaryActionStyle() -> some View {
        buttonStyle(.glass)
            .controlSize(.large)
            .labelStyle(.titleAndIcon)
    }

    /// Secondary actions inside cards, banners and form rows.
    func cardActionStyle() -> some View {
        buttonStyle(.glass)
            .controlSize(.regular)
            .labelStyle(.titleAndIcon)
    }
}
