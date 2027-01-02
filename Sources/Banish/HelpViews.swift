import AppKit
import SwiftUI
import BanishCore

struct WelcomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showPractice = false

    private let points: [(String, LocalizedStringKey)] = [
        ("checklist", "Only what you tick moves, and it goes to the Trash."),
        ("arrow.uturn.backward.circle", "Changed your mind? Put Back (⌘Z) restores items until you empty the Trash."),
        ("lock", "Never touched: macOS’s own apps, Documents/Desktop/Downloads, shared containers, symlinks."),
        ("magnifyingglass", "Every file shows why it matched and how sure Banish is."),
        ("eye.slash", "No account, no tracking, no network access.")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .frame(width: 52, height: 52)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Welcome to Banish").font(.title2.weight(.semibold))
                    Text("Remove a Mac app completely — and undo it.").foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .banishGlass(radius: 16)

            VStack(alignment: .leading, spacing: 10) {
                ForEach(points.indices, id: \.self) { index in
                    let (symbol, text) = points[index]
                    Label(text, systemImage: symbol)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 4)

            HStack {
                Button("Try Banish with Sample Files") { showPractice = true }
                Spacer()
                Button("Get Started") { model.dismissWelcome() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 500)
        .sheet(isPresented: $showPractice) { PracticeView() }
    }
}

struct HelpView: View {
    @EnvironmentObject private var model: AppModel

    private let sections: [(LocalizedStringKey, [LocalizedStringKey])] = [
        ("What moves", [
            "Only the items you tick. They go to the Trash through macOS; Banish never deletes permanently and never uses an administrator password.",
            "The app, exact-ID caches, logs and saved state, and launch agents that start a program inside the app are ticked for you.",
            "Anything that may hold your data (preferences, Application Support, containers, web data) waits for you to tick it."
        ]),
        ("What stays", [
            "Apps that are part of macOS and Banish itself.",
            "Files claimed by another installed app, data used by a second copy of the app, writing in Documents/Desktop/Downloads/Keychains.",
            "Shared group containers the app’s signature does not claim, symlinks, items that changed after scanning, and anything in /Library that needs an administrator."
        ]),
        ("Leftovers", [
            "Files whose app is gone and that Banish’s own history recorded removing. Nothing is ticked for you.",
            "If an app cannot be inspected, leftover removal stays off until the list is complete."
        ]),
        ("Put Back", [
            "History is written before anything moves. Put Back restores items to their original path and never overwrites something already there.",
            "Restoration only works while the item is still identifiable in the Trash."
        ]),
        ("Shortcuts", [
            "⌘O Open App · ⌘F Search · ⌘1/2/3/4 Apps, Leftovers, History, Storage",
            "⌘⌫ Move to Trash · ⌘Z Put Back last removal · ⌘R Refresh · ⌘/ this help"
        ])
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("How Banish Decides").font(.title2.weight(.semibold)).padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(sections.indices, id: \.self) { section in
                        let (title, lines) = sections[section]
                        VStack(alignment: .leading, spacing: 6) {
                            Text(title).font(.headline)
                            ForEach(lines.indices, id: \.self) { index in
                                (Text(verbatim: "• ") + Text(lines[index]))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button("Done") { model.showHelp = false }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
            .padding(.top, 12)
        }
        .padding(22)
        .frame(width: 520, height: 480)
    }
}
