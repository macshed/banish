import SwiftUI
import BanishCore

struct LeftoversView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Search leftovers", text: $model.leftoverSearch)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 240)
                if model.keptLeftoverCount > 0 {
                    Toggle("Show kept (\(model.keptLeftoverCount))", isOn: $model.showKeptLeftovers)
                        .help("Items Banish will not remove: used by another app, unowned, or not attributed by history.")
                }
                Spacer()
                Button("Scan Again") {
                    if model.lastRemoval?.items.first?.source == .orphan { model.lastRemoval = nil }
                    model.refresh()
                }
                .disabled(model.scanningLeftovers || model.busy || model.quitting)
            }
            .padding(14)
            Divider()

            if let done = model.lastRemoval, done.items.first?.source == .orphan {
                RemovalResult(entry: done)
            } else if model.scanningLeftovers || model.leftovers == nil {
                ProgressView("Looking for leftovers…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let result = model.leftovers, !result.candidates.isEmpty {
                let visible = model.visibleLeftovers()
                if visible.isEmpty {
                    EmptyState(
                        symbol: "line.3.horizontal.decrease.circle",
                        title: "Nothing matches",
                        text: model.keptLeftoverCount > 0 && !model.showKeptLeftovers
                            ? "No removable leftovers match. Turn on “Show kept” to see what Banish left alone and why."
                            : "No leftovers match “\(model.leftoverSearch)”."
                    ) {
                        if model.keptLeftoverCount > 0 && !model.showKeptLeftovers {
                            Button("Show kept") { model.showKeptLeftovers = true }
                        }
                    }
                } else {
                    let groups = Dictionary(grouping: visible, by: \.bundleID)
                        .sorted { rank($0.value) > rank($1.value) }
                    List {
                        ForEach(result.warnings, id: \.self) { Banner(text: $0) }
                        ForEach(groups, id: \.key) { id, items in
                            Section("\(id) · \(formattedBytes(items.compactMap(\.bytes).reduce(0, +)))") {
                                ForEach(items) {
                                    CandidateRow(item: $0, selection: $model.leftoverIDs, title: $0.category.rawValue)
                                }
                            }
                        }
                    }
                    .listStyle(.inset)
                    RemoveBar(plan: model.leftoverPlan)
                }
            } else if let result = model.leftovers {
                EmptyState(
                    symbol: "checkmark.circle",
                    title: "No leftovers found",
                    text: (["No caches, logs, preferences or saved state from a missing app were found."] +
                        result.warnings).joined(separator: " ")
                ) {}
            }
        }
    }

    /// Removable groups first, biggest first.
    private func rank(_ items: [Candidate]) -> (Int, Int64) {
        (items.contains { $0.eligibility == .manual } ? 1 : 0, items.compactMap(\.bytes).reduce(0, +))
    }
}

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if model.history.isEmpty {
            EmptyState(
                symbol: "clock.arrow.circlepath",
                title: "Nothing removed yet",
                text: "What you move to the Trash with Banish is listed here, so you can put it back."
            ) {
                Button("Show Apps") { model.tab = .apps }
            }
        } else {
            VStack(spacing: 0) {
                HStack {
                    Text("\(model.history.count) removal\(model.history.count == 1 ? "" : "s") · \(model.movedTotal) item\(model.movedTotal == 1 ? "" : "s") in the Trash · \(formattedBytes(model.movedBytesTotal))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer()
                    Button("Undo Last (⌘Z)") { model.undoLast() }
                        .disabled(model.movedTotal == 0 || model.busy)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                Divider()
                List(model.history) { entry in
                    HistoryRow(entry: entry, expanded: entry.id == model.history.first?.id)
                }
                .listStyle(.inset)
            }
        }
    }
}

struct HistoryRow: View {
    @EnvironmentObject private var model: AppModel
    let entry: HistoryEntry
    @StateObject private var open: LocalState<Bool>

    init(entry: HistoryEntry, expanded: Bool) {
        self.entry = entry
        _open = StateObject(wrappedValue: LocalState(expanded))
    }

    var body: some View {
        DisclosureGroup(isExpanded: $open.value) {
            ForEach(entry.items) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.shortPath(item.original))
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                        Text(item.message).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if item.outcome == .moved {
                        Button {
                            model.revealTrash(item)
                        } label: {
                            Image(systemName: "magnifyingglass")
                        }
                        .buttonStyle(.borderless)
                        .help("Show in Trash")
                        .accessibilityLabel("Show \(item.original.lastPathComponent) in the Trash")
                        Button("Put Back") { model.putBack(entry.id, item: item.id) }
                            .disabled(model.busy)
                            .accessibilityLabel("Put back \(item.original.lastPathComponent)")
                    }
                }
                .padding(.vertical, 2)
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.appName).fontWeight(.medium)
                    Text("\(entry.date.formatted(date: .abbreviated, time: .shortened)) · \(entry.movedCount) of \(entry.items.count) in Trash · \(formattedBytes(entry.movedBytes))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if entry.movedCount > 0 {
                    Button("Put Back All") { model.putBack(entry.id) }
                        .disabled(model.busy)
                        .accessibilityLabel("Put back everything from \(entry.appName)")
                }
            }
            .padding(.vertical, 4)
        }
    }
}
