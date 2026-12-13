import Foundation
import Testing
@testable import CleanupCrew

struct ReportTests {
    @Test func candidateSummaryDisclosesItsLimitAndKeepsEveryCSVRow() async throws {
        let root = try temporaryFolder()
        let logs = root.child("_CleanupCrew Logs")
        for n in 1...251 {
            try Data("sample \(n)".utf8).write(to: root.child("~$sample-\(n).doc"), options: .withoutOverwriting)
        }
        let candidates = try await CleanupEngine().generateDeletionCandidates(codexSortURL: root, logsURL: logs)
        let urls = try FileManager.default.contentsOfDirectory(at: logs, includingPropertiesForKeys: nil)
        let csv = try String(contentsOf: #require(urls.first { $0.pathExtension == "csv" }), encoding: .utf8)
        let md = try String(contentsOf: #require(urls.first { $0.pathExtension == "md" }), encoding: .utf8)
        #expect(candidates.count == 251)
        #expect(csv.split(separator: "\n").count == 252)
        #expect(md.components(separatedBy: "~$sample-").count == 251)
        let disclosed = md.contains("Showing 250 of 251") && md.contains("CSV")
        #expect(disclosed)
    }

    @Test func redactedCopiesContainOnlyFixedLabelsAndCounts() throws {
        let root = try temporaryFolder()
        let sensitive = "Customer name contact@example.invalid 192.0.2.45 2001:db8::1"
        let file = root.child(sensitive + ".csv")
        try Data("personal".utf8).write(to: file, options: .withoutOverwriting)
        let item = SortPlanItem(source: file, destination: root.child("Private", sensitive),
                                category: .projects, note: sensitive, size: 42, modified: Date(), identity: nil)
        let preview = ReportSummary.sort(SortPreview([item]))
        let operation = ReportSummary.activity(OperationSummary(title: sensitive, scanned: 1,
                                                                skipped: 1, message: sensitive, logURL: file))
        #expect(preview.csv == "Report,Group,Count\nSort preview,Scanned,1\nSort preview,Proposed moves,1\nSort preview,Projects,1\n")
        #expect(operation.csv == "Report,Group,Count\nLast operation,Scanned,1\nLast operation,Moved,0\nLast operation,Skipped,1\nLast operation,Conflicts,0\nLast operation,Errors,0\n")
        let first = try preview.write(to: root)
        let second = try preview.write(to: root)
        #expect(first != second)
        #expect(try String(contentsOf: first, encoding: .utf8) == preview.csv)
        #expect(try Data(contentsOf: file) == Data("personal".utf8))
        let attributes = try FileManager.default.attributesOfItem(atPath: first.path)
        #expect(attributes[.posixPermissions] as? Int == 0o600)
        let link = root.child("alias")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root)
        #expect(throws: (any Error).self) { try operation.write(to: link) }
    }

    @Test func pageBoundsAndCategoryChangesNeverDropRows() {
        for count in [0, 1, 99, 100, 101, 250, 251, 10_001] {
            var shown = [Int]()
            let start = ResultPage(count: count, requested: -1)
            #expect(start.index == 0)
            for number in 0...start.last {
                let page = ResultPage(count: count, requested: number)
                #expect(page.range.count <= 100)
                shown.append(contentsOf: page.range)
            }
            #expect(shown == Array(0..<count))
            #expect(ResultPage(count: count, requested: .max).range.upperBound == count)
        }
        let url = URL(fileURLWithPath: "/example")
        let items = (0..<10_001).map { i in
            SortPlanItem(source: url, destination: i.isMultiple(of: 2) ? url : nil,
                         category: i.isMultiple(of: 2) ? .documents : .review,
                         note: "", size: 0, modified: Date(), identity: nil)
        }
        let preview = SortPreview(items)
        #expect(preview.rows(in: nil).count == 10_001)
        #expect(preview.rows(in: .documents).count == 5_001)
        #expect(preview.rows(in: .school).isEmpty)
        #expect(preview.proposed == 5_001)
        #expect(ReportSummary.sort(preview).csv.contains("Documents,5001\n"))
        let tiers = Array(repeating: DeletionTier.manualReview, count: 251)
        for kind in [ReportSummary.Review.deletion, .leftovers, .quarantine] {
            #expect(ReportSummary.review(kind, tiers: tiers).csv.contains("Manual Review,251\n"))
        }
    }

    @Test func largePreviewKeepsTheFinalEntryAndExportsWithoutFileDetails() async throws {
        let root = try temporaryFolder()
        let logs = root.child("Codex Sort", "_CleanupCrew Logs")
        let rows = (0..<2_501).map { i in
            SortPlanItem(source: root.child("Example-\(i).pdf"), destination: nil, category: .review,
                         note: "Private explanation \(i)", size: 1, modified: Date(), identity: nil)
        }
        let preview = SortPreview(rows)
        let file = try await CleanupEngine().writeSortReport(preview: preview, downloadsURL: root, logsURL: logs)
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(text.utf8.count > 128 * 1024)
        #expect(text.hasSuffix("  Private explanation 2500\n"))
        #expect(text.components(separatedBy: "Example-").count == 2502)
        let redacted = ReportSummary.sort(preview).csv
        #expect(redacted.contains("Needs Review,2501\n"))
        #expect(!redacted.contains("Private"))
        #expect(!redacted.contains("Example"))
    }
}
