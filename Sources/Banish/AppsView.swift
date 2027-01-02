import SwiftUI
import BanishCore

struct AppsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var searching: Bool

    var body: some View {
        HStack(spacing: 0) {
            appList
                .frame(width: DS.Layout.appListWidth)
                .background(Palette.canvas)
            Divider()
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.canvas)
        }
        .onChange(of: model.searchFocusRequest) { _, _ in
            searching = true
        }
        .dsAnimation(DS.Motion.quick, value: model.selectedPath, reduceMotion: reduceMotion)
    }

    private var apps: [InstalledApp] { model.visibleApps }

    private var appList: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                SearchField(placeholder: "Search apps", text: $model.search, focus: $searching)
                HStack(spacing: DS.Space.md) {
                    sortMenu
                    filterMenu
                    groupToggle
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, DS.Space.lg)
            .padding(.top, DS.Space.lg)
            .padding(.bottom, DS.Space.md)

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
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, DS.Layout.appRowHeight)
            .overlay {
                if apps.isEmpty {
                    if model.loading {
                        VStack(spacing: DS.Space.md) {
                            ProgressView().controlSize(.small)
                            Text("Looking for apps…")
                                .font(.caption)
                                .foregroundStyle(Palette.textSecondary)
                        }
                    } else {
                        VStack(spacing: DS.Space.md) {
                            Image(systemName: "magnifyingglass")
                                .font(.title2)
                                .foregroundStyle(Palette.textTertiary)
                                .accessibilityHidden(true)
                            Text(verbatim: emptySearchMessage)
                                .font(.callout)
                                .foregroundStyle(Palette.textSecondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                            if model.filters.activeCount > 0 {
                                Button("Clear Filters") { model.filters = AppFilters() }
                                    .controlSize(.small)
                            }
                        }
                        .padding(DS.Space.xl)
                    }
                }
            }

            Divider()
            footer
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort by", selection: $model.sort) {
                ForEach(AppSort.allCases) { Text($0.title).tag($0) }
            }
        } label: {
            Label(model.sort.title, systemImage: "arrow.up.arrow.down")
                .font(.callout)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Sort by")
    }

    private var filterMenu: some View {
        Menu {
            filterMenuContent
        } label: {
            Label(filterTitle, systemImage: "line.3.horizontal.decrease.circle")
                .font(.callout)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Show only running, recent, unused, Intel-only, duplicate, Homebrew, App Store, unsigned or large apps")
    }

    private var groupToggle: some View {
        Toggle(isOn: $model.groupByDeveloper) {
            Image(systemName: "person.2")
                .font(.callout)
        }
        .toggleStyle(.button)
        .controlSize(.small)
        .help("Group by developer")
        .accessibilityLabel(String(localized: "Group by developer"))
    }

    private var footer: some View {
        HStack(alignment: .center, spacing: DS.Space.md) {
            if model.batchMode {
                Text(verbatim: model.batchSelection.isEmpty
                     ? String(localized: "Click apps to pick several.")
                     : String(format: String(localized: "%lld selected · ⌘-click for more."), model.batchSelection.count))
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(2)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: String(format: String(localized: "%lld apps. macOS’s own apps are hidden."), apps.count))
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if model.externalAppCount > 0 {
                        Text(verbatim: String(format: String(localized: "%lld more outside the Applications folders are known."), model.externalAppCount))
                            .font(.caption2)
                            .foregroundStyle(Palette.textTertiary)
                            .lineLimit(3)
                    }
                }
                .help("Apps elsewhere on this Mac, found from Spotlight metadata. They are never removed here, and their data stays out of Leftovers.")
            }
            Spacer(minLength: DS.Space.sm)
            Button(model.batchMode ? String(localized: "Done") : String(localized: "Select…")) { model.toggleBatchMode() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize()
                .disabled(model.busy || model.quitting || model.loading)
                .help(model.batchMode ? "Stop choosing apps" : "Choose several apps to remove together")
        }
        .padding(.horizontal, DS.Space.lg)
        .padding(.vertical, DS.Space.md)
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

    @ViewBuilder private var filterMenuContent: some View {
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
        Divider()
        Toggle("Group by developer", isOn: $model.groupByDeveloper)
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
                .id(app.url.path)
                .transition(.opacity)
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
        HStack(spacing: DS.Space.md) {
            if model.batchMode {
                let picked = model.batchSelection.contains(app.url.path)
                Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(picked ? Palette.accent : Palette.textTertiary)
                    .accessibilityHidden(true)
            }
            FileIcon(url: app.url, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                HStack(spacing: DS.Space.xs) {
                    if app.broken {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Palette.warning)
                            .accessibilityHidden(true)
                    } else if model.isRunning(app) {
                        Circle()
                            .fill(Palette.success)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                    }
                    Text(verbatim: used)
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: DS.Space.sm)
            Text(verbatim: app.bytes.map { formattedBytes($0) } ?? "…")
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1)
        }
        .padding(.vertical, DS.Space.xs)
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
    @StateObject private var detailsOpen = LocalState(false)
    @FocusState private var fileSearching: Bool
    let app: InstalledApp

    var body: some View {
        VStack(spacing: 0) {
            header
            if app.broken || model.scan == nil {
                standaloneActions
            }
            Divider()
            content
        }
        .onChange(of: app.url.path) { _, _ in
            detailsOpen.value = false
            model.candidateSearch = ""
        }
    }

    @ViewBuilder private var content: some View {
        if app.broken {
            EmptyState(
                symbol: "exclamationmark.triangle",
                title: String(localized: "This app can’t be removed"),
                text: String(localized: "Its bundle is damaged or incomplete, so Banish only lists it. Reinstall it, or remove it with its own installer.")
            ) {
                EmptyView()
            }
        } else if let scan = model.scan {
            toolbar(scan: scan)
            candidateList(scan: scan)
            RemoveBar(plan: model.plan)
        } else if let error = model.scanError {
            EmptyState(
                symbol: "exclamationmark.circle",
                title: String(format: String(localized: "Couldn’t inspect %@"), app.name),
                text: error
            ) {
                Button("Refresh") { model.refresh() }
                    .disabled(model.loading || model.busy || model.quitting)
            }
        } else {
            VStack(spacing: DS.Space.md) {
                ProgressView()
                Text(verbatim: String(format: String(localized: "Finding %@’s files…"), app.name))
                    .font(.callout)
                    .foregroundStyle(Palette.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private var detailRows: [(String, String)] {
        [
            (String(localized: "Developer"), developerText),
            (String(localized: "Team ID"), app.teamID ?? String(localized: "Unknown")),
            (String(localized: "Source"), sourceTitle),
            (String(localized: "Installed"), installedText),
            (String(localized: "Last opened"), lastOpenedText),
            (String(localized: "Location"), model.shortPath(app.url))
        ]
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

    private var header: some View {
        VStack(alignment: .leading, spacing: DS.Space.md) {
            HStack(alignment: .top, spacing: DS.Space.lg) {
                FileIcon(url: app.url, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: DS.Space.sm) {
                        Text(verbatim: app.name)
                            .font(.dsPageTitle)
                            .lineLimit(1)
                            .textSelection(.enabled)
                            .help(app.name)
                        if model.protectedItems.contains(app.url.path) {
                            StatusBadge(text: String(localized: "Protected"), color: Palette.accent, symbol: "lock.fill")
                        }
                    }
                    Text(verbatim: String(format: String(localized: "Version %@ · %@"), app.version, app.bundleID))
                        .font(.dsMeta)
                        .foregroundStyle(Palette.textSecondary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(app.bundleID)
                    if !facts.isEmpty {
                        Text(verbatim: facts)
                            .font(.caption)
                            .foregroundStyle(Palette.textSecondary)
                            .lineLimit(2)
                            .help("Facts read from the app bundle and its code signature")
                    }
                }
                Spacer(minLength: DS.Space.md)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(verbatim: model.scan.map { formattedBytes($0.candidates.compactMap(\.bytes).reduce(0, +)) } ?? "…")
                        .font(.dsHeroNumber)
                        .monospacedDigit()
                        .lineLimit(1)
                    Text("Total footprint")
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                        .lineLimit(1)
                }
            }
            if !app.broken {
                HStack(alignment: .top, spacing: DS.Space.lg) {
                    Grid(alignment: .leading, horizontalSpacing: DS.Space.xl, verticalSpacing: 4) {
                        GridRow {
                            compactStat("Bundle size", formattedBytes(app.bytes))
                            compactStat("Associated data", storageStats.map { formattedBytes($0.data) } ?? scanningText)
                        }
                        GridRow {
                            compactStat("Caches", storageStats.map { formattedBytes($0.cache) } ?? scanningText)
                            compactStat("Reclaimable", storageStats.map { formattedBytes($0.reclaimable) } ?? scanningText)
                        }
                    }
                    Spacer(minLength: DS.Space.sm)
                    Button {
                        detailsOpen.value.toggle()
                    } label: {
                        Label("Details", systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(Palette.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .help("Developer, source, install date, last opened and location")
                    .popover(isPresented: $detailsOpen.value, arrowEdge: .bottom) {
                        detailsPopover
                    }
                }
            }
        }
        .padding(.horizontal, DS.Layout.pagePadding)
        .padding(.top, DS.Space.lg)
        .padding(.bottom, DS.Space.md)
    }

    private func compactStat(_ title: String, _ value: String) -> some View {
        HStack(spacing: DS.Space.xs) {
            Text(verbatim: title)
                .font(.caption)
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1)
            Text(verbatim: value)
                .font(.callout.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .fixedSize()
    }

    private var detailsPopover: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            ForEach(detailRows, id: \.0) { label, value in
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.md) {
                    Text(verbatim: label)
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                        .frame(width: 78, alignment: .leading)
                    Text(verbatim: value)
                        .font(.caption)
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(value)
                }
            }
        }
        .padding(DS.Space.lg)
        .frame(minWidth: 300)
    }

    private func actionButtons(scan: ScanResult?) -> some View {
        HStack(spacing: DS.Space.xs) {
            if let scan, !app.broken {
                exportMenu(scan: scan)
                    .controlSize(.small)
                    .fixedSize()
                moreMenu
                    .controlSize(.small)
                    .fixedSize()
            }
            RowIconButton(
                symbol: "magnifyingglass",
                help: String(localized: "Show in Finder"),
                label: String(format: String(localized: "Show %@ in Finder"), app.name)
            ) { model.reveal(app.url) }
            copyMenu
        }
    }

    private var standaloneActions: some View {
        HStack {
            Spacer(minLength: 0)
            actionButtons(scan: app.broken ? nil : model.scan)
        }
        .padding(.horizontal, DS.Layout.pagePadding)
        .padding(.bottom, DS.Space.md)
    }

    private var moreMenu: some View {
        Menu {
            Button("Reset App…") { model.openReset(app) }
                .disabled(app.broken || model.scan == nil || model.busy || model.quitting)
            Button("Clear Caches & Logs…") { model.openCacheCleanup(app) }
                .disabled(app.broken || model.scan == nil || model.busy || model.quitting)
            Button("Custom Rules…") { model.customRulesApp = app }
                .disabled(model.busy || model.quitting)
            Button("Background Items…") { model.openBackgroundItems(for: app) }
                .disabled(model.busy || model.quitting)
            Divider()
            if model.protectedItems.contains(app.url.path) {
                Button("Stop Protecting App") { model.removeProtection(app.url) }
            } else {
                Button("Protect App") { model.protect(app.url) }
            }
        } label: {
            Label("More", systemImage: "ellipsis.circle")
        }
        .fixedSize()
        .help("Reset the app, clear its caches, add custom rules, list background items or protect it")
    }

    private var copyMenu: some View {
        Menu {
            Button("Copy Info") { model.copy(infoText) }
            Button("Copy Bundle ID") { model.copy(app.bundleID) }
            Button("Copy Path") { model.copy(app.url.path) }
        } label: {
            Image(systemName: "doc.on.doc")
                .font(.system(size: 13))
                .foregroundStyle(Palette.textSecondary)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Copy Info, Bundle ID or Path")
        .accessibilityLabel(String(localized: "Copy"))
    }

    private func toolbar(scan: ScanResult) -> some View {
        HStack(spacing: DS.Space.md) {
            actionButtons(scan: scan)
            Spacer(minLength: DS.Space.sm)
            SearchField(placeholder: "Filter files", text: $model.candidateSearch, focus: $fileSearching)
                .frame(minWidth: 88, maxWidth: 130)
                .help("Filter files by name, path or reason")
            Menu {
                Picker("Sort files by", selection: $model.candidateSort) {
                    ForEach(CandidateSort.allCases) { Text($0.title).tag($0) }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.textSecondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Sort files by")
            .accessibilityLabel(String(localized: "Sort files by"))
            selectMenu(scan: scan)
                .controlSize(.small)
                .fixedSize()
            Text(verbatim: String(format: String(localized: "%lld of %lld ticked"), model.selectedIDs.count, scan.candidates.count))
                .font(.caption)
                .foregroundStyle(Palette.textSecondary)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, DS.Layout.pagePadding)
        .padding(.vertical, DS.Space.sm)
    }

    private func selectMenu(scan: ScanResult) -> some View {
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
        .help("Choose which files are ticked")
    }

    private func candidateList(scan: ScanResult) -> some View {
        List {
            ForEach(scan.warnings, id: \.self) { warning in
                HStack(spacing: DS.Space.md) {
                    Banner(text: warning + " " + String(localized: "Some files may be missing from this list."))
                    Button("Full Disk Access…") { model.openFullDiskAccess() }
                        .controlSize(.small)
                        .fixedSize()
                }
                .listRowSeparator(.hidden)
            }
            if let cask = model.brewCasks[app.url.path] {
                Banner(text: homebrewNote(cask), symbol: "shippingbox")
                    .listRowSeparator(.hidden)
            }
            ForEach(scan.notes, id: \.self) { note in
                Banner(text: note, symbol: "info.circle")
                    .listRowSeparator(.hidden)
            }
            ForEach(model.displayedCandidates) { item in
                CandidateRow(item: item, selection: $model.selectedIDs, title: item.category.rawValue)
            }
            if scan.candidates.count == 1 {
                Text(String(localized: "No other files were found in your Library."))
                    .font(.callout)
                    .foregroundStyle(Palette.textSecondary)
            } else if model.displayedCandidates.isEmpty,
                      !model.candidateSearch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(spacing: DS.Space.md) {
                    Text(verbatim: String(format: String(localized: "No files match “%@”."), model.candidateSearch))
                        .font(.callout)
                        .foregroundStyle(Palette.textSecondary)
                    Button("Clear Search") { model.candidateSearch = "" }
                        .controlSize(.small)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, DS.Space.xxl)
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, DS.Layout.rowMinHeight)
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
                HStack(spacing: DS.Space.md) {
                    Button("Put Back (⌘Z)") { model.putBack(entry.id) }
                        .buttonStyle(.borderedProminent)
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
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.shortPath(item.original))
                            .font(.caption.monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(item.message).font(.caption).foregroundStyle(Palette.textSecondary)
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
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
                title: String(localized: "Choose apps to remove together"),
                text: String(localized: "Click apps on the left (⌘-click or Shift-click for more). Banish inspects each one, then moves only each app’s certain files in one pass. Everything still goes to the Trash and can be put back.")
            ) {
                EmptyView()
            }
        } else {
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.lg) {
                    VStack(alignment: .leading, spacing: DS.Space.xs) {
                        Text("Selected apps")
                            .font(.dsPageTitle)
                        Text(verbatim: apps.count == 1
                             ? String(localized: "1 app")
                             : String(format: String(localized: "%lld apps"), apps.count))
                            .font(.dsMeta)
                            .foregroundStyle(Palette.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, DS.Layout.pagePadding)
                .padding(.top, DS.Space.xl)
                .padding(.bottom, DS.Space.lg)
                Divider()
                List {
                    ForEach(apps) { app in
                        HStack(spacing: DS.Space.lg) {
                            FileIcon(url: app.url, size: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.name).font(.dsRowTitle).lineLimit(1)
                                if let error = model.batchScanErrors[app.url.path] {
                                    Text("Not included: \(error)")
                                        .font(.caption)
                                        .foregroundStyle(Palette.warning)
                                } else if let item = items.first(where: { $0.app.url.path == app.url.path }) {
                                    Text(verbatim: item.plan.count == 1
                                         ? "\(String(localized: "1 item")) · \(formattedBytes(item.movedBytes))"
                                         : "\(String(format: String(localized: "%lld items"), item.plan.count)) · \(formattedBytes(item.movedBytes))")
                                        .font(.caption)
                                        .foregroundStyle(Palette.textSecondary)
                                } else if model.batchScans[app.url.path] != nil {
                                    Text("Nothing certain to move")
                                        .font(.caption)
                                        .foregroundStyle(Palette.textSecondary)
                                } else {
                                    Text("Inspecting…")
                                        .font(.caption)
                                        .foregroundStyle(Palette.textSecondary)
                                }
                            }
                            Spacer(minLength: DS.Space.md)
                            if model.isRunning(app) {
                                StatusBadge(text: String(localized: "Running"), color: Palette.success)
                            }
                        }
                        .padding(.vertical, DS.Space.sm)
                    }
                    Section {
                        Text("Only each app and its certain files move (caches, logs and saved state named exactly for it). A file shared by two selected apps is moved once, and data used by a duplicate copy stays. Items that may hold your data are not included here; open an app to choose them individually.")
                            .font(.callout)
                            .foregroundStyle(Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, DS.Space.sm)
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)

                VStack(spacing: 0) {
                    Divider()
                    HStack(spacing: DS.Space.lg) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: itemCount == 0
                                 ? String(localized: "Nothing to move yet")
                                 : "\(apps.count == 1 ? String(localized: "1 app") : String(format: String(localized: "%lld apps"), apps.count)) · \(itemCount == 1 ? String(localized: "1 item") : String(format: String(localized: "%lld items"), itemCount)) · \(formattedBytes(bytes))")
                                .font(.callout.weight(.semibold))
                                .monospacedDigit()
                            Text(model.scanningBatch ? String(localized: "Inspecting selected apps…") : String(localized: "Goes to the Trash. You can put it back."))
                                .font(.caption)
                                .foregroundStyle(Palette.textSecondary)
                        }
                        Spacer(minLength: DS.Space.md)
                        if model.busy || model.quitting { ProgressView().controlSize(.small) }
                        if let progress = model.batchProgress {
                            Text(verbatim: progress)
                                .font(.caption)
                                .foregroundStyle(Palette.textSecondary)
                                .lineLimit(1)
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
                            .tint(Palette.danger)
                            .controlSize(.large)
                            .disabled(model.dryRun || items.isEmpty || model.scanningBatch || model.busy || model.quitting || model.loading)
                    }
                    .padding(.horizontal, DS.Layout.pagePadding)
                    .padding(.vertical, DS.Space.lg)
                }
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
                    ? String(localized: "Nothing was moved. Review the results below.")
                    : String(format: String(localized: "%@ moved. You can put everything back until you empty the Trash."), formattedBytes(batch.movedBytes))
            ) {
                HStack(spacing: DS.Space.md) {
                    Button("Put Back All (⌘Z)") { model.putBackBatch() }
                        .buttonStyle(.borderedProminent)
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
                        .foregroundStyle(Palette.textSecondary)
                        .textSelection(.enabled)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .frame(maxHeight: 160)
            }
        }
    }
}
