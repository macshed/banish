import SwiftUI
import AppKit
import UniformTypeIdentifiers
import BanishCore

private struct CustomRulesDraft {
    var rules: [CustomRule] = []
    var folder = CustomRules.approvedFolders[0].folder
    var path = ""
    var name = ""
    var error: String?
    var loaded = false
}

/// Local cleanup rules for one app: plain paths inside approved Library folders,
/// never scripts. Rules only add unticked suggestions and never bypass checks.
struct CustomRulesView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let app: InstalledApp
    @StateObject private var state = LocalState(CustomRulesDraft())

    private var appRules: [CustomRule] {
        state.value.rules.filter { $0.bundleID.caseInsensitiveCompare(app.bundleID) == .orderedSame }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Custom Rules…").font(.title3.weight(.semibold))
            Text("Rules only add unticked suggestions for this app. Banish checks every path against the approved Library folders and never runs scripts.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: "\(app.name) · \(app.bundleID)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Divider()

            if appRules.isEmpty {
                Text("No custom rules for this app yet.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(appRules) { rule in
                        HStack(alignment: .top, spacing: 8) {
                            Toggle("", isOn: Binding(
                                get: { rule.enabled },
                                set: { setEnabled($0, id: rule.id) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: rule.name).fontWeight(.medium)
                                ForEach(rule.paths, id: \.self) { path in
                                    Text(verbatim: path)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                }
                                if !rule.note.isEmpty {
                                    Text(verbatim: rule.note)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button("Delete", role: .destructive) { delete(rule.id) }
                                .controlSize(.small)
                        }
                    }
                }
                .listStyle(.inset)
            }

            Divider()
            HStack(spacing: 8) {
                Picker("Folder", selection: Binding(
                    get: { state.value.folder },
                    set: { state.value.folder = $0 }
                )) {
                    ForEach(CustomRules.approvedFolders, id: \.folder) { entry in
                        Text(verbatim: entry.folder).tag(entry.folder)
                    }
                }
                .labelsHidden()
                .frame(width: 230)
                TextField("Path inside the folder (for example org.example.app/cache)", text: Binding(
                    get: { state.value.path },
                    set: { state.value.path = $0 }
                ))
                .textFieldStyle(.roundedBorder)
            }
            HStack(spacing: 8) {
                TextField("Rule name (optional)", text: Binding(
                    get: { state.value.name },
                    set: { state.value.name = $0 }
                ))
                .textFieldStyle(.roundedBorder)
                Button("Add Rule") { add() }
                    .disabled(state.value.path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Text("Custom rules only add suggestions. Nothing is ticked for you.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let error = state.value.error {
                Banner(text: error)
            }
            Divider()
            HStack {
                Button("Import…") { importRules() }
                    .disabled(!state.value.loaded)
                Button("Export…") { exportRules() }
                    .disabled(!state.value.loaded)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 600, height: 500)
        .onAppear(perform: load)
    }

    private func load() {
        let store = CustomRules.load(policy: model.policy)
        state.value.rules = store.rules
        state.value.error = store.warning
        state.value.loaded = true
    }

    private func commit(_ store: CustomRules) {
        do {
            try store.save(policy: model.policy)
            state.value.rules = store.rules
            state.value.error = nil
            model.reloadAfterCustomRuleChange()
        } catch {
            state.value.error = error.localizedDescription
        }
    }

    private func add() {
        var store = CustomRules(rules: state.value.rules)
        let tail = state.value.path.trimmingCharacters(in: .whitespacesAndNewlines)
        let relative = state.value.folder + "/" + tail
        let typed = state.value.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let rule = CustomRule(
            bundleID: app.bundleID,
            name: typed.isEmpty ? app.name : typed,
            paths: [relative])
        do {
            try store.add(rule, policy: model.policy)
        } catch {
            state.value.error = error.localizedDescription
            return
        }
        do {
            try store.save(policy: model.policy)
            state.value.rules = store.rules
            state.value.path = ""
            state.value.name = ""
            state.value.error = nil
            model.reloadAfterCustomRuleChange()
        } catch {
            state.value.error = error.localizedDescription
        }
    }

    private func setEnabled(_ enabled: Bool, id: UUID) {
        var store = CustomRules(rules: state.value.rules)
        _ = store.setEnabled(enabled, id: id)
        commit(store)
    }

    private func delete(_ id: UUID) {
        var store = CustomRules(rules: state.value.rules)
        _ = store.remove(id: id)
        commit(store)
    }

    private func exportRules() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "banish-rules.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try CustomRules(rules: state.value.rules).exportData()
            try data.write(to: url, options: .atomic)
            state.value.error = nil
        } catch {
            state.value.error = error.localizedDescription
        }
    }

    private func importRules() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let imported = try CustomRules.decodeImport(data, policy: model.policy)
            var store = CustomRules(rules: state.value.rules)
            try store.merge(imported, policy: model.policy)
            try store.save(policy: model.policy)
            state.value.rules = store.rules
            state.value.error = nil
            model.reloadAfterCustomRuleChange()
        } catch {
            state.value.error = error.localizedDescription
        }
    }
}
