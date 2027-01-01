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
                    Button(tab.rawValue) { model.tab = tab }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                }
                Divider()
                Button("Refresh") { model.refresh() }
                    .keyboardShortcut("r", modifiers: .command)
                Button("Move to Trash…") { model.removeShortcut() }
                    .keyboardShortcut(.delete, modifiers: .command)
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

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $model.tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(8)
            Divider()

            if !model.inventoryWarnings.isEmpty {
                Banner(text: model.inventoryWarnings.joined(separator: " "))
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
        .sheet(isPresented: $model.showHelp) { HelpView().environmentObject(model) }
        .sheet(item: $model.explaining) { item in
            ExplainView(item: item).environmentObject(model)
        }
        .sheet(item: $model.cacheCleanupApp) { app in
            CacheCleanupSheet(app: app).environmentObject(model)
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
        .alert("Quit \(model.removalRequest?.app?.name ?? "the app") first?",
               isPresented: $model.quitPrompt, presenting: model.removalRequest) { request in
            Button("Quit") { model.quitSelected(request) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Save your work. Banish asks it to quit and never forces it.")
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
        guard let request = model.removalRequest else { return "Move to Trash?" }
        let plan = request.plan
        let size = formattedBytes(plan.compactMap(\.bytes).reduce(0, +))
        let name = request.app?.name ?? "Leftovers"
        return "\(name) · Move \(plan.count) item\(plan.count == 1 ? "" : "s") (\(size)) to the Trash?"
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var notifyOnRemoval = LocalState(
        UserDefaults.standard.object(forKey: UserNotificationPoster.enabledKey) as? Bool ?? true)

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "development build"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Full Disk Access").font(.headline)
            Text("Banish works without it. macOS may then hide or refuse some app data, such as sandbox containers, and the Trash. To allow it: open the settings below, press +, choose Banish, then quit and reopen Banish.")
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
            HStack {
                Button("How Banish Decides") { model.showHelp = true }
                Button("Releases & Updates") {
                    // Opens the releases page in the browser; Banish itself never uses the network.
                    if let url = URL(string: "https://github.com/macshed/banish/releases") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            Text("Updates are installed by downloading the next release; Banish does not update itself.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            Text("Banish \(version). Free and open source. No accounts, tracking or network access. Nothing is permanently deleted.")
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
