import Testing
import Foundation
@testable import BanishCore

private func testIdentity(directory: Bool = false) -> FileIdentity {
    FileIdentity(
        device: 1, inode: 42, birthSeconds: 1_700_000_000, birthNanos: 0,
        modifiedSeconds: 1_700_000_100, modifiedNanos: 0, directory: directory)
}

private func testCandidate(
    _ path: String, category: BanishCore.Category = .cache, confidence: Confidence = .high,
    eligibility: Eligibility = .standard, reason: String = "Named for org.example.app",
    bytes: Int64? = 1_024, bundleID: String = "org.example.app",
    source: ScanSource = .uninstaller
) -> Candidate {
    let url = URL(fileURLWithPath: path)
    return Candidate(
        url: url, category: category, confidence: confidence, eligibility: eligibility,
        reason: reason, bytes: bytes, identity: testIdentity(directory: category != .preferences),
        rootIdentity: testIdentity(directory: true), bundleID: bundleID, appURL: url, source: source)
}

private func testApp(
    name: String = "Sketchpad", home: URL = URL(fileURLWithPath: "/Users/alice")
) -> InstalledApp {
    InstalledApp(
        name: name, bundleID: "org.example.sketchpad", version: "3.1",
        url: home.appendingPathComponent("Applications/\(name).app"), bytes: 42_000_000,
        protected: false, identity: testIdentity(directory: true), helperIDs: [], names: [name],
        lastUsed: Date(timeIntervalSince1970: 1_700_000_000),
        architectures: "Universal", minimumOS: "13.0", signature: "Signed", sandboxed: true)
}

private func testScan(home: URL = URL(fileURLWithPath: "/Users/alice")) -> ScanResult {
    ScanResult(
        candidates: [
            testCandidate(
                home.appendingPathComponent("Applications/Sketchpad.app").path,
                category: .application, bytes: 42_000_000),
            testCandidate(
                home.appendingPathComponent("Library/Caches/org.example.sketchpad").path,
                bytes: 12_000),
            testCandidate(
                home.appendingPathComponent("Library/Application Support/Sketchpad").path,
                category: .support, confidence: .review, eligibility: .manual,
                reason: "Might hold drawings", bytes: 8_000),
        ],
        warnings: ["Containers could not be read."],
        notes: ["A vendor uninstaller exists."])
}

private func roundTrip(_ report: ScanReport) throws -> ScanReport {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    encoder.dateEncodingStrategy = .iso8601
    let data = try encoder.encode(report)
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(ScanReport.self, from: data)
}

@Suite("Scan reports")
struct ReportsTests {
    @Test("Every builder round-trips through JSON")
    func jsonRoundTrip() throws {
        let home = URL(fileURLWithPath: "/Users/alice")
        let app = testApp()
        let scan = testScan()
        let candidate = scan.candidates[1]
        var historyItem = HistoryItem(candidate: scan.candidates[0])
        historyItem.outcome = .moved
        historyItem.trashed = home.appendingPathComponent(".Trash/Sketchpad.app")
        historyItem.message = "Moved to the Trash"
        let entry = HistoryEntry(
            id: UUID(), appName: "Sketchpad", date: Date(timeIntervalSince1970: 1_700_000_200),
            items: [historyItem])

        let reports: [ScanReport] = [
            .appScan(app: app, scan: scan, generatedAt: Date(timeIntervalSince1970: 1_700_000_300)),
            .dryRunPlan(title: "Sketchpad", candidates: [candidate], app: app),
            .historyEntry(entry),
            .historyBatch([entry], failures: ["Tunebox: still running"]),
            .inventory(
                apps: [app],
                storage: [StorageGroup(category: .cache, url: home.appendingPathComponent("Library/Caches/x"), name: "x", bytes: 120, itemCount: 3)],
                leftovers: CleanupScanResult(candidates: [testCandidate(home.appendingPathComponent("Library/Logs/old.log").path, source: .orphan)], warnings: [])),
            .storage([StorageGroup(category: .logs, url: home.appendingPathComponent("Library/Logs/y"), name: "y", bytes: 5, itemCount: 1)]),
            .leftovers(CleanupScanResult(candidates: [candidate], warnings: ["A warning"])),
        ]

        for report in reports {
            let decoded = try roundTrip(report)
            #expect(decoded == report, "\(report.kind) did not round-trip")
            // Also valid plain JSON for other tools.
            let object = try JSONSerialization.jsonObject(with: report.jsonData())
            #expect(object is [String: Any])
        }
        #expect(reports.map(\.kind) == [.appScan, .dryRun, .historyEntry, .batchSummary, .inventory, .storage, .leftovers])
        #expect(reports[0].candidates.count == 3)
        #expect(reports[1].candidates.count == 1)
        #expect(reports[2].history.first?.movedCount == 1)
    }

    @Test("Report JSON never includes serial numbers or hostnames")
    func noMachineIdentifiers() throws {
        let report = ScanReport.appScan(app: testApp(), scan: testScan())
        let json = String(decoding: report.jsonData(), as: UTF8.self)
        #expect(!json.lowercased().contains("serial"))
        #expect(!json.lowercased().contains("hostname"))
        #expect(!json.contains(ProcessInfo.processInfo.hostName))
    }

    @Test("CSV quotes commas, quotes and line breaks")
    func csvEscaping() {
        #expect(ScanReport.csvField("plain") == "plain")
        #expect(ScanReport.csvField("a,b") == "\"a,b\"")
        #expect(ScanReport.csvField("say \"hi\"") == "\"say \"\"hi\"\"\"")
        #expect(ScanReport.csvField("line1\nline2") == "\"line1\nline2\"")
        #expect(ScanReport.csvField("cr\rhere") == "\"cr\rhere\"")

        let tricky = testCandidate(
            "/Users/alice/Library/Caches/weird, \"name\"\nsecond line",
            reason: "Contains a comma, a \"quote\" and\nnewline", bytes: 7)
        let report = ScanReport(
            kind: .dryRun, title: "Tricky", generatedAt: Date(timeIntervalSince1970: 0),
            candidates: [ReportItem(candidate: tricky)])
        let csv = report.csvString()
        #expect(csv.contains("\"weird, \"\"name\"\"\nsecond line\""))
        #expect(csv.contains("\"Contains a comma, a \"\"quote\"\" and\nnewline\""))
        // Header + one row, with CRLF record separators.
        let lines = csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        #expect(lines.count == 2)
        #expect(lines[0].hasPrefix("Category,Name,Path,"))
    }

    @Test("Storage and inventory CSV use their own columns")
    func csvSections() {
        let home = URL(fileURLWithPath: "/Users/alice")
        let group = StorageGroup(
            category: .cache, url: home.appendingPathComponent("Library/Caches/x"),
            name: "x", bytes: 120, itemCount: 3)
        let storageCSV = ScanReport.storage([group]).csvString()
        #expect(storageCSV.hasPrefix("Category,Name,Path,Size (bytes),Items\r\n"))
        #expect(storageCSV.contains("Caches,x,/Users/alice/Library/Caches/x,120,3"))

        let inventory = ScanReport.inventory(apps: [testApp()], storage: [group])
        let csv = inventory.csvString()
        #expect(csv.contains("Name,Bundle ID,Version,Path,Size (bytes)"))
        #expect(csv.contains("Sketchpad,org.example.sketchpad,3.1,/Users/alice/Applications/Sketchpad.app"))
        #expect(csv.contains("Storage category,Storage name"))
        #expect(csv.contains("Caches,x,"))
    }

    @Test("HTML is self-contained and escapes markup in names")
    func htmlEscaping() throws {
        let evil = "<script>alert('x')</script> & \"friends\""
        let home = URL(fileURLWithPath: "/Users/alice")
        let app = testApp(name: evil)
        let scan = ScanResult(
            candidates: [testCandidate(home.appendingPathComponent("Library/Caches/\(evil)").path, reason: "<img src=x onerror=1>")],
            warnings: ["<b>warning</b>"], notes: [])
        let html = ScanReport.appScan(app: app, scan: scan, generatedAt: Date(timeIntervalSince1970: 1_700_000_000)).htmlString()

        #expect(html.hasPrefix("<!DOCTYPE html>"))
        #expect(!html.lowercased().contains("<script"))
        #expect(!html.contains("<img"))
        #expect(!html.contains("<b>warning</b>"))
        #expect(html.contains("&lt;script&gt;alert(&#39;x&#39;)&lt;/script&gt; &amp; &quot;friends&quot;"))
        #expect(html.contains("&lt;img src=x onerror=1&gt;"))
        #expect(html.contains("&lt;b&gt;warning&lt;/b&gt;"))
        // No external resources: no links, images, fonts or scripts loaded from elsewhere.
        #expect(!html.contains("http://"))
        #expect(!html.contains("https://"))
        #expect(!html.contains("<link"))
        #expect(!html.contains("<img"))
        #expect(!html.contains("javascript:"))
        #expect(!html.contains("<iframe"))
        #expect(html.contains("<style>"))
        #expect(html.contains("2023-11-14T22:13:20Z"))
        #expect(html.contains("<h1>&lt;script&gt;"))
    }

    @Test("Redacted copy removes the home path, the user name and any /Users/<name>")
    func redaction() throws {
        let home = URL(fileURLWithPath: "/Users/alice")
        let scan = testScan(home: home)
        let entry = HistoryEntry(
            id: UUID(), appName: "Sketchpad", date: Date(timeIntervalSince1970: 1_700_000_000),
            items: [HistoryItem(candidate: scan.candidates[0])])
        let inventory = ScanReport.inventory(
            apps: [testApp(home: home)], storage: [
                StorageGroup(category: .support, url: home.appendingPathComponent("Library/Application Support/Sketchpad"), name: "Sketchpad", bytes: 10, itemCount: 1),
                StorageGroup(category: .cache, url: URL(fileURLWithPath: "/Users/bob/Library/Caches/z"), name: "z", bytes: 5, itemCount: 1),
            ],
            leftovers: CleanupScanResult(candidates: [testCandidate("/Users/alice/Library/Logs/old.log", source: .orphan)], warnings: []))
        let reports = [ScanReport.appScan(app: testApp(home: home), scan: scan), .historyEntry(entry), inventory]

        for report in reports {
            for format in ReportFormat.allCases {
                let data = report.data(format: format, redacted: true, home: home)
                let text = String(decoding: data, as: UTF8.self)
                #expect(!text.contains("/Users/alice"), "\(report.kind) \(format) leaked the home path")
                #expect(!text.contains("/Users/bob"), "\(report.kind) \(format) leaked another user")
                #expect(!text.contains("alice"), "\(report.kind) \(format) leaked the user name")
                #expect(text.contains("~"), "\(report.kind) \(format) has no ~ replacement")
                #expect(!text.lowercased().contains("hostname"))
                #expect(!text.lowercased().contains("serial number"))
            }
        }

        // Unredacted output keeps the real paths for the user's own records.
        let plainData = ScanReport.appScan(app: testApp(home: home), scan: scan).data(format: .json, redacted: false, home: home)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let plain = try decoder.decode(ScanReport.self, from: plainData)
        #expect(plain.candidates[1].path == "/Users/alice/Library/Caches/org.example.sketchpad")

        // Redacted JSON still decodes and holds the tilde paths.
        let redacted = Redaction.redacted(inventory, home: home)
        #expect(redacted.apps.first?.path == "~/Applications/Sketchpad.app")
        #expect(redacted.candidates.first?.path == "~/Library/Logs/old.log")
        #expect(redacted.storage.map(\.path) == ["~/Library/Application Support/Sketchpad", "~/Library/Caches/z"])

        // Free text: home path, other /Users paths and punctuation boundaries.
        #expect(Redaction.redact("/Users/alice/Library/Logs and /Users/bob/x.", home: home) == "~/Library/Logs and ~/x.")
        #expect(Redaction.redact("copy at \"/Users/carol/Desktop/a.txt\", ok", home: home) == "copy at \"~/Desktop/a.txt\", ok")
        #expect(Redaction.redact("/Users/", home: home) == "/Users/")
        #expect(Redaction.redact("no paths here", home: home) == "no paths here")
    }

    @Test("Suggested file names are safe and descriptive")
    func filenames() {
        let report = ScanReport.appScan(app: testApp(name: "Sketch/Book: Pro"), scan: testScan())
        #expect(report.suggestedFilename(format: .json) == "Banish-Sketch-Book--Pro-appScan.json")
        #expect(report.suggestedFilename(format: .html, redacted: true) == "Banish-Sketch-Book--Pro-appScan-redacted.html")
        #expect(ScanReport.storage([]).suggestedFilename(format: .csv) == "Banish-Storage-overview-storage.csv")
    }
}

@Suite("Preview redaction")
struct PreviewRedactionTests {
    @Test("Sensitive keys are recognized by name")
    func sensitiveKeys() {
        for key in ["Password", "user_password", "TOKEN", "apiToken", "clientSecret", "apiKey", "API_KEY", "credentials", "passwd", "pwd"] {
            #expect(Redaction.isSensitiveKey(key), "\(key) should be sensitive")
        }
        for key in ["Username", "Server", "CFBundleIdentifier", "Theme", "volume", "lastUsed"] {
            #expect(!Redaction.isSensitiveKey(key), "\(key) should not be sensitive")
        }
    }

    @Test("Plist preview lists key = value with secrets masked")
    func plistPreview() throws {
        let plist: [String: Any] = [
            "Username": "alice",
            "Password": "hunter2",
            "APIKey": "sk-live-12345",
            "Server": "example.com",
            "Retries": 3,
            "Nested": ["AuthToken": "tok-999", "Region": "eu"],
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        let preview = Redaction.preview(data: data, filename: "settings.plist")
        let text = try #require(preview)
        #expect(text.contains("Username = alice"))
        #expect(text.contains("Password = ••••••"))
        #expect(text.contains("APIKey = ••••••"))
        #expect(text.contains("Nested.AuthToken = ••••••"))
        #expect(text.contains("Nested.Region = eu"))
        #expect(text.contains("Server = example.com"))
        #expect(text.contains("Retries = 3"))
        #expect(!text.contains("hunter2"))
        #expect(!text.contains("sk-live-12345"))
        #expect(!text.contains("tok-999"))
    }

    @Test("JSON preview masks nested secrets")
    func jsonPreview() throws {
        let json = """
        {"user": "bob", "auth": {"token": "abc123", "password": "letmein"}, "items": ["one", {"secret": "s3"}]}
        """
        let text = try #require(Redaction.preview(data: Data(json.utf8), filename: "config.json"))
        #expect(text.contains("user = bob"))
        #expect(text.contains("auth.token = ••••••"))
        #expect(text.contains("auth.password = ••••••"))
        #expect(text.contains("items[1].secret = ••••••"))
        #expect(!text.contains("abc123"))
        #expect(!text.contains("letmein"))
        #expect(!text.contains("s3"))
    }

    @Test("Text preview masks key = value and key: value lines and caps lines")
    func textPreview() throws {
        let log = """
        password = hunter2
        api_token: tok_xyz
        Username: alice
        "secret": "top-secret",
        plain line with no separator
        """
        let text = try #require(Redaction.preview(data: Data(log.utf8), filename: "app.log"))
        #expect(text.contains("password = ••••••"))
        #expect(text.contains("api_token: ••••••"))
        #expect(text.contains("Username: alice"))
        #expect(text.contains("\"secret\": ••••••"))
        #expect(text.contains("plain line with no separator"))
        #expect(!text.contains("hunter2"))
        #expect(!text.contains("tok_xyz"))
        #expect(!text.contains("top-secret"))

        let many = (1...200).map { "line \($0)" }.joined(separator: "\n")
        let capped = Redaction.preview(data: Data(many.utf8), filename: "notes.txt", maxLines: 10)
        #expect(capped?.components(separatedBy: "\n").count == 11)
        #expect(capped?.contains("more lines not shown") == true)
    }

    @Test("Only small, safe text types are previewed")
    func previewLimits() {
        #expect(Redaction.preview(data: Data("hello".utf8), filename: "tool.sh") == nil)
        #expect(Redaction.preview(data: Data("hello".utf8), filename: "binary") == nil)
        #expect(Redaction.preview(data: Data("#!/bin/sh\necho hi".utf8), filename: "run.command") == nil)
        #expect(Redaction.preview(data: Data("readme".utf8), filename: "README.md") == "readme")
        #expect(Redaction.preview(data: Data("plain text".utf8), filename: "NOTES.TXT") == "plain text")
        let oversized = Data(repeating: 0x41, count: Redaction.previewByteLimit + 1)
        #expect(Redaction.preview(data: oversized, filename: "big.txt") == nil)
        let atLimit = Data(repeating: 0x41, count: Redaction.previewByteLimit)
        #expect(Redaction.preview(data: atLimit, filename: "ok.txt") != nil)
        // Invalid UTF-8 never crashes.
        #expect(Redaction.preview(data: Data([0xff, 0xfe, 0x00, 0x41]), filename: "weird.txt") != nil)
    }
}

@Suite("File info")
struct FileInspectorTests {
    @Test("Reads dates, ownership, permissions and directory children")
    func inspectFixture() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("banish-fileinfo-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["a.txt", "b.txt", "c.txt", "d.txt", "e.txt", "f.txt", "g.txt", ".hidden"] {
            try Data("x".utf8).write(to: folder.appendingPathComponent(name))
        }
        let file = folder.appendingPathComponent("a.txt")
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)

        let folderInfo = try #require(FileInfo.inspect(folder))
        #expect(folderInfo.isDirectory)
        #expect(folderInfo.childCount == 8)
        #expect(folderInfo.childNames.count == 5)
        #expect(folderInfo.truncatedChildren)
        #expect(folderInfo.childNames.first == ".hidden")
        #expect(folderInfo.createdAt != nil)
        #expect(folderInfo.modifiedAt != nil)
        #expect(folderInfo.owner?.isEmpty == false)
        #expect(folderInfo.group?.isEmpty == false)
        #expect(folderInfo.permissions?.contains("755 (rwxr-xr-x)") == true)

        let fileInfo = try #require(FileInfo.inspect(file))
        #expect(!fileInfo.isDirectory)
        #expect(fileInfo.childCount == nil)
        #expect(fileInfo.childNames.isEmpty)
        #expect(!fileInfo.truncatedChildren)
        #expect(fileInfo.permissions == "644 (rw-r--r--)")

        #expect(FileInfo.inspect(root.appendingPathComponent("missing")) == nil)
    }

    @Test("rwx includes setuid, setgid and sticky bits")
    func permissionStrings() {
        #expect(FileInfo.rwx(0o755) == "rwxr-xr-x")
        #expect(FileInfo.rwx(0o644) == "rw-r--r--")
        #expect(FileInfo.rwx(0o4755) == "rwsr-xr-x")
        #expect(FileInfo.rwx(0o4644) == "rwSr--r--")
        #expect(FileInfo.rwx(0o1777) == "rwxrwxrwt")
        #expect(FileInfo.rwx(0o000) == "---------")
    }
}
