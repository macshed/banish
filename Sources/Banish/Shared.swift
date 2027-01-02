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
        VStack(spacing: DS.Space.lg) {
            ZStack {
                Circle()
                    .fill(Palette.raised)
                    .frame(width: 72, height: 72)
                    .overlay(Circle().strokeBorder(Palette.hairline.opacity(0.6), lineWidth: 0.5))
                Image(systemName: symbol)
                    .font(.system(size: 28, weight: .regular))
                    .foregroundStyle(Palette.textSecondary)
            }
            .accessibilityHidden(true)
            VStack(spacing: DS.Space.sm) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text(text)
                    .font(.callout)
                    .foregroundStyle(Palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 380)
            }
            actions
                .padding(.top, DS.Space.xs)
        }
        .padding(DS.Space.xxxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Banner: View {
    let text: String
    var symbol = "exclamationmark.triangle"

    private var tint: Color {
        symbol.contains("exclamation") || symbol.contains("warning") ? Palette.warning : Palette.info
    }

    var body: some View {
        HStack(alignment: .top, spacing: DS.Space.md) {
            Image(systemName: symbol)
                .font(.callout.weight(.medium))
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.Space.lg)
        .padding(.vertical, DS.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: DS.Radius.card))
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.card)
                .strokeBorder(tint.opacity(0.25), lineWidth: 0.5)
        )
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

    private var certaintyColor: Color {
        if blocked { return Palette.neutral }
        if item.preselected { return Palette.success }
        if item.confidence == .high { return Palette.info }
        return Palette.warning
    }

    var body: some View {
        HStack(alignment: .top, spacing: DS.Space.md) {
            Toggle(isOn: Binding(
                get: { selection.contains(item.id) },
                set: { if $0 { selection.insert(item.id) } else { selection.remove(item.id) } }
            )) {
                Text("\(title), \(item.url.lastPathComponent), \(formattedBytes(item.bytes))")
            }
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(blocked || model.busy)
            .padding(.top, 1)

            Group {
                if item.category == .application, !blocked {
                    FileIcon(url: item.url, size: 20)
                } else {
                    Image(systemName: blocked ? "lock.fill" : item.category.symbol)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Palette.textSecondary)
                        .frame(width: 20, height: 20)
                        .background(Palette.raised, in: RoundedRectangle(cornerRadius: 5))
                }
            }
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.sm) {
                    Text(LocalizedStringKey(title))
                        .font(.dsRowTitle)
                        .lineLimit(1)
                    StatusBadge(text: certainty, color: certaintyColor)
                    Spacer(minLength: DS.Space.sm)
                    Text(verbatim: formattedBytes(item.bytes))
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(blocked ? Palette.textTertiary : Palette.textPrimary)
                }
                Text(verbatim: model.shortPath(item.url))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(model.shortPath(item.url))
                Text(item.reason)
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 1)
            }

            HStack(spacing: 2) {
                RowIconButton(
                    symbol: "info.circle",
                    help: String(localized: "Explain this item"),
                    label: String(format: String(localized: "Explain %@"), item.url.lastPathComponent)
                ) { model.explaining = item }
                RowIconButton(
                    symbol: "magnifyingglass",
                    help: String(localized: "Show in Finder"),
                    label: String(format: String(localized: "Show %@ in Finder"), item.url.lastPathComponent)
                ) { model.reveal(item.url) }
            }
        }
        .padding(.vertical, DS.Space.sm)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let plan: [Candidate]

    private var summary: String {
        guard !plan.isEmpty else { return String(localized: "Nothing ticked") }
        let items = plan.count == 1
            ? String(localized: "1 item")
            : String(format: String(localized: "%lld items"), plan.count)
        return "\(items) · \(formattedBytes(plan.compactMap(\.bytes).reduce(0, +)))"
    }

    var body: some View {
        HStack(spacing: DS.Space.lg) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: summary)
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .dsAnimation(DS.Motion.quick, value: plan.count, reduceMotion: reduceMotion)
                Label {
                    Text(model.dryRun
                         ? String(localized: "Dry run: nothing will be moved.")
                         : String(localized: "Goes to the Trash. You can put it back."))
                } icon: {
                    Image(systemName: model.dryRun ? "eye" : "arrow.uturn.backward")
                        .font(.caption)
                }
                .font(.caption)
                .foregroundStyle(Palette.textSecondary)
            }
            Spacer(minLength: DS.Space.md)
            if model.busy || model.quitting { ProgressView().controlSize(.small) }
            Button("Move to Trash…") { model.requestRemoval() }
                .buttonStyle(.borderedProminent)
                .tint(Palette.danger)
                .controlSize(.large)
                .disabled(model.dryRun || plan.isEmpty || model.busy || model.quitting || model.loading)
        }
        .padding(.horizontal, DS.Layout.pagePadding)
        .padding(.vertical, DS.Space.lg)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
