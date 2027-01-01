import SwiftUI
import BanishCore

private struct ExplainDetails {
    var info: FileInfo?
    var preview: String?
}

/// "Explain this item": the evidence behind one row, in one place.
struct ExplainView: View {
    @EnvironmentObject private var model: AppModel
    let item: Candidate
    @StateObject private var details = LocalState(ExplainDetails())

    /// Read-only metadata plus a redacted text preview of small safe file types.
    @MainActor private static func loadDetails(_ item: Candidate) -> ExplainDetails {
        let info = FileInfo.inspect(item.url)
        var preview: String?
        let ext = item.url.pathExtension.lowercased()
        if info?.isDirectory == false, Redaction.previewExtensions.contains(ext),
           let handle = try? FileHandle(forReadingFrom: item.url) {
            defer { try? handle.close() }
            if let data = try? handle.read(upToCount: Redaction.previewByteLimit + 1) {
                preview = Redaction.preview(data: data, filename: item.url.lastPathComponent)
            }
        }
        return ExplainDetails(info: info, preview: preview)
    }

    private var categoryTitle: String {
        String(localized: String.LocalizationValue(item.category.rawValue))
    }

    private var certainty: String {
        if item.eligibility == .blocked { return String(localized: "Kept") }
        switch item.confidence {
        case .high: return item.preselected ? String(localized: "Certain") : String(localized: "Exact match")
        case .likely: return String(localized: "Likely")
        case .review: return String(localized: "Unsure")
        }
    }

    private var eligibilityText: String {
        switch item.eligibility {
        case .standard: return String(localized: "Can be removed")
        case .manual: return String(localized: "Your choice")
        case .blocked: return String(localized: "Kept — Banish will not move it")
        }
    }

    private var outcome: String {
        switch item.eligibility {
        case .blocked:
            return String(localized: "Banish will not move this item. It is listed so you can see what was found and why it stays.")
        case .standard where item.preselected:
            return String(localized: "Ticked for you: it matched exactly and the app rebuilds it. Untick it if you want to keep it.")
        case .standard:
            return String(localized: "Not ticked by default. Tick it if you want it gone.")
        case .manual:
            return String(localized: "Not ticked. It may hold your settings or data, so Banish leaves the choice to you.")
        }
    }

    private var foundBy: String {
        switch item.source {
        case .uninstaller: return String(localized: "App scan")
        case .orphan: return String(localized: "Leftovers scan")
        case .storage: return String(localized: "Storage explorer (0.1 history)")
        case .junk: return String(localized: "Junk scan (0.1 history)")
        case .cacheCleanup: return String(localized: "Caches & logs cleanup")
        case .reset: return String(localized: "App reset")
        }
    }

    private var created: String? {
        guard item.identity.birthSeconds > 0 else { return nil }
        let date = Date(timeIntervalSince1970: TimeInterval(item.identity.birthSeconds) + TimeInterval(item.identity.birthNanos) / 1_000_000_000)
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: item.category.symbol)
                    .font(.system(size: 24))
                    .foregroundStyle(.secondary)
                    .frame(width: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.url.lastPathComponent)
                        .font(.title3.weight(.semibold))
                        .lineLimit(2)
                        .textSelection(.enabled)
                    Text(verbatim: "\(categoryTitle) · \(certainty)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    EvidenceSection("What happens") {
                        Text(outcome).fixedSize(horizontal: false, vertical: true)
                    }
                    EvidenceSection("Why it matched") {
                        Text(item.reason).fixedSize(horizontal: false, vertical: true)
                    }
                    EvidenceSection("Facts") {
                        EvidenceRow(label: "Eligibility", value: eligibilityText)
                        EvidenceRow(label: "Confidence", value: String(localized: String.LocalizationValue(item.confidence.rawValue)))
                        EvidenceRow(label: "Matched for", value: item.bundleID)
                        EvidenceRow(label: "App", value: model.shortPath(item.appURL))
                        EvidenceRow(label: "Found by", value: foundBy)
                        EvidenceRow(label: "Size", value: formattedBytes(item.bytes))
                        EvidenceRow(label: "Path", value: model.shortPath(item.url), monospaced: true)
                    }
                    EvidenceSection("On disk") {
                        if let info = details.value.info {
                            if let date = info.createdAt {
                                EvidenceRow(label: "Created", value: date.formatted(date: .abbreviated, time: .shortened))
                            }
                            if let date = info.modifiedAt {
                                EvidenceRow(label: "Modified", value: date.formatted(date: .abbreviated, time: .shortened))
                            }
                            if let owner = info.owner {
                                EvidenceRow(label: "Owner", value: info.group.map { "\(owner) · \($0)" } ?? owner)
                            }
                            if let permissions = info.permissions {
                                EvidenceRow(label: "Permissions", value: permissions, monospaced: true)
                            }
                            if info.isDirectory, let count = info.childCount {
                                let names = info.childNames.joined(separator: ", ")
                                let summary = count == 0
                                    ? String(localized: "Empty folder")
                                    : String(format: String(localized: "%lld items: %@%@"), count, names, info.truncatedChildren ? ", …" : "")
                                EvidenceRow(label: "Contents", value: summary)
                            }
                        } else {
                            Text("File information is not available: the item may be gone or not readable.")
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Button("Show in Finder") { model.reveal(item.url) }
                            .controlSize(.small)
                    }
                    if let preview = details.value.preview {
                        EvidenceSection("Preview (redacted)") {
                            Text(verbatim: preview)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor)))
                            Text("Only the first 64 KB of plist, JSON and plain-text files are shown. Values for password, token, secret, key and credential fields are masked.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    EvidenceSection("Checked before moving") {
                        Text(verbatim: String(format: String(localized: "Banish pins this exact object (inode %lld%@) and checks it again right before anything moves. If the item was replaced or changed since the scan, it is left alone. Items only ever go to the Trash, never deleted."), item.identity.inode, created.map { String(format: String(localized: ", created %@"), $0) } ?? ""))
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Spacer()
                Button("Done") { model.explaining = nil }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
            .padding(.top, 12)
        }
        .padding(22)
        .frame(width: 560, height: 560)
        .task(id: item.id) {
            details.value = Self.loadDetails(item)
        }
    }
}

private struct EvidenceSection<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            content
        }
    }
}

private struct EvidenceRow: View {
    let label: LocalizedStringKey
    let value: String
    var monospaced = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 92, alignment: .leading)
            Text(verbatim: value)
                .font(monospaced ? .callout.monospaced() : .callout)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
