import AppKit
import SwiftUI
import BanishCore

enum Tab: String, CaseIterable, Identifiable {
    case apps = "Apps"
    case leftovers = "Leftovers"
    case history = "History"
    case storage = "Storage"
    var id: Self { self }

    var title: String {
        switch self {
        case .apps: String(localized: "Apps")
        case .leftovers: String(localized: "Leftovers")
        case .history: String(localized: "History")
        case .storage: String(localized: "Storage")
        }
    }

    var symbol: String {
        switch self {
        case .apps: "square.grid.2x2"
        case .leftovers: "shippingbox"
        case .history: "clock.arrow.circlepath"
        case .storage: "internaldrive"
        }
    }
}

extension AppSort {
    var title: String {
        switch self {
        case .size: String(localized: "Size")
        case .lastUsed: String(localized: "Longest unused")
        case .name: String(localized: "Name")
        case .installDate: String(localized: "Install date")
        case .developer: String(localized: "Developer")
        }
    }
}

enum StorageSort: String, CaseIterable, Identifiable {
    case size = "Size"
    case name = "Name"
    var id: Self { self }

    var title: String {
        switch self {
        case .size: String(localized: "Size")
        case .name: String(localized: "Name")
        }
    }
}

enum CandidateSort: String, CaseIterable, Identifiable {
    case category = "Category"
    case size = "Size"
    case confidence = "Confidence"
    var id: Self { self }

    var title: String {
        switch self {
        case .category: String(localized: "Category")
        case .size: String(localized: "Size")
        case .confidence: String(localized: "Confidence")
        }
    }
}

struct RemovalRequest {
    let app: InstalledApp?
    let plan: [Candidate]
    var largeFiles = false
}

struct BatchResult {
    let entries: [HistoryEntry]
    let failures: [String]

    var movedCount: Int { entries.reduce(0) { $0 + $1.movedCount } }
    var movedBytes: Int64 { entries.reduce(0) { $0 + $1.movedBytes } }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var tab: Tab = .apps {
        didSet {
            if oldValue == .storage, tab != .storage {
                storageTask?.cancel()
                scanningStorage = false
            }
            if tab == .leftovers, leftovers == nil { loadLeftovers() }
            if tab == .storage, storage == nil || storageFailed { loadStorage() }
        }
    }
    @Published var apps: [InstalledApp] = []
    @Published var search = ""
    @Published var sort: AppSort = .size {
        didSet {
            guard oldValue != sort else { return }
            UserDefaults.standard.set(sort.rawValue, forKey: Self.sortKey)
        }
    }
    @Published var filters = AppFilters() {
        didSet { if oldValue != filters { Self.save(filters) } }
    }
    @Published var groupByDeveloper = false {
        didSet {
            guard oldValue != groupByDeveloper else { return }
            UserDefaults.standard.set(groupByDeveloper, forKey: Self.groupKey)
        }
    }
    @Published var loading = false
    @Published var inventoryWarnings: [String] = []
    /// Apps Spotlight knows outside the Applications folders (never removable here).
    @Published private(set) var externalAppCount = 0
    /// Homebrew casks keyed by the installed app's path (read-only Caskroom metadata).
    @Published private(set) var brewCasks: [String: BrewCask] = [:]
    /// Sheet request for the read-only background items list.
    @Published var backgroundRequest: BackgroundSheetRequest?

    @Published var selectedPath: String? {
        didSet {
            guard oldValue != selectedPath else { return }
            if selectedPath != nil, lastRemoval?.items.first?.source != .orphan { lastRemoval = nil }
            inspect()
        }
    }
    @Published var scan: ScanResult?
    @Published private(set) var scanError: String?
    @Published var selectedIDs = Set<String>()
    @Published var candidateSearch = ""
    @Published var candidateSort: CandidateSort = .category

    /// Read-only inspection mode: every removal entry point refuses and explains.
    @Published var dryRun: Bool {
        didSet { UserDefaults.standard.set(dryRun, forKey: Self.dryRunKey) }
    }
    static let dryRunKey = "banish.dryRun"
    static let dryRunMessage = String(localized: "Dry run is on: nothing was moved. Turn off Dry run to move items to the Trash.")

    /// nil until the first leftovers scan.
    @Published var leftovers: CleanupScanResult?
    @Published var leftoverIDs = Set<String>()
    @Published var scanningLeftovers = false
    @Published var leftoverSearch = ""
    @Published var showKeptLeftovers = false
    @Published var leftoverGrouping: LeftoverGrouping = .bundleID
    @Published var leftoverSort: LeftoverSort = .largest

    /// nil until the first storage scan.
    @Published var storage: [StorageGroup]?
    @Published var scanningStorage = false
    @Published var storageSearch = ""
    @Published var storageSort: StorageSort = .size
    @Published var storageSection: StorageSection = .folders
    @Published private(set) var storageFailed = false

    @Published var showWelcome = !UserDefaults.standard.bool(forKey: "banish.welcomeSeen")
    @Published var showHelp = false
    @Published var showPalette = false
    /// Bumped by ⌘F so the visible section can focus its own search field.
    @Published var searchFocusRequest = 0
    @Published var infoApp: InstalledApp?
    @Published var explaining: Candidate?

    // Caches and logs of a kept app, scanned on demand in a sheet.
    @Published var cacheCleanupApp: InstalledApp?
    @Published var cacheScan: ScanResult?
    @Published var cacheSelection = Set<String>()
    @Published var cacheScanning = false
    @Published var cacheError: String?
    @Published var cacheConfirming = false
    @Published var cacheResult: HistoryEntry?
    /// App whose custom-rules sheet is open.
    @Published var customRulesApp: InstalledApp?

    // Reset of a kept app, scanned on demand in a sheet.
    @Published var resetApp: InstalledApp?
    @Published var resetScan: ScanResult?
    @Published var resetSelection = Set<String>()
    @Published var resetScanning = false
    @Published var resetError: String?
    @Published var resetConfirming = false
    @Published var resetResult: HistoryEntry?
    @Published var resetReopen = true

    @Published var history: [HistoryEntry] = []
    @Published var lastRemoval: HistoryEntry?
    @Published var busy = false
    @Published var running = Set<String>()
    @Published var confirming = false
    @Published var quitPrompt = false
    @Published private(set) var quitting = false
    @Published private(set) var removalRequest: RemovalRequest?
    @Published var message: String?
    private var pendingReviews: [ReviewRequest] = []

    @Published var batchMode = false
    @Published var batchSelection = Set<String>() {
        didSet { if oldValue != batchSelection { scheduleBatchScan() } }
    }
    @Published private(set) var batchScans: [String: ScanResult] = [:]
    @Published private(set) var batchScanErrors: [String: String] = [:]
    @Published private(set) var scanningBatch = false
    @Published private(set) var batchRequest: [BatchRemovalItem] = []
    @Published var batchConfirming = false
    @Published var batchQuitPrompt = false
    @Published private(set) var batchProgress: String?
    @Published var lastBatch: BatchResult?
    /// Canonical paths the user protected from removal (sorted, from protected.json).
    @Published private(set) var protectedItems: [String] = []

    let policy: PathPolicy
    private let operations: OperationCoordinator
    private let notifier: RemovalNotifying
    private var scanTask: Task<Void, Never>?
    private var sizeTask: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?
    private var leftoversTask: Task<Void, Never>?
    private var cacheTask: Task<Void, Never>?
    private var resetTask: Task<Void, Never>?
    private var storageTask: Task<Void, Never>?
    private var spotlightTask: Task<Void, Never>?
    private var trashWatchTask: Task<Void, Never>?
    private var trashSeen = Set<String>()
    private var trashedQueue: [String] = []
    private var sizeCache: [String: CachedSize] = [:]
    private var sizeCacheDirty = false
    private var batchTask: Task<Void, Never>?
    private var started = false

    private var sizeCacheURL: URL {
        policy.library.appendingPathComponent("Application Support/Banish/size-cache.json")
    }

    /// An app someone moved to the Trash outside Banish, offered as a leftovers hint.
    @Published var trashedApp: String?

    var trashedAppName: String {
        (trashedApp as NSString?)?.deletingPathExtension ?? ""
    }

    private static let sortKey = "banish.appSort"
    private static let filtersKey = "banish.appFilters"
    private static let groupKey = "banish.groupByDeveloper"

    init(policy: PathPolicy = PathPolicy(), operations: OperationCoordinator? = nil, notifier: RemovalNotifying? = nil) {
        self.policy = policy
        self.operations = operations ?? OperationCoordinator(policy: policy, isKnownApp: Self.isKnownApp)
        self.notifier = notifier ?? (Bundle.main.bundleIdentifier == nil ? NoopNotifier() : UserNotificationPoster())
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: Self.sortKey), let saved = AppSort(rawValue: raw) {
            sort = saved
        }
        if let data = defaults.data(forKey: Self.filtersKey),
           let saved = try? JSONDecoder().decode(AppFilters.self, from: data) {
            filters = saved
        }
        groupByDeveloper = defaults.bool(forKey: Self.groupKey)
        self.dryRun = UserDefaults.standard.bool(forKey: Self.dryRunKey)
        protectedItems = ProtectedItems.load(policy: policy).paths
    }

    // MARK: - Protected items

    /// This policy plus the protected list on disk, for scans and settings.
    private var scanningPolicy: PathPolicy {
        var current = policy
        current.protectedPaths = mergedProtectedPaths()
        return current
    }

    private func mergedProtectedPaths() -> [String] {
        Array(Set(policy.protectedPaths).union(ProtectedItems.load(policy: policy).paths)).sorted()
    }

    func protect(_ url: URL) {
        updateProtection { $0.add(url) }
    }

    func removeProtection(_ url: URL) {
        updateProtection { $0.remove(url) }
    }

    private func updateProtection(_ change: (inout ProtectedItems) -> Bool) {
        var items = ProtectedItems.load(policy: policy)
        guard change(&items) else { return }
        do {
            try items.save(policy: policy)
        } catch {
            message = error.localizedDescription
            return
        }
        let saved = ProtectedItems.load(policy: policy)
        protectedItems = saved.paths
        if let warning = saved.warning { message = warning }
        guard !busy, !quitting else { return }
        // Rescan what is on screen so the change takes effect at once.
        selectedIDs.removeAll()
        leftoverIDs.removeAll()
        cacheSelection.removeAll()
        if selectedApp != nil { inspect() }
        if leftovers != nil { loadLeftovers() }
        if let app = cacheCleanupApp { scanCaches(for: app) }
    }

    private static func save(_ filters: AppFilters) {
        if let data = try? JSONEncoder().encode(filters) {
            UserDefaults.standard.set(data, forKey: filtersKey)
        }
    }

    /// Offscreen renders and fresh installs start with default list settings.
    static func resetSavedPreferences() {
        for key in [sortKey, filtersKey, groupKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private nonisolated static let isKnownApp: @Sendable (String) -> Bool = { id in
        if ExternalApps.shared.contains(id) { return true }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return false }
        return !url.pathComponents.contains(".Trash") && !url.pathComponents.contains(".Trashes")
    }

    // MARK: - Derived

    var visibleApps: [InstalledApp] {
        AppInventory.visible(
            apps, query: search, filters: filters,
            context: AppInventoryContext(runningBundleIDs: running), sort: sort)
    }

    var appSections: [AppSection] {
        AppInventory.sections(visibleApps)
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    var selectedApp: InstalledApp? { apps.first { $0.url.path == selectedPath } }

    var batchApps: [InstalledApp] {
        apps.filter { !$0.protected && batchSelection.contains($0.url.path) }
    }

    var batchItems: [BatchRemovalItem] {
        BatchPlanner.make(apps: batchApps, scans: batchScans)
    }

    var plan: [Candidate] {
        RemovalPlanner.make(candidates: scan?.candidates ?? [], selection: selectedIDs)
    }

    /// The scan's candidates after the AppDetail filter and sort.
    var displayedCandidates: [Candidate] {
        let query = candidateSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        let indexed = (scan?.candidates ?? []).enumerated().filter { _, item in
            guard !query.isEmpty else { return true }
            return item.url.lastPathComponent.localizedCaseInsensitiveContains(query)
                || item.url.path.localizedCaseInsensitiveContains(query)
                || item.reason.localizedCaseInsensitiveContains(query)
                || item.category.rawValue.localizedCaseInsensitiveContains(query)
        }
        func group(_ item: Candidate) -> Int {
            if item.category == .application { return 0 }
            if item.preselected { return 1 }
            return item.eligibility == .blocked ? 3 : 2
        }
        func confidenceRank(_ item: Candidate) -> Int {
            if item.eligibility == .blocked { return 3 }
            switch item.confidence {
            case .high: return 0
            case .likely: return 1
            case .review: return 2
            }
        }
        return indexed.sorted { left, right in
            switch candidateSort {
            case .category:
                let l = group(left.element), r = group(right.element)
                return l != r ? l < r : left.offset < right.offset
            case .size:
                let l = left.element.bytes ?? -1, r = right.element.bytes ?? -1
                return l != r ? l > r : left.offset < right.offset
            case .confidence:
                let l = confidenceRank(left.element), r = confidenceRank(right.element)
                if l != r { return l < r }
                let lb = left.element.bytes ?? -1, rb = right.element.bytes ?? -1
                return lb != rb ? lb > rb : left.offset < right.offset
            }
        }.map(\.element)
    }

    var leftoverPlan: [Candidate] {
        RemovalPlanner.make(candidates: leftovers?.candidates ?? [], selection: leftoverIDs)
    }

    var keptLeftoverCount: Int {
        leftovers?.candidates.filter { $0.eligibility == .blocked }.count ?? 0
    }

    var cachePlan: [Candidate] {
        RemovalPlanner.make(candidates: cacheScan?.candidates ?? [], selection: cacheSelection)
    }

    /// What the Reset sheet may offer (never the app, launch agents or blocked items).
    var resetAvailable: [Candidate] {
        AppResetPlanner.available(candidates: resetScan?.candidates ?? [])
    }

    var resetPlan: [Candidate] {
        RemovalPlanner.make(candidates: resetAvailable, selection: resetSelection)
    }

    func visibleLeftovers() -> [Candidate] {
        let all = leftovers?.candidates ?? []
        let hasRemovable = all.contains { $0.eligibility == .manual }
        let includeKept = showKeptLeftovers || !hasRemovable
        let query = leftoverSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        return all.filter { item in
            if !includeKept && item.eligibility == .blocked { return false }
            guard !query.isEmpty else { return true }
            return item.url.lastPathComponent.localizedCaseInsensitiveContains(query) ||
                item.bundleID.localizedCaseInsensitiveContains(query) ||
                item.category.rawValue.localizedCaseInsensitiveContains(query) ||
                item.reason.localizedCaseInsensitiveContains(query)
        }
    }

    var visibleStorage: [StorageGroup] {
        let query = storageSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = (storage ?? []).filter { group in
            query.isEmpty ||
                group.name.localizedCaseInsensitiveContains(query) ||
                group.category.rawValue.localizedCaseInsensitiveContains(query)
        }
        return filtered.sorted { left, right in
            switch storageSort {
            case .size where left.bytes != right.bytes:
                return left.bytes > right.bytes
            case .name where left.name.caseInsensitiveCompare(right.name) != .orderedSame:
                return left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending
            case .size, .name:
                return left.bytes != right.bytes
                    ? left.bytes > right.bytes
                    : left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending
            }
        }
    }

    var leftoverSections: [LeftoverSection] {
        LeftoverOrganizer.sections(
            visibleLeftovers(), grouping: leftoverGrouping, sort: leftoverSort)
    }

    func leftoverSectionTitle(_ section: LeftoverSection) -> String {
        let name = leftoverGrouping == .developer
            ? String(format: String(localized: "%@ · developer"), section.title)
            : section.title
        return String(format: String(localized: "%@ · %lld · %@"), name, section.items.count, formattedBytes(section.bytes))
    }

    var movedTotal: Int {
        history.reduce(0) { $0 + $1.movedCount }
    }

    var movedBytesTotal: Int64 {
        history.reduce(0) { $0 + $1.movedBytes }
    }

    func dismissWelcome() {
        UserDefaults.standard.set(true, forKey: "banish.welcomeSeen")
        showWelcome = false
    }

    func revealTrash(_ item: HistoryItem) {
        if let url = item.trashed, FileManager.default.fileExists(atPath: url.path) {
            reveal(url)
        } else {
            message = String(localized: "This item is no longer in the Trash (it may have been emptied).")
        }
    }

    func isRunning(_ app: InstalledApp) -> Bool {
        !running.isDisjoint(with: app.helperIDs.union([app.bundleID]))
    }

    // MARK: - Loading

    func start() {
        guard !started else { return }
        started = true
        updateRunning()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.updateRunning() }
            }
        }
        sizeCache = SizeCache.load(from: sizeCacheURL)
        let protected = ProtectedItems.load(policy: policy)
        protectedItems = protected.paths
        if let warning = protected.warning { message = warning }
        refresh()
        loadHistory()
        startTrashWatcher()
        NotificationCenter.default.addObserver(
            forName: .banishReviewRequested, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.drainReviewRequests() }
        }
    }

    /// Handles links (`banish://review?...`), "Open With Banish" and the Services menu.
    /// A request that arrives before the app list is loaded waits for the next refresh.
    func drainReviewRequests() {
        let requests = ReviewRouter.shared.takePending()
        for request in requests {
            switch request {
            case .path(let path):
                let url = URL(fileURLWithPath: path)
                if apps.contains(where: { $0.url.standardizedFileURL.path == url.standardizedFileURL.path }) {
                    open(url)
                } else if loading || apps.isEmpty {
                    pendingReviews.append(request)
                } else {
                    open(url)
                }
            case .bundleID(let id):
                if let app = apps.first(where: { $0.bundleID == id }) {
                    open(app.url)
                } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                    open(url)
                } else {
                    message = String(format: String(localized: "No installed application has the bundle identifier “%@”."), id)
                }
            }
        }
    }

    private var trashURL: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".Trash")
    }

    /// Polls the Trash lightly so an app moved there in Finder can be offered
    /// its leftovers. Without Full Disk Access the Trash cannot be listed.
    private func startTrashWatcher() {
        trashSeen = TrashWatch.appNames(in: trashURL)
        trashWatchTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard !Task.isCancelled else { return }
                self?.checkTrash()
            }
        }
    }

    private func checkTrash() {
        let current = TrashWatch.appNames(in: trashURL)
        // Banish's own moves are recorded (and still pending in lastRemoval while reloading).
        var own = Set(history.flatMap { $0.items.compactMap { $0.trashed?.lastPathComponent } })
        if let last = lastRemoval {
            own.formUnion(last.items.compactMap { $0.trashed?.lastPathComponent })
        }
        let added = TrashWatch.arrived(current: current, previous: trashSeen, own: own)
        trashSeen = current
        // Several apps trashed between polls are offered one after another.
        for name in added where name != trashedApp && !trashedQueue.contains(name) {
            trashedQueue.append(name)
        }
        showNextTrashedApp()
    }

    private func showNextTrashedApp() {
        guard trashedApp == nil, !busy, !trashedQueue.isEmpty else { return }
        trashedApp = trashedQueue.removeFirst()
    }

    /// Dismisses the current notice and offers the next app, if one is waiting.
    func dismissTrashedApp() {
        trashedApp = nil
        showNextTrashedApp()
    }

    /// The user chose to look for leftovers of an app moved to the Trash in Finder.
    func checkTrashLeftovers() {
        trashedApp = nil
        trashedQueue.removeAll()
        guard !busy, !quitting else { return }
        showKeptLeftovers = true
        leftoverSearch = ""
        tab = .leftovers
        loadLeftovers()
    }

    private func updateRunning() {
        running = Set(NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }.compactMap(\.bundleIdentifier))
    }

    /// Lists apps at once, then fills in sizes a few at a time.
    func refresh() {
        guard !busy, !quitting else { return }
        loading = true
        loadTask?.cancel()
        sizeTask?.cancel()
        let policy = policy

        loadTask = Task {
            let work = Task.detached(priority: .userInitiated) {
                let result = try AppDiscovery(policy: policy).load()
                let brew = BrewInventory.scan(applicationRoots: policy.applicationRoots)
                let casks = result.apps.reduce(into: [String: BrewCask]()) { found, app in
                    guard !app.protected, let cask = brew.cask(for: app) else { return }
                    found[app.url.path] = cask
                }
                return (result, casks)
            }
            do {
                let loaded = try await withTaskCancellationHandler {
                    try await work.value
                } onCancel: {
                    work.cancel()
                }
                let result = loaded.0
                let casks = loaded.1
                guard !Task.isCancelled else { return }
                let old = Dictionary(apps.map { ($0.url.path, $0) }, uniquingKeysWith: { a, _ in a })
                brewCasks = casks
                apps = result.apps.map {
                    var app = $0
                    app.isHomebrew = casks[app.url.path] != nil
                    if let previous = old[app.url.path], previous.identity == app.identity {
                        app.bytes = previous.bytes
                    }
                    if app.bytes == nil {
                        app.bytes = SizeCache.size(for: app.url, identity: app.identity, in: sizeCache)
                    }
                    return app
                }
                inventoryWarnings = result.warnings
                // Rescan the open app too, so "changed since the scan" has a way out.
                if selectedApp == nil { selectedPath = nil } else { inspect() }
                measureSizes()
                refreshExternalApps()
                if !pendingReviews.isEmpty {
                    let waiting = pendingReviews
                    pendingReviews = []
                    for request in waiting {
                        if case .path(let path) = request { open(URL(fileURLWithPath: path)) }
                    }
                }
                if batchMode {
                    // Drop apps that are no longer installed from the selection.
                    let installed = Set(apps.map(\.url.path))
                    let kept = batchSelection.intersection(installed)
                    if kept != batchSelection {
                        batchSelection = kept
                    } else if !batchSelection.isEmpty {
                        scheduleBatchScan()
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                message = error.localizedDescription
                inventoryWarnings = [String(localized: "The app list could not be refreshed.")]
            }
            loading = false
        }
        if tab == .leftovers || leftovers != nil || scanningLeftovers { loadLeftovers() }
        if tab == .storage || storage != nil || scanningStorage { loadStorage() }
    }

    /// Apps outside the Applications folders, found through Spotlight metadata
    /// only. Their bundle IDs keep their data from being offered as leftovers.
    private func refreshExternalApps() {
        spotlightTask?.cancel()
        let policy = policy
        spotlightTask = Task { [weak self] in
            let ids = await SpotlightApps.refresh(policy: policy)
            guard !Task.isCancelled else { return }
            self?.externalAppCount = ids.count
        }
    }

    private func measureSizes() {
        let urls = apps.filter { !$0.protected }.map(\.url)
        sizeTask = Task {
            await SizeCalculator.measureEach(urls) { index, size in
                await MainActor.run {
                    guard !Task.isCancelled,
                          let row = apps.firstIndex(where: { $0.url.path == urls[index].path }) else { return }
                    apps[row].bytes = size
                    if let size {
                        sizeCache = SizeCache.updated(
                            sizeCache, url: apps[row].url, identity: apps[row].identity, bytes: size)
                        sizeCacheDirty = true
                    }
                }
            }
            if !Task.isCancelled, sizeCacheDirty {
                sizeCacheDirty = false
                SizeCache.save(sizeCache, to: sizeCacheURL)
            }
        }
    }

    // MARK: - One app

    func inspect() {
        scanTask?.cancel()
        scan = nil
        scanError = nil
        selectedIDs = []
        candidateSearch = ""
        guard let app = selectedApp else { return }
        let policy = scanningPolicy
        let protected = ProtectedItems(paths: policy.protectedPaths)
        let inventory = apps

        scanTask = Task {
            let work = Task.detached(priority: .userInitiated) {
                try await FootprintScanner(policy: policy, protectedItems: protected).scan(app, inventory: inventory)
            }
            do {
                let result = try await withTaskCancellationHandler {
                    try await work.value
                } onCancel: {
                    work.cancel()
                }
                guard !Task.isCancelled else { return }
                scan = result
                selectedIDs = Set(result.candidates.filter(\.preselected).map(\.id))
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled { scanError = error.localizedDescription }
            }
        }
    }

    /// Custom rules changed: rescan the app on screen so new suggestions appear.
    func reloadAfterCustomRuleChange() {
        guard !busy, !quitting, selectedApp != nil else { return }
        inspect()
    }

    /// An app opened from the panel or dropped on the window.
    func open(_ url: URL) {
        let path = url.standardizedFileURL.path
        tab = .apps
        if batchMode { toggleBatchMode() }
        if let app = apps.first(where: { $0.url.standardizedFileURL.path == path }) {
            if app.protected {
                message = String(format: String(localized: "%@ is part of macOS or is Banish itself, so it can't be removed."), app.name)
            } else {
                search = ""
                selectedPath = app.url.path
            }
        } else {
            message = String(format: String(localized: "Banish removes apps that are in the Applications folder. Move “%@” there, then press ⌘R."), url.lastPathComponent)
        }
    }

    func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = policy.applicationRoots.first
        panel.prompt = String(localized: "Show Files")
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    // MARK: - Remove

    /// ⌘⌫. In a text field it is the text's own shortcut; the button must not be.
    func removeShortcut() {
        if let editor = NSApp.keyWindow?.firstResponder as? NSTextView {
            editor.deleteToBeginningOfLine(nil)
        } else {
            requestRemoval()
        }
    }

    func requestRemoval() {
        guard !busy, !quitting, !loading, !confirming, !quitPrompt else { return }
        if dryRun { message = Self.dryRunMessage; return }
        if tab == .leftovers {
            let plan = leftoverPlan
            guard !scanningLeftovers, !plan.isEmpty else { return }
            removalRequest = RemovalRequest(app: nil, plan: plan)
            confirming = true
        } else if tab == .apps, let app = selectedApp {
            let plan = plan
            guard !plan.isEmpty else { return }
            removalRequest = RemovalRequest(app: app, plan: plan)
            updateRunning()
            if isRunning(app) { quitPrompt = true } else { confirming = true }
        }
    }

    func requestLargeFileRemoval(_ plan: [Candidate]) {
        guard !busy, !quitting, !loading, !confirming, !quitPrompt else { return }
        if dryRun { message = Self.dryRunMessage; return }
        guard !plan.isEmpty else { return }
        removalRequest = RemovalRequest(app: nil, plan: plan, largeFiles: true)
        confirming = true
    }

    func quitSelected(_ request: RemovalRequest) {
        guard let app = request.app, !busy, !quitting else { return }
        quitting = true
        let ids = app.helperIDs.union([app.bundleID])
        for running in NSWorkspace.shared.runningApplications
        where ids.contains(running.bundleIdentifier ?? "") {
            running.terminate()
        }
        Task {
            defer { quitting = false }
            for _ in 0..<30 {
                updateRunning()
                if !isRunning(app) {
                    confirming = true
                    return
                }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            message = String(format: String(localized: "%@ is still running. Quit it (it may live in the menu bar), then try again. Nothing was moved."), app.name)
        }
    }

    func remove(_ request: RemovalRequest) {
        if dryRun { message = Self.dryRunMessage; return }
        guard !busy, !quitting else { return }
        let selection = Set(request.plan.map(\.id))
        perform(request) {
            if request.largeFiles {
                return try await self.operations.executeLargeFileCleanup(
                    title: String(localized: "Large Files"), candidates: request.plan,
                    selection: selection)
            }
            guard let app = request.app else {
                return try await self.operations.executeCleanup(
                    title: "Leftovers", candidates: request.plan, selection: selection)
            }
            let ids = app.helperIDs.union([app.bundleID])
            return try await self.operations.execute(
                app: app, candidates: request.plan, selection: selection,
                isRunning: {
                    await MainActor.run {
                        NSWorkspace.shared.runningApplications.contains {
                            !$0.isTerminated && ids.contains($0.bundleIdentifier ?? "")
                        }
                    }
                })
        }
    }

    private func perform(_ request: RemovalRequest, work: @escaping () async throws -> HistoryEntry) {
        busy = true
        Task {
            var done: HistoryEntry?
            do {
                done = try await work()
            } catch {
                message = error.localizedDescription
            }
            busy = false
            if let done {
                if let app = request.app, selectedPath == app.url.path { selectedPath = nil }
                lastRemoval = done
                lastBatch = nil
                leftoverIDs = []
                leftoverSearch = ""
                if let notice = RemovalNoticeBuilder.make(
                    appName: request.app?.name, movedCount: done.movedCount, movedBytes: done.movedBytes) {
                    notifier.postRemoval(notice)
                }
            }
            reload()
        }
    }

    private func reload() {
        loadHistory()
        refresh()
    }

    // MARK: - Several apps at once

    func toggleBatchMode() {
        guard !busy, !quitting else { return }
        batchMode.toggle()
        if batchMode {
            selectedPath = nil
            lastRemoval = nil
            lastBatch = nil
        } else {
            batchTask?.cancel()
            scanningBatch = false
            batchSelection = []
            batchScans = [:]
            batchScanErrors = [:]
        }
    }

    /// Scans the selected apps so the confirmation knows exactly what will move.
    private func scheduleBatchScan() {
        batchTask?.cancel()
        batchScans = [:]
        batchScanErrors = [:]
        let selected = batchApps
        guard batchMode, !selected.isEmpty else {
            scanningBatch = false
            return
        }
        scanningBatch = true
        let policy = scanningPolicy
        let protected = ProtectedItems(paths: policy.protectedPaths)
        let inventory = apps

        batchTask = Task {
            var scans: [String: ScanResult] = [:]
            var errors: [String: String] = [:]
            for app in selected {
                if Task.isCancelled { return }
                let work = Task.detached(priority: .userInitiated) {
                    try await FootprintScanner(policy: policy, protectedItems: protected).scan(app, inventory: inventory)
                }
                do {
                    let result = try await withTaskCancellationHandler {
                        try await work.value
                    } onCancel: {
                        work.cancel()
                    }
                    guard !Task.isCancelled else { return }
                    scans[app.url.path] = result
                } catch {
                    guard !Task.isCancelled else { return }
                    errors[app.url.path] = error.localizedDescription
                }
                let pending = selected.filter {
                    scans[$0.url.path] == nil && errors[$0.url.path] == nil
                }.count
                batchScans = scans
                batchScanErrors = errors
                scanningBatch = pending > 0
            }
            batchScans = scans
            batchScanErrors = errors
            scanningBatch = false
        }
    }

    func requestBatchRemoval() {
        guard !busy, !quitting, !loading, !confirming, !quitPrompt,
              !batchConfirming, !batchQuitPrompt, !scanningBatch else { return }
        if dryRun { message = Self.dryRunMessage; return }
        let request = batchItems
        guard !request.isEmpty else { return }
        batchRequest = request
        updateRunning()
        if request.contains(where: { isRunning($0.app) }) {
            batchQuitPrompt = true
        } else {
            batchConfirming = true
        }
    }

    func quitBatch() {
        guard !batchRequest.isEmpty, !busy, !quitting else { return }
        let apps = batchRequest.map(\.app).filter { isRunning($0) }
        guard !apps.isEmpty else {
            batchConfirming = true
            return
        }
        quitting = true
        let ids = apps.reduce(into: Set<String>()) { result, app in
            result.formUnion(app.helperIDs)
            result.insert(app.bundleID)
        }
        for running in NSWorkspace.shared.runningApplications
        where ids.contains(running.bundleIdentifier ?? "") {
            running.terminate()
        }
        Task {
            defer { quitting = false }
            for _ in 0..<30 {
                updateRunning()
                if apps.allSatisfy({ !isRunning($0) }) {
                    batchConfirming = true
                    return
                }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            let names = apps.filter { isRunning($0) }.map(\.name).joined(separator: ", ")
            message = "\(names) still running. Quit it (it may live in the menu bar), then try again. Nothing was moved."
        }
    }

    func removeBatch() {
        if dryRun { message = Self.dryRunMessage; return }
        guard !busy, !quitting else { return }
        let request = batchRequest
        guard !request.isEmpty else { return }
        batchRequest = []
        busy = true
        Task {
            var entries: [HistoryEntry] = []
            var failures: [String] = []
            for (index, item) in request.enumerated() {
                batchProgress = "Removing \(index + 1) of \(request.count): \(item.app.name)…"
                let selection = Set(item.plan.map(\.id))
                let ids = item.app.helperIDs.union([item.app.bundleID])
                do {
                    let entry = try await operations.execute(
                        app: item.app, candidates: item.plan, selection: selection,
                        isRunning: {
                            await MainActor.run {
                                NSWorkspace.shared.runningApplications.contains {
                                    !$0.isTerminated && ids.contains($0.bundleIdentifier ?? "")
                                }
                            }
                        })
                    entries.append(entry)
                } catch {
                    failures.append("\(item.app.name): \(error.localizedDescription)")
                }
            }
            busy = false
            batchProgress = nil
            batchSelection = []
            batchMode = false
            lastRemoval = entries.last
            lastBatch = entries.isEmpty ? nil : BatchResult(entries: entries, failures: failures)
            if let notice = RemovalNoticeBuilder.make(
                appName: nil,
                movedCount: entries.reduce(0) { $0 + $1.movedCount },
                movedBytes: entries.reduce(0) { $0 + $1.movedBytes }) {
                notifier.postRemoval(notice)
            }
            if !failures.isEmpty { message = failures.joined(separator: "\n") }
            reload()
        }
    }

    // MARK: - Put back

    func loadHistory() {
        Task {
            do {
                history = try await operations.history()
            } catch {
                message = String(format: String(localized: "Banish could not read its history, so it will not move anything. %@"), error.localizedDescription)
            }
        }
    }

    func putBack(_ entry: UUID, item: UUID? = nil) {
        guard !busy, !quitting else { return }
        busy = true
        Task {
            do {
                if let item {
                    try await operations.putBack(entryID: entry, itemID: item)
                } else {
                    let failures = try await operations.putBackAll(entryID: entry)
                    if !failures.isEmpty { message = failures.joined(separator: "\n") }
                }
            } catch {
                message = error.localizedDescription
            }
            busy = false
            if lastRemoval?.id == entry { lastRemoval = nil }
            if cacheResult?.id == entry {
                cacheResult = nil
                if let app = cacheCleanupApp { scanCaches(for: app) }
            }
            if resetResult?.id == entry {
                resetResult = nil
                if let app = resetApp { scanForReset(app) }
            }
            reload()
        }
    }

    // MARK: - History tools

    /// Puts back only some items of one removal (for example the app without its data).
    func putBackSubset(_ entry: UUID, itemIDs: Set<UUID>) {
        guard !busy, !quitting, !itemIDs.isEmpty else { return }
        busy = true
        Task {
            do {
                let failures = try await operations.restore(entryID: entry, subsetOfItemIDs: itemIDs)
                if !failures.isEmpty { message = failures.joined(separator: "\n") }
            } catch {
                message = error.localizedDescription
            }
            busy = false
            if lastRemoval?.id == entry { lastRemoval = nil }
            if cacheResult?.id == entry {
                cacheResult = nil
                if let app = cacheCleanupApp { scanCaches(for: app) }
            }
            reload()
        }
    }

    /// Moves a trashed item into a folder the user picks instead of its original location.
    func restoreToAlternative(_ entry: UUID, item: HistoryItem) {
        guard !busy, !quitting else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Restore Here")
        panel.message = String(format: String(localized: "Choose a folder for “%@”. Its original location is left untouched."), item.original.lastPathComponent)
        panel.directoryURL = policy.home
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        busy = true
        Task {
            do {
                try await operations.restoreToAlternative(entryID: entry, itemID: item.id, to: folder)
                let target = folder.appendingPathComponent(item.original.lastPathComponent)
                message = String(format: String(localized: "Restored “%@” to %@"), item.original.lastPathComponent, shortPath(target))
            } catch {
                message = error.localizedDescription
            }
            busy = false
            if lastRemoval?.id == entry { lastRemoval = nil }
            if cacheResult?.id == entry {
                cacheResult = nil
                if let app = cacheCleanupApp { scanCaches(for: app) }
            }
            reload()
        }
    }

    /// Saves the whole history as JSON or CSV. The chosen file extension decides the format.
    func exportHistory(defaultCSV: Bool) {
        guard !busy, !history.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = defaultCSV ? [.commaSeparatedText] : [.json]
        panel.nameFieldStringValue = defaultCSV ? "Banish History.csv" : "Banish History.json"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let csv = url.pathExtension.lowercased() != "json"
            let text = try (csv ? HistoryExport.csv(history) : HistoryExport.json(history))
            try Data(text.utf8).write(to: url, options: .atomic)
            message = String(format: String(localized: "Exported history to %@"), shortPath(url))
        } catch {
            message = error.localizedDescription
        }
    }

    /// Forgets Banish's removal records only; everything stays in the Trash.
    func clearHistory() {
        guard !busy, !quitting else { return }
        busy = true
        Task {
            do {
                try await operations.clearHistory(keepingTrash: true)
                message = String(localized: "History cleared. Removed items are still in the Trash.")
            } catch {
                message = error.localizedDescription
            }
            busy = false
            lastRemoval = nil
            lastBatch = nil
            reload()
        }
    }

    /// ⌘Z: put back the most recent removal that still has items in the Trash.
    func undoLast() {
        // While typing, ⌘Z undoes text, never a removal.
        if let editor = NSApp.keyWindow?.firstResponder as? NSTextView {
            editor.undoManager?.undo()
            return
        }
        putBackLast()
    }

    /// Puts back the most recent removal without the text-editing check, for the menu bar.
    func putBackLast() {
        if let batch = lastBatch, !batch.entries.isEmpty {
            putBackBatch()
        } else if let entry = history.first(where: { $0.movedCount > 0 }) {
            putBack(entry.id)
        }
    }

    /// Puts back every app and file from the last batch, as far as the Trash still has them.
    func putBackBatch() {
        guard !busy, !quitting, let batch = lastBatch else { return }
        busy = true
        Task {
            var failures: [String] = []
            for entry in batch.entries {
                do {
                    failures += try await operations.putBackAll(entryID: entry.id)
                } catch {
                    failures.append("\(entry.appName): \(error.localizedDescription)")
                }
            }
            busy = false
            if !failures.isEmpty { message = failures.joined(separator: "\n") }
            lastBatch = nil
            if lastRemoval != nil { lastRemoval = nil }
            reload()
        }
    }

    func dismissBatchResult() {
        lastBatch = nil
        lastRemoval = nil
    }

    // MARK: - Caches and logs of a kept app

    func openCacheCleanup(_ app: InstalledApp) {
        guard !busy, !quitting else { return }
        cacheCleanupApp = app
        scanCaches(for: app)
    }

    func closeCacheCleanup() {
        cacheTask?.cancel()
        cacheCleanupApp = nil
        cacheScan = nil
        cacheSelection = []
        cacheError = nil
        cacheResult = nil
        cacheScanning = false
    }

    func scanCaches(for app: InstalledApp) {
        guard !busy, !quitting else { return }
        cacheTask?.cancel()
        cacheScanning = true
        cacheScan = nil
        cacheSelection = []
        cacheError = nil
        cacheResult = nil
        let policy = scanningPolicy
        let inventory = apps
        cacheTask = Task {
            let work = Task.detached(priority: .userInitiated) {
                try await CacheCleanupScanner(policy: policy).scan(app, inventory: inventory)
            }
            do {
                let result = try await withTaskCancellationHandler {
                    try await work.value
                } onCancel: {
                    work.cancel()
                }
                guard !Task.isCancelled else { return }
                cacheScan = result
                cacheScanning = false
            } catch is CancellationError {
                cacheScanning = false
            } catch {
                guard !Task.isCancelled else { return }
                cacheError = error.localizedDescription
                cacheScanning = false
            }
        }
    }

    func requestCacheCleanup() {
        if dryRun { message = Self.dryRunMessage; return }
        guard !busy, !quitting, !cacheScanning, let app = cacheCleanupApp else { return }
        guard !isRunning(app) else {
            message = "\(app.name) is running. Quit it first. Nothing was moved."
            return
        }
        guard !cachePlan.isEmpty else { return }
        cacheConfirming = true
    }

    func removeCaches() {
        if dryRun { message = Self.dryRunMessage; return }
        guard !busy, !quitting, let app = cacheCleanupApp else { return }
        let plan = cachePlan
        guard !plan.isEmpty else { return }
        let selection = Set(plan.map(\.id))
        let ids = app.helperIDs.union([app.bundleID])
        busy = true
        Task {
            var done: HistoryEntry?
            do {
                done = try await operations.executeCacheCleanup(
                    app: app, candidates: plan, selection: selection,
                    isRunning: {
                        await MainActor.run {
                            NSWorkspace.shared.runningApplications.contains {
                                !$0.isTerminated && ids.contains($0.bundleIdentifier ?? "")
                            }
                        }
                    })
            } catch {
                message = error.localizedDescription
            }
            busy = false
            if let done {
                cacheResult = done
                cacheSelection = []
                if let notice = RemovalNoticeBuilder.make(
                    appName: nil, movedCount: done.movedCount, movedBytes: done.movedBytes) {
                    notifier.postRemoval(notice)
                }
            }
            reload()
        }
    }

    // MARK: - Reset an installed app

    func openReset(_ app: InstalledApp) {
        guard !busy, !quitting else { return }
        resetReopen = true
        resetApp = app
        scanForReset(app)
    }

    func closeReset() {
        resetTask?.cancel()
        resetApp = nil
        resetScan = nil
        resetSelection = []
        resetError = nil
        resetResult = nil
        resetScanning = false
    }

    func scanForReset(_ app: InstalledApp) {
        guard !busy, !quitting else { return }
        resetTask?.cancel()
        resetScanning = true
        resetScan = nil
        resetSelection = []
        resetError = nil
        resetResult = nil
        let policy = policy
        let inventory = apps
        resetTask = Task {
            let work = Task.detached(priority: .userInitiated) {
                try await FootprintScanner(policy: policy).scan(app, inventory: inventory)
            }
            do {
                let result = try await withTaskCancellationHandler {
                    try await work.value
                } onCancel: {
                    work.cancel()
                }
                guard !Task.isCancelled else { return }
                resetScan = result
                resetSelection = Set(AppResetPlanner.make(
                    candidates: result.candidates,
                    categories: AppResetPlanner.defaultCategories).map(\.id))
                resetScanning = false
            } catch is CancellationError {
                resetScanning = false
            } catch {
                guard !Task.isCancelled else { return }
                resetError = error.localizedDescription
                resetScanning = false
            }
        }
    }

    /// Ticks or unticks every offered item of one category.
    func setResetCategory(_ category: BanishCore.Category, selected: Bool) {
        for item in resetAvailable where item.category == category {
            if selected { resetSelection.insert(item.id) } else { resetSelection.remove(item.id) }
        }
    }

    func resetCategorySelected(_ category: BanishCore.Category) -> Bool {
        let items = resetAvailable.filter { $0.category == category }
        return !items.isEmpty && items.allSatisfy { resetSelection.contains($0.id) }
    }

    func requestReset() {
        guard !busy, !quitting, !resetScanning, let app = resetApp else { return }
        guard !resetPlan.isEmpty else { return }
        guard !isRunning(app) else {
            message = "\(app.name) is running. Quit it first. Nothing was moved."
            return
        }
        resetConfirming = true
    }

    func performReset() {
        guard !busy, !quitting, let app = resetApp, let scan = resetScan else { return }
        let plan = resetPlan
        guard !plan.isEmpty else { return }
        let selection = Set(plan.map(\.id))
        let ids = app.helperIDs.union([app.bundleID])
        let reopen = resetReopen
        busy = true
        Task {
            var done: HistoryEntry?
            do {
                done = try await operations.executeReset(
                    app: app, candidates: scan.candidates, selection: selection,
                    isRunning: {
                        await MainActor.run {
                            NSWorkspace.shared.runningApplications.contains {
                                !$0.isTerminated && ids.contains($0.bundleIdentifier ?? "")
                            }
                        }
                    })
            } catch {
                message = error.localizedDescription
            }
            busy = false
            if let done {
                resetResult = done
                resetSelection = []
                if reopen, !app.protected {
                    NSWorkspace.shared.open(app.url)
                }
                if let notice = RemovalNoticeBuilder.make(
                    appName: app.name, movedCount: done.movedCount, movedBytes: done.movedBytes) {
                    notifier.postRemoval(notice)
                }
            }
            reload()
        }
    }

    // MARK: - Leftovers

    private func loadLeftovers() {
        guard !busy else { return }
        leftoversTask?.cancel()
        scanningLeftovers = true
        leftoverIDs = []
        let pending = loadTask
        let policy = scanningPolicy

        leftoversTask = Task {
            await pending?.value
            await spotlightTask?.value
            guard !Task.isCancelled else { return }

            let records = try? await operations.history()
            guard !Task.isCancelled else { return }
            var removed: [String: String] = [:]
            for entry in records ?? [] {
                for item in entry.items
                where item.category == .application && item.outcome == .moved {
                    removed[item.bundleID] = removed[item.bundleID] ?? entry.appName
                }
            }
            let installed = Set(apps.flatMap { [$0.bundleID] + $0.helperIDs })
            let complete = inventoryWarnings.isEmpty && records != nil

            let work = Task.detached(priority: .userInitiated) {
                await OrphanScanner(policy: policy, isKnownApp: Self.isKnownApp)
                    .scan(installedBundleIDs: installed, frozenBundleIDs: removed, inventoryComplete: complete)
            }
            let result = await withTaskCancellationHandler {
                await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled else { return }
            let historyWarning = records == nil ? [String(localized: "Removal history could not be read.")] : []
            leftovers = CleanupScanResult(candidates: result.candidates, warnings: historyWarning + result.warnings)
            scanningLeftovers = false
        }
    }

    // MARK: - Storage (read-only)

    func loadStorage() {
        storageTask?.cancel()
        scanningStorage = true
        storageFailed = false
        let policy = policy

        storageTask = Task {
            let work = Task.detached(priority: .userInitiated) {
                try await StorageScan(policy: policy).scan()
            }
            let result = await withTaskCancellationHandler {
                try? await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled else { return }
            if let result {
                storage = result
            } else if !(work.isCancelled) {
                storageFailed = true
            }
            scanningStorage = false
        }
    }

    func openFullDiskAccess() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Background items (read-only)

    func openBackgroundItems(for app: InstalledApp?) {
        guard !busy, !quitting else { return }
        backgroundRequest = BackgroundSheetRequest(app: app)
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func requestSearchFocus() {
        searchFocusRequest &+= 1
    }

    func shortPath(_ url: URL) -> String {
        url.path.hasPrefix(policy.home.path + "/")
            ? "~" + url.path.dropFirst(policy.home.path.count)
            : url.path
    }
}
