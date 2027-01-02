import AppKit
import SwiftUI
import BanishCore

/// One thing the palette can do: a command on the app or a jump to an app.
struct PaletteItem: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let symbol: String
    let run: () -> Void
}

/// ⌘K: type to find a command or an app. Everything here only selects, opens
/// or reveals; nothing moves files.
struct CommandPaletteView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var query = LocalState("")
    @StateObject private var selection = LocalState(0)
    @FocusState private var focused: Bool

    private var items: [PaletteItem] {
        var result: [PaletteItem] = []

        for (index, tab) in Tab.allCases.enumerated() {
            result.append(PaletteItem(
                id: "tab.\(tab.rawValue)",
                title: String(format: String(localized: "Go to %@"), tab.title),
                subtitle: String(format: String(localized: "Section · ⌘%lld"), index + 1),
                symbol: "square.grid.2x2"
            ) { model.tab = tab })
        }
        result.append(PaletteItem(
            id: "refresh", title: String(localized: "Refresh"),
            subtitle: String(localized: "Rescan apps, leftovers and storage · ⌘R"),
            symbol: "arrow.clockwise"
        ) { model.refresh() })
        result.append(PaletteItem(
            id: "open", title: String(localized: "Open App…"),
            subtitle: String(localized: "Choose an application to inspect · ⌘O"),
            symbol: "folder"
        ) { model.chooseApp() })
        result.append(PaletteItem(
            id: "batch", title: model.batchMode ? String(localized: "Stop choosing several apps") : String(localized: "Remove Several Apps…"),
            subtitle: String(localized: "Batch selection in Apps"),
            symbol: "checklist"
        ) { model.tab = .apps; model.toggleBatchMode() })
        result.append(PaletteItem(
            id: "undo", title: String(localized: "Put Back Last Removal"),
            subtitle: String(localized: "Undo the most recent removal · ⌘Z"),
            symbol: "arrow.uturn.backward"
        ) { model.putBackLast() })
        result.append(PaletteItem(
            id: "help", title: String(localized: "How Banish Decides"),
            subtitle: String(localized: "Help · ⌘/"),
            symbol: "questionmark.circle"
        ) { model.showHelp = true })

        for app in model.visibleApps {
            result.append(PaletteItem(
                id: "app.\(app.url.path)",
                title: app.name,
                subtitle: app.bundleID + (app.version.isEmpty ? "" : " · \(app.version)"),
                symbol: "app"
            ) {
                model.tab = .apps
                model.search = ""
                model.selectedPath = app.url.path
            })
        }

        let needle = query.value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return Array(result.prefix(12)) }
        return result.filter {
            $0.title.lowercased().contains(needle) || $0.subtitle.lowercased().contains(needle) ||
                $0.title.lowercased().split(separator: " ").map(String.init).contains { $0.hasPrefix(needle) }
        }
    }

    var body: some View {
        let list = items
        let clamped = min(max(selection.value, 0), max(list.count - 1, 0))
        VStack(spacing: 0) {
            HStack(spacing: DS.Space.lg) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Palette.textSecondary)
                    .accessibilityHidden(true)
                TextField("Type a command or an app", text: $query.value)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focused)
                    .onSubmit { run(list, clamped) }
                    .onChange(of: query.value) { _, _ in selection.value = 0 }
                    .accessibilityLabel(String(localized: "Command palette search"))
            }
            .padding(.horizontal, DS.Space.xl)
            .padding(.vertical, 14)
            Divider()
            if list.isEmpty {
                VStack(spacing: DS.Space.sm) {
                    Image(systemName: "magnifyingglass")
                        .font(.title2)
                        .foregroundStyle(Palette.textTertiary)
                        .accessibilityHidden(true)
                    Text(verbatim: String(format: String(localized: "Nothing matches “%@”."), query.value))
                        .foregroundStyle(Palette.textSecondary)
                }
                .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                ScrollViewReader { proxy in
                    List {
                        ForEach(Array(list.enumerated()), id: \.element.id) { index, item in
                            Button {
                                selection.value = index
                                run(list, index)
                            } label: {
                                HStack(spacing: DS.Space.lg) {
                                    Image(systemName: item.symbol)
                                        .font(.system(size: 14))
                                        .frame(width: 22)
                                        .foregroundStyle(index == clamped ? Palette.accent : Palette.textSecondary)
                                        .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.title)
                                            .font(.body.weight(.medium))
                                            .lineLimit(1)
                                        Text(item.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(Palette.textSecondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: DS.Space.md)
                                    if index == clamped {
                                        Image(systemName: "return")
                                            .font(.caption)
                                            .foregroundStyle(Palette.textTertiary)
                                            .accessibilityHidden(true)
                                    }
                                }
                                .padding(.horizontal, DS.Space.md)
                                .padding(.vertical, DS.Space.sm)
                                .contentShape(Rectangle())
                                .background(index == clamped ? Palette.accent.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 7))
                            }
                            .buttonStyle(.plain)
                            .id(item.id)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 1, leading: DS.Space.md, bottom: 1, trailing: DS.Space.md))
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .onChange(of: selection.value) { _, new in
                        if list.indices.contains(new) { proxy.scrollTo(list[new].id) }
                    }
                }
            }
            Divider()
            HStack {
                Text("↑↓ to move · Return to run · Esc to close")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                Spacer()
                Button("Close") { model.showPalette = false }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, DS.Space.xl)
            .padding(.vertical, DS.Space.lg)
        }
        .background(Palette.raised)
        .frame(width: 560, height: 420)
        .onKeyPress(.downArrow) {
            move(by: 1, in: list)
            return .handled
        }
        .onKeyPress(.upArrow) {
            move(by: -1, in: list)
            return .handled
        }
        .onAppear {
            query.value = ""
            selection.value = 0
            focused = true
        }
    }

    private func move(by step: Int, in list: [PaletteItem]) {
        guard !list.isEmpty else { return }
        let count = list.count
        selection.value = ((selection.value + step) % count + count) % count
    }

    private func run(_ list: [PaletteItem], _ index: Int) {
        guard list.indices.contains(index) else { return }
        model.showPalette = false
        list[index].run()
    }
}

/// ⌘I: the core facts about the selected app, with copy actions.
struct AppInfoView: View {
    @EnvironmentObject private var model: AppModel
    let app: InstalledApp

    private var facts: String {
        var parts: [String] = []
        if let arch = app.architectures { parts.append(arch) }
        if let os = app.minimumOS { parts.append("macOS \(os)+") }
        parts.append(app.signature ?? String(localized: "Not signed"))
        if app.sandboxed { parts.append(String(localized: "Sandboxed")) }
        return parts.joined(separator: " · ")
    }

    private var summary: String {
        """
        \(app.name) \(app.version)
        Bundle ID: \(app.bundleID)
        Path: \(app.url.path)
        \(facts)
        """
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                FileIcon(url: app.url, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name).font(.title2.weight(.semibold)).lineLimit(2)
                    Text("Version \(app.version)").foregroundStyle(.secondary)
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                row(String(localized: "Bundle ID"), app.bundleID, monospaced: true)
                row(String(localized: "Location"), model.shortPath(app.url), monospaced: true)
                row(String(localized: "Facts"), facts)
                if let bytes = app.bytes {
                    row(String(localized: "Size"), formattedBytes(bytes))
                }
                if let lastUsed = app.lastUsed {
                    row(String(localized: "Last opened"), lastUsed.formatted(date: .abbreviated, time: .shortened))
                }
                row(String(localized: "Helpers"), "\(app.helperIDs.count)")
            }
            .textSelection(.enabled)
            HStack {
                Button(String(localized: "Copy Info")) { copy(summary) }
                Button(String(localized: "Copy Bundle ID")) { copy(app.bundleID) }
                Button(String(localized: "Copy Path")) { copy(app.url.path) }
                Spacer()
                Button(String(localized: "Done")) { model.infoApp = nil }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 500)
    }

    private func row(_ label: String, _ value: String, monospaced: Bool = false) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).font(monospaced ? .callout.monospaced() : .callout).textSelection(.enabled)
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
