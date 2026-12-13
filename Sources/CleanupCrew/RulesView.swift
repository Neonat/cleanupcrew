import AppKit
import SwiftUI

struct RulesView: View {
    let rules: [SortRule]
    let isWorking: Bool
    let save: ([SortRule]) throws -> Void

    @State private var editing: SortRule?
    @State private var saveError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Sorting Rules")
                        .font(.title3.weight(.semibold))
                    Text("Rules stay on this Mac. Files that match different folders appear in Needs Review.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    edit(SortRule())
                } label: {
                    Label("Add Rule", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(18)

            if let saveError {
                Label(saveError, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .padding([.horizontal, .bottom], 18)
            }

            Divider()
            if rules.isEmpty {
                ContentUnavailableView(
                    "No personal rules yet",
                    systemImage: "folder.badge.gearshape",
                    description: Text("Add a project, a subject, or your own folder. Choose which downloads belong there.")
                )
            } else {
                List {
                    ForEach(RuleGroup.allCases) { group in
                        let members = rules.filter { $0.group == group }
                        if !members.isEmpty {
                            Section(group.rawValue) {
                                ForEach(members) { rule in
                                    ruleRow(rule)
                                }
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .disabled(isWorking)
        .sheet(item: $editing) { rule in
            RuleEditor(rule: rule, isNew: !rules.contains { $0.id == rule.id }) { updated in
                try replace(updated)
            } remove: {
                try save(rules.filter { $0.id != rule.id })
            }
        }
    }

    private func ruleRow(_ rule: SortRule) -> some View {
        HStack(spacing: 14) {
            Toggle("Enable \(rule.folder)", isOn: Binding(
                get: { rule.enabled },
                set: { enabled in
                    var updated = rule
                    updated.enabled = enabled
                    do {
                        try replace(updated)
                        saveError = nil
                    } catch {
                        saveError = error.localizedDescription
                    }
                }
            ))
            .toggleStyle(.switch)
            .labelsHidden()

            VStack(alignment: .leading, spacing: 3) {
                Text(rule.folder)
                    .font(.headline)
                Text(summary(for: rule))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Edit…") { edit(rule) }
                .accessibilityLabel("Edit \(rule.folder)")
                .buttonStyle(.bordered)
        }
        .padding(.vertical, 6)
    }

    private func summary(for rule: SortRule) -> String {
        var filters: [String] = []
        if !rule.phrases.isEmpty {
            filters.append("Name matches \(rule.phrases.joined(separator: " or "))")
        }
        if !rule.extensions.isEmpty {
            filters.append(rule.extensions.joined(separator: ", ").uppercased())
        }
        if !rule.domains.isEmpty {
            filters.append("From \(rule.domains.joined(separator: " or "))")
        }
        if let start = rule.start {
            filters.append("Since \(start.formatted(date: .abbreviated, time: .shortened))")
        }
        if let end = rule.end {
            filters.append("Through \(end.formatted(date: .abbreviated, time: .shortened))")
        }
        return filters.joined(separator: " · ")
    }

    private func edit(_ rule: SortRule) {
        saveError = nil
        editing = rule
    }

    private func replace(_ rule: SortRule) throws {
        var updated = rules
        if let index = updated.firstIndex(where: { $0.id == rule.id }) {
            updated[index] = rule
        } else {
            updated.append(rule)
        }
        try save(updated)
    }
}

private struct RuleEditor: View {
    let isNew: Bool
    let save: (SortRule) throws -> Void
    let remove: () throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var rule: SortRule
    @State private var phrases: String
    @State private var extensions: String
    @State private var domains: String
    @State private var example: (file: URL, metadata: DownloadMetadata)?
    @State private var confirmingRemoval = false
    @State private var saveError: String?

    init(rule: SortRule, isNew: Bool, save: @escaping (SortRule) throws -> Void, remove: @escaping () throws -> Void) {
        self.isNew = isNew
        self.save = save
        self.remove = remove
        _rule = State(initialValue: rule)
        _phrases = State(initialValue: rule.phrases.joined(separator: ", "))
        _extensions = State(initialValue: rule.extensions.joined(separator: ", "))
        _domains = State(initialValue: rule.domains.joined(separator: ", "))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(isNew ? "Add Rule" : "Edit Rule")
                    .font(.title3.weight(.semibold))
                Spacer()
                Button("Choose Example…", action: chooseExample)
                    .help("Pick a download to see its name, type, source website and time.")
                Toggle("Enabled", isOn: $rule.enabled)
                    .toggleStyle(.switch)
            }
            .padding(18)

            Divider()
            if let example {
                exampleDetails(example.file, metadata: example.metadata)
                Divider()
            }
            Form {
                Section("Destination in Codex Sort") {
                    Picker("Group", selection: $rule.group) {
                        ForEach(RuleGroup.allCases) { group in
                            Text(group.rawValue).tag(group)
                        }
                    }
                    TextField("Folder name", text: $rule.folder, prompt: Text("Annual report"))
                }
                Section {
                    TextField("Filename phrases", text: $phrases, prompt: Text("annual report, year in review"))
                    TextField("File extensions", text: $extensions, prompt: Text("pdf, docx"))
                    TextField("Source websites", text: $domains, prompt: Text("example.com"))
                        .autocorrectionDisabled()
                } header: {
                    Text("Match downloads")
                } footer: {
                    Text("Choose at least one filter. All filled filters must match. Separate alternatives with commas. Phrases match whole words regardless of case or punctuation. Websites include subdomains.")
                }
                Section {
                    timeLimit("From", value: $rule.start)
                    timeLimit("Through", value: $rule.end)
                } header: {
                    Text("Download time")
                } footer: {
                    Text("The time range includes the start and end minutes. If the download time is missing, Cleanup Crew uses the time the file was added to the folder.")
                }
            }
            .formStyle(.grouped)

            Divider()
            if let saveError {
                Label(saveError, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .padding([.horizontal, .top], 18)
            }
            HStack {
                if !isNew {
                    Button("Remove Rule…", role: .destructive) { confirmingRemoval = true }
                        .alert("Remove this rule?", isPresented: $confirmingRemoval) {
                            Button("Remove Rule", role: .destructive) { perform(remove) }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("Future previews will stop using this rule. Existing files stay in their folders.")
                        }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save Rule") {
                    perform {
                        var updated = rule
                        updated.phrases = values(in: phrases)
                        updated.extensions = values(in: extensions)
                        updated.domains = values(in: domains)
                        try save(updated.validated())
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(18)
        }
        .frame(width: 560, height: 600)
    }

    private func chooseExample() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.prompt = "Use Example"
        panel.message = "Choose a download. Select which details to use in your rule. The file stays in place."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        example = (url, DownloadMetadata.read(url))
    }

    private func exampleDetails(_ file: URL, metadata: DownloadMetadata) -> some View {
        let stem = file.deletingPathExtension().lastPathComponent
        let time = metadata.date?.formatted(date: .abbreviated, time: .shortened)
        let label = metadata.usedDateAdded ? "Added to folder" : "Downloaded"

        return HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(ReportText.visible(file.lastPathComponent)).lineLimit(1).truncationMode(.middle)
                Text(metadata.hosts.isEmpty ? "No website recorded" : metadata.hosts.joined(separator: ", "))
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                Text(time.map { "\(label) \($0)" } ?? "No time recorded")
                    .foregroundStyle(.secondary)
            }
            .font(.callout)
            Spacer()
            Menu("Use Details") {
                if !stem.contains(",") {
                    Button("Add name “\(stem)”") { phrases = adding(stem, to: phrases) }
                }
                if !file.pathExtension.isEmpty {
                    Button("Add type .\(file.pathExtension)") {
                        extensions = adding(file.pathExtension, to: extensions)
                    }
                }
                ForEach(metadata.hosts, id: \.self) { host in
                    Button("Add website \(host)") { domains = adding(host, to: domains) }
                }
                if let date = metadata.date, let time {
                    Divider()
                    Button("From \(time)") { rule.start = date }
                    Button("Through \(time)") { rule.end = date }
                }
            }
            .fixedSize()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    private func adding(_ value: String, to input: String) -> String {
        var entries = values(in: input)
        if !entries.contains(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) {
            entries.append(value)
        }
        return entries.joined(separator: ", ")
    }

    private func timeLimit(_ label: String, value: Binding<Date?>) -> some View {
        HStack {
            Toggle(label, isOn: Binding(
                get: { value.wrappedValue != nil },
                set: { value.wrappedValue = $0 ? Date() : nil }
            ))
            .toggleStyle(.checkbox)
            Spacer()
            if let date = Binding(value) {
                DatePicker(label, selection: date, displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
            }
        }
    }

    private func values(in input: String) -> [String] {
        input.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func perform(_ operation: () throws -> Void) {
        do {
            try operation()
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}
