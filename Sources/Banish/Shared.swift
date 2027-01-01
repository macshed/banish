import AppKit
import SwiftUI
import BanishCore

// shortcut: @State is a macro in the macOS 27 SDK and its plugin ships only with
// full Xcode, so Command Line Tools installs can't expand it. Switch back to
// @State once the project requires a full Xcode toolchain.
final class LocalState<Value>: ObservableObject {
    @Published var value: Value
    init(_ value: Value) { self.value = value }
}

struct FileIcon: View {
    let url: URL
    var size: CGFloat = 32

    @MainActor private static let cache = NSCache<NSString, NSImage>()

    private var icon: NSImage {
        if let cached = Self.cache.object(forKey: url.path as NSString) { return cached }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        Self.cache.setObject(image, forKey: url.path as NSString)
        return image
    }

    var body: some View {
        Image(nsImage: icon)
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct EmptyState<Actions: View>: View {
    let symbol: String
    let title: String
    let text: String
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title).font(.title2.weight(.semibold))
            Text(text)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 380)
            actions.padding(.top, 6)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Banner: View {
    let text: String
    var symbol = "exclamationmark.triangle"

    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.orange)
        }
        .font(.callout)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// One file that may be moved: what it is, where, why it matched, how big.
struct CandidateRow: View {
    @EnvironmentObject private var model: AppModel
    let item: Candidate
    @Binding var selection: Set<String>
    var title: String

    private var blocked: Bool { item.eligibility == .blocked }

    private var certainty: String {
        if blocked { return String(localized: "Kept") }
        switch item.confidence {
        case .high: return item.preselected ? String(localized: "Certain") : String(localized: "Exact match")
        case .likely: return String(localized: "Likely")
        case .review: return String(localized: "Unsure")
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Toggle(isOn: Binding(
                get: { selection.contains(item.id) },
                set: { if $0 { selection.insert(item.id) } else { selection.remove(item.id) } }
            )) {
                Text("\(title), \(item.url.lastPathComponent), \(formattedBytes(item.bytes))")
            }
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(blocked || model.busy)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Image(systemName: blocked ? "lock" : item.category.symbol)
                        .foregroundStyle(.secondary)
                        .frame(width: 16)
                        .accessibilityHidden(true)
                    Text(LocalizedStringKey(title)).fontWeight(.medium)
                    Text(certainty)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(item.preselected ? Color.green : blocked || item.confidence == .high ? .secondary : .orange)
                    Spacer()
                    Text(blocked ? "" : formattedBytes(item.bytes))
                        .monospacedDigit()
                }
                Text(model.shortPath(item.url))
                    .font(.caption.monospaced())
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Text(item.reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                model.explaining = item
            } label: {
                Image(systemName: "info.circle")
            }
            .buttonStyle(.borderless)
            .help("Explain this item")
            .accessibilityLabel(String(format: String(localized: "Explain %@"), item.url.lastPathComponent))

            Button {
                model.reveal(item.url)
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help("Show in Finder")
            .accessibilityLabel(String(format: String(localized: "Show %@ in Finder"), item.url.lastPathComponent))
        }
        .padding(.vertical, 4)
        .contextMenu {
            if model.protectedItems.contains(item.url.path) {
                Button("Stop Protecting") { model.removeProtection(item.url) }
            } else {
                Button("Protect from Removal") { model.protect(item.url) }
            }
            Button("Explain This Item") { model.explaining = item }
            Divider()
            Button("Copy Path") { Clipboard.copy(item.url.path) }
            Button("Copy Name") { Clipboard.copy(item.url.lastPathComponent) }
            Button("Copy Size") { Clipboard.copy(formattedBytes(item.bytes)) }
            Divider()
            Button("Show in Finder") { model.reveal(item.url) }
        }
    }
}

/// The bar under a list: how much is ticked, and the one destructive button.
struct RemoveBar: View {
    @EnvironmentObject private var model: AppModel
    let plan: [Candidate]

    private var summary: String {
        guard !plan.isEmpty else { return String(localized: "Nothing ticked") }
        let items = plan.count == 1
            ? String(localized: "1 item")
            : String(format: String(localized: "%lld items"), plan.count)
        return "\(items) · \(formattedBytes(plan.compactMap(\.bytes).reduce(0, +)))"
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: summary)
                    .fontWeight(.medium)
                    .monospacedDigit()
                Text(model.dryRun
                     ? String(localized: "Dry run: nothing will be moved.")
                     : String(localized: "Goes to the Trash. You can put it back."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.busy || model.quitting { ProgressView().controlSize(.small) }
            Button("Move to Trash…") { model.requestRemoval() }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.large)
                .disabled(model.dryRun || plan.isEmpty || model.busy || model.quitting || model.loading)
        }
        .padding(14)
        .background(.bar)
    }
}
