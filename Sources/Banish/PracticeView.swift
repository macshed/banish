import SwiftUI

extension View {
    @ViewBuilder
    func banishGlass(radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            glassEffect(in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
        #else
        background(.regularMaterial, in: shape)
        #endif
    }
}

struct PracticeView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var mode: Mode = .review
    @State private var selected = Set(Mode.review.files.filter(\.preselected).map(\.id))
    @State private var moved: [SampleFile] = []
    @State private var restored = false

    private struct SampleFile: Identifiable {
        let id: String
        let reason: LocalizedStringKey
        var preselected = false
        var protected = false
    }

    private enum Mode: String, CaseIterable, Identifiable {
        case review, leftovers

        var id: Self { self }

        var title: LocalizedStringKey {
            switch self {
            case .review: "Review an App"
            case .leftovers: "Find Leftovers"
            }
        }

        var files: [SampleFile] {
            switch self {
            case .review:
                [
                    SampleFile(id: "Sketchpad.app", reason: "Selected application bundle.", preselected: true),
                    SampleFile(id: "org.example.sketchpad (Caches)", reason: "The cache name exactly matches the bundle identifier.", preselected: true),
                    SampleFile(id: "org.example.sketchpad.plist", reason: "This file can contain your settings."),
                    SampleFile(id: "Shared Brush Library", reason: "Another installed app uses this folder.", protected: true)
                ]
            case .leftovers:
                [
                    SampleFile(id: "net.oldtool.viewer (Caches)", reason: "The app is gone. This cache can be rebuilt."),
                    SampleFile(id: "net.oldtool.viewer.plist", reason: "This preferences file could contain personal settings."),
                    SampleFile(id: "Shared Viewer Support", reason: "Another installed app uses this folder.", protected: true)
                ]
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Try Banish").font(.title2.weight(.semibold))
                Text("Practice with sample files. This demo makes no changes to your Mac.")
                    .foregroundStyle(.secondary)
            }

            Picker("Demo", selection: $mode) {
                ForEach(Mode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(6)
            .banishGlass(radius: 12)
            .onChange(of: mode) { _, _ in reset() }

            if moved.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(mode.files) { file in
                        Toggle(isOn: selection(for: file)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: file.id).fontWeight(.medium)
                                Text(file.reason).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.checkbox)
                        .disabled(file.protected)
                    }
                    if restored {
                        Label("Sample files put back.", systemImage: "checkmark.circle")
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
            } else {
                VStack(alignment: .leading, spacing: 9) {
                    Label("Moved to the Demo Trash", systemImage: "trash")
                        .font(.headline)
                    ForEach(moved) { file in
                        Text(verbatim: file.id).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
            }

            HStack {
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if moved.isEmpty {
                    Button("Move to Demo Trash") {
                        moved = mode.files.filter { !$0.protected && selected.contains($0.id) }
                        restored = false
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selected.isEmpty)
                } else {
                    Button("Reset Demo", action: reset)
                    Button("Put Back") {
                        moved = []
                        restored = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(24)
        .frame(width: 500)
    }

    private func selection(for file: SampleFile) -> Binding<Bool> {
        Binding(
            get: { selected.contains(file.id) },
            set: { isSelected in
                guard !file.protected else { return }
                if isSelected { selected.insert(file.id) }
                else { selected.remove(file.id) }
                restored = false
            }
        )
    }

    private func reset() {
        selected = Set(mode.files.filter(\.preselected).map(\.id))
        moved = []
        restored = false
    }
}
