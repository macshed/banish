import SwiftUI
import BanishCore

/// Self-contained read-only loader for the AI Models and Developer Data sections.
/// Nothing here can tick, move or remove anything.
@MainActor
final class ModelDataModel: ObservableObject {
    @Published var aiScan: AIModelScan?
    @Published var devGroups: [DetectedDataGroup]?
    @Published var scanning = false
    @Published var failed = false
    private var task: Task<Void, Never>?
    private var loadedKey = ""

    func loadIfNeeded(policy: PathPolicy, apps: [InstalledApp], section: StorageSection) {
        guard section == .models || section == .developer else { return }
        let key = key(policy, apps, section)
        guard task == nil, loadedKey != key || failed else { return }
        load(policy: policy, apps: apps, section: section)
    }

    func cancel() {
        task?.cancel()
        task = nil
        scanning = false
    }

    func load(policy: PathPolicy, apps: [InstalledApp], section: StorageSection) {
        guard section == .models || section == .developer else { return }
        task?.cancel()
        scanning = true
        failed = false
        let home = policy.home
        let key = key(policy, apps, section)

        task = Task {
            let work = Task.detached(priority: .userInitiated) { () -> (AIModelScan?, [DetectedDataGroup]?) in
                switch section {
                case .models:
                    return (try? await AIModels.scan(home: home), nil)
                case .developer:
                    return (nil, await DeveloperData.scan(policy: policy, installedApps: apps))
                case .folders, .map, .largeFiles, .background, .insights, .relationships:
                    return (nil, nil)
                }
            }
            let result = await withTaskCancellationHandler {
                await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled else { return }
            if let scan = result.0 {
                aiScan = scan
                loadedKey = key
            } else if let groups = result.1 {
                devGroups = groups
                loadedKey = key
            } else {
                failed = true
            }
            scanning = false
            task = nil
        }
    }

    private func key(_ policy: PathPolicy, _ apps: [InstalledApp], _ section: StorageSection) -> String {
        let appKey = section == .developer ? apps.map(\.bundleID).sorted().joined(separator: ",") : ""
        return "\(policy.home.path)|\(section.rawValue)|\(appKey)"
    }
}

struct AIModelsSection: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var data: ModelDataModel

    var body: some View {
        Group {
            if let scan = data.aiScan {
                if scan.groups.isEmpty {
                    EmptyState(
                        symbol: "brain",
                        title: String(localized: "No AI models found"),
                        text: String(localized: "Models and caches from Ollama, LM Studio, Jan, GPT4All, Hugging Face and MLX appear here, read-only.")
                    ) {
                        Button("Scan Again") { data.load(policy: model.policy, apps: model.apps, section: .models) }
                    }
                } else {
                    List {
                        if !scan.incompleteGroups.isEmpty || !scan.duplicates.isEmpty {
                            Section(String(localized: "Needs attention")) {
                                ForEach(scan.incompleteGroups) { group in
                                    HStack(spacing: 8) {
                                        Image(systemName: "arrow.down.circle")
                                            .foregroundStyle(.orange)
                                            .accessibilityHidden(true)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(group.name).lineLimit(1)
                                            Text(String(format: String(localized: "%lld incomplete files"), group.incompleteCount))
                                                .font(.caption)
                                                .foregroundStyle(.orange)
                                            Text(model.shortPath(group.path))
                                                .font(.caption.monospaced())
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                                .textSelection(.enabled)
                                        }
                                        Spacer()
                                        Text(formattedBytes(group.bytes))
                                            .font(.callout)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                        revealButton(group.path, name: group.name)
                                    }
                                    .padding(.vertical, 2)
                                }
                                ForEach(scan.duplicates) { duplicate in
                                    HStack(spacing: 8) {
                                        Image(systemName: "doc.on.doc")
                                            .foregroundStyle(.secondary)
                                            .accessibilityHidden(true)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(duplicate.name).lineLimit(1)
                                            Text(String(format: String(localized: "%lld copies in different model folders"), duplicate.groupPaths.count))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Text(model.shortPath(duplicate.groupPaths[0]))
                                                .font(.caption.monospaced())
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                                .textSelection(.enabled)
                                        }
                                        Spacer()
                                        Text(formattedBytes(duplicate.bytes))
                                            .font(.callout)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                        Section(String(localized: "Model folders")) {
                            ForEach(scan.groups) { group in
                                AIModelRow(group: group)
                            }
                        }
                    }
                    .listStyle(.inset)
                }
                footer(scan)
            } else if data.failed {
                EmptyState(
                    symbol: "exclamationmark.triangle",
                    title: String(localized: "Could not look for AI models"),
                    text: String(localized: "The model folders could not be read this time.")
                ) {
                    Button("Scan Again") { data.load(policy: model.policy, apps: model.apps, section: .models) }
                }
            } else {
                ProgressView("Looking for AI models…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func revealButton(_ url: URL, name: String) -> some View {
        Button {
            model.reveal(url)
        } label: {
            Image(systemName: "magnifyingglass")
        }
        .buttonStyle(.borderless)
        .help("Show in Finder")
        .accessibilityLabel(String(format: String(localized: "Show %@ in Finder"), name))
    }

    private func footer(_ scan: AIModelScan) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Text(verbatim: String(format: String(localized: "%@ · %@ in AI model folders"),
                                      groupsLabel(scan.groups.count), formattedBytes(scan.totalBytes)))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            Text(String(localized: "Banish never removes model weights. These folders are shown read-only; remove them in the app or in Finder."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }
    }

    private func groupsLabel(_ count: Int) -> String {
        count == 1 ? String(localized: "1 folder") : String(format: String(localized: "%lld folders"), count)
    }
}

struct AIModelRow: View {
    @EnvironmentObject private var model: AppModel
    let group: AIModelGroup

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: group.kind.symbol)
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(group.name).lineLimit(1)
                    Text(group.kind.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if group.shared {
                        Text(String(localized: "Shared"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.blue)
                    }
                    if group.incomplete {
                        Text(String(format: String(localized: "%lld incomplete"), group.incompleteCount))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.orange)
                    }
                }
                Text(model.shortPath(group.path))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                if !group.usedBy.isEmpty {
                    Text(String(format: String(localized: "Used by: %@"), group.usedBy.joined(separator: ", ")))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            Text(verbatim: group.fileCount == 1 ? String(localized: "1 file") : String(format: String(localized: "%lld files"), group.fileCount))
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Text(formattedBytes(group.bytes))
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 70, alignment: .trailing)
            Button {
                model.reveal(group.path)
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help("Show in Finder")
            .accessibilityLabel(String(format: String(localized: "Show %@ in Finder"), group.name))
        }
        .padding(.vertical, 2)
    }
}

struct DeveloperDataSection: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var data: ModelDataModel

    private var sections: [(owner: String, items: [DetectedDataGroup])] {
        let groups = data.devGroups ?? []
        var order: [String] = []
        var byOwner: [String: [DetectedDataGroup]] = [:]
        for group in groups {
            if byOwner[group.ownerAppName] == nil { order.append(group.ownerAppName) }
            byOwner[group.ownerAppName, default: []].append(group)
        }
        return order.map { ($0, byOwner[$0] ?? []) }
    }

    var body: some View {
        Group {
            if let groups = data.devGroups {
                if groups.isEmpty {
                    EmptyState(
                        symbol: "hammer",
                        title: String(localized: "No developer data found"),
                        text: String(localized: "Derived data, simulators, IDE caches and containers appear here read-only when their app is installed.")
                    ) {
                        Button("Scan Again") { data.load(policy: model.policy, apps: model.apps, section: .developer) }
                    }
                } else {
                    List {
                        ForEach(sections, id: \.owner) { section in
                            Section(section.owner) {
                                ForEach(section.items) { group in
                                    DeveloperDataRow(group: group)
                                }
                            }
                        }
                    }
                    .listStyle(.inset)
                }
                footer(groups)
            } else if data.failed {
                EmptyState(
                    symbol: "exclamationmark.triangle",
                    title: String(localized: "Could not look for developer data"),
                    text: String(localized: "The developer folders could not be read this time.")
                ) {
                    Button("Scan Again") { data.load(policy: model.policy, apps: model.apps, section: .developer) }
                }
            } else {
                ProgressView("Looking for developer data…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func footer(_ groups: [DetectedDataGroup]) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Text(verbatim: String(format: String(localized: "%@ · %@ in developer data"),
                                      groups.count == 1 ? String(localized: "1 item") : String(format: String(localized: "%lld items"), groups.count),
                                      formattedBytes(groups.reduce(0) { $0 + $1.bytes })))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            Text(String(localized: "Read-only: Banish never removes developer data or virtual machines. Remove them in Finder or in the app; caches and derived data are rebuilt."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }
    }
}

struct DeveloperDataRow: View {
    @EnvironmentObject private var model: AppModel
    let group: DetectedDataGroup

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: group.kind.symbol)
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(group.title).lineLimit(1)
                    Text(group.kind.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(String(localized: "Never removed"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Text(model.shortPath(group.path))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Text(group.note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Text(formattedBytes(group.bytes))
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 70, alignment: .trailing)
            Button {
                model.reveal(group.path)
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help("Show in Finder")
            .accessibilityLabel(String(format: String(localized: "Show %@ in Finder"), group.title))
        }
        .padding(.vertical, 2)
    }
}


/// Wrapper used by the Storage tab for the read-only AI Models and Developer Data sections.
struct ModelDataSection: View {
    @EnvironmentObject private var model: AppModel
    let section: StorageSection
    @StateObject private var data = ModelDataModel()

    var body: some View {
        Group {
            if section == .models {
                AIModelsSection(data: data)
            } else {
                DeveloperDataSection(data: data)
            }
        }
        .onAppear { data.loadIfNeeded(policy: model.policy, apps: model.apps, section: section) }
        .onDisappear { data.cancel() }
    }
}
