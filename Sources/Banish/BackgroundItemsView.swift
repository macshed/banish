import AppKit
import SwiftUI
import BanishCore

struct BackgroundSheetRequest: Identifiable {
    let id = UUID()
    let app: InstalledApp?
}

/// Read-only list of login items, launch agents and daemons, privileged helpers and
/// app-bundled helpers. There are no removal controls here.
struct BackgroundItemsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let app: InstalledApp?

    @StateObject private var allItems = LocalState<[BackgroundItem]>([])
    @StateObject private var warnings = LocalState<[String]>([])
    @StateObject private var loaded = LocalState(false)
    @StateObject private var runningKnown = LocalState(true)
    @StateObject private var showAll: LocalState<Bool>

    init(app: InstalledApp?) {
        self.app = app
        _showAll = StateObject(wrappedValue: LocalState(app == nil))
    }

    private var visible: [BackgroundItem] {
        guard let app, !showAll.value else { return allItems.value }
        return allItems.value.filter { belongs($0, to: app) }
    }

    private func belongs(_ item: BackgroundItem, to app: InstalledApp) -> Bool {
        if item.path.hasPrefix(app.url.path + "/") { return true }
        if let owner = item.ownerBundleID { return owner == app.bundleID }
        return item.ownerAppName == app.name
    }

    private var subtitle: String {
        if let app, !showAll.value {
            return String(format: String(localized: "Background items owned by %@"), app.name)
        }
        return String(localized: "All background items on this Mac")
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if !loaded.value {
                ProgressView("Looking for background items…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if visible.isEmpty {
                EmptyState(symbol: "bolt.slash", title: emptyTitle, text: emptyText) {
                    Button("Refresh") { load() }
                }
            } else {
                List {
                    ForEach(visible) { item in
                        BackgroundItemRow(item: item)
                    }
                    if !warnings.value.isEmpty {
                        Section {
                            ForEach(warnings.value, id: \.self) { warning in
                                Text(warning).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
            Divider()
            footer
        }
        .frame(width: 760, height: 540)
        .onAppear { if !loaded.value { load() } }
    }

    private var emptyTitle: String {
        if let app, !showAll.value {
            return String(format: String(localized: "No background items found for %@"), app.name)
        }
        return String(localized: "No background items found")
    }

    private var emptyText: String {
        if let app, !showAll.value {
            return String(format: String(localized: "Banish found no login items, launch agents or bundled helpers inside %@. Turn on “Show all background items on this Mac” to see everything else."), app.name)
        }
        return String(localized: "No login items, launch agents, launch daemons, privileged helpers or bundled helpers were found.")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Background Items").font(.title2.weight(.semibold))
                Text(verbatim: subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if !loaded.value { ProgressView().controlSize(.small) }
            Button("Refresh") { load() }
                .disabled(!loaded.value)
            Button("Done") { dismiss() }
                .keyboardShortcut(.defaultAction)
        }
        .padding(16)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if app != nil {
                Toggle("Show all background items on this Mac", isOn: $showAll.value)
            }
            if !runningKnown.value {
                Text("Running state unavailable")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("launchctl list could not be read, so running state is unknown.")
            }
            Spacer()
            Button("Open Login Items Settings") { openLoginItemsSettings() }
                .help("Open System Settings › General › Login Items & Extensions")
        }
        .padding(12)
        .background(.bar)
    }

    private func load() {
        loaded.value = false
        let policy = model.policy
        let apps = model.apps
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                BackgroundItems(policy: policy, apps: apps).scan()
            }.value
            allItems.value = result.items
            warnings.value = result.warnings
            runningKnown.value = result.runningStatesKnown
            loaded.value = true
        }
    }

    private func openLoginItemsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

struct BackgroundItemRow: View {
    @EnvironmentObject private var model: AppModel
    let item: BackgroundItem

    private var ownerText: String {
        if let owner = item.ownerAppName {
            return String(format: String(localized: "Owner: %@"), owner)
        }
        if let id = item.ownerBundleID {
            return String(format: String(localized: "Owner: %@"), id)
        }
        return String(localized: "Owner not identified")
    }

    private var kindTitle: String {
        String(localized: String.LocalizationValue(item.kind.title))
    }

    private var purpose: String {
        String(localized: String.LocalizationValue(item.purpose))
    }

    private var location: String {
        let url = URL(fileURLWithPath: item.path)
        let parent = url.deletingLastPathComponent().path
        return parent.hasPrefix(model.policy.home.path + "/")
            ? "~" + parent.dropFirst(model.policy.home.path.count) + "/" + url.lastPathComponent
            : item.path
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: item.kind.symbol)
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(item.label)
                        .fontWeight(.medium)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(item.label)
                    Text(verbatim: kindTitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    if let running = item.running {
                        Text(running ? String(localized: "Running") : String(localized: "Not running"))
                            .font(.caption)
                            .foregroundStyle(running ? Color.green : Color.secondary)
                    }
                }
                Text(verbatim: ownerText + " · " + purpose)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: location)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                if let note = item.adminNote {
                    Text(LocalizedStringKey(note))
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Button("Show in Finder") {
                model.reveal(URL(fileURLWithPath: item.path))
            }
            .controlSize(.small)
            .accessibilityLabel(String(format: String(localized: "Show %@ in Finder"), item.label))
        }
        .padding(.vertical, 4)
    }
}
