import Foundation

/// What a finished removal says in a local notification.
public struct RemovalNotice: Equatable, Sendable {
    public let title: String
    public let body: String

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }
}

public enum RemovalNoticeBuilder {
    /// `appName` is nil for leftover cleanups. Returns nil when nothing moved.
    public static func make(appName: String?, movedCount: Int, movedBytes: Int64) -> RemovalNotice? {
        guard movedCount > 0 else { return nil }
        let title: String
        if let appName, !appName.isEmpty {
            title = movedCount == 1
                ? "Moved \(appName) to the Trash"
                : "Moved \(appName) and \(movedCount - 1) more item\(movedCount == 2 ? "" : "s") to the Trash"
        } else {
            title = "Moved \(movedCount) item\(movedCount == 1 ? "" : "s") to the Trash"
        }
        return RemovalNotice(title: title, body: movedBytes > 0 ? formattedBytes(movedBytes) : "")
    }
}
