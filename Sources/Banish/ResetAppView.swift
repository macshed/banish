import SwiftUI
import BanishCore

/// Reset an installed app without uninstalling it: move caches, logs, saved
/// state and web data (plus preferences or Application Support only when ticked)
/// to the Trash. Never the app bundle, never licenses or accounts by default.
struct ResetAppView: View {
    @EnvironmentObject private var model: AppModel
    let app: InstalledApp

    private static let categories: [BanishCore.Category] = [
        .cache, .logs, .savedState, .web, .preferences, .support
    ]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .frame(width: 700, height: 580)
        .confirmationDialog(
            "Reset \(app.name)?",
            isPresented: $model.resetConfirming
        ) {
            Button("Reset", role: .destructive) { model.performReset() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(model.resetPlan.count) item\(model.resetPlan.count == 1 ? "" : "s") (\(formattedBytes(model.resetPlan.compactMap(\.bytes).reduce(0, +)))) move to the Trash. \(app.name) stays installed, and you can put the items back from History until you empty the Trash.")
        }
        .onAppear {
            if model.resetScan == nil, model.resetResult == nil, !model.resetScanning {
                model.scanForReset(app)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            FileIcon(url: app.url, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text("Reset \(app.name)")
                    .font(.headline)
                    .lineLimit(2)
                Text("Move caches, logs, saved state and web data to the Trash while keeping the app installed. Your documents are never touched; licenses and accounts are excluded by default.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Close") { model.closeReset() }
                .keyboardShortcut(.cancelAction)
                .disabled(model.busy)
        }
        .padding(14)
    }

    @ViewBuilder private var content: some View {
        if let entry = model.resetResult {
            RemovalResult(entry: entry) { model.closeReset() }
        } else if model.resetScanning {
            ProgressView("Looking for files to reset…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = model.resetError {
            EmptyState(
                symbol: "exclamationmark.circle",
                title: "Couldn’t inspect \(app.name)",
                text: error
            ) {
                HStack {
                    Button("Try Again") { model.scanForReset(app) }
                    Button("Close") { model.closeReset() }
                }
            }
        } else if model.resetScan != nil {
            if model.resetAvailable.isEmpty {
                EmptyState(
                    symbol: "checkmark.circle",
                    title: "Nothing to reset",
                    text: "No caches, logs, saved state or web data named exactly for \(app.name) were found."
                ) {
                    Button("Done") { model.closeReset() }
                        .keyboardShortcut(.defaultAction)
                }
            } else {
                List {
                    ForEach(model.resetScan?.warnings ?? [], id: \.self) { Banner(text: $0) }
                    if model.isRunning(app) {
                        Banner(
                            text: "\(app.name) is running. Quit it first; Banish will not reset a running app.",
                            symbol: "info.circle"
                        )
                    }
                    Section("Categories") {
                        ForEach(Self.categories, id: \.self) { category in
                            let count = model.resetAvailable.filter { $0.category == category }.count
                            Toggle(isOn: Binding(
                                get: { model.resetCategorySelected(category) },
                                set: { model.setResetCategory(category, selected: $0) }
                            )) {
                                Text(verbatim: title(for: category) + " · " + (count == 1 ? String(localized: "1 item") : String(format: String(localized: "%lld items"), count)))
                            }
                            .toggleStyle(.checkbox)
                            .disabled(count == 0 || model.busy)
                        }
                    }
                    Section("Items") {
                        ForEach(model.resetAvailable) { item in
                            CandidateRow(item: item, selection: $model.resetSelection, title: item.category.rawValue)
                        }
                    }
                }
                .listStyle(.inset)
                footer(plan: model.resetPlan)
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func title(for category: BanishCore.Category) -> String {
        switch category {
        case .preferences: return String(localized: "Preferences (may sign you out)")
        case .support: return String(localized: "Application Support (may delete data)")
        default: return String(localized: String.LocalizationValue(category.rawValue))
        }
    }

    private func footer(plan: [Candidate]) -> some View {
        VStack(spacing: 0) {
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("Everything goes to the Trash and can be put back from History. Preferences and Application Support are off by default: they may hold your settings, licenses or accounts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(plan.isEmpty
                             ? "Nothing ticked"
                             : "\(plan.count) item\(plan.count == 1 ? "" : "s") · \(formattedBytes(plan.compactMap(\.bytes).reduce(0, +)))")
                            .fontWeight(.medium)
                            .monospacedDigit()
                        Toggle("Reopen \(app.name) after resetting", isOn: $model.resetReopen)
                            .controlSize(.small)
                            .disabled(model.busy)
                    }
                    Spacer()
                    if model.busy { ProgressView().controlSize(.small) }
                    Button("Reset…") { model.requestReset() }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.large)
                        .disabled(plan.isEmpty || model.busy || model.quitting || model.isRunning(app))
                }
            }
            .padding(14)
        }
        .background(.bar)
    }
}
