import AppKit
import SwiftUI
import BanishCore

@main
enum Launcher {
    static func main() async {
        // Draws the screens to PNG files from a fake Mac, without opening a window.
        if let folder = ProcessInfo.processInfo.environment["BANISH_RENDER"] {
            await Render.run(into: URL(fileURLWithPath: folder))
        } else {
            BanishApp.main()
        }
    }
}

struct BanishApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Banish", id: "main") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 920, minHeight: 560)
                .background(WindowRegistration())
                .onAppear { model.start() }
        }
        .defaultSize(width: 1040, height: 700)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open App…") { model.chooseApp() }
                    .keyboardShortcut("o", modifiers: .command)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Put Back Last Removal") { model.undoLast() }
                    .keyboardShortcut("z", modifiers: .command)
            }
            CommandMenu("Go") {
                ForEach(Array(Tab.allCases.enumerated()), id: \.element) { index, tab in
                    Button(tab.title) { model.tab = tab }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                }
                Divider()
                Button("Refresh") { model.refresh() }
                    .keyboardShortcut("r", modifiers: .command)
                Toggle("Dry Run (nothing moves)", isOn: $model.dryRun)
                Divider()
                Button("Background Items…") { model.openBackgroundItems(for: model.selectedApp) }
                Divider()
                Button("Move to Trash…") { model.removeShortcut() }
                    .keyboardShortcut(.delete, modifiers: .command)
            }
            CommandMenu("Actions") {
                Button("Command Palette…") { model.showPalette = true }
                    .keyboardShortcut("k", modifiers: .command)
                Divider()
                Button("App Information…") {
                    if let app = model.selectedApp { model.infoApp = app }
                }
                .keyboardShortcut("i", modifiers: .command)
                .disabled(model.selectedApp == nil)
                Button("Rescan Selected App") { model.inspect() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(model.selectedApp == nil)
                Button("Reveal Selected in Finder") {
                    if let app = model.selectedApp { model.reveal(app.url) }
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(model.selectedApp == nil)
                Button("Copy Selected App Path") {
                    guard let app = model.selectedApp else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(app.url.path, forType: .string)
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(model.selectedApp == nil)
            }
            CommandGroup(replacing: .help) {
                Button("How Banish Decides") { model.showHelp = true }
                    .keyboardShortcut("/", modifiers: .command)
            }
        }

        Settings {
            SettingsView().environmentObject(model)
        }

        MenuBarExtra("Banish", systemImage: "trash") {
            MenuBarView().environmentObject(model)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tabSelection: Binding<Tab?> {
        Binding(
            get: { model.tab },
            set: { value in if let value { model.tab = value } }
        )
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: DS.Layout.sidebarIdeal)
                .background(Palette.sidebar)
            Divider()
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background {
            Button("Find") { model.requestSearchFocus() }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    model.requestSearchFocus()
                } label: {
                    Label("Search", systemImage: "magnifyingglass")
                }
                .help("Focus the search field in this section (⌘F)")
                Button {
                    model.refresh()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(model.loading || model.busy || model.quitting)
                .help("Refresh apps, leftovers and storage (⌘R)")
                Button {
                    model.showHelp = true
                } label: {
                    Label("How Banish Decides", systemImage: "questionmark.circle")
                }
                .help("How Banish Decides (⌘/)")
            }
        }
        .sheet(isPresented: $model.showWelcome) { WelcomeView().environmentObject(model) }
        .sheet(isPresented: $model.showHelp) { HelpView().environmentObject(model) }
        .sheet(isPresented: $model.showPalette) { CommandPaletteView().environmentObject(model) }
        .sheet(item: $model.infoApp) { app in
            AppInfoView(app: app).environmentObject(model)
        }
        .sheet(item: $model.explaining) { item in
            ExplainView(item: item).environmentObject(model)
        }
        .sheet(item: $model.cacheCleanupApp) { app in
            CacheCleanupSheet(app: app).environmentObject(model)
        }
        .sheet(item: $model.customRulesApp) { app in
            CustomRulesView(app: app).environmentObject(model)
        }
        .onOpenURL { ReviewRouter.shared.submit(url: $0) }
        .sheet(item: $model.resetApp) { app in
            ResetAppView(app: app).environmentObject(model)
        }
        .sheet(item: $model.backgroundRequest) { request in
            BackgroundItemsView(app: request.app).environmentObject(model)
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let app = urls.first(where: { $0.pathExtension.lowercased() == "app" }) else { return false }
            model.open(app)
            return true
        }
        .confirmationDialog(confirmTitle, isPresented: $model.confirming, presenting: model.removalRequest) { request in
            Button("Move to Trash", role: .destructive) { model.remove(request) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Only the ticked items move. You can put them back until you empty the Trash.")
        }
        .alert(quitTitle,
               isPresented: $model.quitPrompt, presenting: model.removalRequest) { request in
            Button("Quit") { model.quitSelected(request) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Save your work. Banish asks it to quit and never forces it.")
        }
        .alert(
            "\(model.trashedAppName.isEmpty ? "An app" : model.trashedAppName) was moved to the Trash",
            isPresented: Binding(
                get: { model.trashedApp != nil },
                set: { if !$0 { model.dismissTrashedApp() } }
            )
        ) {
            Button("Check Leftovers") { model.checkTrashLeftovers() }
            Button("Not Now", role: .cancel) {}
        } message: {
            Text("Banish can look for caches, logs and preferences that app left behind. Nothing is ticked for you.")
        }
        .confirmationDialog(batchConfirmTitle, isPresented: $model.batchConfirming) {
            Button("Move to Trash", role: .destructive) { model.removeBatch() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(model.batchRequest.map(\.app.name).joined(separator: ", ")). Only each app’s certain files move. You can put them back until you empty the Trash.")
        }
        .alert(batchQuitTitle, isPresented: $model.batchQuitPrompt) {
            Button("Quit") { model.quitBatch() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Save your work. Banish asks them to quit and never forces it.")
        }
        .alert("Banish", isPresented: Binding(
            get: { model.message != nil },
            set: { if !$0 { model.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.message ?? "")
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: tabSelection) {
                ForEach(Tab.allCases) { tab in
                    Label(tab.title, systemImage: tab.symbol)
                        .font(.body)
                        .padding(.vertical, 4)
                        .tag(tab)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 36)
            sidebarFooter
        }
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: DS.Space.md) {
            Divider()
            Toggle(isOn: $model.dryRun) {
                Label(String(localized: "Dry run"), systemImage: "eye")
                    .font(.callout)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .help("Dry run: nothing will be moved. Export the report to review.")
            Button {
                model.showHelp = true
            } label: {
                Label(String(localized: "How Banish Decides"), systemImage: "questionmark.circle")
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.textSecondary)
            .help("How Banish Decides")
        }
        .padding(.horizontal, DS.Space.md)
        .padding(.top, DS.Space.sm)
        .padding(.bottom, DS.Space.md)
    }

    private var detail: some View {
        VStack(spacing: 0) {
            if !model.inventoryWarnings.isEmpty {
                Banner(text: model.inventoryWarnings.joined(separator: " "))
                    .padding(.horizontal, DS.Layout.pagePadding)
                    .padding(.top, DS.Space.lg)
                    .transition(.opacity)
            }
            if model.dryRun {
                Banner(text: String(localized: "Dry run: nothing will be moved. Export the report to review."), symbol: "eye")
                    .padding(.horizontal, DS.Layout.pagePadding)
                    .padding(.top, DS.Space.lg)
                    .transition(.opacity)
            }
            Group {
                switch model.tab {
                case .apps: AppsView()
                case .leftovers: LeftoversView()
                case .history: HistoryView()
                case .storage: StorageView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Palette.canvas)
        .dsAnimation(DS.Motion.standard, value: model.dryRun, reduceMotion: reduceMotion)
    }

    private var confirmTitle: String {
        guard let request = model.removalRequest else { return String(localized: "Move to Trash?") }
        let plan = request.plan
        let size = formattedBytes(plan.compactMap(\.bytes).reduce(0, +))
        let name = request.app?.name ?? (request.largeFiles
            ? String(localized: "Large Files")
            : String(localized: "Leftovers"))
        let items = plan.count == 1
            ? String(localized: "1 item")
            : String(format: String(localized: "%lld items"), plan.count)
        return String(format: String(localized: "%@ · Move %@ (%@) to the Trash?"), name, items, size)
    }

    private var quitTitle: String {
        let name = model.removalRequest?.app?.name ?? String(localized: "the app")
        return String(format: String(localized: "Quit %@ first?"), name)
    }

    private var batchConfirmTitle: String {
        let items = model.batchRequest
        let count = items.reduce(0) { $0 + $1.plan.count }
        let size = formattedBytes(items.reduce(Int64(0)) { $0 + $1.movedBytes })
        return "\(items.count) app\(items.count == 1 ? "" : "s") · Move \(count) item\(count == 1 ? "" : "s") (\(size)) to the Trash?"
    }

    private var batchQuitTitle: String {
        let running = model.batchRequest.map(\.app).filter { model.isRunning($0) }.map(\.name)
        return running.isEmpty ? "Quit running apps first?" : "Quit \(running.joined(separator: ", ")) first?"
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var notifyOnRemoval = LocalState(
        UserDefaults.standard.object(forKey: UserNotificationPoster.enabledKey) as? Bool ?? true)

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? String(localized: "development build")
    }

    var body: some View {
        Form {
            Section {
                Text(String(localized: "Banish works without it. macOS may then hide or refuse some app data, such as sandbox containers, and the Trash. To allow it: open the settings below, press +, choose Banish, then quit and reopen Banish."))
                    .font(.callout)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: DS.Space.md) {
                    Button("Open Full Disk Access Settings") { model.openFullDiskAccess() }
                    Button("Show Banish in Finder") { model.reveal(Bundle.main.bundleURL) }
                }
            } header: {
                Label("Full Disk Access", systemImage: "lock.shield")
            }

            Section {
                Toggle(isOn: Binding(
                    get: { notifyOnRemoval.value },
                    set: { value in
                        notifyOnRemoval.value = value
                        UserDefaults.standard.set(value, forKey: UserNotificationPoster.enabledKey)
                    }
                )) {
                    Text("Notify when a removal finishes")
                }
                .toggleStyle(.switch)
            } header: {
                Label("Notifications", systemImage: "bell")
            }

            Section {
                if model.protectedItems.isEmpty {
                    Text("None yet.")
                        .foregroundStyle(Palette.textSecondary)
                } else {
                    ForEach(model.protectedItems, id: \.self) { path in
                        HStack(alignment: .firstTextBaseline, spacing: DS.Space.md) {
                            Image(systemName: "lock.fill")
                                .font(.caption)
                                .foregroundStyle(Palette.textSecondary)
                                .accessibilityHidden(true)
                            Text(verbatim: model.shortPath(URL(fileURLWithPath: path)))
                                .font(.callout.monospaced())
                                .lineLimit(2)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                                .help(path)
                            Spacer(minLength: DS.Space.md)
                            Button("Remove") {
                                model.removeProtection(URL(fileURLWithPath: path))
                            }
                            .controlSize(.small)
                            .accessibilityLabel(String(format: String(localized: "Stop protecting %@"), URL(fileURLWithPath: path).lastPathComponent))
                        }
                    }
                }
            } header: {
                Label("Protected items", systemImage: "lock")
            } footer: {
                Text(String(localized: "Banish never moves these items or anything inside them, and Put Back leaves them in the Trash. Protect a file from its right-click menu or an app from its detail view."))
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section {
                HStack(spacing: DS.Space.md) {
                    Button("How Banish Decides") { model.showHelp = true }
                    Button("Releases & Updates") {
                        // Opens the releases page in the browser; Banish itself never uses the network.
                        if let url = URL(string: "https://github.com/macshed/banish/releases") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                Text(String(localized: "Updates are installed by downloading the next release; Banish does not update itself."))
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(String(format: String(localized: "Banish %@. Free and open source. No accounts, tracking or network access. Nothing is permanently deleted."), version))
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Text("History: ~/Library/Application Support/Banish/history.json (backup: history.backup.json)")
                    .font(.caption.monospaced())
                    .foregroundStyle(Palette.textSecondary)
                    .textSelection(.enabled)
            } header: {
                Label("About Banish", systemImage: "info.circle")
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 620)
    }
}
