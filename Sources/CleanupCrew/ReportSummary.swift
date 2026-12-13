import Foundation

/// A shareable export is built from closed sets of labels and integer counts.
/// Paths, match evidence, rule names and other free text never enter the file.
struct ReportSummary: Identifiable, Sendable {
    let id = UUID()
    enum Review: String {
        case deletion = "Delete Review"
        case leftovers = "App Leftovers"
        case quarantine = "Quarantine"
    }

    let csv: String

    private init(_ section: String, _ rows: [(String, Int)]) {
        csv = "Report,Group,Count\n" + rows.map { "\(section),\($0.0),\($0.1)\n" }.joined()
    }

    static func sort(_ preview: SortPreview) -> Self {
        var rows = [("Scanned", preview.items.count), ("Proposed moves", preview.proposed)]
        for category in SortCategory.allCases {
            if let count = preview.byCategory[category]?.count {
                rows.append((category.rawValue, count))
            }
        }
        return Self("Sort preview", rows)
    }

    static func review(_ section: Review, tiers: some Sequence<DeletionTier>) -> Self {
        let counts = tiers.reduce(into: [DeletionTier: Int]()) { $0[$1, default: 0] += 1 }
        return Self(section.rawValue, DeletionTier.allCases.map { ($0.displayName, counts[$0, default: 0]) })
    }

    static func activity(_ summary: OperationSummary) -> Self {
        Self("Last operation", [
            ("Scanned", summary.scanned), ("Moved", summary.moved), ("Skipped", summary.skipped),
            ("Conflicts", summary.conflicts), ("Errors", summary.errors)
        ])
    }

    func write(to folder: URL) throws -> URL {
        let file = folder.child("Cleanup Crew - Redacted Summary - \(UUID().uuidString).csv")
        try SafeFiles.writeNew(Data(csv.utf8), to: file)
        return file
    }
}

/// Compute totals and the category index once per scan, away from the view.
struct SortPreview {
    let items: [SortPlanItem]
    let byCategory: [SortCategory: [SortPlanItem]]
    let proposed: Int

    init(_ items: [SortPlanItem] = []) {
        self.items = items
        byCategory = Dictionary(grouping: items, by: \.category)
        proposed = items.reduce(0) { $0 + ($1.isMovable ? 1 : 0) }
    }

    func rows(in category: SortCategory?) -> [SortPlanItem] {
        guard let category else { return items }
        return byCategory[category] ?? []
    }
}

struct ResultPage {
    static let size = 100
    let index: Int
    let last: Int
    let range: Range<Int>

    init(count: Int, requested: Int) {
        last = count == 0 ? 0 : (count - 1) / Self.size
        index = min(max(0, requested), last)
        let start = index * Self.size
        range = start..<(start + min(Self.size, count - start))
    }
}
