import SwiftUI
import BanishCore

/// Read-only overview of the approved Library and application folders.
/// Nothing here can be ticked, moved or removed: use Apps or Leftovers for that.
struct StorageView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Search storage", text: $model.storageSearch)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 240)
                Picker("Sort by", selection: $model.storageSort) {
                    ForEach(StorageSort.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: 140)
                Spacer()
                Button("Scan") { model.loadStorage() }
                    .disabled(model.scanningStorage)
                if model.scanningStorage { ProgressView().controlSize(.small) }
            }
            .padding(14)
            Divider()

            if let groups = model.storage {
                let visible = model.visibleStorage
                if groups.isEmpty {
                    EmptyState(
                        symbol: "internaldrive",
                        title: "Nothing to measure",
                        text: "No folders were found in the Library folders Banish is allowed to read."
                    ) {}
                } else if visible.isEmpty {
                    EmptyState(
                        symbol: "line.3.horizontal.decrease.circle",
                        title: "Nothing matches",
                        text: "No folder matches “\(model.storageSearch)”."
                    ) {}
                } else {
                    storageList(visible)
                }
                readOnlyFooter(groups: groups)
            } else if model.storageFailed {
                EmptyState(
                    symbol: "exclamationmark.triangle",
                    title: "Could not measure storage",
                    text: "The Library folders could not be read this time."
                ) {
                    Button("Scan Again") { model.loadStorage() }
                }
            } else {
                ProgressView("Measuring Library folders…")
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
                Section("\(category.rawValue) · \(formattedBytes(items.reduce(0) { $0 + $1.bytes }))") {
                    ForEach(items) { group in
                        StorageRow(group: group)
                    }
                }
            }
        }
        .listStyle(.inset)
    }

    private func readOnlyFooter(groups: [StorageGroup]) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Text("\(groups.count) folder\(groups.count == 1 ? "" : "s") · \(formattedBytes(groups.reduce(0) { $0 + $1.bytes })) in approved Library folders")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                Text("Read-only: nothing here can be removed from this view — use Apps or Leftovers.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(14)
        }
    }
}

struct StorageRow: View {
    @EnvironmentObject private var model: AppModel
    let group: StorageGroup

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: group.category.symbol)
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(group.name).lineLimit(1)
                Text(model.shortPath(group.url))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer()
            Text("\(group.itemCount) item\(group.itemCount == 1 ? "" : "s")")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Text(formattedBytes(group.bytes))
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 70, alignment: .trailing)
            Button {
                model.reveal(group.url)
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help("Show in Finder")
            .accessibilityLabel("Show \(group.name) in Finder")
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
