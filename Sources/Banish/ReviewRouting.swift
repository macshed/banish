import AppKit
import BanishCore

/// Routes "review this app" requests from URLs, the Services menu and
/// "Open With" to the window's model. Requests that arrive before the window
/// exists wait here until the model asks for them.
@MainActor
final class ReviewRouter {
    static let shared = ReviewRouter()

    private var pending: [ReviewRequest] = []

    func submit(_ request: ReviewRequest) {
        pending.append(request)
        MainWindowOpener.shared.show()
        NotificationCenter.default.post(name: .banishReviewRequested, object: nil)
    }

    func submit(urls: [URL]) {
        for url in urls where url.isFileURL && url.pathExtension.lowercased() == "app" {
            submit(.path(url.path))
        }
    }

    func submit(url: URL) {
        if let request = DeepLink.parse(url) {
            submit(request)
        } else {
            submit(urls: [url])
        }
    }

    func takePending() -> [ReviewRequest] {
        defer { pending.removeAll() }
        return pending
    }
}

extension Notification.Name {
    static let banishReviewRequested = Notification.Name("banish.reviewRequested")
}
