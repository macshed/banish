import AppKit
import SwiftUI
import BanishCore

struct MenuBarView: View {
    @EnvironmentObject private var model: AppModel

    private var summary: String {
        let tracked = model.apps.filter { !$0.protected }
        let bytes = tracked.compactMap(\.bytes).reduce(0, +)
        let apps = tracked.count == 1
            ? String(localized: "1 app")
            : String(format: String(localized: "%lld apps"), tracked.count)
        var parts = [apps, String(format: String(localized: "%@ tracked"), formattedBytes(bytes))]
        if let leftovers = model.leftovers {
            let removable = leftovers.candidates.filter { $0.eligibility == .manual }.count
            parts.append(removable == 1
                ? String(localized: "1 leftover")
                : String(format: String(localized: "%lld leftovers"), removable))
        }
        return parts.joined(separator: " · ")
    }

    private var lastUndoable: HistoryEntry? {
        model.history.first { $0.movedCount > 0 }
    }

    var body: some View {
        Button("Open Banish") { MainWindowOpener.shared.show() }
        Button("Refresh") { model.refresh() }
            .disabled(model.busy || model.quitting || model.loading)
        Divider()
        Text(verbatim: summary)
        if let last = lastUndoable {
            Text(verbatim: String(format: String(localized: "Last removal: %@ · %@"), last.appName, last.movedCount == 1
                ? String(localized: "1 item")
                : String(format: String(localized: "%lld items"), last.movedCount)))
            Button("Put Back Last Removal") { model.putBackLast() }
                .disabled(model.busy || model.quitting)
        }
        Divider()
        Button("Quit Banish") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
