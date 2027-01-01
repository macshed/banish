import SwiftUI
import BanishCore

/// Clear caches and logs for an app that stays installed. Exact identifiers only,
/// nothing is ticked for you, and a running app is left alone.
struct CacheCleanupSheet: View {
    @EnvironmentObject private var model: AppModel
    let app: InstalledApp

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .frame(width: 680, height: 540)
        .confirmationDialog(
            "Move \(model.cachePlan.count) item\(model.cachePlan.count == 1 ? "" : "s") to the Trash?",
            isPresented: $model.cacheConfirming
        ) {
            Button("Move to Trash", role: .destructive) { model.removeCaches() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Only the ticked caches and logs move, and \(app.name) stays installed. You can put them back from History until you empty the Trash.")
        }
        .onAppear {
            if model.cacheScan == nil, model.cacheResult == nil, !model.cacheScanning {
                model.scanCaches(for: app)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            FileIcon(url: app.url, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text("Clear Caches & Logs — \(app.name)")
                    .font(.headline)
                    .lineLimit(2)
                Text("Only caches and logs named exactly for this app’s identifier or its own helpers. Nothing is ticked for you; the app stays installed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Close") { model.closeCacheCleanup() }
                .keyboardShortcut(.cancelAction)
                .disabled(model.busy)
        }
        .padding(14)
    }

    @ViewBuilder private var content: some View {
        if let entry = model.cacheResult {
            RemovalResult(entry: entry) { model.closeCacheCleanup() }
        } else if model.cacheScanning {
            ProgressView("Looking for caches and logs…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = model.cacheError {
            EmptyState(
                symbol: "exclamationmark.circle",
                title: "Couldn’t inspect caches and logs",
                text: error
            ) {
                HStack {
                    Button("Try Again") { model.scanCaches(for: app) }
                    Button("Close") { model.closeCacheCleanup() }
                }
            }
        } else if let scan = model.cacheScan {
            if scan.candidates.isEmpty {
                EmptyState(
                    symbol: "checkmark.circle",
                    title: "Nothing to clear",
                    text: "No caches or logs named exactly for \(app.name) were found."
                ) {
                    Button("Done") { model.closeCacheCleanup() }
                        .keyboardShortcut(.defaultAction)
                }
            } else {
                List {
                    ForEach(scan.warnings, id: \.self) { Banner(text: $0) }
                    if model.isRunning(app) {
                        Banner(
                            text: "\(app.name) is running. Quit it first; Banish will not clear caches or logs of a running app.",
                            symbol: "info.circle"
                        )
                    }
                    ForEach(scan.candidates) { item in
                        CandidateRow(item: item, selection: $model.cacheSelection, title: item.category.rawValue)
                    }
                }
                .listStyle(.inset)
                footer(plan: model.cachePlan)
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func footer(plan: [Candidate]) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(plan.isEmpty
                     ? "Nothing ticked"
                     : "\(plan.count) item\(plan.count == 1 ? "" : "s") · \(formattedBytes(plan.compactMap(\.bytes).reduce(0, +)))")
                    .fontWeight(.medium)
                    .monospacedDigit()
                Text("Goes to the Trash and stays in History, so you can put it back.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.busy { ProgressView().controlSize(.small) }
            Button("Move to Trash…") { model.requestCacheCleanup() }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.large)
                .disabled(model.dryRun || plan.isEmpty || model.busy || model.quitting || model.isRunning(app))
        }
        .padding(14)
        .background(.bar)
    }
}
