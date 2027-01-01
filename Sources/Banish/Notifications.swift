import AppKit
import SwiftUI
@preconcurrency import UserNotifications
import BanishCore

@MainActor
protocol RemovalNotifying {
    func postRemoval(_ notice: RemovalNotice)
}

@MainActor
struct NoopNotifier: RemovalNotifying {
    func postRemoval(_ notice: RemovalNotice) {}
}

/// Posts a local notification. Does nothing in an unbundled process
/// (`swift run`, tests), where UserNotifications refuses to hand out a center.
@MainActor
struct UserNotificationPoster: RemovalNotifying {
    static let enabledKey = "banish.notifyOnRemoval"

    func postRemoval(_ notice: RemovalNotice) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        guard UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = notice.title
            content.body = notice.body
            let request = UNNotificationRequest(
                identifier: UUID().uuidString, content: content, trigger: nil)
            center.add(request)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().delegate = self
    }

    /// Shows the banner even while Banish is the frontmost app.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        Task { @MainActor in
            MainWindowOpener.shared.show()
            completionHandler()
        }
    }
}

/// Brings the main window forward from AppKit (menu bar, notification click).
@MainActor
final class MainWindowOpener {
    static let shared = MainWindowOpener()
    private var open: (() -> Void)?

    func register(_ action: OpenWindowAction) {
        open = { action(id: "main") }
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        if let open {
            open()
        } else if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
            window.makeKeyAndOrderFront(nil)
        }
    }
}

/// Lives in the main Window scene only, so the offscreen Render path never touches openWindow.
struct WindowRegistration: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear { MainWindowOpener.shared.register(openWindow) }
    }
}
