import AppKit
import SwiftUI

struct ContentView: View {
    @State private var downloadsURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
    @State private var sortPlan: [SortPlanItem] = []
    @State private var selectedSortCategory: SortCategory?
    @State private var selectedSortItemID: SortPlanItem.ID?
    @State private var sortReportURL: URL?
    @State private var sortMoveLogURL: URL?
    @State private var sortWasApplied = false
    @State private var rules: [SortRule] = []
    @State private var ruleLoadError: String?
    @State private var generatedGuide: URL?
    @State private var reportPreview: ReportPreview?
    @State private var deletionCandidates: [DeletionCandidate] = []
    @State private var appLeftoverCandidates: [AppLeftoverCandidate] = []
    @State private var quarantinedAppLeftovers: [QuarantinedAppLeftover] = []
    @State private var operationSummary = OperationSummary(title: "Idle", message: "Preview the sort or add your own rules.")
    @State private var logEntries: [LogEntry] = []
    @State private var selectedTab = "sort"
    @State private var isWorking = false

    private let engine = CleanupEngine()

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            VStack(spacing: 0) {
                header
                Divider()
                content
            }
        }
        .onAppear(perform: loadRules)
        .sheet(item: $reportPreview) { report in
            VStack(alignment: .leading, spacing: 14) {
                Text(report.url.lastPathComponent).font(.headline)
                ScrollView([.horizontal, .vertical]) {
                    Text(verbatim: report.content)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                HStack {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([report.url]) }
                    Spacer()
                    Button("Done") { reportPreview = nil }
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(20)
            .frame(minWidth: 680, idealWidth: 800, minHeight: 400, idealHeight: 520)
        }
    }

    private var sidebar: some View {
        List(selection: $selectedTab) {
            Label("Sort", systemImage: "folder")
                .tag("sort")
            Label("Rules", systemImage: "slider.horizontal.3")
                .badge(rules.filter(\.enabled).count)
                .tag("rules")
            Label("Delete Review", systemImage: "trash.slash")
                .tag("delete")
            Label("App Leftovers", systemImage: "app.badge.checkmark")
                .tag("leftovers")
            Label("Activity", systemImage: "list.bullet.rectangle")
                .tag("activity")
        }
        .navigationSplitViewColumnWidth(190)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles.rectangle.stack")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.teal)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cleanup Crew")
                        .font(.title2.weight(.semibold))
                    Text(rules.isEmpty ? "General categories · Add your own in Rules" : "\(rules.filter(\.enabled).count) active rules on this Mac")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isWorking {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            HStack(spacing: 8) {
                Text(ReportText.visible(downloadsURL.path))
                    .font(.system(.body, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))

                Button {
                    chooseDownloadsFolder()
                } label: {
                    Label("Choose Folder", systemImage: "folder.badge.gearshape")
                }
                .disabled(isWorking)
            }

            summaryBar
        }
        .padding(18)
    }

    private var summaryBar: some View {
        HStack(spacing: 16) {
            StatView(label: "Scanned", value: "\(operationSummary.scanned)")
            StatView(label: "Moved", value: "\(operationSummary.moved)")
            StatView(label: "Skipped", value: "\(operationSummary.skipped)")
            StatView(label: "Conflicts", value: "\(operationSummary.conflicts)")
            StatView(label: "Errors", value: "\(operationSummary.errors)")
            Spacer()
            Text(operationSummary.message)
                .foregroundStyle(operationSummary.errors > 0 ? .red : .secondary)
                .lineLimit(2)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch selectedTab {
        case "rules":
            if let ruleLoadError {
                ContentUnavailableView {
                    Label("Check your rules file", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(ruleLoadError)
                } actions: {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([RuleStore.local.fileURL])
                    }
                    Button("Reload Rules", action: loadRules)
                }
            } else {
                RulesView(rules: rules, isWorking: isWorking, save: saveRules)
            }
        case "delete":
            deleteView
        case "leftovers":
            appLeftoversView
        case "activity":
            activityView
        default:
            sortView
        }
    }

    private var sortView: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                sortActions
                sortFilters
            }
            .padding(18)

            sortTable

            if let item = sortPlan.first(where: { $0.id == selectedSortItemID }) {
                sortItemDetails(item)
            }
        }
    }

    private var sortActions: some View {
        HStack(spacing: 8) {
            Button {
                runSortDryRun()
            } label: {
                Label("Preview Sort", systemImage: "doc.text.magnifyingglass")
            }
            .buttonStyle(.borderedProminent)
            .disabled(isWorking || ruleLoadError != nil)

            Button {
                executeSort()
            } label: {
                Label("Move All \(sortPlan.filter(\.isMovable).count) Files", systemImage: "arrow.down.doc")
            }
            .disabled(isWorking || ruleLoadError != nil || sortWasApplied || !sortPlan.contains(where: \.isMovable))

            Spacer()

            Button {
                openSortFile(sortGuideURL)
            } label: {
                Label("Open Category Guide", systemImage: "book")
            }
            .disabled(!FileManager.default.fileExists(atPath: sortGuideURL.path))

            Menu {
                Button {
                    openSortFile(sortReportURL)
                } label: {
                    Label("Open Preview Report", systemImage: "doc.text.magnifyingglass")
                }
                .disabled(sortReportURL == nil)

                Button {
                    openSortFile(sortMoveLogURL)
                } label: {
                    Label("Open Move Log", systemImage: "list.bullet.rectangle")
                }
                .disabled(sortMoveLogURL == nil)
            } label: {
                Label("Reports", systemImage: "doc.text")
            }
            .fixedSize()
            .disabled(sortReportURL == nil && sortMoveLogURL == nil)

            Button {
                showFolder(codexSortURL())
            } label: {
                Label("Open Sort Folder", systemImage: "folder")
            }
            .disabled(!FileManager.default.fileExists(atPath: codexSortURL().path))
        }
    }

    private var sortFilters: some View {
        let counts = Dictionary(grouping: sortPlan, by: \.category).mapValues(\.count)
        let proposed = sortPlan.filter(\.isMovable).count
        let review = counts[.review, default: 0]

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Picker("Category", selection: $selectedSortCategory) {
                    Text("All Categories (\(sortPlan.count))").tag(nil as SortCategory?)
                    ForEach(SortCategory.allCases) { category in
                        Text("\(category.rawValue) (\(counts[category, default: 0]))")
                            .tag(Optional(category))
                    }
                }
                .fixedSize()
                .disabled(sortReportURL == nil)
                .onChange(of: selectedSortCategory) {
                    selectedSortItemID = nil
                }

                Spacer()

                if sortReportURL != nil {
                    Text(sortWasApplied ? "Last preview · \(review) to review" : "\(proposed) proposed moves · \(review) to review")
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            if sortReportURL != nil {
                Text(selectedSortCategory?.description ?? "Choose a category to see what belongs there.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var sortTable: some View {
        let visiblePlan = selectedSortCategory.map { category in
            sortPlan.filter { $0.category == category }
        } ?? sortPlan

        return Table(visiblePlan, selection: $selectedSortItemID) {
            TableColumn("Name") { item in
                Text(ReportText.visible(item.filename))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(ReportText.visible(item.filename))
            }
            .width(min: 140, ideal: 230)

            TableColumn("Category") { item in
                Text(item.displayCategory)
                    .lineLimit(1)
                    .help(item.category.description)
            }
            .width(min: 110, ideal: 140)

            TableColumn("Planned Destination") { item in
                let path = item.destination?.relativePath(from: downloadsURL) ?? "Stays in place"
                Text(ReportText.visible(path))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(item.isMovable ? .primary : .secondary)
                    .help(ReportText.visible(path))
            }
            .width(min: 145, ideal: 240)

            TableColumn("Reason") { item in
                Text(ReportText.visible(item.note))
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                    .help(ReportText.visible(item.note))
            }
            .width(min: 140, ideal: 245)
        }
        .overlay {
            if visiblePlan.isEmpty && !isWorking {
                if sortReportURL == nil {
                    ContentUnavailableView(
                        "Preview Sort",
                        systemImage: "doc.text.magnifyingglass",
                        description: Text("See where each item would go and why before moving it.")
                    )
                } else {
                    ContentUnavailableView(
                        selectedSortCategory == nil ? "No Items Found" : "No Items in This Category",
                        systemImage: "tray"
                    )
                }
            }
        }
    }

    private func sortItemDetails(_ item: SortPlanItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text(ReportText.visible(item.filename))
                    .font(.headline)
                    .textSelection(.enabled)
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 5) {
                    GridRow(alignment: .top) {
                        Text("From")
                            .foregroundStyle(.secondary)
                        Text(ReportText.visible(item.source.path))
                            .font(.system(.caption, design: .monospaced))
                    }
                    GridRow(alignment: .top) {
                        Text("Planned destination")
                            .foregroundStyle(.secondary)
                        Text(ReportText.visible(item.destination?.path ?? "Stays in place"))
                            .font(.system(.caption, design: .monospaced))
                    }
                    GridRow(alignment: .top) {
                        Text("Reason")
                            .foregroundStyle(.secondary)
                        Text(ReportText.visible(item.note))
                    }
                    GridRow(alignment: .top) {
                        Text("Size")
                            .foregroundStyle(.secondary)
                        Text(item.size.cleanupCrewSizeString)
                    }
                }
                .font(.callout)
                .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .background(.bar)
    }

    private var deleteView: some View {
        VStack(spacing: 14) {
            HStack {
                Button {
                    generateDeletionReport()
                } label: {
                    Label("Scan Deletion Candidates", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                .disabled(isWorking)

                Button {
                    quarantineSafeCandidates()
                } label: {
                    Label("Move Safe Tiers to _Delete Review", systemImage: "archivebox")
                }
                .disabled(isWorking || deletionCandidates.filter { $0.tier != .manualReview }.isEmpty)

                Spacer()
                Text(candidateSummary)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)

            Table(deletionCandidates) {
                TableColumn("Tier") { candidate in
                    Text(candidate.tier.displayName)
                        .foregroundStyle(color(for: candidate.tier))
                }
                TableColumn("Name") { candidate in
                    Text(ReportText.visible(candidate.filename))
                        .lineLimit(1)
                }
                TableColumn("Size") { candidate in
                    Text(candidate.size.cleanupCrewSizeString)
                        .foregroundStyle(.secondary)
                }
                TableColumn("Reason") { candidate in
                    Text(candidate.reason)
                        .lineLimit(1)
                }
                TableColumn("Keep Hint") { candidate in
                    Text(ReportText.visible(candidate.keepHint))
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var appLeftoversView: some View {
        VStack(spacing: 14) {
            HStack {
                Button {
                    scanAppLeftovers()
                } label: {
                    Label("Scan App Leftovers", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                .disabled(isWorking)

                Button {
                    quarantineAppLeftovers()
                } label: {
                    Label("Move Safe Tiers to Quarantine", systemImage: "archivebox")
                }
                .disabled(isWorking || appLeftoverCandidates.filter { $0.tier != .manualReview }.isEmpty)

                Button {
                    showFolder(appLeftoverQuarantineURL())
                } label: {
                    Label("Open Quarantine", systemImage: "folder")
                }

                Button {
                    refreshAppLeftoverQuarantine()
                } label: {
                    Label("Refresh Quarantine", systemImage: "arrow.clockwise")
                }
                .disabled(isWorking)

                Button {
                    restoreQuarantinedAppLeftovers()
                } label: {
                    Label("Restore All", systemImage: "arrow.uturn.backward")
                }
                .disabled(isWorking || quarantinedAppLeftovers.isEmpty)

                Spacer()
                Text("\(appLeftoverSummary), \(quarantinedAppLeftovers.count) quarantined")
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)

            VStack(spacing: 10) {
                HStack {
                    Text("Candidates")
                        .font(.headline)
                    Spacer()
                }
                .padding(.horizontal, 18)

                Table(appLeftoverCandidates) {
                    TableColumn("Tier") { candidate in
                        Text(candidate.tier.displayName)
                            .foregroundStyle(color(for: candidate.tier))
                    }
                    TableColumn("Name") { candidate in
                        Text(ReportText.visible(candidate.filename))
                            .lineLimit(1)
                    }
                    TableColumn("Size") { candidate in
                        Text(candidate.size.cleanupCrewSizeString)
                            .foregroundStyle(.secondary)
                    }
                    TableColumn("Path") { candidate in
                        Text(ReportText.visible(candidate.path.path))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    TableColumn("Reason") { candidate in
                        Text(candidate.reason)
                            .lineLimit(1)
                    }
                }
            }

            Divider()

            VStack(spacing: 10) {
                HStack {
                    Text("Quarantine")
                        .font(.headline)
                    Spacer()
                }
                .padding(.horizontal, 18)

                Table(quarantinedAppLeftovers) {
                    TableColumn("Tier") { item in
                        Text(item.tier.displayName)
                            .foregroundStyle(color(for: item.tier))
                    }
                    TableColumn("Name") { item in
                        Text(ReportText.visible(item.filename))
                            .lineLimit(1)
                    }
                    TableColumn("Size") { item in
                        Text(item.size.cleanupCrewSizeString)
                            .foregroundStyle(.secondary)
                    }
                    TableColumn("Restore To") { item in
                        Text(ReportText.visible(item.originalPath.path))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    TableColumn("Quarantine Path") { item in
                        Text(ReportText.visible(item.quarantinePath.path))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .frame(minHeight: 160)
            }
        }
    }

    private var activityView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Activity")
                    .font(.headline)
                Spacer()
                Button {
                    showFolder(logsURL())
                } label: {
                    Label("Open Logs Folder", systemImage: "folder")
                }
                .disabled(!FileManager.default.fileExists(atPath: logsURL().path))
            }
            .padding(18)

            List(logEntries.reversed()) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.message)
                    Text(entry.date, style: .time)
                        .foregroundStyle(.secondary)
                        .font(.caption)
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var candidateSummary: String {
        let verySafe = deletionCandidates.filter { $0.tier == .veryLikelySafe }
        let probably = deletionCandidates.filter { $0.tier == .probablySafe }
        let manual = deletionCandidates.filter { $0.tier == .manualReview }
        let safeBytes = (verySafe + probably).reduce(Int64(0)) { $0 + $1.size }
        return "\(verySafe.count + probably.count) quarantine-ready, \(manual.count) manual review, \(safeBytes.cleanupCrewSizeString)"
    }

    private var appLeftoverSummary: String {
        let verySafe = appLeftoverCandidates.filter { $0.tier == .veryLikelySafe }
        let probably = appLeftoverCandidates.filter { $0.tier == .probablySafe }
        let manual = appLeftoverCandidates.filter { $0.tier == .manualReview }
        let safeBytes = (verySafe + probably).reduce(Int64(0)) { $0 + $1.size }
        return "\(verySafe.count + probably.count) quarantine-ready, \(manual.count) manual review, \(safeBytes.cleanupCrewSizeString)"
    }


    private func loadRules() {
        do {
            let loaded = try RuleStore.local.load()
            if rules != loaded { resetPreview() }
            rules = loaded
            ruleLoadError = nil
        } catch {
            resetPreview()
            ruleLoadError = error.localizedDescription
            operationSummary = OperationSummary(title: "Rules", errors: 1, message: "Open Rules to check your profile.")
        }
    }

    private func saveRules(_ updated: [SortRule]) throws {
        do {
            try RuleStore.local.save(updated, replacing: rules)
        } catch RuleStore.StoreError.changed {
            loadRules()
            throw RuleStore.StoreError.changed
        }
        rules = try RuleStore.local.load()
        resetPreview()
        operationSummary = OperationSummary(title: "Rules", message: "Rules saved. Preview the sort to see new matches.")
    }

    private func resetPreview() {
        sortPlan = []
        selectedSortCategory = nil
        selectedSortItemID = nil
        sortReportURL = nil
        sortWasApplied = false
    }

    private func chooseDownloadsFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = downloadsURL
        panel.message = "Choose the folder cleanupcrew should organize."
        if panel.runModal() == .OK, let url = panel.url {
            downloadsURL = url
            resetPreview()
            generatedGuide = nil
            sortMoveLogURL = nil
            deletionCandidates = []
            operationSummary = OperationSummary(title: "Folder Changed", message: "Preview the sort for the selected folder.")
            appendLog("Selected \(url.path)")
        }
    }

    private func runSortDryRun() {
        loadRules()
        guard ruleLoadError == nil else { return }
        resetPreview()
        operationSummary = OperationSummary(title: "Sort Preview")

        runTask("Building sort preview") {
            let plan = try await engine.buildSortPlan(downloadsURL: downloadsURL, rules: rules)
            let reportURL = try await engine.writeSortReport(plan: plan, downloadsURL: downloadsURL, logsURL: logsURL())
            let guideURL = try await engine.writeSortGuide(downloadsURL: downloadsURL)
            await MainActor.run {
                generatedGuide = guideURL
                sortPlan = plan
                sortReportURL = reportURL
                operationSummary = OperationSummary(
                    title: "Sort Preview",
                    scanned: plan.count,
                    skipped: plan.filter { !$0.isMovable }.count,
                    message: "Preview ready. No files moved."
                )
                appendLog("Created sort preview with \(plan.count) items.")
            }
        }
    }

    private func executeSort() {
        loadRules()
        let plan = sortPlan
        guard !sortWasApplied, plan.contains(where: \.isMovable) else { return }

        runTask("Executing sort") {
            let summary = try await engine.executeSort(plan: plan, logsURL: logsURL())
            await MainActor.run {
                sortWasApplied = true
                sortMoveLogURL = summary.logURL
                operationSummary = OperationSummary(
                    title: "Sort Complete",
                    scanned: summary.scanned,
                    moved: summary.moved,
                    skipped: summary.skipped,
                    conflicts: summary.conflicts,
                    errors: summary.errors,
                    message: summary.moved < plan.filter(\.isMovable).count
                        ? "Moved \(summary.moved) items. Open the move log for skipped moves."
                        : "Moved \(summary.moved) items into Codex Sort."
                )
                appendLog("Sorted \(summary.moved) items, skipped \(summary.skipped), conflicts \(summary.conflicts), errors \(summary.errors).")
            }
        }
    }

    private struct ReportPreview: Identifiable {
        let url: URL
        let content: String
        var id: URL { url }
    }

    private func openSortFile(_ url: URL?) {
        guard let url else { return }
        let content: String
        do {
            let data = try SafeFiles.read(url, limit: 2 * 1024 * 1024)
            guard let text = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadInapplicableStringEncoding) }
            content = text
        } catch {
            content = "Preview requires a regular UTF-8 file up to 2 MB. Check the file in Finder."
        }
        reportPreview = ReportPreview(url: url, content: content)
    }

    private func showFolder(_ url: URL) {
        guard (try? SafeFiles.validateDirectory(url, under: url)) != nil,
              NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: url.path) else {
            operationSummary.message = "Could not show that folder in Finder."
            return
        }
    }

    private var sortGuideURL: URL {
        if let generatedGuide { return generatedGuide }
        let updated = codexSortURL().appendingPathComponent("Cleanup Crew Guide.txt")
        if FileManager.default.fileExists(atPath: updated.path) { return updated }
        return codexSortURL().appendingPathComponent("Start Here.txt")
    }

    private func generateDeletionReport() {
        runTask("Scanning deletion candidates") {
            let codexSortURL = downloadsURL.appendingPathComponent("Codex Sort", isDirectory: true)
            let candidates = try await engine.generateDeletionCandidates(codexSortURL: codexSortURL, logsURL: logsURL())
            let safeCount = candidates.filter { $0.tier != .manualReview }.count
            let safeSize = candidates.filter { $0.tier != .manualReview }.reduce(Int64(0)) { $0 + $1.size }
            await MainActor.run {
                deletionCandidates = candidates
                operationSummary = OperationSummary(
                    title: "Deletion Report",
                    scanned: candidates.count,
                    message: "\(safeCount) quarantine-ready items totaling \(safeSize.cleanupCrewSizeString)."
                )
                appendLog("Generated deletion report with \(candidates.count) candidates.")
            }
        }
    }

    private func quarantineSafeCandidates() {
        runTask("Moving safe candidates") {
            let codexSortURL = downloadsURL.appendingPathComponent("Codex Sort", isDirectory: true)
            let summary = try await engine.quarantineCandidates(deletionCandidates, codexSortURL: codexSortURL, logsURL: logsURL())
            let remaining = try await engine.generateDeletionCandidates(codexSortURL: codexSortURL, logsURL: logsURL())
            await MainActor.run {
                deletionCandidates = remaining
                operationSummary = OperationSummary(
                    title: "Quarantine Complete",
                    scanned: summary.scanned,
                    moved: summary.moved,
                    skipped: summary.skipped,
                    conflicts: summary.conflicts,
                    errors: summary.errors,
                    message: "Moved safe tiers into _Delete Review. Nothing was deleted."
                )
                appendLog("Quarantined \(summary.moved) items, skipped \(summary.skipped), conflicts \(summary.conflicts), errors \(summary.errors).")
            }
        }
    }

    private func scanAppLeftovers() {
        runTask("Scanning app leftovers") {
            let candidates = try await engine.generateAppLeftoverCandidates(logsURL: logsURL())
            let safeCount = candidates.filter { $0.tier != .manualReview }.count
            let safeSize = candidates.filter { $0.tier != .manualReview }.reduce(Int64(0)) { $0 + $1.size }
            await MainActor.run {
                appLeftoverCandidates = candidates
                operationSummary = OperationSummary(
                    title: "App Leftover Report",
                    scanned: candidates.count,
                    message: "\(safeCount) quarantine-ready leftovers totaling \(safeSize.cleanupCrewSizeString)."
                )
                appendLog("Generated app-leftover report with \(candidates.count) candidates.")
            }
        }
    }

    private func quarantineAppLeftovers() {
        runTask("Moving app leftovers") {
            let summary = try await engine.quarantineAppLeftovers(appLeftoverCandidates, logsURL: logsURL())
            let remaining = try await engine.generateAppLeftoverCandidates(logsURL: logsURL())
            let quarantined = await engine.listQuarantinedAppLeftovers()
            await MainActor.run {
                appLeftoverCandidates = remaining
                quarantinedAppLeftovers = quarantined
                operationSummary = OperationSummary(
                    title: "App Leftover Quarantine Complete",
                    scanned: summary.scanned,
                    moved: summary.moved,
                    skipped: summary.skipped,
                    conflicts: summary.conflicts,
                    errors: summary.errors,
                    message: "Moved safe app leftovers into CleanupCrew quarantine. Nothing was deleted."
                )
                appendLog("Quarantined \(summary.moved) app leftovers, skipped \(summary.skipped), conflicts \(summary.conflicts), errors \(summary.errors).")
            }
        }
    }

    private func refreshAppLeftoverQuarantine() {
        runTask("Refreshing app-leftover quarantine") {
            let items = await engine.listQuarantinedAppLeftovers()
            await MainActor.run {
                quarantinedAppLeftovers = items
                operationSummary = OperationSummary(
                    title: "App Leftover Quarantine",
                    scanned: items.count,
                    message: "\(items.count) quarantined items are available to restore."
                )
                appendLog("Refreshed app-leftover quarantine with \(items.count) items.")
            }
        }
    }

    private func restoreQuarantinedAppLeftovers() {
        runTask("Restoring app leftovers") {
            let summary = try await engine.restoreAppLeftovers(quarantinedAppLeftovers, logsURL: logsURL())
            let remaining = await engine.listQuarantinedAppLeftovers()
            await MainActor.run {
                quarantinedAppLeftovers = remaining
                operationSummary = OperationSummary(
                    title: "App Leftover Restore Complete",
                    scanned: summary.scanned,
                    moved: summary.moved,
                    skipped: summary.skipped,
                    conflicts: summary.conflicts,
                    errors: summary.errors,
                    message: "Restored quarantined leftovers. Conflicts were restored with a suffix."
                )
                appendLog("Restored \(summary.moved) app leftovers, skipped \(summary.skipped), conflicts \(summary.conflicts), errors \(summary.errors).")
            }
        }
    }

    private func runTask(_ label: String, operation: @escaping () async throws -> Void) {
        isWorking = true
        operationSummary.message = label
        appendLog(label)
        Task {
            do {
                try await operation()
            } catch {
                await MainActor.run {
                    operationSummary.errors += 1
                    operationSummary.message = error.localizedDescription
                    appendLog("Error: \(error.localizedDescription)")
                }
            }
            await MainActor.run {
                isWorking = false
            }
        }
    }

    private func appendLog(_ message: String) {
        logEntries.append(LogEntry(date: Date(), message: message))
    }

    private func logsURL() -> URL {
        codexSortURL()
            .appendingPathComponent("_CleanupCrew Logs", isDirectory: true)
    }

    private func codexSortURL() -> URL {
        downloadsURL.appendingPathComponent("Codex Sort", isDirectory: true)
    }

    private func appLeftoverQuarantineURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("CleanupCrew", isDirectory: true)
            .appendingPathComponent("Quarantine", isDirectory: true)
    }

    private func color(for tier: DeletionTier) -> Color {
        switch tier {
        case .veryLikelySafe: .green
        case .probablySafe: .orange
        case .manualReview: .secondary
        }
    }
}

private struct StatView: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.headline)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: 76, alignment: .leading)
    }
}
