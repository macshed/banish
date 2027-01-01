import SwiftUI
import BanishCore

struct LeftoversView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            // Two rows so long translated labels never squeeze the search field
            // at the minimum window width.
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    TextField("Search leftovers", text: $model.leftoverSearch)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 240)
                    Spacer()
                    Button("Scan Again") {
                        if model.lastRemoval?.items.first?.source == .orphan { model.lastRemoval = nil }
                        model.refresh()
                    }
                    .disabled(model.scanningLeftovers || model.busy || model.quitting)
                    .fixedSize()
                }
                HStack(spacing: 10) {
                    Menu {
                        Picker("Group by", selection: $model.leftoverGrouping) {
                            ForEach(LeftoverGrouping.allCases) { Text($0.title).tag($0) }
                        }
                    } label: {
                        Label(String(format: String(localized: "Group: %@"), model.leftoverGrouping.title),
                              systemImage: "square.stack.3d.up")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Group leftovers by bundle ID or by developer")
                    Menu {
                        Picker("Sort by", selection: $model.leftoverSort) {
                            ForEach(LeftoverSort.allCases) { Text($0.title).tag($0) }
                        }
                    } label: {
                        Label(String(format: String(localized: "Sort: %@"), model.leftoverSort.title),
                              systemImage: "arrow.up.arrow.down")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Sort old removal groups and their items")
                    if model.keptLeftoverCount > 0 {
                        Toggle(String(format: String(localized: "Show kept (%lld)"), model.keptLeftoverCount), isOn: $model.showKeptLeftovers)
                            .help("Items Banish will not remove: used by another app, unowned, or not attributed by history.")
                            .fixedSize()
                    }
                    Spacer(minLength: 0)
                }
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
                        title: String(localized: "Nothing matches"),
                        text: model.keptLeftoverCount > 0 && !model.showKeptLeftovers
                            ? String(localized: "No removable leftovers match. Turn on “Show kept” to see what Banish left alone and why.")
                            : String(format: String(localized: "No leftovers match “%@”."), model.leftoverSearch)
                    ) {
                        if model.keptLeftoverCount > 0 && !model.showKeptLeftovers {
                            Button("Show kept") { model.showKeptLeftovers = true }
                        }
                    }
                } else {
                    let sections = model.leftoverSections
                    List {
                        ForEach(result.warnings, id: \.self) { Banner(text: $0) }
                        ForEach(sections) { section in
                            Section(model.leftoverSectionTitle(section)) {
                                ForEach(section.items) {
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
                    title: String(localized: "No leftovers found"),
                    text: ([String(localized: "No caches, logs, preferences or saved state from a missing app were found.")] +
                        result.warnings).joined(separator: " ")
                ) {}
            }
        }
    }

}

extension LeftoverGrouping {
    var title: String { String(localized: String.LocalizationValue(rawValue)) }
}

extension LeftoverSort {
    var title: String { String(localized: String.LocalizationValue(rawValue)) }
}

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel

    private var summary: String {
        let removals = model.history.count == 1
            ? String(localized: "1 removal")
            : String(format: String(localized: "%lld removals"), model.history.count)
        let items = model.movedTotal == 1
            ? String(localized: "1 item in the Trash")
            : String(format: String(localized: "%lld items in the Trash"), model.movedTotal)
        return String(format: String(localized: "%@ · %@ · %@"), removals, items, formattedBytes(model.movedBytesTotal))
    }

    var body: some View {
        if model.history.isEmpty {
            EmptyState(
                symbol: "clock.arrow.circlepath",
                title: String(localized: "Nothing removed yet"),
                text: String(localized: "What you move to the Trash with Banish is listed here, so you can put it back.")
            ) {
                Button("Show Apps") { model.tab = .apps }
            }
        } else {
            VStack(spacing: 0) {
                HStack {
                    Text(verbatim: summary)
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
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                            .help(model.shortPath(item.original))
                        Text(item.message).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Spacer()
                    if item.outcome == .moved {
                        Button {
                            model.revealTrash(item)
                        } label: {
                            Image(systemName: "magnifyingglass")
                        }
                        .buttonStyle(.borderless)
                        .help("Show in Trash")
                        .accessibilityLabel(String(format: String(localized: "Show %@ in the Trash"), item.original.lastPathComponent))
                        Button("Put Back") { model.putBack(entry.id, item: item.id) }
                            .disabled(model.busy)
                            .accessibilityLabel(String(format: String(localized: "Put back %@"), item.original.lastPathComponent))
                    }
                }
                .padding(.vertical, 2)
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(entry.appName).fontWeight(.medium)
                            .lineLimit(2)
                            .help(entry.appName)
                        if entry.kind == .reset {
                            Text("Reset")
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(.quaternary, in: Capsule())
                        } else if entry.kind == .cleanup {
                            Text("Cleanup")
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(.quaternary, in: Capsule())
                        }
                    }
                    Text(verbatim: String(format: String(localized: "%@ · %lld of %lld in Trash · %@"), entry.date.formatted(date: .abbreviated, time: .shortened), entry.movedCount, entry.items.count, formattedBytes(entry.movedBytes)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                if entry.movedCount > 0 {
                    Button("Put Back All") { model.putBack(entry.id) }
                        .disabled(model.busy)
                        .fixedSize()
                        .accessibilityLabel(String(format: String(localized: "Put back everything from %@"), entry.appName))
                }
            }
            .padding(.vertical, 4)
        }
    }
}
