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
                .frame(minWidth: 820, minHeight: 520)
                .background(WindowRegistration())
                .onAppear { model.start() }
        }
        .defaultSize(width: 1000, height: 680)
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
                Button("Try Banish with Sample Files") { model.showPractice = true }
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

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $model.tab) {
                ForEach(Tab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .banishGlass(radius: 14)
            .padding(7)
            Divider()

            if !model.inventoryWarnings.isEmpty {
                Banner(text: model.inventoryWarnings.joined(separator: " "))
                    .padding(8)
            }
            if model.dryRun {
                Banner(text: String(localized: "Dry run: nothing will be moved. Export the report to review."), symbol: "eye")
                    .padding(8)
            }

            switch model.tab {
            case .apps: AppsView()
            case .leftovers: LeftoversView()
            case .history: HistoryView()
            case .storage: StorageView()
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $model.showWelcome) { WelcomeView().environmentObject(model) }
        .sheet(isPresented: $model.showPractice) { PracticeView() }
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

    private var confirmTitle: String {
        guard let request = model.removalRequest else { return String(localized: "Move to Trash?") }
        let plan = request.plan
        let size = formattedBytes(plan.compactMap(\.bytes).reduce(0, +))
        let name = request.app?.name ?? String(localized: "Leftovers")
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
        VStack(alignment: .leading, spacing: 14) {
            Text("Full Disk Access").font(.headline)
            Text(String(localized: "Banish works without it. macOS may then hide or refuse some app data, such as sandbox containers, and the Trash. To allow it: open the settings below, press +, choose Banish, then quit and reopen Banish."))
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Open Full Disk Access Settings") { model.openFullDiskAccess() }
                Button("Show Banish in Finder") { model.reveal(Bundle.main.bundleURL) }
            }
            Divider()
            Toggle("Notify when a removal finishes", isOn: Binding(
                get: { notifyOnRemoval.value },
                set: { value in
                    notifyOnRemoval.value = value
                    UserDefaults.standard.set(value, forKey: UserNotificationPoster.enabledKey)
                }
            ))
            Divider()
            Text("Protected items").font(.headline)
            Text(String(localized: "Banish never moves these items or anything inside them, and Put Back leaves them in the Trash. Protect a file from its right-click menu or an app from its detail view."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if model.protectedItems.isEmpty {
                Text("None yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(model.protectedItems, id: \.self) { path in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(verbatim: model.shortPath(URL(fileURLWithPath: path)))
                                    .font(.caption.monospaced())
                                    .lineLimit(2)
                                    .truncationMode(.middle)
                                    .textSelection(.enabled)
                                    .help(path)
                                Spacer(minLength: 8)
                                Button("Remove") {
                                    model.removeProtection(URL(fileURLWithPath: path))
                                }
                                .controlSize(.small)
                                .accessibilityLabel(String(format: String(localized: "Stop protecting %@"), URL(fileURLWithPath: path).lastPathComponent))
                            }
                        }
                    }
                }
                .frame(maxHeight: 110)
            }
            Divider()
            HStack {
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
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            Text(String(format: String(localized: "Banish %@. Free and open source. No accounts, tracking or network access. Nothing is permanently deleted."), version))
                .fixedSize(horizontal: false, vertical: true)
            Text("History: ~/Library/Application Support/Banish/history.json (backup: history.backup.json)")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .padding(20)
        .frame(width: 460)
    }
}
