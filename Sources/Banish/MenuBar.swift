import AppKit
import SwiftUI
import BanishCore

struct MenuBarView: View {
    @EnvironmentObject private var model: AppModel

    private var summary: String {
        let tracked = model.apps.filter { !$0.protected }
        let bytes = tracked.compactMap(\.bytes).reduce(0, +)
        var parts = ["\(tracked.count) app\(tracked.count == 1 ? "" : "s")", "\(formattedBytes(bytes)) tracked"]
        if let leftovers = model.leftovers {
            let removable = leftovers.candidates.filter { $0.eligibility == .manual }.count
            parts.append("\(removable) leftover\(removable == 1 ? "" : "s")")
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
        Text(summary)
        if let last = lastUndoable {
            Text("Last removal: \(last.appName) · \(last.movedCount) item\(last.movedCount == 1 ? "" : "s")")
            Button("Put Back Last Removal") { model.putBackLast() }
                .disabled(model.busy || model.quitting)
        }
        Divider()
        Button("Quit Banish") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
