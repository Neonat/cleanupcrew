import Foundation
import Testing
@testable import CleanupCrew

struct RuleTests {
    private func rule(_ folder: String, group: RuleGroup = .project) -> SortRule {
        var rule = SortRule()
        rule.group = group
        rule.folder = folder
        rule.phrases = [folder]
        return rule
    }

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return folder
    }

    @Test func phrasesMatchWholeWordsAcrossSeparators() throws {
        let matcher = try RuleMatcher(rules: [rule("Blue Ridge")])
        for name in ["BlueRidge sketch.pdf", "BLUE_ridge.pdf", "team-blue-ridge.png"] {
            let file = URL.temporaryDirectory.appendingPathComponent(name)
            guard case let .folder(group, folder, reason)? = matcher.match(file, host: nil, downloadedAt: nil) else {
                Issue.record("Expected a project match for \(name)")
                continue
            }
            #expect(group == .project)
            #expect(folder == "Blue Ridge")
            #expect(!reason.isEmpty)
        }
        let nearMiss = URL.temporaryDirectory.appendingPathComponent("Blue Ridgeway.pdf")
        #expect(matcher.match(nearMiss, host: nil, downloadedAt: nil) == nil)
    }

    @Test func everyConfiguredFieldMustMatch() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var workshop = rule("Workshop")
        workshop.phrases = ["brief", "outline"]
        workshop.extensions = ["pdf", "txt"]
        workshop.domains = ["example.org", "example.net"]
        workshop.start = start
        workshop.end = start.addingTimeInterval(60)
        let matcher = try RuleMatcher(rules: [workshop])

        func matches(_ name: String, _ host: String?, _ offset: TimeInterval?) -> Bool {
            let url = URL.temporaryDirectory.appendingPathComponent(name)
            let date = offset.map { start.addingTimeInterval($0) }
            return matcher.match(url, host: host, downloadedAt: date) != nil
        }

        #expect(matches("brief.pdf", "example.org", 0))
        #expect(matches("Outline.TXT", "files.example.net", 119))
        #expect(!matches("brief.pdf", "otherexample.org", 1))
        #expect(!matches("brief.pdf", "example.org.other.net", 1))
        #expect(!matches("brief.pdf", nil, 1))
        #expect(!matches("brief.pdf", "example.org", nil))
        #expect(!matches("brief.pdf", "example.org", -1))
        #expect(!matches("brief.pdf", "example.org", 120))
        #expect(!matches("brief.png", "example.org", 1))
        #expect(!matches("memo.pdf", "example.org", 1))
    }

    @Test func examplesOfferOnlyDistinctWebHosts() {
        let hosts = DownloadMetadata.webHosts(from: [
            "https://Downloads.Example.org/assets/draft.pdf?token=sample",
            "https://downloads.example.org/other", "file:///tmp/notes",
            "https://example.com/lesson#chapter", "invalid"
        ])
        #expect(hosts == ["downloads.example.org", "example.com"])
    }

    @Test func repeatedReviewsPreserveEveryReport() async throws {
        let sorted = try temporaryFolder()
        let logs = sorted.child("_CleanupCrew Logs")
        let engine = CleanupEngine()
        let manager = FileManager.default
        for _ in 0..<3 {
            _ = try await engine.generateDeletionCandidates(codexSortURL: sorted, logsURL: logs)
        }
        let reports = try manager.contentsOfDirectory(at: logs, includingPropertiesForKeys: nil)
        let pairs = Dictionary(grouping: reports) { $0.deletingPathExtension() }
        #expect(pairs.count == 3)
        #expect(pairs.values.allSatisfy { $0.map(\.pathExtension).sorted() == ["csv", "md"] })
    }

    @Test func competingDestinationsRequireReview() throws {
        let project = rule("Orchard")
        var subject = rule("Botany", group: .subject)
        let file = URL.temporaryDirectory.appendingPathComponent("Botany Orchard.pdf")
        let competing = try RuleMatcher(rules: [project, subject])
        guard case .review? = competing.match(file, host: nil, downloadedAt: nil) else {
            Issue.record("Competing project and subject matches should stay in place")
            return
        }
        subject.enabled = false
        let enabled = try RuleMatcher(rules: [subject, project])
        guard case .folder(.project, "Orchard", _)? = enabled.match(file, host: nil, downloadedAt: nil) else {
            Issue.record("A disabled rule should have no effect")
            return
        }
    }

    @Test(arguments: ["", "..", "../Outside", "Nested/Folder", ".hidden", "A:B", "two\nlines", "_Delete Review"])
    func destinationsMustBeSingleVisibleFolders(_ name: String) {
        var invalid = rule("Sample")
        invalid.folder = name
        #expect(throws: (any Error).self) { try invalid.validated() }
    }

    @Test func profilesAreIndependentAndInvalidEditsPreserveSavedRules() throws {
        let root = try temporaryFolder()
        let profile = root.appendingPathComponent("first.json")
        let first = RuleStore(fileURL: profile)
        let second = RuleStore(fileURL: root.appendingPathComponent("second.json"))
        let rules = [rule("Workshop"), rule("Botany", group: .subject)]
        try first.save(rules)
        #expect(try second.load().isEmpty)
        let attributes = try FileManager.default.attributesOfItem(atPath: profile.path)
        #expect(attributes[.posixPermissions] as? Int == 0o600)
        #expect(throws: RuleStore.StoreError.changed) { try first.save([], replacing: []) }
        var invalid = rules[0]
        invalid.phrases = []
        #expect(throws: (any Error).self) { try first.save([invalid]) }
        #expect(try RuleStore(fileURL: profile).load() == rules)

        let malformed = root.appendingPathComponent("malformed.json")
        try Data("invalid JSON".utf8).write(to: malformed, options: .withoutOverwriting)
        #expect(throws: RuleStore.StoreError.unreadable) { try RuleStore(fileURL: malformed).load() }
    }

    @Test func customFoldersApplyOnlyWithRulesAndStayOutOfDeleteReview() async throws {
        let downloads = try temporaryFolder()
        let rules = [rule("Orchard"), rule("Botany", group: .subject), rule("Fabric", group: .custom)]
        for rule in rules {
            let file = downloads.appendingPathComponent("\(rule.folder).pdf")
            try Data("sample".utf8).write(to: file, options: .withoutOverwriting)
        }
        let engine = CleanupEngine()
        let defaults = try await engine.buildSortPlan(downloadsURL: downloads, rules: [])
        #expect(defaults.count == 3)
        #expect(defaults.allSatisfy { $0.category == .documents })

        let plan = try await engine.buildSortPlan(downloadsURL: downloads, rules: rules)
        let sorted = downloads.appendingPathComponent("Codex Sort", isDirectory: true)
        let logs = sorted.appendingPathComponent("_CleanupCrew Logs", isDirectory: true)
        let expected = ["Projects/Orchard/Orchard.pdf", "School/Botany/Botany.pdf", "My Folders/Fabric/Fabric.pdf"]
        let paths = plan.compactMap { $0.destination?.relativePath(from: sorted) }
        try #require(paths.sorted() == expected.sorted())
        let summary = try await engine.executeSort(plan: plan, logsURL: logs)
        #expect(summary.moved == 3)
        #expect(summary.errors == 0)

        for path in expected {
            let file = sorted.appendingPathComponent(path)
            #expect(try Data(contentsOf: file) == Data("sample".utf8))
            let marker = file.deletingLastPathComponent().appendingPathComponent("~$temporary.doc")
            try Data("test".utf8).write(to: marker, options: .withoutOverwriting)
        }
        let control = sorted.appendingPathComponent("~$outside.doc")
        try Data("control".utf8).write(to: control, options: .withoutOverwriting)
        let candidates = try await engine.generateDeletionCandidates(codexSortURL: sorted, logsURL: logs)
        #expect(candidates.map(\.filename) == [control.lastPathComponent])
    }

    @Test func preserveEditedGuideAndSkipReplacements() async throws {
        let downloads = try temporaryFolder()
        let engine = CleanupEngine()
        let sorted = downloads.child("Codex Sort")
        let original = sorted.child("Start Here.txt")
        try FileManager.default.createDirectory(at: sorted, withIntermediateDirectories: false)
        try Data("My notes".utf8).write(to: original, options: .withoutOverwriting)
        let guide = try await engine.writeSortGuide(downloadsURL: downloads)
        #expect(guide != original)
        #expect(try Data(contentsOf: original) == Data("My notes".utf8))
        #expect(try await engine.writeSortGuide(downloadsURL: downloads) == guide)

        let source = downloads.child("Workshop.pdf")
        let date = Date(timeIntervalSince1970: 1_750_000_000)
        try Data("first".utf8).write(to: source, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: source.path)
        let plan = try await engine.buildSortPlan(downloadsURL: downloads, rules: [rule("Workshop")])
        try #require(plan.filter(\.isMovable).count == 1)
        try FileManager.default.moveItem(at: source, to: downloads.child("Original.pdf"))
        try Data("other".utf8).write(to: source, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: source.path)
        let result = try await engine.executeSort(plan: plan, logsURL: sorted.child("_CleanupCrew Logs"))
        #expect(result.moved == 0)
        #expect(result.errors == 0)
        #expect(try Data(contentsOf: source) == Data("other".utf8))
    }

    @Test func quarantineRechecksTheKeptCopy() async throws {
        let root = try temporaryFolder()
        let sorted = root.child("Codex Sort")
        let docs = sorted.child("Documents")
        let logs = sorted.child("_CleanupCrew Logs")
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        for name in ["a.txt", "copy.txt"] {
            try Data("same".utf8).write(to: docs.child(name), options: .withoutOverwriting)
        }
        let engine = CleanupEngine()
        let items = try await engine.generateDeletionCandidates(codexSortURL: sorted, logsURL: logs)
        try #require(items.count == 1 && items.first?.tier == .probablySafe)
        try FileManager.default.moveItem(at: docs.child("a.txt"), to: root.child("held.txt"))
        let result = try await engine.quarantineCandidates(items, codexSortURL: sorted, logsURL: logs)
        #expect(result.moved == 0)
        #expect(result.skipped == 1)
        #expect(try Data(contentsOf: docs.child("copy.txt")) == Data("same".utf8))
    }

    @Test func generalSafetyChecksTakePrecedenceOverCustomRules() async throws {
        let downloads = try temporaryFolder()
        for name in ["Conference Invoice.pdf", "Conference.zip", ".conference.txt", "Conference.part"] {
            try Data("example".utf8).write(to: downloads.child(name), options: .withoutOverwriting)
        }
        try FileManager.default.createDirectory(at: downloads.child("Conference"), withIntermediateDirectories: false)
        let plan = try await CleanupEngine().buildSortPlan(downloadsURL: downloads, rules: [rule("Conference")])
        #expect(plan.filter(\.isMovable).map(\.filename) == ["Conference.zip"])
        #expect(plan.first { $0.filename == "Conference Invoice.pdf" }?.category == .review)
        #expect(plan.first { $0.filename == "Conference" }?.category == .review)
    }

    @Test func projectDestinationSymlinkCannotLeaveSelectedFolder() async throws {
        let downloads = try temporaryFolder()
        let outside = try temporaryFolder()
        let sorted = downloads.child("Codex Sort")
        try FileManager.default.createDirectory(at: sorted, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: sorted.child("Projects"), withDestinationURL: outside)
        let source = downloads.child("Workshop.pdf")
        try Data("sample".utf8).write(to: source, options: .withoutOverwriting)

        let plan = try await CleanupEngine().buildSortPlan(downloadsURL: downloads, rules: [rule("Workshop")])
        let item = try #require(plan.first { $0.filename == "Workshop.pdf" })
        #expect(item.category == .review)
        #expect(item.destination == nil)
        #expect(FileManager.default.fileExists(atPath: source.path))
        #expect(!FileManager.default.fileExists(atPath: outside.child("Workshop").path))
    }
}
