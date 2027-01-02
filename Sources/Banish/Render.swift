import AppKit
import SwiftUI
import BanishCore
import Darwin

/// `BANISH_RENDER=<folder> swift run Banish` writes screenshots of a fake Mac.
/// It uses its own temp home and Trash, and never shows a window.
@MainActor
enum Render {
    private struct RenderTrash: TrashOperating {
        let directory: URL
        func folder(for original: URL) throws -> URL { directory }
        func trash(_ url: URL) throws -> URL {
            // Banish passes a pinned inode path; read the object's real name from it.
            let source = FileSafety.linkedPath(of: url) ?? url
            var target = directory.appendingPathComponent(source.lastPathComponent)
            if FileManager.default.fileExists(atPath: target.path) {
                target = directory.appendingPathComponent(UUID().uuidString + source.lastPathComponent)
            }
            try FileManager.default.moveItem(at: url, to: target)
            return target
        }
    }

    private struct NoLaunch: LaunchControlling {
        func unload(label: String) {}
        func load(plist: URL) {}
    }

    static func run(into folder: URL) async {
        do {
            try await render(into: folder)
        } catch {
            FileHandle.standardError.write(Data("render failed: \(error)\n".utf8))
            exit(1)
        }
    }

    private static func render(into folder: URL) async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        AppModel.resetSavedPreferences()
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(fm.temporaryDirectory.path, &buffer)
        let home = URL(fileURLWithPath: String(cString: buffer)).appendingPathComponent("banish-render-\(UUID())")
        defer { try? fm.removeItem(at: home) }

        func write(_ path: String, _ data: Data) throws {
            let url = home.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
        func file(_ path: String, megabytes: Double) throws {
            try write(path, Data(count: Int(megabytes * 1_000_000)))
        }

        for (name, id, size) in [("Sketchpad", "org.example.sketchpad", 42.0), ("Tunebox", "org.example.tunebox", 18), ("Ledger", "org.example.ledger", 7)] {
            try write("Applications/\(name).app/Contents/Info.plist", PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": id, "CFBundleName": name, "CFBundleShortVersionString": "3.1", "CFBundleExecutable": "bin"],
                format: .xml, options: 0))
            try file("Applications/\(name).app/Contents/MacOS/bin", megabytes: size)
            let color: NSColor = name == "Sketchpad" ? .systemOrange : name == "Tunebox" ? .systemTeal : .systemIndigo
            let icon = NSImage(size: NSSize(width: 256, height: 256), flipped: false) { rect in
                color.setFill()
                NSBezierPath(roundedRect: rect.insetBy(dx: 20, dy: 20), xRadius: 50, yRadius: 50).fill()
                return true
            }
            NSWorkspace.shared.setIcon(icon, forFile: home.appendingPathComponent("Applications/\(name).app").path)
        }
        let id = "org.example.sketchpad"
        try file("Library/Caches/\(id)/cache", megabytes: 12)
        try file("Library/Logs/\(id)/log", megabytes: 0.4)
        try file("Library/Preferences/\(id).plist", megabytes: 0.01)
        try file("Library/Application Support/Sketchpad/drawings", megabytes: 8)
        try file("Library/Containers/\(id)/data", megabytes: 3)
        try file("Library/Caches/net.oldtool.viewer/cache", megabytes: 5)
        try file("Library/Preferences/net.oldtool.viewer.plist", megabytes: 0.01)
        try file("Library/Application Support/Orbital/backup.bin", megabytes: 60)
        try write("Library/LaunchAgents/org.example.tunebox.agent.plist", PropertyListSerialization.data(
            fromPropertyList: [
                "Label": "org.example.tunebox.agent",
                "ProgramArguments": [home.appendingPathComponent("Applications/Tunebox.app/Contents/MacOS/bin").path],
                "RunAtLoad": true
            ], format: .xml, options: 0))
        try fm.createDirectory(at: home.appendingPathComponent("Trash"), withIntermediateDirectories: true)
        try fm.createDirectory(at: home.appendingPathComponent("Library/Application Support"), withIntermediateDirectories: true)

        let policy = PathPolicy(home: home, applicationRoots: [home.appendingPathComponent("Applications")])
        let operations = OperationCoordinator(
            policy: policy,
            trashService: RenderTrash(directory: home.appendingPathComponent("Trash")),
            launchControl: NoLaunch())
        let model = AppModel(policy: policy, operations: operations)
        model.showWelcome = false
        model.showHelp = false

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 660),
            styleMask: [.titled], backing: .buffered, defer: false)

        func settle() async { try? await Task.sleep(nanoseconds: 1_200_000_000) }

        func shot(_ name: String, @ViewBuilder root: @escaping () -> some View) async throws {
            for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                window.appearance = NSAppearance(named: appearance)
                let view = NSHostingView(rootView: AnyView(root().environmentObject(model)))
                view.sizingOptions = []
                window.contentView = view
                window.setContentSize(NSSize(width: 1000, height: 660))
                await settle()
                view.layoutSubtreeIfNeeded()
                guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
                    throw BanishError.unavailable("No bitmap.")
                }
                view.cacheDisplay(in: view.bounds, to: image)
                try image.representation(using: .png, properties: [:])?
                    .write(to: folder.appendingPathComponent("\(name)-\(suffix).png"))
            }
        }

        func shot(_ name: String) async throws {
            try await shot(name) { RootView() }
        }

        model.refresh()
        await settle()
        try await shot("apps")
        model.selectedPath = model.apps.first { $0.bundleID == id }?.url.path
        await settle()
        try await shot("review")
        model.toggleBatchMode()
        model.batchSelection = Set(model.apps.map(\.url.path))
        await settle()
        try await shot("batch")
        model.toggleBatchMode()
        model.tab = .leftovers
        await settle()
        try await shot("leftovers")
        model.tab = .storage
        await settle()
        try await shot("storage")
        model.storageSection = .map
        await settle()
        try await shot("storage-map")
        model.storageSection = .largeFiles
        await settle()
        try await shot("large-files")
        model.storageSection = .background
        await settle()
        try await shot("background")
        model.storageSection = .folders
        model.tab = .apps
        model.selectedPath = model.apps.first { $0.bundleID == id }?.url.path
        await settle()
        model.requestRemoval()
        model.confirming = false
        if let request = model.removalRequest { model.remove(request) }
        await settle()
        try await shot("removed")
        model.tab = .history
        await settle()
        try await shot("history")
        model.tab = .storage
        model.storageSection = .insights
        await settle()
        try await shot("insights")
        model.storageSection = .relationships
        await settle()
        try await shot("relationships")
        try await shot("settings") {
            SettingsView()
                .frame(width: 1000, height: 660)
                .background(Palette.canvas)
        }
        try await shot("palette") {
            ZStack {
                Palette.canvas
                CommandPaletteView()
                    .background(Palette.raised)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.hairline.opacity(0.7), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
            }
            .frame(width: 1000, height: 660)
        }
    }
}
