import AppKit
import SwiftUI
import UniformTypeIdentifiers
import BanishCore

/// Writes reports to a local file the user picks, or copies a redacted one to the clipboard.
/// Nothing is ever uploaded; errors go through `model.message`, success stays quiet.
@MainActor
enum ReportExporter {
    static func export(_ report: ScanReport, preferred: ReportFormat, model: AppModel) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType.json, UTType.commaSeparatedText, UTType.html]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = report.suggestedFilename(format: preferred)
        panel.title = String(localized: "Export Report")
        panel.prompt = String(localized: "Export")
        guard panel.runModal() == .OK, let url = panel.url else { return }

        // The extension typed in the save panel wins when it names a known format.
        let format = ReportFormat(rawValue: url.pathExtension.lowercased()) ?? preferred
        let target = url.pathExtension.isEmpty ? url.appendingPathExtension(format.fileExtension) : url
        do {
            try report.data(format: format, redacted: false, home: model.policy.home)
                .write(to: target, options: .atomic)
        } catch {
            model.message = String(format: String(localized: "Could not export the report: %@"), error.localizedDescription)
        }
    }

    static func copyRedacted(_ report: ScanReport, model: AppModel) {
        let data = report.data(format: .json, redacted: true, home: model.policy.home)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(String(decoding: data, as: UTF8.self), forType: .string)
    }
}

enum Clipboard {
    static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}

/// "Export…" menu for one ready-made report: JSON, CSV, HTML and a redacted clipboard copy.
struct ReportExportMenu: View {
    @EnvironmentObject private var model: AppModel
    let report: ScanReport
    var label: LocalizedStringKey = "Export…"
    var includeRedactedCopy = true

    var body: some View {
        Menu(label) {
            ForEach(ReportFormat.allCases, id: \.self) { format in
                Button(String(format: String(localized: "%@…"), format.rawValue.uppercased())) {
                    ReportExporter.export(report, preferred: format, model: model)
                }
            }
            if includeRedactedCopy {
                Divider()
                Button("Copy Redacted Report") { ReportExporter.copyRedacted(report, model: model) }
                    .help("Copies JSON with your home folder and user name replaced by ~")
            }
        }
        .fixedSize()
    }
}
