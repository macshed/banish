import SwiftUI
import BanishCore

struct AppsView: View {
    @EnvironmentObject private var model: AppModel
    @FocusState private var searching: Bool

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 300)
            Divider()
            detail.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background {
            Button("Find") { searching = true }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    private var sidebar: some View {
        let apps = model.visibleApps
        return VStack(spacing: 8) {
            TextField("Search apps (⌘F)", text: $model.search)
                .textFieldStyle(.roundedBorder)
                .focused($searching)
            Picker("Sort by", selection: $model.sort) {
                ForEach(AppSort.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            Toggle("Dry run (nothing moves)", isOn: $model.dryRun)
                .help("Inspect and export reports without moving anything to the Trash")
                .fixedSize()

            HStack(spacing: 10) {
                Menu {
                    filterMenu
                } label: {
                    Label(filterTitle, systemImage: "line.3.horizontal.decrease.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Show only running, recent, unused, Intel-only, duplicate, Homebrew, App Store, unsigned or large apps")
                Toggle("Group by developer", isOn: $model.groupByDeveloper)
                    .toggleStyle(.checkbox)
                    .help("Show a section per developer, most sections sorted by name")
                Spacer(minLength: 0)
            }
            .font(.caption)

            Group {
                if model.batchMode {
                    List(apps, selection: $model.batchSelection) { app in
                        AppRow(app: app).tag(app.url.path)
                    }
                } else if model.groupByDeveloper {
                    List(selection: $model.selectedPath) {
                        ForEach(model.appSections) { section in
                            Section(section.title) {
                                ForEach(section.apps) { app in
                                    AppRow(app: app).tag(app.url.path)
                                }
                            }
                        }
                    }
                } else {
                    List(apps, selection: $model.selectedPath) { app in
                        AppRow(app: app).tag(app.url.path)
                    }
                }
            }
            .listStyle(.inset)
            .overlay {
                if apps.isEmpty {
                    if model.loading {
                        ProgressView("Looking for apps…")
                    } else {
                        Text(verbatim: emptySearchMessage)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            HStack(spacing: 6) {
                Group {
                    if model.batchMode {
                        Text(model.batchSelection.isEmpty
                            ? "Click apps to pick several."
                            : "\(model.batchSelection.count) selected · ⌘-click for more.")
                    } else {
                        Text(String(format: String(localized: "%lld apps. macOS’s own apps are hidden."), apps.count) +
                             (model.externalAppCount > 0
                              ? " " + String(format: String(localized: "%lld more outside the Applications folders are known."), model.externalAppCount)
                              : ""))
                            .help("Apps elsewhere on this Mac, found from Spotlight metadata. They are never removed here, and their data stays out of Leftovers.")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button(model.batchMode ? String(localized: "Done") : String(localized: "Select…")) { model.toggleBatchMode() }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .fixedSize()
                    .disabled(model.busy || model.quitting || model.loading)
                    .help(model.batchMode ? "Stop choosing apps" : "Choose several apps to remove together")
            }
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
    }

    private var emptySearchMessage: String {
        if !model.search.isEmpty {
            return String(format: String(localized: "No app matches “%@”."), model.search)
        }
        return model.filters.activeCount > 0
            ? String(localized: "No apps match the chosen filters.")
            : String(localized: "No removable apps found.")
    }

    private var filterTitle: String {
        let count = model.filters.activeCount
        return count == 0 ? String(localized: "Filter") : String(format: String(localized: "Filter (%lld)"), count)
    }

    private func sizeBinding(_ bytes: Int64) -> Binding<Bool> {
        Binding(
            get: { model.filters.minBytes == bytes },
            set: { on in model.filters.minBytes = on ? bytes : nil }
        )
    }

    @ViewBuilder private var filterMenu: some View {
        Toggle("Running", isOn: $model.filters.running)
        Toggle("Recently installed", isOn: $model.filters.recentlyInstalled)
        Toggle("Unused (90+ days)", isOn: $model.filters.unused)
        Toggle("Intel-only", isOn: $model.filters.intelOnly)
        Toggle("Duplicates", isOn: $model.filters.duplicates)
        Divider()
        Toggle("Homebrew", isOn: $model.filters.homebrew)
        Toggle("App Store", isOn: $model.filters.appStore)
        Toggle("Unsigned", isOn: $model.filters.unsigned)
        Divider()
        Menu("Larger than") {
            Toggle("10 MB", isOn: sizeBinding(10_000_000))
            Toggle("100 MB", isOn: sizeBinding(100_000_000))
            Toggle("500 MB", isOn: sizeBinding(500_000_000))
            Toggle("1 GB", isOn: sizeBinding(1_000_000_000))
        }
        if model.filters.activeCount > 0 {
            Divider()
            Button("Clear Filters") { model.filters = AppFilters() }
        }
    }

    @ViewBuilder private var detail: some View {
        if model.batchMode {
            BatchDetail()
        } else if let batch = model.lastBatch {
            BatchResultView(batch: batch)
        } else if let app = model.selectedApp {
            AppDetail(app: app)
        } else if let done = model.lastRemoval, done.items.first?.source != .orphan {
            RemovalResult(entry: done)
        } else {
            EmptyState(
                symbol: "arrow.down.app",
                title: String(localized: "Which app should go?"),
                text: String(localized: "Pick one on the left or drop it here. You see every file Banish found before anything moves.")
            ) {
                Button("Open App… (⌘O)") { model.chooseApp() }
            }
        }
    }
}

struct AppRow: View {
    @EnvironmentObject private var model: AppModel
    let app: InstalledApp

    private var used: String {
        if app.broken { return String(localized: "Damaged or incomplete") }
        if model.isRunning(app) { return String(localized: "Running") }
        guard let date = app.lastUsed else { return String(format: String(localized: "Version %@"), app.version) }
        return String(format: String(localized: "Used %@"), date.formatted(.relative(presentation: .named)))
    }

    var body: some View {
        HStack(spacing: 10) {
            if model.batchMode {
                let picked = model.batchSelection.contains(app.url.path)
                Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(picked ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
            }
            FileIcon(url: app.url)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name).lineLimit(1)
                Text(verbatim: used).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(app.bytes.map { formattedBytes($0) } ?? "…")
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .contextMenu {
            if model.protectedItems.contains(app.url.path) {
                Button("Stop Protecting") { model.removeProtection(app.url) }
            } else {
                Button("Protect App from Removal") { model.protect(app.url) }
            }
        }
    }
}

struct AppDetail: View {
    @EnvironmentObject private var model: AppModel
    let app: InstalledApp

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            factsPanel
            Divider()
            if app.broken {
                EmptyState(
                    symbol: "exclamationmark.triangle",
                    title: String(localized: "This app can’t be removed"),
                    text: String(localized: "Its bundle is damaged or incomplete, so Banish only lists it. Reinstall it, or remove it with its own installer.")
                ) {
                    EmptyView()
                }
            } else if let scan = model.scan {
                List {
                    ForEach(scan.warnings, id: \.self) { warning in
                        HStack {
                            Banner(text: warning + " " + String(localized: "Some files may be missing from this list."))
                            Button("Full Disk Access…") { model.openFullDiskAccess() }
                        }
                    }
                    if let cask = model.brewCasks[app.url.path] {
                        Banner(text: homebrewNote(cask), symbol: "shippingbox")
                    }
                    ForEach(scan.notes, id: \.self) { Banner(text: $0, symbol: "info.circle") }
                    ForEach(model.displayedCandidates) { item in
                        CandidateRow(item: item, selection: $model.selectedIDs, title: item.category.rawValue)
                    }
                    if scan.candidates.count == 1 {
                        Text(String(localized: "No other files were found in your Library."))
                            .foregroundStyle(.secondary)
                    } else if model.displayedCandidates.isEmpty,
                              !model.candidateSearch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(verbatim: String(format: String(localized: "No files match “%@”."), model.candidateSearch))
                            .foregroundStyle(.secondary)
                    }
                }
                .listStyle(.inset)
                RemoveBar(plan: model.plan)
            } else if let error = model.scanError {
                EmptyState(symbol: "exclamationmark.circle", title: String(format: String(localized: "Couldn’t inspect %@"), app.name), text: error) {
                    Button("Refresh") { model.refresh() }
                        .disabled(model.loading || model.busy || model.quitting)
                }
            } else {
                ProgressView {
                    Text(String(format: String(localized: "Finding %@’s files…"), app.name))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var facts: String {
        var parts: [String] = []
        if let arch = app.architectures { parts.append(arch) }
        if let os = app.minimumOS { parts.append(String(format: String(localized: "macOS %@+"), os)) }
        parts.append(app.signature ?? String(localized: "Not signed"))
        if app.sandboxed { parts.append(String(localized: "Sandboxed")) }
        if app.isHomebrew || model.brewCasks[app.url.path] != nil {
            parts.append(String(localized: "Homebrew"))
        }
        return parts.joined(separator: " · ")
    }

    private var sourceTitle: String {
        switch app.source {
        case .appStore: return String(localized: "App Store")
        case .homebrew: return String(localized: "Homebrew")
        case .direct: return String(localized: "Direct")
        }
    }

    private var developerText: String {
        app.developer ?? String(localized: "Unknown developer")
    }

    private var installedText: String {
        app.installDate.map { $0.formatted(date: .abbreviated, time: .omitted) }
            ?? String(localized: "Unknown")
    }

    private var lastOpenedText: String {
        if model.isRunning(app) { return String(localized: "Running now") }
        return app.lastUsed.map { $0.formatted(date: .abbreviated, time: .shortened) }
            ?? String(localized: "Never")
    }

    /// nil until the footprint scan finishes. Associated data excludes the app
    /// bundle; cache counts Caches only; reclaimable counts every unblocked item.
    private var storageStats: (data: Int64, cache: Int64, footprint: Int64, reclaimable: Int64)? {
        guard let scan = model.scan, !app.broken else { return nil }
        let others = scan.candidates.filter { $0.category != .application }
        return (
            data: others.compactMap(\.bytes).reduce(0, +),
            cache: others.filter { $0.category == .cache }.compactMap(\.bytes).reduce(0, +),
            footprint: scan.candidates.compactMap(\.bytes).reduce(0, +),
            reclaimable: scan.candidates.filter { $0.eligibility != .blocked }.compactMap(\.bytes).reduce(0, +)
        )
    }

    private var scanningText: String {
        app.broken ? String(localized: "Not available") : String(localized: "Scanning…")
    }

    private var factRows: [(String, String)] {
        var rows: [(String, String)] = [
            (String(localized: "Developer"), developerText),
            (String(localized: "Team ID"), app.teamID ?? String(localized: "Unknown")),
            (String(localized: "Source"), sourceTitle),
            (String(localized: "Installed"), installedText),
            (String(localized: "Last opened"), lastOpenedText),
            (String(localized: "Location"), model.shortPath(app.url)),
            (String(localized: "Bundle size"), formattedBytes(app.bytes))
        ]
        if let stats = storageStats {
            rows.append((String(localized: "Associated data"), formattedBytes(stats.data)))
            rows.append((String(localized: "Caches"), formattedBytes(stats.cache)))
            rows.append((String(localized: "Total footprint"), formattedBytes(stats.footprint)))
            rows.append((String(localized: "Reclaimable"), formattedBytes(stats.reclaimable)))
        } else {
            rows.append((String(localized: "Associated data"), scanningText))
            rows.append((String(localized: "Total footprint"), scanningText))
            rows.append((String(localized: "Reclaimable"), scanningText))
        }
        return rows
    }

    private var factsPanel: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 250), spacing: 14, alignment: .leading)],
            alignment: .leading, spacing: 5
        ) {
            ForEach(factRows, id: \.0) { label, value in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 104, alignment: .leading)
                    Text(value)
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(value)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var infoText: String {
        var lines = [
            "\(app.name) \(app.version)",
            "Bundle ID: \(app.bundleID)",
            "Developer: \(developerText)",
            "Team ID: \(app.teamID ?? "Unknown")",
            "Source: \(sourceTitle)",
            "Installed: \(installedText)",
            "Last opened: \(lastOpenedText)",
            "Path: \(app.url.path)",
            "Bundle size: \(formattedBytes(app.bytes))",
            "Facts: \(facts)"
        ]
        if let stats = storageStats {
            lines.append("Associated data: \(formattedBytes(stats.data))")
            lines.append("Caches: \(formattedBytes(stats.cache))")
            lines.append("Total footprint: \(formattedBytes(stats.footprint))")
            lines.append("Reclaimable: \(formattedBytes(stats.reclaimable))")
        }
        return lines.joined(separator: "\n")
    }

    private func homebrewNote(_ cask: BrewCask) -> String {
        String(
            format: String(localized: "Installed with Homebrew (cask %@ %@). To update or remove with Homebrew, use `brew` in Terminal; Banish only moves files to the Trash."),
            cask.token, cask.version)
    }

    /// The app, then what is ticked by default, then the rest, then what stays.
    private func order(_ item: Candidate) -> Int {
        if item.category == .application { return 0 }
        if item.preselected { return 1 }
        return item.eligibility == .blocked ? 3 : 2
    }

    private func filterBar(scan: ScanResult) -> some View {
        HStack(spacing: 8) {
            TextField("Filter files by name, path or reason", text: $model.candidateSearch)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
            Picker("Sort files by", selection: $model.candidateSort) {
                ForEach(CandidateSort.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            .fixedSize()
            Spacer()
            Text("\(model.displayedCandidates.count) of \(scan.candidates.count)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    private func exportMenu(scan: ScanResult) -> some View {
        let scanReport = ScanReport.appScan(app: app, scan: scan)
        let planReport = ScanReport.dryRunPlan(
            title: app.name, candidates: model.plan, app: app, warnings: scan.warnings)
        return Menu("Export…") {
            Button("Scan Report (JSON)…") { ReportExporter.export(scanReport, preferred: .json, model: model) }
            Button("Scan Report (CSV)…") { ReportExporter.export(scanReport, preferred: .csv, model: model) }
            Button("Scan Report (HTML)…") { ReportExporter.export(scanReport, preferred: .html, model: model) }
            Divider()
            Button("Dry-Run Plan (JSON)…") { ReportExporter.export(planReport, preferred: .json, model: model) }
                .disabled(model.plan.isEmpty)
            Button("Dry-Run Plan (CSV)…") { ReportExporter.export(planReport, preferred: .csv, model: model) }
                .disabled(model.plan.isEmpty)
            Button("Dry-Run Plan (HTML)…") { ReportExporter.export(planReport, preferred: .html, model: model) }
                .disabled(model.plan.isEmpty)
            Divider()
            Button("Copy Redacted Report") { ReportExporter.copyRedacted(scanReport, model: model) }
                .help("Copies JSON with your home folder and user name replaced by ~")
        }
        .fixedSize()
        .help("Export this scan or the ticked plan as JSON, CSV or HTML")
    }

    private var header: some View {
        HStack(spacing: 14) {
            FileIcon(url: app.url, size: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.title2.weight(.semibold)).lineLimit(1)
                Text(verbatim: String(format: String(localized: "Version %@ · %@"), app.version, app.bundleID))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(1)
                Text(verbatim: facts)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help("Facts read from the app bundle and its code signature")
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                if let scan = model.scan {
                    Text(formattedBytes(scan.candidates.compactMap(\.bytes).reduce(0, +)))
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                }
                HStack(spacing: 8) {
                    if let scan = model.scan, !app.broken {
                        Button("Reset App…") { model.openReset(app) }
                            .controlSize(.small)
                            .disabled(model.busy || model.quitting)
                            .help("Move caches, logs, saved state and web data to the Trash while keeping the app installed")
                        Button("Clear Caches & Logs…") { model.openCacheCleanup(app) }
                            .controlSize(.small)
                            .disabled(model.busy || model.quitting)
                            .help("Move only caches and logs named exactly for this app to the Trash, leaving the app installed")
                        exportMenu(scan: scan)
                            .controlSize(.small)
                        Button("Custom Rules…") { model.customRulesApp = app }
                            .controlSize(.small)
                            .disabled(model.busy || model.quitting)
                            .help("Add your own unticked suggestions for this app, inside the approved Library folders")
                        Menu("Select") {
                            Button("Only certain files") {
                                model.selectedIDs = Set(scan.candidates.filter(\.preselected).map(\.id))
                            }
                            Button("Everything that can be removed") {
                                model.selectedIDs = Set(scan.candidates.filter { $0.eligibility != .blocked }.map(\.id))
                            }
                            Button("Nothing") { model.selectedIDs = [] }
                        }
                        .fixedSize()
                        if model.protectedItems.contains(app.url.path) {
                            Button("Protected") { model.removeProtection(app.url) }
                                .controlSize(.small)
                                .help("This app is protected from removal. Click to allow removing it again.")
                        } else {
                            Button("Protect App") { model.protect(app.url) }
                                .controlSize(.small)
                                .help("Keep this app out of every removal, including batch removal")
                        }
                        Button("Background Items…") { model.openBackgroundItems(for: app) }
                            .controlSize(.small)
                            .disabled(model.busy || model.quitting)
                            .help("List login items, launch agents and helpers owned by this app (read-only)")
                    }
                    Button("Show in Finder") { model.reveal(app.url) }
                        .controlSize(.small)
                    Menu("Copy") {
                        Button("Copy Info") { model.copy(infoText) }
                        Button("Copy Bundle ID") { model.copy(app.bundleID) }
                        Button("Copy Path") { model.copy(app.url.path) }
                    }
                    .fixedSize()
                }
            }
        }
        .padding(16)
    }
}

/// What just happened, with undo right there.
struct RemovalResult: View {
    @EnvironmentObject private var model: AppModel
    let entry: HistoryEntry
    var onDone: (() -> Void)? = nil

    var body: some View {
        let stayed = entry.items.filter { $0.outcome != .moved }
        let appMoved = entry.items.contains { $0.category == .application && $0.outcome == .moved }
        let title = if stayed.isEmpty && appMoved {
            String(format: String(localized: "%@ is in the Trash"), entry.appName)
        } else if stayed.isEmpty {
            entry.movedCount == 1
                ? String(localized: "1 item moved to the Trash")
                : String(format: String(localized: "%lld items moved to the Trash"), entry.movedCount)
        } else {
            String(format: String(localized: "%lld of %lld items moved"), entry.movedCount, entry.items.count)
        }
        let text = entry.movedCount == 0
            ? String(localized: "Review the results below.")
            : String(format: String(localized: "%@ moved. You can put the items back until you empty the Trash."), formattedBytes(entry.movedBytes))
        VStack(spacing: 0) {
            EmptyState(
                symbol: stayed.isEmpty ? "checkmark.circle" : "exclamationmark.circle",
                title: title,
                text: text
            ) {
                HStack {
                    Button("Put Back (⌘Z)") { model.putBack(entry.id) }
                        .disabled(entry.movedCount == 0 || model.busy)
                    ReportExportMenu(report: ScanReport.historyEntry(entry))
                    Button("Done") {
                        if let onDone { onDone() } else { model.lastRemoval = nil }
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            if !stayed.isEmpty {
                List(stayed) { item in
                    VStack(alignment: .leading) {
                        Text(model.shortPath(item.original)).font(.caption.monospaced())
                        Text(item.message).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .listStyle(.inset)
                .frame(maxHeight: 200)
            }
        }
    }
}

/// Several apps chosen in the sidebar: what will move, then one button.
struct BatchDetail: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let apps = model.batchApps
        let items = model.batchItems
        let itemCount = items.reduce(0) { $0 + $1.plan.count }
        let bytes = items.reduce(Int64(0)) { $0 + $1.movedBytes }

        if apps.isEmpty {
            EmptyState(
                symbol: "checklist",
                title: "Choose apps to remove together",
                text: "Click apps on the left (⌘-click or Shift-click for more). Banish inspects each one, then moves only each app’s certain files in one pass. Everything still goes to the Trash and can be put back."
            ) {
                EmptyView()
            }
        } else {
            VStack(spacing: 0) {
                List {
                    Section("Selected apps") {
                        ForEach(apps) { app in
                            HStack(spacing: 10) {
                                FileIcon(url: app.url, size: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(app.name).fontWeight(.medium)
                                    if let error = model.batchScanErrors[app.url.path] {
                                        Text("Not included: \(error)")
                                            .font(.caption)
                                            .foregroundStyle(.orange)
                                    } else if let item = items.first(where: { $0.app.url.path == app.url.path }) {
                                        Text("\(item.plan.count) item\(item.plan.count == 1 ? "" : "s") · \(formattedBytes(item.movedBytes))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    } else if model.batchScans[app.url.path] != nil {
                                        Text("Nothing certain to move")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text("Inspecting…")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if model.isRunning(app) {
                                    Text("Running")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    Section {
                        Text("Only each app and its certain files move (caches, logs and saved state named exactly for it). A file shared by two selected apps is moved once, and data used by a duplicate copy stays. Items that may hold your data are not included here; open an app to choose them individually.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .listStyle(.inset)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(itemCount == 0
                            ? "Nothing to move yet"
                            : "\(items.count) app\(items.count == 1 ? "" : "s") · \(itemCount) item\(itemCount == 1 ? "" : "s") · \(formattedBytes(bytes))")
                            .fontWeight(.medium)
                            .monospacedDigit()
                        Text(model.scanningBatch ? "Inspecting selected apps…" : "Goes to the Trash. You can put it back.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if model.busy || model.quitting { ProgressView().controlSize(.small) }
                    if let progress = model.batchProgress {
                        Text(progress)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !items.isEmpty {
                        ReportExportMenu(
                            report: ScanReport.dryRunPlan(
                                title: "Batch", candidates: items.flatMap(\.plan),
                                warnings: Array(model.batchScanErrors.values)),
                            label: "Export Plan…",
                            includeRedactedCopy: false)
                    }
                    Button("Remove \(items.count) App\(items.count == 1 ? "" : "s")…") { model.requestBatchRemoval() }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.large)
                        .disabled(model.dryRun || items.isEmpty || model.scanningBatch || model.busy || model.quitting || model.loading)
                }
                .padding(14)
                .background(.bar)
            }
        }
    }
}

/// What a batch just did, with one button to put all of it back.
struct BatchResultView: View {
    @EnvironmentObject private var model: AppModel
    let batch: BatchResult

    var body: some View {
        VStack(spacing: 0) {
            EmptyState(
                symbol: batch.failures.isEmpty && batch.movedCount > 0 ? "checkmark.circle" : "exclamationmark.circle",
                title: "\(batch.entries.count) app\(batch.entries.count == 1 ? "" : "s") · \(batch.movedCount) item\(batch.movedCount == 1 ? "" : "s") moved to the Trash",
                text: batch.movedCount == 0
                    ? "Nothing was moved. Review the results below."
                    : "\(formattedBytes(batch.movedBytes)) moved. You can put everything back until you empty the Trash."
            ) {
                HStack {
                    Button("Put Back All (⌘Z)") { model.putBackBatch() }
                        .disabled(batch.movedCount == 0 || model.busy)
                    ReportExportMenu(report: ScanReport.historyBatch(batch.entries, failures: batch.failures))
                    Button("Done") { model.dismissBatchResult() }
                        .keyboardShortcut(.defaultAction)
                }
            }
            if !batch.failures.isEmpty {
                List(batch.failures, id: \.self) { failure in
                    Text(failure)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                .listStyle(.inset)
                .frame(maxHeight: 160)
            }
        }
    }
}
