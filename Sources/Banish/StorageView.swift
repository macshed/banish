import SwiftUI
import BanishCore

/// Read-only overview of the approved Library and application folders.
/// Nothing here can be ticked, moved or removed: use Apps or Leftovers for that.
struct StorageView: View {
    @EnvironmentObject private var model: AppModel
    @FocusState private var searching: Bool

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: DS.Space.lg) {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text(Tab.storage.title)
                        .font(.dsPageTitle)
                    Text(String(localized: "What takes space in your Library. Everything here is read-only except Large Files, which can move files to the Trash."))
                        .font(.dsMeta)
                        .foregroundStyle(Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Picker("Storage view", selection: $model.storageSection) {
                    ForEach(StorageSection.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DS.Layout.pagePadding)
            .padding(.top, DS.Space.xl)
            .padding(.bottom, DS.Space.lg)
            Divider()
            switch model.storageSection {
            case .folders: folders
            case .map: StorageMapView()
            case .largeFiles: LargeFilesView()
            case .background: BackgroundItemsSection()
            case .insights: StorageInsightsView()
            case .relationships: StorageRelationshipsView()
            case .models, .developer: ModelDataSection(section: model.storageSection)
            }
        }
        .background(Palette.canvas)
        .onChange(of: model.searchFocusRequest) { _, _ in
            if model.storageSection != .folders { model.storageSection = .folders }
            searching = true
        }
    }

    @ViewBuilder
    private var folders: some View {
        VStack(spacing: 0) {
            HStack(spacing: DS.Space.md) {
                SearchField(placeholder: "Search storage", text: $model.storageSearch, focus: $searching)
                    .frame(minWidth: 140, maxWidth: 240)
                Menu {
                    Picker("Sort by", selection: $model.storageSort) {
                        ForEach(StorageSort.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    Label(model.storageSort.title, systemImage: "arrow.up.arrow.down")
                        .font(.callout)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Sort by")
                Spacer(minLength: DS.Space.md)
                if let groups = model.storage, !groups.isEmpty {
                    let report = ScanReport.storage(groups)
                    Menu("Export Overview…") {
                        Button("JSON…") { ReportExporter.export(report, preferred: .json, model: model) }
                        Button("CSV…") { ReportExporter.export(report, preferred: .csv, model: model) }
                        Divider()
                        Button("Copy Redacted Report") { ReportExporter.copyRedacted(report, model: model) }
                    }
                    .fixedSize()
                    .help("Export the storage overview as a local JSON or CSV file")
                }
                Button("Scan") { model.loadStorage() }
                    .disabled(model.scanningStorage)
                    .fixedSize()
                if model.scanningStorage { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, DS.Layout.pagePadding)
            .padding(.vertical, DS.Space.md)
            Divider()

            if let groups = model.storage {
                let visible = model.visibleStorage
                if groups.isEmpty {
                    EmptyState(
                        symbol: "internaldrive",
                        title: String(localized: "Nothing to measure"),
                        text: String(localized: "No folders were found in the Library folders Banish is allowed to read.")
                    ) {}
                } else if visible.isEmpty {
                    EmptyState(
                        symbol: "line.3.horizontal.decrease.circle",
                        title: String(localized: "Nothing matches"),
                        text: String(format: String(localized: "No folder matches “%@”."), model.storageSearch)
                    ) {}
                } else {
                    storageList(visible)
                }
                readOnlyFooter(groups: groups)
            } else if model.storageFailed {
                EmptyState(
                    symbol: "exclamationmark.triangle",
                    title: String(localized: "Could not measure storage"),
                    text: String(localized: "The Library folders could not be read this time.")
                ) {
                    Button("Scan Again") { model.loadStorage() }
                }
            } else {
                VStack(spacing: DS.Space.md) {
                    ProgressView()
                    Text("Measuring Library folders…")
                        .font(.callout)
                        .foregroundStyle(Palette.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func storageList(_ groups: [StorageGroup]) -> some View {
        let sections = Category.allCases.compactMap { category in
            let items = groups.filter { $0.category == category }
            return items.isEmpty ? nil : (category, items)
        }
        return List {
            ForEach(sections, id: \.0) { category, items in
                Section(String(format: String(localized: "%@ · %@"), String(localized: String.LocalizationValue(category.rawValue)), formattedBytes(items.reduce(0) { $0 + $1.bytes }))) {
                    ForEach(items) { group in
                        StorageRow(group: group)
                    }
                }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
    }

    private func groupCount(_ count: Int) -> String {
        count == 1 ? String(localized: "1 folder") : String(format: String(localized: "%lld folders"), count)
    }

    private func readOnlyFooter(groups: [StorageGroup]) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Label {
                    Text(verbatim: String(format: String(localized: "%@ · %@ in approved Library folders"), groupCount(groups.count), formattedBytes(groups.reduce(0) { $0 + $1.bytes })))
                        .font(.callout)
                        .foregroundStyle(Palette.textSecondary)
                        .monospacedDigit()
                } icon: {
                    Image(systemName: "lock")
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
                Spacer(minLength: DS.Space.md)
                Text(String(localized: "Read-only: nothing here can be removed from this view — use Apps or Leftovers."))
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)
            }
            .padding(.horizontal, DS.Layout.pagePadding)
            .padding(.vertical, DS.Space.lg)
        }
    }
}

struct StorageRow: View {
    @EnvironmentObject private var model: AppModel
    let group: StorageGroup

    var body: some View {
        HStack(spacing: DS.Space.lg) {
            Group {
                if group.category == .application {
                    FileIcon(url: group.url, size: 20)
                } else {
                    Image(systemName: group.category.symbol)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Palette.textSecondary)
                        .frame(width: 20, height: 20)
                        .background(Palette.raised, in: RoundedRectangle(cornerRadius: 5))
                }
            }
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(group.name)
                    .font(.dsRowTitle)
                    .lineLimit(1)
                Text(verbatim: model.shortPath(group.url))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(model.shortPath(group.url))
            }
            Spacer(minLength: DS.Space.md)
            Text(verbatim: group.itemCount == 1 ? String(localized: "1 item") : String(format: String(localized: "%lld items"), group.itemCount))
                .font(.caption)
                .foregroundStyle(Palette.textSecondary)
                .monospacedDigit()
            Text(verbatim: formattedBytes(group.bytes))
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(Palette.textSecondary)
                .frame(minWidth: 70, alignment: .trailing)
            RowIconButton(
                symbol: "magnifyingglass",
                help: String(localized: "Show in Finder"),
                label: String(format: String(localized: "Show %@ in Finder"), group.name)
            ) { model.reveal(group.url) }
        }
        .padding(.vertical, DS.Space.xs)
        .accessibilityElement(children: .contain)
    }
}
