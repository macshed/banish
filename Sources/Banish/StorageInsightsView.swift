import SwiftUI
import BanishCore

enum StorageSection: String, CaseIterable, Identifiable {
    case folders = "Folders"
    case map = "Map"
    case largeFiles = "Large Files"
    case background = "Background"
    case insights = "Insights"
    case relationships = "Relationships"
    case models = "AI Models"
    case developer = "Developer"

    var id: Self { self }

    var title: String {
        switch self {
        case .folders: String(localized: "Folders")
        case .map: String(localized: "Map")
        case .largeFiles: String(localized: "Large Files")
        case .background: String(localized: "Background")
        case .insights: String(localized: "Insights")
        case .relationships: String(localized: "Relationships")
        case .models: String(localized: "AI Models")
        case .developer: String(localized: "Developer")
        }
    }
}

/// Read-only storage insights computed from the same data the Storage tab
/// already holds. Nothing here can be ticked, moved or removed.
struct StorageInsightsView: View {
    @EnvironmentObject private var model: AppModel

    private var report: StorageInsightsReport {
        StorageInsights(
            installedApps: model.apps.map { StorageAppInfo(app: $0) },
            dataGroups: model.storage ?? [],
            leftovers: model.leftovers?.candidates ?? [],
            history: model.history,
            now: Date(),
            cloudStorageURL: StorageInsights.cloudStorageURL(home: model.policy.home)
        ).insights
    }

    var body: some View {
        let report = self.report
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                overview(report)
                breakdown(report)
                developers(report)
                largestApps(report)
                largestData(report)
                largeFlags(report)
                unused(report)
                orphans(report)
                duplicates(report)
                recovery(report)
                Text("Read-only insights: nothing here can be removed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(14)
        }
    }

    // MARK: Overview

    private func overview(_ report: StorageInsightsReport) -> some View {
        let b = report.breakdown
        return InsightCard(title: String(localized: "Storage at a glance"), symbol: "internaldrive") {
            ShareBar(segments: [
                (String(localized: "Applications"), b.applicationBytes, .blue),
                (String(localized: "Rebuildable data"), b.rebuildableBytes, .orange),
                (String(localized: "Personal data"), b.personalBytes, .green)
            ])
            legendRow(String(localized: "Applications"), b.applicationBytes, total: b.totalBytes, color: .blue,
                      detail: appCount(b.applicationCount))
            legendRow(String(localized: "Associated data"), b.associatedDataBytes, total: b.totalBytes, color: .gray)
            legendRow(String(localized: "Rebuildable data"), b.rebuildableBytes, total: b.totalBytes, color: .orange,
                      detail: String(localized: "Caches, logs, saved state, web"))
            legendRow(String(localized: "Personal data"), b.personalBytes, total: b.totalBytes, color: .green,
                      detail: String(localized: "Preferences, support, containers, groups"))
            Divider()
            HStack {
                Text("Total measured").fontWeight(.medium)
                Spacer()
                Text(formattedBytes(b.totalBytes)).fontWeight(.medium).monospacedDigit()
            }
            Text("Sizes show disk space allocated. Clones and compressed files may share blocks, so totals are estimates; logical file size can differ.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("iCloud Drive and other cloud folders live in ~/Library/CloudStorage, outside Banish’s roots and never scanned. Cloud-only files use no local space here.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if report.hasCloudStorageDirectory {
                Text("A Library/CloudStorage folder exists on this Mac and is never scanned.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func legendRow(_ title: String, _ bytes: Int64, total: Int64, color: Color, detail: String? = nil) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(verbatim: total > 0 ? String(format: "%.0f%%", Double(bytes) / Double(total) * 100) : "—")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Text(formattedBytes(bytes)).monospacedDigit().frame(minWidth: 80, alignment: .trailing)
        }
    }

    private func appCount(_ count: Int) -> String {
        count == 1 ? String(localized: "1 app") : String(format: String(localized: "%lld apps"), count)
    }

    // MARK: Breakdown

    private func breakdown(_ report: StorageInsightsReport) -> some View {
        let maxBytes = report.byCategory.first?.bytes ?? 0
        return InsightCard(title: String(localized: "By category"), symbol: "chart.bar") {
            if report.byCategory.isEmpty {
                Text("No measured folders yet.").foregroundStyle(.secondary)
            } else {
                ForEach(report.byCategory) { item in
                    BarRow(
                        label: String(localized: String.LocalizationValue(item.category.rawValue)),
                        bytes: item.bytes,
                        maxBytes: maxBytes,
                        detail: item.count == 1 ? String(localized: "1 folder") : String(format: String(localized: "%lld folders"), item.count))
                }
            }
        }
    }

    // MARK: Developers

    private func developers(_ report: StorageInsightsReport) -> some View {
        let maxBytes = report.developers.first?.totalBytes ?? 0
        return InsightCard(title: String(localized: "By developer"), symbol: "building.2") {
            if report.developers.isEmpty && report.unattributedDataBytes == 0 {
                Text("No apps measured yet.").foregroundStyle(.secondary)
            } else {
                ForEach(report.developers.prefix(10)) { dev in
                    BarRow(
                        label: dev.vendor,
                        bytes: dev.totalBytes,
                        maxBytes: maxBytes,
                        detail: String(format: String(localized: "%lld apps · %@ app · %@ data"),
                                       dev.appCount, formattedBytes(dev.appBytes), formattedBytes(dev.dataBytes)))
                }
                if report.developers.count > 10 {
                    Text(String(format: String(localized: "and %lld more developers"), report.developers.count - 10))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if report.unattributedDataBytes > 0 {
                    Text(String(format: String(localized: "Data not attributable to a developer: %@"), formattedBytes(report.unattributedDataBytes)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Largest

    private func largestApps(_ report: StorageInsightsReport) -> some View {
        InsightCard(title: String(localized: "Largest applications"), symbol: "app") {
            if report.largestApps.isEmpty {
                Text("No apps measured yet.").foregroundStyle(.secondary)
            } else {
                ForEach(report.largestApps) { usage in
                    AppUsageRow(usage: usage)
                }
            }
        }
    }

    private func largestData(_ report: StorageInsightsReport) -> some View {
        InsightCard(title: String(localized: "Largest data folders"), symbol: "folder") {
            if report.largestDataGroups.isEmpty {
                Text("No measured folders yet.").foregroundStyle(.secondary)
            } else {
                ForEach(report.largestDataGroups) { group in
                    HStack(spacing: 8) {
                        Image(systemName: group.category.symbol).foregroundStyle(.secondary).frame(width: 18).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(group.name).lineLimit(1)
                            Text(String(localized: String.LocalizationValue(group.category.rawValue)))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(formattedBytes(group.bytes)).monospacedDigit().foregroundStyle(.secondary)
                        RevealButton(url: group.url, name: group.name)
                    }
                }
            }
        }
    }

    // MARK: Unusual data

    private func largeFlags(_ report: StorageInsightsReport) -> some View {
        InsightCard(title: String(localized: "Large caches and support folders"), symbol: "exclamationmark.triangle") {
            if report.largeDataFlags.isEmpty {
                Text("No folder stands out by the heuristic below.").foregroundStyle(.secondary)
            } else {
                ForEach(report.largeDataFlags) { flag in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: flag.group.category.symbol).foregroundStyle(.orange).frame(width: 18).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(flag.group.name).lineLimit(1)
                            Text(flagDetail(flag)).font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Text(formattedBytes(flag.group.bytes)).monospacedDigit().foregroundStyle(.secondary)
                        RevealButton(url: flag.group.url, name: flag.group.name)
                    }
                }
            }
            Text("The heuristic: a Caches or Application Support folder over 1 GB that takes more than half of that app’s footprint (app plus its data), or, when the owner is unknown, is in the top 10% of data folders by size.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func flagDetail(_ flag: StorageLargeDataFlag) -> String {
        switch flag.reason {
        case .shareOfApp:
            let percent = Int((flag.share ?? 0) * 100)
            return String(format: String(localized: "%lld%% of %@’s footprint"), percent, flag.ownerName ?? "")
        case .topDecile:
            return String(localized: "top decile of data folders")
        }
    }

    // MARK: Unused

    private func unused(_ report: StorageInsightsReport) -> some View {
        InsightCard(title: String(localized: "Unused apps"), symbol: "clock.arrow.circlepath") {
            if report.unusedBuckets.allSatisfy({ $0.count == 0 }) {
                Text("Every non-protected app was used recently.").foregroundStyle(.secondary)
            } else {
                ForEach(report.unusedBuckets) { bucket in
                    HStack {
                        Text(String(format: String(localized: "Unused for %lld+ days"), bucket.days))
                        Spacer()
                        Text(String(format: String(localized: "%lld stale · %lld never opened"), bucket.stale.count, bucket.neverOpened.count))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(formattedBytes(bucket.totalBytes))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 80, alignment: .trailing)
                    }
                }
                Text("Stale means Spotlight’s last-used date is older than the bucket. Never opened means no last-used date was recorded. Protected apps are left out.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Orphans

    private func orphans(_ report: StorageInsightsReport) -> some View {
        InsightCard(title: String(localized: "Orphaned application data"), symbol: "archivebox") {
            if model.leftovers == nil {
                Text("Leftovers have not been scanned yet.")
                    .foregroundStyle(.secondary)
                Button("Scan Leftovers") { model.tab = .leftovers }
            } else if report.largestOrphans.isEmpty {
                Text("No orphaned application data was found.").foregroundStyle(.secondary)
            } else {
                ForEach(report.largestOrphans) { item in
                    HStack(spacing: 8) {
                        Image(systemName: item.category.symbol).foregroundStyle(.secondary).frame(width: 18).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.url.lastPathComponent).lineLimit(1)
                            Text(item.bundleID).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text(formattedBytes(item.bytes)).monospacedDigit().foregroundStyle(.secondary)
                        RevealButton(url: item.url, name: item.url.lastPathComponent)
                    }
                }
            }
        }
    }

    // MARK: Duplicates and recovery

    private func duplicates(_ report: StorageInsightsReport) -> some View {
        InsightCard(title: String(localized: "Duplicate copies"), symbol: "square.on.square") {
            if report.duplicates.isEmpty {
                Text("No duplicate bundle identifiers were found.").foregroundStyle(.secondary)
            } else {
                ForEach(report.duplicates) { duplicate in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(duplicate.bundleID).lineLimit(1)
                            Spacer()
                            Text(String(format: String(localized: "%lld copies · %@ redundant"),
                                        duplicate.copies.count, formattedBytes(duplicate.redundantBytes)))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        ForEach(duplicate.copies) { copy in
                            HStack(spacing: 6) {
                                Text(verbatim: "•")
                                Text(model.shortPath(copy.app.url))
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Text(formattedBytes(copy.bytes)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    private func recovery(_ report: StorageInsightsReport) -> some View {
        let r = report.recovery
        return InsightCard(title: String(localized: "Potential and recovered space"), symbol: "arrow.counterclockwise") {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Potentially reclaimable").fontWeight(.medium)
                    Text("Estimate only: non-protected apps plus caches, logs, saved state and web storage that belong to them. It is not a promise of space freed.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Text(formattedBytes(report.reclaimable.totalBytes)).fontWeight(.medium).monospacedDigit()
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Recovered with Banish").fontWeight(.medium)
                    Text(String(format: String(localized: "%lld removals · %lld items moved"), r.entryCount, r.movedItemCount))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(formattedBytes(r.totalBytes)).fontWeight(.medium).monospacedDigit()
            }
            if !r.byMonth.isEmpty {
                Divider()
                Text("By month").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                ForEach(r.byMonth) { item in
                    HStack {
                        Text(monthTitle(item))
                        Spacer()
                        Text(formattedBytes(item.bytes)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func monthTitle(_ item: StorageMonthlyRecovery) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let date = calendar.date(from: DateComponents(year: item.year, month: item.month, day: 1)) ?? Date()
        return date.formatted(.dateTime.month(.wide).year())
    }
}

/// Read-only relationship facts derived from installed app metadata.
struct StorageRelationshipsView: View {
    @EnvironmentObject private var model: AppModel

    private var dependencies: SharedDependencies {
        SharedDependencies.from(apps: model.apps)
    }

    var body: some View {
        let deps = dependencies
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if deps.isEmpty {
                    EmptyState(
                        symbol: "point.3.connected.trianglepath.dotted",
                        title: String(localized: "No shared relationships found"),
                        text: String(localized: "No vendor families, overlapping helper identifiers or duplicate bundle identifiers were found among the installed apps.")
                    ) {}
                } else {
                    families(deps)
                    helpers(deps)
                    duplicates(deps)
                }
                Text("Read-only: these relationships are derived from bundle identifiers and helper lists. Nothing here changes what Banish can remove.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
        }
    }

    private func families(_ deps: SharedDependencies) -> some View {
        InsightCard(title: String(localized: "Vendor families"), symbol: "building.2") {
            if deps.families.isEmpty {
                Text("No two installed apps share a vendor.").foregroundStyle(.secondary)
            } else {
                ForEach(deps.families) { family in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(family.vendor).fontWeight(.medium)
                        ForEach(family.apps) { app in
                            InstalledAppRow(app: app)
                        }
                        Text(SharedDependencies.explain(family.dependency))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func helpers(_ deps: SharedDependencies) -> some View {
        InsightCard(title: String(localized: "Cross-owned helpers"), symbol: "puzzlepiece.extension") {
            if deps.crossOwnedHelpers.isEmpty {
                Text("No app’s helper identifier matches another installed app.").foregroundStyle(.secondary)
            } else {
                ForEach(deps.crossOwnedHelpers) { helper in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(helper.helperID).font(.callout.monospaced()).lineLimit(1)
                        Text(String(format: String(localized: "Helper of %@ · matches %@"), helper.ownerName, helper.otherName))
                            .font(.callout)
                        Text(SharedDependencies.explain(helper.dependency))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func duplicates(_ deps: SharedDependencies) -> some View {
        InsightCard(title: String(localized: "Duplicate bundle identifiers"), symbol: "square.on.square") {
            if deps.duplicates.isEmpty {
                Text("No duplicate bundle identifiers were found.").foregroundStyle(.secondary)
            } else {
                ForEach(deps.duplicates) { duplicate in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(duplicate.bundleID).fontWeight(.medium).lineLimit(1)
                        ForEach(Array(duplicate.paths.enumerated()), id: \.offset) { index, path in
                            Text(verbatim: path)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                            if index < duplicate.appNames.count {
                                Text(duplicate.appNames[index]).font(.caption)
                            }
                        }
                        Text(SharedDependencies.explain(duplicate.dependency))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }
}

// MARK: - Shared rows

private struct AppUsageRow: View {
    @EnvironmentObject private var model: AppModel
    let usage: StorageAppUsage

    var body: some View {
        HStack(spacing: 8) {
            FileIcon(url: usage.app.url, size: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(usage.app.name).lineLimit(1)
                Text(usage.vendor).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(formattedBytes(usage.bytes)).monospacedDigit().foregroundStyle(.secondary)
            Button("Open in Apps") { model.open(usage.app.url) }
                .buttonStyle(.borderless)
                .fixedSize()
            RevealButton(url: usage.app.url, name: usage.app.name)
        }
    }
}

private struct InstalledAppRow: View {
    @EnvironmentObject private var model: AppModel
    let app: InstalledApp

    var body: some View {
        HStack(spacing: 8) {
            FileIcon(url: app.url, size: 20)
            Text(app.name).lineLimit(1)
            Text(app.bundleID).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            Text(formattedBytes(app.bytes)).monospacedDigit().foregroundStyle(.secondary)
            Button("Open in Apps") { model.open(app.url) }
                .buttonStyle(.borderless)
                .fixedSize()
        }
    }
}

private struct RevealButton: View {
    @EnvironmentObject private var model: AppModel
    let url: URL
    let name: String

    var body: some View {
        Button {
            model.reveal(url)
        } label: {
            Image(systemName: "magnifyingglass")
        }
        .buttonStyle(.borderless)
        .help("Show in Finder")
        .accessibilityLabel(String(format: String(localized: "Show %@ in Finder"), name))
    }
}

private struct InsightCard<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.headline)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct ShareBar: View {
    let segments: [(label: String, bytes: Int64, color: Color)]

    var body: some View {
        let total = segments.reduce(Int64(0)) { $0 + $1.bytes }
        GeometryReader { proxy in
            HStack(spacing: 1) {
                ForEach(segments.indices, id: \.self) { index in
                    let segment = segments[index]
                    if total > 0, segment.bytes > 0 {
                        Rectangle()
                            .fill(segment.color)
                            .frame(width: proxy.size.width * CGFloat(Double(segment.bytes) / Double(total)))
                    }
                }
            }
        }
        .frame(height: 10)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

private struct BarRow: View {
    let label: String
    let bytes: Int64
    let maxBytes: Int64
    var detail: String? = nil
    var color: Color = .accentColor

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(label).lineLimit(1)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(formattedBytes(bytes)).monospacedDigit().foregroundStyle(.secondary)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.15))
                    if bytes > 0, maxBytes > 0 {
                        Capsule().fill(color)
                            .frame(width: max(2, proxy.size.width * CGFloat(Double(bytes) / Double(maxBytes))))
                    }
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
    }
}
