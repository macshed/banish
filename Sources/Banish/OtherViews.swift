import SwiftUI
import BanishCore

struct LeftoversView: View {
    @EnvironmentObject private var model: AppModel
    @FocusState private var searching: Bool

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(
                title: Tab.leftovers.title,
                subtitle: String(localized: "Leftovers from apps that are already gone. Nothing is ticked for you.")
            ) {
                if let result = model.leftovers, !result.candidates.isEmpty {
                    let report = ScanReport.leftovers(result)
                    Menu("Export Leftovers…") {
                        Button("JSON…") { ReportExporter.export(report, preferred: .json, model: model) }
                        Button("CSV…") { ReportExporter.export(report, preferred: .csv, model: model) }
                        Divider()
                        Button("Copy Redacted Report") { ReportExporter.copyRedacted(report, model: model) }
                    }
                    .fixedSize()
                    .help("Export the leftovers list as a local JSON or CSV file")
                }
                Button("Scan Again") {
                    if model.lastRemoval?.items.first?.source == .orphan { model.lastRemoval = nil }
                    model.refresh()
                }
                .disabled(model.scanningLeftovers || model.busy || model.quitting)
                .fixedSize()
            }
            HStack(spacing: DS.Space.lg) {
                SearchField(placeholder: "Search leftovers", text: $model.leftoverSearch, focus: $searching)
                    .frame(minWidth: 140, maxWidth: 260)
                Menu {
                    Picker("Group by", selection: $model.leftoverGrouping) {
                        ForEach(LeftoverGrouping.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    Label(String(format: String(localized: "Group: %@"), model.leftoverGrouping.title),
                          systemImage: "square.stack.3d.up")
                        .font(.callout)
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
                        .font(.callout)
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
            .padding(.horizontal, DS.Layout.pagePadding)
            .padding(.bottom, DS.Space.lg)
            Divider()

            if let done = model.lastRemoval, done.items.first?.source == .orphan {
                RemovalResult(entry: done)
            } else if model.scanningLeftovers || model.leftovers == nil {
                VStack(spacing: DS.Space.md) {
                    ProgressView()
                    Text("Looking for leftovers…")
                        .font(.callout)
                        .foregroundStyle(Palette.textSecondary)
                }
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
                        ForEach(result.warnings, id: \.self) { warning in
                            Banner(text: warning)
                                .listRowSeparator(.hidden)
                        }
                        ForEach(sections) { section in
                            Section(model.leftoverSectionTitle(section)) {
                                ForEach(section.items) {
                                    CandidateRow(item: $0, selection: $model.leftoverIDs, title: $0.category.rawValue)
                                }
                            }
                        }
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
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
        .background(Palette.canvas)
        .onChange(of: model.searchFocusRequest) { _, _ in searching = true }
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
    @StateObject private var filter = LocalState<HistoryFilter>(HistoryFilter())
    @StateObject private var confirmClear = LocalState<Bool>(false)
    @FocusState private var searching: Bool

    private var summary: String {
        let removals = model.history.count == 1
            ? String(localized: "1 removal")
            : String(format: String(localized: "%lld removals"), model.history.count)
        let items = model.movedTotal == 1
            ? String(localized: "1 item in the Trash")
            : String(format: String(localized: "%lld items in the Trash"), model.movedTotal)
        return String(format: String(localized: "%@ · %@ · %@"), removals, items, formattedBytes(model.movedBytesTotal))
    }

    private var entries: [HistoryEntry] {
        filter.value.apply(to: model.history)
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
                PageHeader(title: Tab.history.title, subtitle: summary) {
                    Menu {
                        Button("Export as CSV…") { model.exportHistory(defaultCSV: true) }
                        Button("Export as JSON…") { model.exportHistory(defaultCSV: false) }
                    } label: {
                        Label("Export History…", systemImage: "square.and.arrow.up")
                    }
                    .fixedSize()
                    .disabled(model.busy || model.history.isEmpty)
                    .help("Save a copy of this history as a CSV or JSON file")
                    Button("Undo Last (⌘Z)") { model.undoLast() }
                        .fixedSize()
                        .disabled(model.movedTotal == 0 || model.busy)
                    Button("Clear History…") { confirmClear.value = true }
                        .fixedSize()
                        .disabled(model.busy)
                        .help("Forget Banish's removal records. Files in the Trash are not deleted.")
                }
                HStack(spacing: DS.Space.lg) {
                    SearchField(placeholder: "Search history", text: $filter.value.search, focus: $searching)
                        .frame(minWidth: 150, maxWidth: 260)
                    Menu {
                        Picker("App", selection: $filter.value.appName) {
                            Text("All Apps").tag(String?.none)
                            ForEach(HistoryFilter.appNames(in: model.history), id: \.self) { name in
                                Text(name).tag(String?.some(name))
                            }
                        }
                    } label: {
                        Label(filter.value.appName ?? String(localized: "All Apps"), systemImage: "app.badge")
                            .font(.callout)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Show only one app's removals")
                    Menu {
                        Picker("Date", selection: $filter.value.range) {
                            ForEach(HistoryDateRange.allCases) { range in
                                Text(range.title).tag(range)
                            }
                        }
                    } label: {
                        Label(filter.value.range.title, systemImage: "calendar")
                            .font(.callout)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Show only removals from a date range")
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, DS.Layout.pagePadding)
                .padding(.bottom, DS.Space.lg)
                Divider()
                if entries.isEmpty {
                    EmptyState(
                        symbol: "line.3.horizontal.decrease.circle",
                        title: String(localized: "Nothing matches"),
                        text: String(localized: "No removals match the current search, app or date filter.")
                    ) {
                        Button("Clear Filters") { filter.value = HistoryFilter() }
                    }
                } else {
                    List(entries) { entry in
                        HistoryRow(entry: entry, expanded: entry.id == model.history.first?.id)
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Palette.canvas)
            .onChange(of: model.searchFocusRequest) { _, _ in searching = true }
            .confirmationDialog(
                "Clear history?",
                isPresented: $confirmClear.value,
                titleVisibility: .visible
            ) {
                Button("Clear History", role: .destructive) { model.clearHistory() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This only clears Banish's record of removals. Every removed file stays in the Trash, but Banish will no longer be able to put it back. Export your history first if you want a copy.")
            }
        }
    }
}

extension HistoryDateRange {
    var title: String {
        switch self {
        case .all: String(localized: "All time")
        case .last7Days: String(localized: "Last 7 days")
        case .last30Days: String(localized: "Last 30 days")
        case .thisYear: String(localized: "This year")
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

    private var appURL: URL? {
        entry.items.first { $0.category == .application }?.original
    }

    private var trashSummary: String {
        entry.movedCount == 0
            ? String(localized: "Nothing left in the Trash")
            : entry.movedCount == 1
                ? String(localized: "1 item still in the Trash")
                : String(format: String(localized: "%lld items still in the Trash"), entry.movedCount)
    }

    private func movedIDs(where matches: (HistoryItem) -> Bool) -> Set<UUID> {
        Set(entry.items.filter { $0.outcome == .moved && matches($0) }.map(\.id))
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
                        Menu {
                            Button("Put Back") { model.putBack(entry.id, item: item.id) }
                            Button("Restore To…") { model.restoreToAlternative(entry.id, item: item) }
                            Divider()
                            Button("Show in Trash") { model.revealTrash(item) }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .disabled(model.busy)
                        .help("Put Back, Restore To another folder, or Show in Trash")
                        .accessibilityLabel(String(format: String(localized: "More ways to restore %@"), item.original.lastPathComponent))
                    }
                }
                .padding(.vertical, 2)
                .contextMenu {
                    if item.outcome == .moved {
                        Button("Put Back") { model.putBack(entry.id, item: item.id) }
                            .disabled(model.busy)
                        Button("Restore To…") { model.restoreToAlternative(entry.id, item: item) }
                            .disabled(model.busy)
                        Divider()
                        Button("Show in Trash") { model.revealTrash(item) }
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                if let appURL {
                    FileIcon(url: appURL, size: 28)
                } else {
                    Image(systemName: entry.items.first?.category.symbol ?? "shippingbox")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .accessibilityHidden(true)
                }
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
                    Text(verbatim: trashSummary)
                        .font(.caption)
                        .foregroundStyle(entry.movedCount > 0 ? Color.secondary : Color.secondary.opacity(0.8))
                        .lineLimit(1)
                }
                Spacer()
                ReportExportMenu(report: ScanReport.historyEntry(entry), label: "Export Report…")
                if entry.movedCount > 0 {
                    Menu {
                        Button("Put Back All") { model.putBack(entry.id) }
                        Divider()
                        let appOnly = movedIDs { $0.category == .application }
                        let dataOnly = movedIDs { $0.category != .application }
                        let prefsOnly = movedIDs { $0.category == .preferences }
                        if !appOnly.isEmpty {
                            Button("Restore App Without Data") {
                                model.putBackSubset(entry.id, itemIDs: appOnly)
                            }
                        }
                        if !dataOnly.isEmpty {
                            Button("Restore Data Without App") {
                                model.putBackSubset(entry.id, itemIDs: dataOnly)
                            }
                        }
                        if !prefsOnly.isEmpty {
                            Button("Restore Preferences Only") {
                                model.putBackSubset(entry.id, itemIDs: prefsOnly)
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(model.busy)
                    .help("Restore only the app, only its data, or only its preferences")
                    .accessibilityLabel(String(format: String(localized: "More restore options for %@"), entry.appName))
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
