import AppKit
import SwiftUI
import BanishCore

// MARK: - Space Map

/// Read-only treemap of the measured Library folders: each square is one folder,
/// sized by its bytes. Selecting a square shows where it is; nothing can be
/// moved or removed from here.
struct StorageMapView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var selected = LocalState<String?>(nil)

    var body: some View {
        if let groups = model.storage {
            if groups.isEmpty {
                EmptyState(
                    symbol: "internaldrive",
                    title: String(localized: "Nothing to map"),
                    text: String(localized: "No folders were found in the Library folders Banish is allowed to read.")
                ) {}
            } else {
                map(groups)
            }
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
            .onAppear {
                if model.storage == nil && !model.scanningStorage { model.loadStorage() }
            }
        }
    }

    private func map(_ groups: [StorageGroup]) -> some View {
        let items = groups.map {
            SpaceMapItem(id: $0.id, name: $0.name, bytes: $0.bytes, category: $0.category)
        }
        let names = Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0) })
        let selectedGroup = selected.value.flatMap { names[$0] }
        let total = groups.reduce(Int64(0)) { $0 + $1.bytes }

        return VStack(spacing: 0) {
            GeometryReader { geometry in
                let tiles = SpaceMap.layout(
                    items: items,
                    in: CGRect(origin: .zero, size: geometry.size))
                ZStack(alignment: .topLeading) {
                    ForEach(tiles) { tile in
                        if let group = names[tile.id] {
                            SpaceMapTileView(
                                tile: tile,
                                name: group.name,
                                bytes: group.bytes,
                                isSelected: selected.value == tile.id
                            ) {
                                selected.value = selected.value == tile.id ? nil : tile.id
                            }
                        }
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            }
            .padding(.horizontal, DS.Layout.pagePadding)
            .padding(.top, DS.Space.md)
            .padding(.bottom, DS.Space.lg)

            Divider()
            HStack(spacing: DS.Space.md) {
                if let group = selectedGroup {
                    Image(systemName: group.category.symbol)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Palette.textSecondary)
                        .frame(width: 18, height: 18)
                        .background(Palette.raised, in: RoundedRectangle(cornerRadius: 5))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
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
                    Text(verbatim: formattedBytes(group.bytes))
                        .font(.callout.weight(.medium))
                        .monospacedDigit()
                    Button("Show in Finder") { model.reveal(group.url) }
                        .controlSize(.small)
                        .fixedSize()
                } else {
                    Text("Squares are sized by disk usage. Select a square for its path.")
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                    Spacer(minLength: DS.Space.md)
                    Text("Read-only — remove files from Apps or Leftovers.")
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
            }
            .padding(.horizontal, DS.Layout.pagePadding)
            .padding(.vertical, DS.Space.md)
            .background(.bar)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(String(format: String(localized: "Space map of %@ across %lld folders"), formattedBytes(total), groups.count)))
    }
}

private struct SpaceMapTileView: View {
    let tile: SpaceMapTile
    let name: String
    let bytes: Int64
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let width = max(tile.width - 2, 0)
        let height = max(tile.height - 2, 0)
        let showLabel = width >= 96 && height >= 38
        let showSize = width >= 96 && height >= 56
        RoundedRectangle(cornerRadius: DS.Radius.chip)
            .fill(Palette.accent.opacity(isSelected ? 0.34 : 0.14))
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.chip)
                    .strokeBorder(Palette.accent.opacity(isSelected ? 0.9 : 0.3),
                                  lineWidth: isSelected ? 1.5 : 0.75)
            )
            .overlay(alignment: .topLeading) {
                if showLabel {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: name)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Palette.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if showSize {
                            Text(verbatim: formattedBytes(bytes))
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(Palette.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(6)
                }
            }
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .offset(x: tile.x + 1, y: tile.y + 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "\(name), \(formattedBytes(bytes))"))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default, action)
            .help("\(name) · \(formattedBytes(bytes))")
    }
}

// MARK: - Large Files

/// Lists files above a size threshold inside the Library folders Banish can
/// read. Ticked files move to the Trash through History, so they can be put back.
struct LargeFilesView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var files = LocalState<[LargeFile]?>(nil)
    @StateObject private var scanning = LocalState(false)
    @StateObject private var threshold = LocalState<Int64>(50_000_000)
    @StateObject private var selected = LocalState<Set<String>>([])
    @StateObject private var work = LocalState<Task<Void, Never>?>(nil)

    private static let thresholds: [Int64] = [50_000_000, 100_000_000, 500_000_000, 1_000_000_000]

    private func thresholdTitle(_ bytes: Int64) -> String {
        switch bytes {
        case 50_000_000: String(localized: "50 MB")
        case 100_000_000: String(localized: "100 MB")
        case 500_000_000: String(localized: "500 MB")
        default: String(localized: "1 GB")
        }
    }

    private var plan: [Candidate] {
        guard let files = files.value, !selected.value.isEmpty else { return [] }
        return LargeFiles(policy: model.policy).candidates(for: files, selection: selected.value)
    }

    var body: some View {
        if let done = model.lastRemoval, done.items.first?.source == .storage {
            RemovalResult(entry: done) {
                model.lastRemoval = nil
            }
        } else {
            main
        }
    }

    private var main: some View {
        VStack(spacing: 0) {
            HStack(spacing: DS.Space.md) {
                Picker("Show files larger than", selection: $threshold.value) {
                    ForEach(Self.thresholds, id: \.self) { value in
                        Text(verbatim: thresholdTitle(value)).tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
                .help("Show files larger than")
                Menu {
                    Button("All Listed") {
                        selected.value = Set((files.value ?? []).map(\.url.path))
                    }
                    Button("Nothing") { selected.value = [] }
                } label: {
                    Label("Select", systemImage: "checklist")
                        .font(.callout)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled((files.value ?? []).isEmpty || model.busy || model.quitting)
                .help("Tick or untick all listed files")
                Spacer(minLength: DS.Space.md)
                if scanning.value { ProgressView().controlSize(.small) }
                Button("Scan Again") { load() }
                    .disabled(scanning.value || model.busy || model.quitting)
                    .fixedSize()
            }
            .padding(.horizontal, DS.Layout.pagePadding)
            .padding(.vertical, DS.Space.md)
            Divider()

            if let files = files.value {
                if files.isEmpty {
                    EmptyState(
                        symbol: "doc",
                        title: String(format: String(localized: "No files larger than %@"), thresholdTitle(threshold.value)),
                        text: String(localized: "Only Library folders Banish can read are checked. Try a lower size.")
                    ) {
                        EmptyView()
                    }
                } else {
                    List(files) { file in
                        LargeFileRow(
                            file: file,
                            selection: $selected.value,
                            disabled: model.busy || model.quitting)
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                    .environment(\.defaultMinListRowHeight, DS.Layout.rowMinHeight)
                    removeBar(files)
                }
            } else {
                VStack(spacing: DS.Space.md) {
                    ProgressView()
                    Text("Looking for large files…")
                        .font(.callout)
                        .foregroundStyle(Palette.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { if files.value == nil && !scanning.value { load() } }
        .onChange(of: threshold.value) { _, _ in load() }
        .onChange(of: model.lastRemoval?.id) { _, newValue in
            if newValue == nil, files.value != nil { load() }
        }
        .onDisappear { work.value?.cancel() }
    }

    private func removeBar(_ files: [LargeFile]) -> some View {
        let plan = plan
        let selectedBytes = plan.compactMap(\.bytes).reduce(Int64(0), +)
        let totalBytes = files.reduce(Int64(0)) { $0 + $1.bytes }
        let line: String
        if plan.isEmpty {
            let count = files.count == 1
                ? String(localized: "1 file")
                : String(format: String(localized: "%lld files"), files.count)
            line = "\(count) · \(formattedBytes(totalBytes))"
        } else {
            let count = plan.count == 1
                ? String(localized: "1 item")
                : String(format: String(localized: "%lld items"), plan.count)
            line = "\(count) · \(formattedBytes(selectedBytes))"
        }
        let note = plan.isEmpty
            ? String(localized: "Tick files to move them to the Trash.")
            : (model.dryRun
               ? String(localized: "Dry run: nothing will be moved.")
               : String(localized: "Goes to the Trash. You can put it back."))
        return VStack(spacing: 0) {
            Divider()
            HStack(spacing: DS.Space.lg) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: line)
                        .font(.callout.weight(.semibold))
                        .monospacedDigit()
                    Label {
                        Text(verbatim: note)
                    } icon: {
                        Image(systemName: model.dryRun ? "eye" : "arrow.uturn.backward")
                            .font(.caption)
                    }
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                }
                Spacer(minLength: DS.Space.md)
                if model.busy || model.quitting { ProgressView().controlSize(.small) }
                Button("Move to Trash…") { model.requestLargeFileRemoval(plan) }
                    .buttonStyle(.borderedProminent)
                    .tint(Palette.danger)
                    .controlSize(.large)
                    .disabled(plan.isEmpty || model.dryRun || model.busy || model.quitting || model.loading)
            }
            .padding(.horizontal, DS.Layout.pagePadding)
            .padding(.vertical, DS.Space.md)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
        }
    }

    private func load() {
        work.value?.cancel()
        selected.value = []
        scanning.value = true
        let policy = model.policy
        let limit = threshold.value
        work.value = Task { @MainActor in
            let found = await LargeFiles(policy: policy).scan(threshold: limit)
            guard !Task.isCancelled else { return }
            files.value = found
            scanning.value = false
        }
    }
}

private struct LargeFileRow: View {
    @EnvironmentObject private var model: AppModel
    let file: LargeFile
    @Binding var selection: Set<String>
    let disabled: Bool

    var body: some View {
        HStack(spacing: DS.Space.sm) {
            Toggle(isOn: Binding(
                get: { selection.contains(file.url.path) },
                set: { on in
                    if on { selection.insert(file.url.path) } else { selection.remove(file.url.path) }
                }
            )) {
                Text(verbatim: file.url.lastPathComponent)
            }
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(disabled)
            .accessibilityLabel(Text(verbatim: file.url.lastPathComponent))
            FileIcon(url: file.url, size: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.url.lastPathComponent)
                    .font(.dsRowTitle)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: model.shortPath(file.url))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(model.shortPath(file.url))
            }
            Spacer(minLength: DS.Space.md)
            if let modified = file.modified {
                Text(verbatim: modified.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(1)
            }
            Text(verbatim: formattedBytes(file.bytes))
                .font(.callout.weight(.medium))
                .monospacedDigit()
                .frame(minWidth: 70, alignment: .trailing)
            RowIconButton(
                symbol: "magnifyingglass",
                help: String(localized: "Show in Finder"),
                label: String(format: String(localized: "Show %@ in Finder"), file.url.lastPathComponent)
            ) { model.reveal(file.url) }
        }
        .padding(.vertical, DS.Space.xs)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Background Items (Storage section)

/// Read-only list of login items, launch agents, daemons and bundled helpers for
/// the whole Mac. Managing them stays in System Settings › Login Items.
struct BackgroundItemsSection: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var items = LocalState<[BackgroundItem]?>(nil)
    @StateObject private var warnings = LocalState<[String]>([])
    @StateObject private var runningKnown = LocalState(true)
    @StateObject private var work = LocalState<Task<Void, Never>?>(nil)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: DS.Space.md) {
                Text("Login items, launch agents and helpers found on this Mac. Read-only — manage them in Login Items Settings.")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: DS.Space.md)
                if items.value == nil { ProgressView().controlSize(.small) }
                Button("Refresh") { load() }
                    .disabled(items.value == nil)
                    .fixedSize()
                Button("Open Login Items Settings") { openLoginItemsSettings() }
                    .fixedSize()
                    .help("Open System Settings › General › Login Items & Extensions")
            }
            .padding(.horizontal, DS.Layout.pagePadding)
            .padding(.vertical, DS.Space.md)
            Divider()

            if let items = items.value {
                if items.isEmpty {
                    EmptyState(
                        symbol: "bolt.slash",
                        title: String(localized: "No background items found"),
                        text: String(localized: "No login items, launch agents, launch daemons, privileged helpers or bundled helpers were found.")
                    ) {
                        Button("Refresh") { load() }
                    }
                } else {
                    List {
                        ForEach(items) { item in
                            BackgroundItemRow(item: item)
                        }
                        if !warnings.value.isEmpty {
                            Section {
                                ForEach(warnings.value, id: \.self) { warning in
                                    Text(warning).font(.caption).foregroundStyle(Palette.textSecondary)
                                }
                            }
                        }
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                    .environment(\.defaultMinListRowHeight, DS.Layout.rowMinHeight)
                    footer(items)
                }
            } else {
                VStack(spacing: DS.Space.md) {
                    ProgressView()
                    Text("Looking for background items…")
                        .font(.callout)
                        .foregroundStyle(Palette.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { if items.value == nil && work.value == nil { load() } }
        .onDisappear { work.value?.cancel() }
    }

    private func footer(_ items: [BackgroundItem]) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: DS.Space.md) {
                Label {
                    Text(verbatim: items.count == 1
                         ? String(localized: "1 item")
                         : String(format: String(localized: "%lld items"), items.count))
                        .font(.callout)
                        .foregroundStyle(Palette.textSecondary)
                        .monospacedDigit()
                } icon: {
                    Image(systemName: "lock")
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                }
                Spacer(minLength: DS.Space.md)
                if !runningKnown.value {
                    Text("Running state unavailable")
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                        .help("launchctl list could not be read, so running state is unknown.")
                }
                Text("Read-only: Banish lists these items and shows where they live. Turn them off in Login Items Settings.")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
            }
            .padding(.horizontal, DS.Layout.pagePadding)
            .padding(.vertical, DS.Space.lg)
        }
    }

    private func load() {
        work.value?.cancel()
        items.value = nil
        let policy = model.policy
        let apps = model.apps
        work.value = Task { @MainActor in
            let result = await Task.detached(priority: .userInitiated) {
                BackgroundItems(policy: policy, apps: apps).scan()
            }.value
            guard !Task.isCancelled else { return }
            items.value = result.items
            warnings.value = result.warnings
            runningKnown.value = result.runningStatesKnown
        }
    }

    private func openLoginItemsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
