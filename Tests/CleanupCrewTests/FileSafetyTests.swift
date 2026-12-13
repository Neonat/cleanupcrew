import Foundation
import Testing
@testable import CleanupCrew

/// Every test uses a new directory. Keep all sample data and reports for inspection.
func temporaryFolder() throws -> URL {
    let base = ProcessInfo.processInfo.environment["CLEANUPCREW_TEST_DIRECTORY"]
        .map { URL(fileURLWithPath: $0, isDirectory: true) } ?? FileManager.default.temporaryDirectory
    let folder = base.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                            attributes: [.posixPermissions: 0o700])
    return folder
}

struct FileSafetyTests {
    private let manager = FileManager.default

    @Test func occupiedDestinationPreservesBothFiles() async throws {
        let root = try temporaryFolder()
        let file = root.child("Map.pdf")
        let engine = CleanupEngine()
        try Data("new".utf8).write(to: file, options: .withoutOverwriting)
        let plan = try await engine.buildSortPlan(downloadsURL: root)
        let destination = try #require(plan.first?.destination)
        try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("existing".utf8).write(to: destination, options: .withoutOverwriting)
        let result = try await engine.executeSort(plan: plan, logsURL: root.child("Codex Sort", "_CleanupCrew Logs"))
        #expect(result.conflicts == 1 && result.moved == 0)
        #expect(throws: (any Error).self) {
            try SafeFiles.move(file, to: destination, expected: FileIdentity(file))
        }
        #expect(try Data(contentsOf: file) == Data("new".utf8))
        #expect(try Data(contentsOf: destination) == Data("existing".utf8))
    }

    @Test func linkedOutputAfterPreviewLeavesSourceInPlace() async throws {
        let root = try temporaryFolder()
        let outside = try temporaryFolder()
        let file = root.child("Map.pdf")
        let engine = CleanupEngine()
        try Data("sample".utf8).write(to: file, options: .withoutOverwriting)
        let plan = try await engine.buildSortPlan(downloadsURL: root)
        let sorted = root.child("Codex Sort")
        try manager.createSymbolicLink(at: sorted, withDestinationURL: outside)
        await #expect(throws: (any Error).self) {
            try await engine.executeSort(plan: plan, logsURL: sorted.child("_CleanupCrew Logs"))
        }
        #expect(try manager.contentsOfDirectory(atPath: outside.path).isEmpty)
        #expect(try Data(contentsOf: file) == Data("sample".utf8))
    }

    @Test func linkedProfilesAndReportsStayUnchanged() throws {
        let root = try temporaryFolder()
        let profile = root.child("original.json")
        try RuleStore(fileURL: profile).save([])
        let before = try Data(contentsOf: profile)
        let link = root.child("linked.json")
        try manager.createSymbolicLink(at: link, withDestinationURL: profile)
        #expect(throws: RuleStore.StoreError.unreadable) { try RuleStore(fileURL: link).load() }
        #expect(throws: (any Error).self) { try RuleStore(fileURL: link).save([]) }
        #expect(throws: (any Error).self) { try SafeFiles.writeNew(Data(), to: link) }
        #expect(throws: (any Error).self) { try SafeFiles.read(profile, limit: before.count - 1) }
        #expect(try Data(contentsOf: profile) == before)
        #expect(FileIdentity(link) == nil)
    }

    @Test func reportFilesAndFoldersStartPrivate() async throws {
        let root = try temporaryFolder()
        let engine = CleanupEngine()
        let logs = root.child("Codex Sort", "_CleanupCrew Logs")
        let preview = try await engine.writeSortReport(preview: SortPreview(), downloadsURL: root, logsURL: logs)
        let guide = try await engine.writeSortGuide(downloadsURL: root)
        let result = try await engine.executeSort(plan: [], logsURL: logs)
        let log = try #require(result.logURL)
        for file in [guide, preview, log] {
            let permissions = try manager.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
            #expect(permissions == 0o600)
        }
        let permissions = try manager.attributesOfItem(atPath: logs.path)[.posixPermissions] as? Int
        #expect(permissions == 0o700)
        #expect(throws: (any Error).self) { try SafeFiles.writeNew(Data(), to: log) }
        #expect(try String(contentsOf: log, encoding: .utf8).contains("destination"))
    }

    @Test func reportsKeepTextInOneCellAndOneLine() {
        for field in ["=draft", " +draft", "-draft", "@draft", "＝draft", "＠draft", "＋draft", "－draft"] {
            #expect(ReportText.csvCell(field) == "\"\t\(field)\"")
        }
        #expect(ReportText.csvCell("notes, \"draft\"") == "\"notes, \"\"draft\"\"\"")
        #expect(ReportText.visible("line\n\u{202e}2026.pdf") == "line\\u{A}\\u{202E}2026.pdf")
        #expect(ReportText.visible("中文 وتقرير 🎓.pdf") == "中文 وتقرير 🎓.pdf")
        #expect(ReportText.markdownCode("notes`here") == "`` notes`here ``")
    }

    @Test func quarantineAndRestoreAreConfinedToEligibleFolders() async throws {
        let home = try temporaryFolder()
        let engine = CleanupEngine(homeURL: home)
        let logs = home.child("Downloads", "Codex Sort", "_CleanupCrew Logs")
        let cache = home.child("Library", "Caches", "org.example.sample")
        try manager.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("first".utf8).write(to: cache, options: .withoutOverwriting)
        let candidate = AppLeftoverCandidate(path: cache, size: 5, tier: .veryLikelySafe,
                                             reason: "sample", evidence: "sample", identity: FileIdentity(cache))
        let moved = try await engine.quarantineAppLeftovers([candidate], logsURL: logs)
        try #require(moved.moved == 1)
        let items = await engine.listQuarantinedAppLeftovers()
        let item = try #require(items.first)
        #expect(item.originalPath.localPath == cache.localPath)
        let wrong = QuarantinedAppLeftover(quarantinePath: item.quarantinePath,
                                           originalPath: home.child("Library", "Preferences", "org.example.sample"),
                                           size: item.size, tier: item.tier, identity: item.identity)
        let refused = try await engine.restoreAppLeftovers([wrong], logsURL: logs)
        #expect(refused.moved == 0 && refused.errors == 1)
        #expect(!manager.fileExists(atPath: wrong.originalPath.path))
        #expect(try Data(contentsOf: item.quarantinePath) == Data("first".utf8))

        try Data("recent".utf8).write(to: cache, options: .withoutOverwriting)
        let restored = try await engine.restoreAppLeftovers(items, logsURL: logs)
        #expect(restored.moved == 1 && restored.conflicts == 1)
        let copy = cache.deletingLastPathComponent().child("org.example (conflict 1).sample")
        #expect(try Data(contentsOf: cache) == Data("recent".utf8))
        #expect(try Data(contentsOf: copy) == Data("first".utf8))
    }

    @Test func manualReviewAreasStayOutsideAutomaticRestore() async throws {
        let home = try temporaryFolder()
        let engine = CleanupEngine(homeURL: home)
        let folder = await engine.appLeftoverQuarantineURL()
            .appendingPathComponent(DeletionTier.veryLikelySafe.displayName)
            .appendingPathComponent(home.localPath).child("Library", "Preferences")
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let sample = folder.child("notes.txt")
        try Data("review".utf8).write(to: sample, options: .withoutOverwriting)
        #expect(await engine.listQuarantinedAppLeftovers().isEmpty)
        #expect(try Data(contentsOf: sample) == Data("review".utf8))
    }
}
