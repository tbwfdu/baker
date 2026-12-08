import SwiftUI
import UniformTypeIdentifiers

// Shared rows for grouped forms. Every row keeps its label on the leading edge and its
// controls in one trailing column: [field][unit][stepper or menu].

private enum RowMetrics {
    static let fieldWidth: CGFloat = 64
    static let unitWidth: CGFloat = 42
    static let controlWidth: CGFloat = 24
}

/// Right-aligned integer field that clamps to a range when committed.
struct NumberField: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        TextField(title, value: $value, format: .number.grouping(.never))
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(width: RowMetrics.fieldWidth)
            .onChange(of: value) { _, newValue in
                let clamped = min(max(newValue, range.lowerBound), range.upperBound)
                if clamped != newValue { value = clamped }
            }
    }
}

/// Label (with optional subtitle) on the left; editable number, unit and stepper on the right.
struct NumberStepperRow: View {
    let title: String
    var subtitle: String?
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1
    var unit = ""

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                NumberField(title: title, value: $value, range: range)
                UnitLabel(text: unit)
                Stepper(title, value: $value, in: range, step: step)
                    .labelsHidden()
                    .frame(width: RowMetrics.controlWidth)
            }
        } label: {
            Text(title)
            if let subtitle { Text(subtitle) }
        }
    }
}

/// Width × height fields with a presets menu.
struct ResolutionRow: View {
    @Binding var width: Int
    @Binding var height: Int
    let os: GuestOS

    private static let presets: [(width: Int, height: Int)] = [
        (1024, 768), (1280, 800), (1440, 900), (1680, 1050),
        (1920, 1080), (1920, 1200), (2560, 1440),
    ]

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                NumberField(title: "Width", value: $width, range: 640...7680)
                Text("×").foregroundStyle(.secondary)
                NumberField(title: "Height", value: $height, range: 480...4320)
                UnitLabel(text: os == .darwin ? "pt" : "px")
                Menu {
                    ForEach(Self.presets, id: \.width) { preset in
                        Button("\(preset.width) × \(preset.height)") {
                            width = preset.width
                            height = preset.height
                        }
                    }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.semibold))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: RowMetrics.controlWidth)
                .help("Common resolutions")
            }
        } label: {
            Text("Resolution")
            Text(os == .darwin ? "Points; Retina scaling is applied" : "Pixels")
        }
    }
}

/// A file selection row: label on the left, file name and Choose button on the right.
struct FileChooserRow: View {
    let title: String
    @Binding var url: URL?
    let panelTitle: String
    let types: [UTType]

    var body: some View {
        LabeledContent {
            HStack(spacing: 10) {
                Text(url?.lastPathComponent ?? "None selected")
                    .foregroundStyle(url == nil ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(url?.path ?? "")
                Button(url == nil ? "Choose…" : "Change…", systemImage: "folder") {
                    if let picked = Panels.chooseFile(title: panelTitle, types: types) { url = picked }
                }
                .cardActionStyle()
            }
        } label: {
            Text(title)
            if let url {
                Text(url.deletingLastPathComponent().path)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
        }
    }
}

/// Footer text used under form sections; optionally styled as a warning.
struct SectionNote: View {
    let text: String
    var isWarning = false

    var body: some View {
        if isWarning {
            Label(text, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        } else {
            Text(text).foregroundStyle(.secondary)
        }
    }
}

/// Fixed-width, single-line unit so the trailing controls stay in one column.
private struct UnitLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
            .frame(width: RowMetrics.unitWidth, alignment: .leading)
    }
}
