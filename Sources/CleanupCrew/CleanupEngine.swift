import CryptoKit
import Foundation

enum CleanupError: Error, LocalizedError {
    case downloadsMissing(URL)
    case codexSortMissing(URL)
    case unsafeSortPath(URL)

    var errorDescription: String? {
        switch self {
        case .downloadsMissing(let url):
            "Downloads folder does not exist: \(url.path)"
        case .codexSortMissing(let url):
            "Codex Sort folder does not exist yet: \(url.path)"
        case .unsafeSortPath(let url):
            "Cleanup Crew could not verify this path: \(ReportText.visible(url.path))"
        }
    }
}

actor CleanupEngine {
    private let fileManager = FileManager.default
    private let homeURL: URL

    init(homeURL: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.homeURL = URL(fileURLWithPath: homeURL.localPath, isDirectory: true)
    }

    private let protectedTopLevel = Set([
        "Personal_Admin_Sensitive", SortCategory.personalAdmin.rawValue, SortCategory.school.rawValue,
        SortCategory.projects.rawValue, SortCategory.custom.rawValue, "_Delete Review", "_CleanupCrew Logs",
        "Start Here.txt", "Cleanup Crew Guide.txt"
    ].map { $0.lowercased() })
    private let noInternalDuplicateTopLevel = Set(["System and Hidden"])
    private let maxHashSize: Int64 = 100 * 1024 * 1024

    private let installerExts = Set(["dmg", "pkg"])
    private let archiveExts = Set(["zip", "tar", "gz", "rar", "7z"])
    private let videoExts = Set(["mov", "mp4", "m4v", "avi", "webm", "mkv", "mts"])
    private let audioExts = Set(["mp3", "m4a", "wav", "aac", "aiff", "flac", "ogg"])
    private let imageExts = Set(["png", "jpg", "jpeg", "heic", "heif", "webp", "avif", "gif", "svg", "tif", "tiff", "bmp", "dng", "arw", "cr2", "cr3", "nef"])
    private let documentExts = Set(["pdf", "docx", "doc", "pptx", "ppt", "xlsx", "xls", "csv", "tsv", "key", "pages", "numbers", "epub", "rtf", "odt", "ods", "odp"])
    private let projectExts = Set(["psd", "aep", "prproj", "aseprite", "excalidraw", "ai", "fig", "sketch"])
    private let codeExts = Set(["py", "ipynb", "html", "md", "json", "txt"])

    func buildSortPlan(downloadsURL: URL, rules: [SortRule] = []) throws -> [SortPlanItem] {
        let matcher = try RuleMatcher(rules: rules)
        guard fileManager.fileExists(atPath: downloadsURL.path) else {
            throw CleanupError.downloadsMissing(downloadsURL)
        }

        try SafeFiles.validateDirectory(downloadsURL, under: downloadsURL)
        let sortURL = downloadsURL.appendingPathComponent("Codex Sort", isDirectory: true)
        try SafeFiles.validateDirectory(sortURL, under: sortURL)
        let urls = try fileManager.contentsOfDirectory(
            at: downloadsURL,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey],
            options: [.skipsSubdirectoryDescendants]
        ).sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }

        var reservedDestinations = Set<String>()
        return urls.map { url in
            let item = classifyTopLevelItem(url, codexSortURL: sortURL, matcher: matcher)
            guard let destination = item.destination else { return item }

            do {
                try SafeFiles.validateDirectory(destination.deletingLastPathComponent(), under: sortURL)
            } catch {
                return SortPlanItem(source: item.source, destination: nil, category: .review,
                                    note: error.localizedDescription, size: item.size, modified: item.modified, identity: item.identity)
            }
            let available = availableSortDestination(destination, reserved: reservedDestinations)
            if let available {
                reservedDestinations.insert(sortPathKey(available))
            }
            guard available != destination else { return item }
            let note = available == nil
                ? "No available filename in the destination folder."
                : "\(item.note) Added a suffix because that filename was already in use."
            return SortPlanItem(source: item.source, destination: available, category: available == nil ? .review : item.category,
                                note: note, size: item.size, modified: item.modified, identity: item.identity)
        }
    }

    func executeSort(plan: [SortPlanItem], logsURL: URL) throws -> OperationSummary {
        let sortURL = logsURL.deletingLastPathComponent()
        try SafeFiles.validateDirectory(logsURL, under: sortURL)
        try SafeFiles.createDirectory(logsURL)
        let logURL = logsURL.appendingPathComponent(sortReportName("sort-log", extension: "csv"))
        let log = try SafeFiles.createFile(logURL)
        defer { try? log.close() }
        let headers = ["status", "source", "destination", "category", "reason", "result"]
        try log.write(contentsOf: Data(headers.map(ReportText.csvCell).joined(separator: ",").utf8))
        var summary = OperationSummary(title: "Sort", scanned: plan.count, logURL: logURL)

        for item in plan {
            let result: (status: String, detail: String)
            if let destination = item.destination {
                do {
                    let freshSource = URL(fileURLWithPath: item.source.path)
                    let current = resourceValues(freshSource)
                    guard item.source.deletingLastPathComponent().localPath == sortURL.deletingLastPathComponent().localPath,
                          sortURL.lastPathComponent == "Codex Sort" else { throw CleanupError.unsafeSortPath(item.source) }
                    try SafeFiles.validateDirectory(destination.deletingLastPathComponent(), under: sortURL)
                    if item.identity == nil || FileIdentity(freshSource) != item.identity
                        || current.isSymbolicLink || current.isAlias || current.isHidden
                        || current.size != item.size || current.modified != item.modified {
                        summary.skipped += 1
                        result = ("skipped", "Source changed or went missing after the preview. Scan again.")
                    } else if sortPathExists(destination) {
                        summary.skipped += 1
                        summary.conflicts += 1
                        result = ("skipped", "The previewed destination is now occupied. Scan again.")
                    } else {
                        try SafeFiles.createDirectory(destination.deletingLastPathComponent())
                        try SafeFiles.move(item.source, to: destination, expected: item.identity)
                        summary.moved += 1
                        result = ("moved", "Moved to the previewed path.")
                    }
                } catch {
                    summary.errors += 1
                    result = ("error", error.localizedDescription)
                }
            } else {
                summary.skipped += 1
                result = ("skipped", "Left in place.")
            }
            let row = [result.status, item.source.path, item.destination?.path ?? "", item.category.rawValue, item.note, result.detail]
            try log.write(contentsOf: Data(("\n" + row.map(ReportText.csvCell).joined(separator: ",")).utf8))
        }
        return summary
    }

    func preparePreview(downloadsURL: URL, rules: [SortRule]) throws -> SortPreview {
        SortPreview(try buildSortPlan(downloadsURL: downloadsURL, rules: rules))
    }

    func writeSortReport(preview: SortPreview, downloadsURL: URL, logsURL: URL) throws -> URL {
        try SafeFiles.validateDirectory(logsURL, under: logsURL.deletingLastPathComponent())
        try SafeFiles.createDirectory(logsURL)
        let reportURL = logsURL.appendingPathComponent(sortReportName("sort-preview", extension: "txt"))
        var writer = try ReportWriter(reportURL)
        let proposed = preview.proposed
        let total = preview.items.count
        let header = [
            "Cleanup Crew Sort Preview", "",
            ReportText.visible(downloadsURL.path),
            "\(total) scanned  |  \(proposed) proposed moves  |  \(total - proposed) stay in place",
            "",
            "Paths below are relative to the selected folder. No files moved during this preview."
        ]
        try writer.append(header.joined(separator: "\n") + "\n")
        for category in SortCategory.allCases {
            guard let items = preview.byCategory[category] else { continue }
            try writer.append("\n\(category.rawValue) (\(items.count))\n\(category.description)\n\n")
            for item in items {
                let source = item.source.relativePath(from: downloadsURL)
                let destination = item.destination.map { String(reflecting: ReportText.visible($0.relativePath(from: downloadsURL))) } ?? "Stays in place"
                try writer.append("\(String(reflecting: ReportText.visible(source))) → \(destination)" + "\n")
                try writer.append("  \(ReportText.visible(item.note))" + "\n")
            }
        }
        try writer.finish()
        return reportURL
    }

    func writeSortGuide(downloadsURL: URL) throws -> URL {
        let sortURL = downloadsURL.appendingPathComponent("Codex Sort", isDirectory: true)
        try SafeFiles.validateDirectory(sortURL, under: sortURL)
        try SafeFiles.createDirectory(sortURL)
        let folderSections = SortCategory.allCases.filter(\.sortsIntoFolder).flatMap { category in
            [category.rawValue, category.description, ""]
        }
        let lines = ["Find your files in Codex Sort", "",
                     "Use the category that best describes the file. A more specific filename rule can take precedence over its format.",
                     "Date folders use the file's last-modified month in YYYY-MM format.", "",
                     "Rules are stored on this Mac. Open Rules in Cleanup Crew to change your folders and conditions.",
                     "If two rules choose different folders, the file stays in place for review.", "",
                     "Folders used by Cleanup Crew", ""] + folderSections + [
            "Folders created by earlier sorts", "",
            "Personal_Admin_Sensitive — older location for finance, records, résumés, certificates and similar admin files.",
            "Images and Screenshots — older location for images grouped by month. Also check Screenshots and Recordings.",
            "Documents_Unsorted_Review — older location for documents and code without a topic match.",
            "Folders_Unsorted_Review — folders from earlier sorts that had no clear project match.",
            "Unsorted_Review — other items from earlier sorts with no clear match.",
            "System and Hidden — older location for items whose names begin with a dot. Press Command–Shift–Period in Finder to see them.",
            "Creative/Audio and Creative/Unmatched Videos — older locations for audio and video.",
            "Creative/Unmatched Project Files — older location for design source files without a project match.",
            "Installers/Installers and Installers/Apps — installer packages and app bundles from earlier sorts.",
            "Archives/Unmatched — older location for compressed files without a project match.", "",
            "Find out why a file moved", "",
            "Open the latest sort-preview in _CleanupCrew Logs for the category, source, destination and reason.",
            "The sort-log CSV records what happened when you applied a preview.",
            "Items shown as Needs Review or Skipped in the preview stay in their original location.",
            "_Delete Review, when present, holds files quarantined from the Delete Review tab.", ""
        ]
        let contents = Data(lines.joined(separator: "\n").utf8)
        for name in ["Start Here.txt", "Cleanup Crew Guide.txt"] {
            let target = sortURL.appendingPathComponent(name)
            if !sortPathExists(target) {
                try SafeFiles.writeNew(contents, to: target)
                return target
            }
            if let values = try? target.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
               values.isRegularFile == true, values.isSymbolicLink == false, values.fileSize == contents.count,
               (try? SafeFiles.read(target, limit: contents.count)) == contents {
                return target
            }
        }
        let logs = sortURL.appendingPathComponent("_CleanupCrew Logs", isDirectory: true)
        try SafeFiles.validateDirectory(logs, under: sortURL)
        try SafeFiles.createDirectory(logs)
        let fallback = logs.appendingPathComponent(sortReportName("guide", extension: "txt"))
        try SafeFiles.writeNew(contents, to: fallback)
        return fallback
    }

    private func sortPathExists(_ url: URL) -> Bool {
        fileManager.fileExists(atPath: url.path) || (try? fileManager.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    private func availableSortDestination(_ destination: URL, reserved: Set<String>) -> URL? {
        if !sortPathExists(destination) && !reserved.contains(sortPathKey(destination)) {
            return destination
        }
        let folder = destination.deletingLastPathComponent()
        let ext = destination.pathExtension
        let stem = destination.deletingPathExtension().lastPathComponent
        for number in 1..<1000 {
            let suffix = ext.isEmpty ? "" : ".\(ext)"
            let candidate = folder.appendingPathComponent("\(stem) (\(number))\(suffix)")
            if !sortPathExists(candidate) && !reserved.contains(sortPathKey(candidate)) {
                return candidate
            }
        }
        return nil
    }

    private func sortPathKey(_ url: URL) -> String {
        url.path.precomposedStringWithCanonicalMapping.lowercased()
    }

    private func sortReportName(_ prefix: String, extension ext: String) -> String {
        "\(prefix)-\(timestamp())-\(UUID().uuidString.prefix(8)).\(ext)"
    }

    func generateDeletionCandidates(codexSortURL: URL, logsURL: URL) throws -> [DeletionCandidate] {
        guard fileManager.fileExists(atPath: codexSortURL.path) else {
            throw CleanupError.codexSortMissing(codexSortURL)
        }

        try SafeFiles.validateDirectory(logsURL, under: codexSortURL)
        let (files, folders) = collectFilesForDeletionScan(codexSortURL: codexSortURL)
        var candidatesByPath: [String: DeletionCandidate] = [:]

        for info in files {
            let name = info.url.lastPathComponent
            if isTemporarySystemFile(name) {
                addCandidate(
                    DeletionCandidate(
                        path: info.url,
                        size: info.size,
                        tier: .veryLikelySafe,
                        reason: "temporary/system file",
                        recommendedAction: "move to _Delete Review",
                        keepHint: "",
                        identity: FileIdentity(info.url)
                    ),
                    to: &candidatesByPath
                )
                continue
            }

            if info.topLevel == "Installers", installerExts.contains(info.ext) {
                addCandidate(
                    DeletionCandidate(
                        path: info.url,
                        size: info.size,
                        tier: .veryLikelySafe,
                        reason: "installer package; usually safe after app is installed",
                        recommendedAction: "move to _Delete Review",
                        keepHint: "",
                        identity: FileIdentity(info.url)
                    ),
                    to: &candidatesByPath
                )
            }

            if info.topLevel == "Installers", !installerExts.contains(info.ext) {
                addCandidate(
                    DeletionCandidate(
                        path: info.url,
                        size: info.size,
                        tier: .manualReview,
                        reason: "app-related item, but not a simple installer package",
                        recommendedAction: "review manually",
                        keepHint: "",
                        identity: FileIdentity(info.url)
                    ),
                    to: &candidatesByPath
                )
            }

            if archiveExts.contains(info.ext), info.topLevel != "System and Hidden" {
                let stem = normalizedArchiveStem(info.url).lowercased()
                let hasFolder = folders.contains(stem)
                addCandidate(
                    DeletionCandidate(
                        path: info.url,
                        size: info.size,
                        tier: .manualReview,
                        reason: hasFolder ? "archive shares a name with a folder, contents unverified" : "archive file without obvious extracted folder",
                        recommendedAction: "review manually",
                        keepHint: "",
                        identity: FileIdentity(info.url)
                    ),
                    to: &candidatesByPath
                )
            }
        }

        addExactDuplicateCandidates(files: files, candidatesByPath: &candidatesByPath, codexSortURL: codexSortURL)
        addLargeManualReviewCandidates(files: files, candidatesByPath: &candidatesByPath)

        let candidates = candidatesByPath.values.sorted {
            if $0.tier.sortRank != $1.tier.sortRank {
                return $0.tier.sortRank < $1.tier.sortRank
            }
            if $0.size != $1.size {
                return $0.size > $1.size
            }
            return $0.path.path < $1.path.path
        }

        try writeDeletionReport(candidates: candidates, scannedCount: files.count, codexSortURL: codexSortURL, logsURL: logsURL)
        return candidates
    }

    func quarantineCandidates(_ candidates: [DeletionCandidate], codexSortURL: URL, logsURL: URL) throws -> OperationSummary {
        let deleteReviewURL = codexSortURL.appendingPathComponent("_Delete Review", isDirectory: true)
        try SafeFiles.validateDirectory(logsURL, under: codexSortURL)
        try SafeFiles.validateDirectory(deleteReviewURL, under: codexSortURL)
        try SafeFiles.createDirectory(deleteReviewURL)
        try SafeFiles.createDirectory(logsURL)

        let selected = candidates.filter { $0.tier == .veryLikelySafe || $0.tier == .probablySafe }
        var rows = [["status", "tier", "source", "final_destination", "reason", "message"]]
        var summary = OperationSummary(title: "Quarantine")
        summary.scanned = selected.count

        for candidate in selected {
            do {
                guard let identity = candidate.identity, identity == FileIdentity(candidate.path) else {
                    summary.skipped += 1
                    rows.append(["skipped", candidate.tier.rawValue, candidate.path.path, "", candidate.reason, "source missing or changed"])
                    continue
                }

                try SafeFiles.validateDirectory(candidate.path.deletingLastPathComponent(), under: codexSortURL)
                if let duplicate = candidate.duplicate {
                    try SafeFiles.validateDirectory(duplicate.keeper.deletingLastPathComponent(), under: codexSortURL)
                    guard let keeper = FileIdentity(duplicate.keeper), keeper.size == identity.size,
                          sha256(duplicate.keeper) == duplicate.hash, sha256(candidate.path) == duplicate.hash else {
                        summary.skipped += 1
                        rows.append(["skipped", candidate.tier.rawValue, candidate.path.path, "", candidate.reason, "duplicate or keeper changed"])
                        continue
                    }
                }

                if candidate.path.localComponents.starts(with: deleteReviewURL.localComponents) {
                    summary.skipped += 1
                    rows.append(["skipped", candidate.tier.rawValue, candidate.path.path, "", candidate.reason, "already in _Delete Review"])
                    continue
                }

                let relativePath = candidate.path.relativePath(from: codexSortURL)
                var destination = deleteReviewURL
                    .appendingPathComponent(candidate.tier.displayName, isDirectory: true)
                    .appendingPathComponent(reasonFolderName(candidate.reason), isDirectory: true)
                for component in relativePath.split(separator: "/").map(String.init) {
                    destination = destination.appendingPathComponent(component)
                }
                let finalDestination = conflictFreeDestination(destination)
                if finalDestination != destination {
                    summary.conflicts += 1
                }
                try SafeFiles.validateDirectory(finalDestination.deletingLastPathComponent(), under: deleteReviewURL)
                try SafeFiles.createDirectory(finalDestination.deletingLastPathComponent())
                try SafeFiles.move(candidate.path, to: finalDestination, expected: identity)
                summary.moved += 1
                rows.append(["moved", candidate.tier.rawValue, candidate.path.path, finalDestination.path, candidate.reason, "ok"])
            } catch {
                summary.errors += 1
                rows.append(["error", candidate.tier.rawValue, candidate.path.path, "", candidate.reason, String(describing: error)])
            }
        }

        try writeCSV(rows, to: logsURL.appendingPathComponent(sortReportName("delete-review-log", extension: "csv")))
        return summary
    }

    func generateAppLeftoverCandidates(logsURL: URL) throws -> [AppLeftoverCandidate] {
        try SafeFiles.validateDirectory(logsURL, under: logsURL.deletingLastPathComponent())
        let apps = installedMacApps()
        let installedBundleIDs = Set(apps.map { $0.bundleID.lowercased() }.filter { !$0.isEmpty })
        let quarantineURL = appLeftoverQuarantineURL()
        var candidates: [AppLeftoverCandidate] = []
        var seen = Set<String>()

        for root in appLeftoverScanRoots() {
            guard (try? SafeFiles.validateDirectory(root, under: homeURL)) != nil else { continue }
            for url in topLevelItems(root) where FileIdentity(url) != nil {
                if url.path.hasPrefix(quarantineURL.path) { continue }
                if seen.contains(url.path) { continue }
                seen.insert(url.path)
                if let candidate = classifyAppLeftover(url, root: root, apps: apps, installedBundleIDs: installedBundleIDs) {
                    candidates.append(candidate)
                }
            }
        }

        candidates.sort {
            if $0.tier.sortRank != $1.tier.sortRank {
                return $0.tier.sortRank < $1.tier.sortRank
            }
            if $0.size != $1.size {
                return $0.size > $1.size
            }
            return $0.path.path < $1.path.path
        }

        try writeAppLeftoverReport(candidates: candidates, installedCount: apps.count, logsURL: logsURL)
        return candidates
    }

    func quarantineAppLeftovers(_ candidates: [AppLeftoverCandidate], logsURL: URL) throws -> OperationSummary {
        try SafeFiles.validateDirectory(logsURL, under: logsURL.deletingLastPathComponent())
        let quarantineURL = appLeftoverQuarantineURL()
        try SafeFiles.validateDirectory(quarantineURL, under: homeURL)
        try SafeFiles.createDirectory(quarantineURL)
        try SafeFiles.createDirectory(logsURL)

        let selected = candidates.filter { $0.tier == .veryLikelySafe || $0.tier == .probablySafe }
        var rows = [["status", "tier", "source", "final_destination", "reason", "message"]]
        var summary = OperationSummary(title: "App Leftover Quarantine")
        summary.scanned = selected.count

        for candidate in selected {
            do {
                guard let identity = candidate.identity, identity == FileIdentity(candidate.path) else {
                    summary.skipped += 1
                    rows.append(["skipped", candidate.tier.rawValue, candidate.path.path, "", candidate.reason, "source missing or changed"])
                    continue
                }
                guard eligibleLibraryPath(candidate.path) else { throw CleanupError.unsafeSortPath(candidate.path) }
                try SafeFiles.validateDirectory(candidate.path.deletingLastPathComponent(), under: homeURL)
                if candidate.path.localComponents.starts(with: quarantineURL.localComponents) {
                    summary.skipped += 1
                    rows.append(["skipped", candidate.tier.rawValue, candidate.path.path, "", candidate.reason, "already quarantined"])
                    continue
                }

                let destination = stagedPath(for: candidate.path, tier: candidate.tier)
                let finalDestination = conflictFreeDestination(destination)
                if finalDestination != destination {
                    summary.conflicts += 1
                }
                try SafeFiles.validateDirectory(finalDestination.deletingLastPathComponent(), under: homeURL)
                try SafeFiles.createDirectory(finalDestination.deletingLastPathComponent())
                try SafeFiles.move(candidate.path, to: finalDestination, expected: identity)
                summary.moved += 1
                rows.append(["moved", candidate.tier.rawValue, candidate.path.path, finalDestination.path, candidate.reason, "ok"])
            } catch {
                summary.errors += 1
                rows.append(["error", candidate.tier.rawValue, candidate.path.path, "", candidate.reason, String(describing: error)])
            }
        }

        try writeCSV(rows, to: logsURL.appendingPathComponent(sortReportName("app-leftover-quarantine-log", extension: "csv")))
        return summary
    }

    private let eligibleLibraryFolders: Set<String> = ["Caches", "Logs", "Saved Application State", "HTTPStorages", "WebKit"]

    private func eligibleLibraryPath(_ url: URL) -> Bool {
        let parent = url.deletingLastPathComponent()
        return eligibleLibraryFolders.contains(parent.lastPathComponent)
            && appLeftoverScanRoots().contains { $0.localPath == parent.localPath }
            && !url.lastPathComponent.hasPrefix(".") && !isProtectedLibraryItem(url)
    }

    private func stagedPath(for original: URL, tier: DeletionTier) -> URL {
        let folder = appLeftoverQuarantineURL().appendingPathComponent(tier.displayName, isDirectory: true)
        return original.localComponents.filter { $0 != "/" }.reduce(folder) {
            $0.appendingPathComponent($1, isDirectory: false)
        }
    }

    func listQuarantinedAppLeftovers() -> [QuarantinedAppLeftover] {
        var items: [QuarantinedAppLeftover] = []

        for tier in [DeletionTier.veryLikelySafe, .probablySafe] {
            for root in appLeftoverScanRoots() where eligibleLibraryFolders.contains(root.lastPathComponent) {
                let stagedRoot = stagedPath(for: root, tier: tier)
                guard (try? SafeFiles.validateDirectory(stagedRoot, under: homeURL)) != nil else { continue }
                for quarantinedURL in topLevelItems(stagedRoot) {
                    let originalURL = root.appendingPathComponent(quarantinedURL.lastPathComponent, isDirectory: false)
                    guard eligibleLibraryPath(originalURL), let identity = FileIdentity(quarantinedURL) else { continue }
                    items.append(
                        QuarantinedAppLeftover(
                            quarantinePath: quarantinedURL,
                            originalPath: originalURL,
                            size: safeRecursiveSize(quarantinedURL),
                            tier: tier,
                            identity: identity
                        )
                    )
                }
            }
        }

        return items.sorted {
            if $0.tier.sortRank != $1.tier.sortRank {
                return $0.tier.sortRank < $1.tier.sortRank
            }
            if $0.size != $1.size {
                return $0.size > $1.size
            }
            return $0.originalPath.path < $1.originalPath.path
        }
    }

    func restoreAppLeftovers(_ quarantined: [QuarantinedAppLeftover], logsURL: URL) throws -> OperationSummary {
        try SafeFiles.validateDirectory(logsURL, under: logsURL.deletingLastPathComponent())
        try SafeFiles.createDirectory(logsURL)
        var rows = [["status", "tier", "quarantine_path", "restore_path", "final_restore_path", "message"]]
        var summary = OperationSummary(title: "App Leftover Restore")
        summary.scanned = quarantined.count

        for item in quarantined {
            do {
                guard let identity = item.identity, identity == FileIdentity(item.quarantinePath) else {
                    summary.skipped += 1
                    rows.append(["skipped", item.tier.rawValue, item.quarantinePath.path, item.originalPath.path, "", "quarantine item missing or changed"])
                    continue
                }

                guard item.tier != .manualReview, eligibleLibraryPath(item.originalPath),
                      stagedPath(for: item.originalPath, tier: item.tier).localPath == item.quarantinePath.localPath else {
                    throw CleanupError.unsafeSortPath(item.originalPath)
                }
                try SafeFiles.validateDirectory(item.quarantinePath.deletingLastPathComponent(), under: homeURL)
                try SafeFiles.validateDirectory(item.originalPath.deletingLastPathComponent(), under: homeURL)
                let finalDestination = conflictFreeDestination(item.originalPath)
                if finalDestination != item.originalPath {
                    summary.conflicts += 1
                }
                try SafeFiles.createDirectory(finalDestination.deletingLastPathComponent())
                try SafeFiles.move(item.quarantinePath, to: finalDestination, expected: identity)
                summary.moved += 1
                rows.append(["restored", item.tier.rawValue, item.quarantinePath.path, item.originalPath.path, finalDestination.path, "ok"])
            } catch {
                summary.errors += 1
                rows.append(["error", item.tier.rawValue, item.quarantinePath.path, item.originalPath.path, "", String(describing: error)])
            }
        }

        try writeCSV(rows, to: logsURL.appendingPathComponent(sortReportName("app-leftover-restore-log", extension: "csv")))
        return summary
    }

    func appLeftoverQuarantineURL() -> URL {
        homeURL
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("CleanupCrew", isDirectory: true)
            .appendingPathComponent("Quarantine", isDirectory: true)
    }

    private func classifyTopLevelItem(_ url: URL, codexSortURL: URL, matcher: RuleMatcher) -> SortPlanItem {
        let values = resourceValues(url)
        let name = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        let stem = url.deletingPathExtension().lastPathComponent.lowercased()
        let words = stem.replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: " ", options: .regularExpression)

        let identity = FileIdentity(url)
        func result(_ category: SortCategory, _ reason: String, folders: [String] = []) -> SortPlanItem {
            let destination: URL?
            if category.sortsIntoFolder {
                let categoryURL = codexSortURL.appendingPathComponent(category.rawValue, isDirectory: true)
                let folder = folders.reduce(categoryURL) { $0.appendingPathComponent($1, isDirectory: true) }
                destination = folder.appendingPathComponent(name, isDirectory: values.isDirectory)
            } else {
                destination = nil
            }
            return SortPlanItem(source: url, destination: destination, category: category, note: reason,
                                size: values.size, modified: values.modified, identity: identity)
        }

        if name.caseInsensitiveCompare("Codex Sort") == .orderedSame {
            return result(.excluded, "This is the existing Codex Sort folder.")
        }
        if values.isDirectory, name.range(of: #"^\d{4}(-\d{4})? files$"#, options: .regularExpression) != nil {
            return result(.excluded, "This is an existing archive folder.")
        }
        if values.isHidden || name.hasPrefix(".") || name.hasPrefix("~$") {
            return result(.excluded, "Hidden item or temporary Office file.")
        }
        if values.isSymbolicLink || values.isAlias {
            return result(.excluded, "This is a link or Finder alias.")
        }
        if ["crdownload", "download", "part", "partial", "filepart", "tmp"].contains(ext) {
            return result(.excluded, "The extension suggests an incomplete or temporary download.")
        }
        if identity == nil {
            return result(.review, "Could not verify this file’s identity.")
        }
        if !values.isRegularFile && !values.isDirectory {
            return result(.review, "This item is neither an ordinary file nor a folder.")
        }
        if values.isDirectory {
            switch ext {
            case "app": return result(.installers, "Mac app bundle (.app).", folders: ["Apps"])
            case "pkg": return result(.installers, "Mac installer bundle (.pkg).")
            case "pages": return result(.documents, "Apple Pages document package (.pages).")
            case "numbers": return result(.documents, "Apple Numbers spreadsheet package (.numbers).")
            case "key": return result(.documents, "Apple Keynote presentation package (.key).")
            default: return result(.review, "Existing folder. Review it as a unit.")
            }
        }
        if installerExts.contains(ext) {
            return result(.installers, "The .\(ext) extension identifies a Mac installer or disk image.")
        }
        let isDocument = documentExts.contains(ext) || codeExts.contains(ext)
        let personal: (label: String, matchedText: String)?
        if isDocument {
            personal = namedMatch(in: words, rules: [
                ("Finance", #"invoice|receipt|bank statement|payslip|tax return"#),
                ("Identity and Records", #"passport|nric|transcript|birth certificate"#),
                ("Résumés and Applications", #"résumé|resume|cv|cover letter|job application|job offer"#),
                ("Insurance", #"insurance policy|insurance claim|indemnity"#),
                ("Work Admin", #"timesheet|leave application|attendance record"#),
                ("Certificates", #"certificate|certification|coursera"#),
                ("Security", #"recovery code|backup code"#)
            ])
        } else {
            personal = nil
        }

        if let match = matcher.match(url) {
            switch match {
            case .review(let reason):
                return result(.review, reason)
            case let .folder(group, folder, reason):
                if let personal {
                    return result(.review, "Matches both the admin keyword “\(personal.matchedText)” and your rule for \(folder).")
                }
                let category: SortCategory = switch group {
                case .project: .projects
                case .subject: .school
                case .custom: .custom
                }
                return result(category, reason, folders: [folder])
            }
        }

        if archiveExts.contains(ext) {
            return result(.archives, "The .\(ext) extension identifies a compressed archive.")
        }

        let isImage = imageExts.contains(ext)
        let isVideo = videoExts.contains(ext)
        let isAudio = audioExts.contains(ext)
        let isDesign = projectExts.contains(ext)
        if isImage || isVideo,
           let match = match(in: words, patterns: #"screen shot|screenshot|screen recording|record [0-9]{4}"#) {
            return result(.recordings, "The filename contains “\(match)”. Filed by last-modified month.",
                          folders: [monthBucket(values.modified)])
        }

        if isImage || isVideo || isAudio || isDesign {
            if let generated = match(in: words, patterns: #"comfyui|gemini generated|image fx|generated image|ai generated"#) {
                let generator = generated == "comfyui" ? "ComfyUI" : "Other Generators"
                return result(.creative, "The filename contains the generator marker “\(generated)”.",
                              folders: ["Generated Media", generator])
            }
            if let project = namedMatch(in: words, rules: [
                ("Product Video", #"product video|demo video"#),
                ("Design Systems", #"design system|wireframe|mockup"#),
                ("Brand Content", #"logo|brand kit|brand assets"#),
                ("Games", #"sprite sheet|pixel art|aseprite"#)
            ]) {
                return result(.creative, "The filename contains the project keyword “\(project.matchedText)”.",
                              folders: [project.label])
            }
        }
        if isDesign {
            return result(.creative, "The .\(ext) extension identifies a design or editing project.",
                          folders: ["Design Source Files"])
        }
        if isImage {
            return result(.images, "The .\(ext) extension identifies an image. Filed by last-modified month.",
                          folders: [monthBucket(values.modified)])
        }
        if isVideo || isAudio {
            let kind = isVideo ? "video" : "audio"
            return result(.media, "The .\(ext) extension identifies \(isVideo ? "a video" : "an audio") file.",
                          folders: [kind.capitalized])
        }

        if isDocument {
            let school = namedMatch(in: words, rules: [
                ("Coursework", #"homework|lecture notes|lecture [0-9]+|course syllabus|coursework|midterm|final exam|tutorial [0-9]+"#)
            ])
            if let personal, let school {
                return result(.review, "The filename matches both personal (“\(personal.matchedText)”) and school (“\(school.matchedText)”) rules.")
            }
            if let personal {
                return result(.personalAdmin, "The filename contains the admin keyword “\(personal.matchedText)”.",
                              folders: [personal.label])
            }
            if let school {
                return result(.school, "The filename contains the coursework keyword “\(school.matchedText)”.",
                              folders: [school.label])
            }
            return result(.documents, "The .\(ext) extension identifies a document, text file or source file.")
        }

        let reason = ext.isEmpty ? "The filename has no recognized extension." : "No sorting rule for .\(ext) files."
        return result(.review, reason)
    }

    private var compiledRules: [String: NSRegularExpression] = [:]

    private func match(in words: String, patterns: String) -> String? {
        let regex: NSRegularExpression
        if let cached = compiledRules[patterns] {
            regex = cached
        } else {
            guard let compiled = try? NSRegularExpression(pattern: "(?<!\\S)(?:\(patterns))(?!\\S)") else {
                return nil
            }
            compiledRules[patterns] = compiled
            regex = compiled
        }
        let range = NSRange(words.startIndex..., in: words)
        guard let match = regex.firstMatch(in: words, range: range),
              let result = Range(match.range, in: words) else { return nil }
        return String(words[result])
    }

    private func namedMatch(in words: String, rules: [(label: String, patterns: String)]) -> (label: String, matchedText: String)? {
        for rule in rules {
            if let matchedText = match(in: words, patterns: rule.patterns) {
                return (rule.label, matchedText)
            }
        }
        return nil
    }

    private struct InstalledMacApp {
        let url: URL
        let name: String
        let bundleID: String
        let tokens: Set<String>
    }

    private func appLeftoverScanRoots() -> [URL] {
        let libraryURL = homeURL.appendingPathComponent("Library", isDirectory: true)
        return [
            libraryURL.appendingPathComponent("Application Support", isDirectory: true),
            libraryURL.appendingPathComponent("Caches", isDirectory: true),
            libraryURL.appendingPathComponent("Preferences", isDirectory: true),
            libraryURL.appendingPathComponent("Containers", isDirectory: true),
            libraryURL.appendingPathComponent("Group Containers", isDirectory: true),
            libraryURL.appendingPathComponent("Logs", isDirectory: true),
            libraryURL.appendingPathComponent("Saved Application State", isDirectory: true),
            libraryURL.appendingPathComponent("LaunchAgents", isDirectory: true),
            libraryURL.appendingPathComponent("HTTPStorages", isDirectory: true),
            libraryURL.appendingPathComponent("WebKit", isDirectory: true)
        ]
    }

    private func installedMacApps() -> [InstalledMacApp] {
        let appRoots = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            homeURL.appendingPathComponent("Applications", isDirectory: true)
        ]
        var apps: [InstalledMacApp] = []
        for root in appRoots {
            scanInstalledApps(in: root, base: root, apps: &apps)
        }

        var unique: [String: InstalledMacApp] = [:]
        for app in apps {
            unique["\(app.bundleID.lowercased())|\(app.url.path)"] = app
        }
        return Array(unique.values)
    }

    private func scanInstalledApps(in directory: URL, base: URL, apps: inout [InstalledMacApp]) {
        guard let items = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for item in items {
            guard FileIdentity(item) != nil else { continue }
            if item.pathExtension.lowercased() == "app" {
                if let app = installedAppInfo(item) {
                    apps.append(app)
                }
                continue
            }

            let values = try? item.resourceValues(forKeys: [.isDirectoryKey])
            guard values?.isDirectory == true else { continue }
            let depth = item.pathComponents.count - base.pathComponents.count
            if depth <= 4 {
                scanInstalledApps(in: item, base: base, apps: &apps)
            }
        }
    }

    private func installedAppInfo(_ appURL: URL) -> InstalledMacApp? {
        let plistURL = appURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Info.plist", isDirectory: false)
        guard let data = try? SafeFiles.read(plistURL, limit: 4 * 1024 * 1024),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
        else {
            return nil
        }

        let name = (plist["CFBundleDisplayName"] as? String)
            ?? (plist["CFBundleName"] as? String)
            ?? (plist["CFBundleExecutable"] as? String)
            ?? appURL.deletingPathExtension().lastPathComponent
        let bundleID = (plist["CFBundleIdentifier"] as? String) ?? ""
        let tokens = tokens(from: name)
            .union(tokens(from: appURL.deletingPathExtension().lastPathComponent))
            .union(tokens(from: bundleID.replacingOccurrences(of: ".", with: " ")))
        return InstalledMacApp(url: appURL, name: name, bundleID: bundleID, tokens: tokens)
    }

    private func classifyAppLeftover(_ url: URL, root: URL, apps: [InstalledMacApp], installedBundleIDs: Set<String>) -> AppLeftoverCandidate? {
        if url.lastPathComponent == "CleanupCrew" || isProtectedLibraryItem(url) {
            return nil
        }

        let name = domainishName(url)
        if installedAppMatch(for: name, apps: apps, installedBundleIDs: installedBundleIDs) != nil {
            return nil
        }

        let rootName = root.lastPathComponent
        let size = safeRecursiveSize(url)
        var evidence = ["location: \(root.path)", "no matching installed app found"]
        if hasThirdPartyHint(name) {
            evidence.append("third-party app name pattern")
        }
        if size == 0 {
            evidence.append("zero-byte or unreadable size")
        }

        let tier: DeletionTier
        let reason: String
        switch rootName {
        case _ where eligibleLibraryFolders.contains(rootName):
            guard hasThirdPartyHint(name) || looksBundleLike(name) else { return nil }
            tier = .veryLikelySafe
            reason = "cache/log/saved-state data for an app that does not appear installed"
        case "Preferences":
            if url.pathExtension.lowercased() == "plist", url.lastPathComponent.contains(".") {
                tier = .manualReview
                reason = "preference plist for an app that does not appear installed"
            } else {
                tier = .manualReview
                reason = "preference-like item with unclear owner"
            }
        case "LaunchAgents":
            tier = .manualReview
            reason = "launch agent for app/service that does not appear installed"
        case "Containers", "Group Containers":
            tier = .manualReview
            reason = "sandbox container/group container; review before quarantine"
        case "Application Support":
            guard hasThirdPartyHint(name) || looksBundleLike(name) else { return nil }
            tier = .manualReview
            reason = "application support folder/file for an app that does not appear installed"
        default:
            return nil
        }

        return AppLeftoverCandidate(
            path: url,
            size: size,
            tier: tier,
            reason: reason,
            evidence: evidence.joined(separator: "; "),
            identity: FileIdentity(url)
        )
    }

    private static let markdownLimit = 250

    private func listing<T>(_ group: [T], lines: inout [String]) -> ArraySlice<T> {
        if group.count > Self.markdownLimit {
            lines.append("Showing \(Self.markdownLimit) of \(group.count) items in this tier. Open the matching CSV for the full list.")
            lines.append("")
        }
        return group.prefix(Self.markdownLimit)
    }

    private func writeAppLeftoverReport(candidates: [AppLeftoverCandidate], installedCount: Int, logsURL: URL) throws {
        try SafeFiles.createDirectory(logsURL)
        let report = logsURL.appendingPathComponent(sortReportName("app-leftover-candidates", extension: "csv"))
        let rows = candidates.lazy.map { candidate in
            [
                candidate.tier.rawValue,
                String(candidate.size),
                candidate.size.cleanupCrewSizeString,
                candidate.path.path,
                candidate.reason,
                candidate.evidence
            ]
        }
        try writeCSV(rows, header: ["tier", "size_bytes", "size", "path", "reason", "evidence"], to: report)

        var lines: [String] = []
        lines.append("# cleanupcrew App Leftover Report")
        lines.append("")
        lines.append("No files were moved or deleted by this report.")
        lines.append("")
        lines.append("- Installed apps detected: \(installedCount)")
        lines.append("- Candidate items: \(candidates.count)")
        for tier in DeletionTier.allCases {
            let tierCandidates = candidates.filter { $0.tier == tier }
            let total = tierCandidates.reduce(Int64(0)) { $0 + $1.size }
            lines.append("- `\(tier.rawValue)`: \(tierCandidates.count) items, \(total.cleanupCrewSizeString)")
        }

        for tier in DeletionTier.allCases {
            lines.append("")
            lines.append("## \(tier.displayName)")
            lines.append("")
            let tierCandidates = candidates.filter { $0.tier == tier }
            if tierCandidates.isEmpty {
                lines.append("_No candidates._")
            }
            for candidate in listing(tierCandidates, lines: &lines) {
                lines.append("- \(candidate.size.cleanupCrewSizeString) \(ReportText.markdownCode(candidate.path.path)) — \(candidate.reason) (\(ReportText.markdownCode(candidate.evidence)))")
            }
        }
        let markdown = report.deletingPathExtension().appendingPathExtension("md")
        try SafeFiles.writeNew(Data(lines.joined(separator: "\n").utf8), to: markdown)
    }

    private func topLevelItems(_ root: URL) -> [URL] {
        guard let items = try? fileManager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .totalFileAllocatedSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return items.sorted {
            $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending
        }
    }

    private func safeRecursiveSize(_ url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .totalFileAllocatedSizeKey])
        guard values?.isDirectory == true else {
            return Int64(values?.fileSize ?? values?.totalFileAllocatedSize ?? 0)
        }

        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .totalFileAllocatedSizeKey],
            options: [.skipsPackageDescendants]
        ) else {
            return 0
        }

        var total: Int64 = 0
        for case let item as URL in enumerator {
            let itemValues = try? item.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .totalFileAllocatedSizeKey])
            if itemValues?.isDirectory == true {
                if item.lastPathComponent == "node_modules" || item.lastPathComponent == ".git" || item.pathExtension.lowercased() == "app" {
                    enumerator.skipDescendants()
                }
                continue
            }
            total += Int64(itemValues?.fileSize ?? itemValues?.totalFileAllocatedSize ?? 0)
        }
        return total
    }

    private func isProtectedLibraryItem(_ url: URL) -> Bool {
        // A matching word in the user's home directory is unrelated to the Library item.
        let lower = url.relativePath(from: homeURL).lowercased()
        let protectedFragments = [
            "apple", "icloud", "cloudkit", "safari", "mail", "messages", "facetime",
            "photos", "photoanalysis", "calendar", "contacts", "addressbook", "findmy",
            "keychain", "security", "accountsd", "identity", "spotlight", "siri",
            "shortcuts", "automator", "finder", "dock", "controlcenter", "notification",
            "coreservices", "quicklook", "family", "screen time", "wallet", "passbook",
            "akd", "assistant", "geoservices", "passkit", "gamekit", "animoji",
            "coresimulator", "diagnosticreports", "crashreporter", "homebrew", "pip",
            "conda", "node-gyp", "typescript", "next-swc", "playwright", "npm", "pnpm",
            "yarn", "kscrash", "sentrycrash", "sentry", "installation", "temporaryitems",
            "1password", "bitwarden", "dashlane", "lastpass", "keeper", "chrome",
            "firefox", "arc", "brave", "edge", "telegram", "whatsapp", "signal",
            "discord", "slack", "zoom", "notion", "obsidian", "dropbox", "google",
            "microsoft", "office", "onedrive", "outlook", "teams", "openai", "codex",
            "chatgpt", "contextstoreagent"
        ]
        if protectedFragments.contains(where: { lower.contains($0) }) {
            return true
        }
        let name = url.lastPathComponent
        return [".GlobalPreferences.plist", ".GlobalPreferences_m.plist", "loginwindow.plist", "MobileMeAccounts.plist"].contains(name)
    }

    private func hasThirdPartyHint(_ name: String) -> Bool {
        let lower = name.lowercased()
        let hints = [
            "adobe", "figma", "notion", "discord", "slack", "zoom", "obsidian",
            "docker", "jetbrains", "intellij", "pycharm", "webstorm", "android",
            "studio", "unity", "epic", "steam", "wacom", "capcut", "mongodb",
            "qoder", "cursor", "pencil", "comfyui", "bambu", "pearcleaner", "alttab",
            "whisky", "withoutbg", "hazel", "setapp", "loom", "grammarly", "godot",
            "unreal", "bluestacks", "autodesk", "rhinoceros", "vlc", "skype", "snap",
            "krita", "musescore", "tiles", "citra", "virtualbox", "riot", "wineskin",
            "balsamiq"
        ]
        return hints.contains { lower.contains($0) }
    }

    private func looksBundleLike(_ name: String) -> Bool {
        let lower = name.lowercased()
        return ["com.", "org.", "net.", "io.", "dev.", "sg.", "unity."].contains {
            lower.hasPrefix($0)
        }
    }

    private func domainishName(_ url: URL) -> String {
        var name = url.lastPathComponent
        for suffix in [".savedState", ".plist", ".binarycookies"] where name.hasSuffix(suffix) {
            name.removeLast(suffix.count)
            break
        }
        return name
    }

    private func installedAppMatch(for name: String, apps: [InstalledMacApp], installedBundleIDs: Set<String>) -> String? {
        let lower = name.lowercased()
        if installedBundleIDs.contains(lower) {
            return "installed bundle id: \(lower)"
        }

        let nameTokens = tokens(from: name).union(tokens(from: name.replacingOccurrences(of: ".", with: " ")))
        guard !nameTokens.isEmpty else { return nil }
        let activeSingleTokenMatches = Set([
            "adobe", "aftereffects", "photoshop", "illustrator", "premiere", "acrobat",
            "jetbrains", "intellij", "pycharm", "webstorm", "steam", "valve",
            "valvesoftware", "autodesk", "autocad", "fusion", "bambu", "bambulab",
            "unity", "unityhub", "docker", "obsidian", "discord", "figma", "slack",
            "zoom", "notion", "pencil", "mongodb", "qoder", "cursor", "loom",
            "grammarly", "godot", "unreal", "bluestacks", "rhinoceros", "videolan",
            "vlc", "skype", "snap", "krita", "musescore", "tiles", "citra",
            "virtualbox", "riot", "wineskin", "balsamiq", "openai", "codex",
            "chatgpt", "microsoft", "onedrive", "office", "word", "excel",
            "powerpoint", "outlook", "teams", "vscode"
        ])

        let matchingTokens = activeSingleTokenMatches.filter { lower.contains($0) }
        for app in apps {
            if lower == app.bundleID.lowercased() {
                return "installed bundle id: \(app.bundleID)"
            }
            let overlap = nameTokens.intersection(app.tokens)
            if overlap.count >= 2 {
                return "installed app token match: \(app.name)"
            }
            if let token = overlap.first, activeSingleTokenMatches.contains(token) {
                return "installed app token match: \(app.name)"
            }
            for token in matchingTokens where app.tokens.contains(token) {
                return "installed app token match: \(app.name)"
            }
        }
        return nil
    }

    private func tokens(from text: String) -> Set<String> {
        let ignored = Set([
            "com", "org", "net", "io", "app", "apps", "mac", "macos", "osx",
            "helper", "launcher", "agent", "login", "service", "desktop", "inc",
            "ltd", "llc", "software", "technology", "technologies"
        ])
        let spaced = text
            .replacingOccurrences(of: #"([a-z])([A-Z])"#, with: "$1 $2", options: .regularExpression)
            .lowercased()
            .replacingOccurrences(of: #"\.(app|plist|savedstate)$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: " ", options: .regularExpression)
        return Set(spaced.split(separator: " ").map(String.init).filter {
            $0.count >= 3 && !ignored.contains($0)
        })
    }

    private struct FileInfo {
        let url: URL
        let relativePath: String
        let topLevel: String
        let ext: String
        let size: Int64
    }

    private struct ResourceValues {
        let isDirectory: Bool
        let isRegularFile: Bool
        let isHidden: Bool
        let isSymbolicLink: Bool
        let isAlias: Bool
        let size: Int64
        let modified: Date
    }

    private func resourceValues(_ url: URL) -> ResourceValues {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isHiddenKey, .isSymbolicLinkKey,
                                        .isAliasFileKey, .contentModificationDateKey, .fileSizeKey, .totalFileAllocatedSizeKey]
        let values = try? url.resourceValues(forKeys: keys)
        let isDirectory = values?.isDirectory ?? false
        let size = Int64(values?.fileSize ?? values?.totalFileAllocatedSize ?? 0)
        let modified = values?.contentModificationDate ?? Date.distantPast
        return ResourceValues(isDirectory: isDirectory, isRegularFile: values?.isRegularFile == true,
                              isHidden: values?.isHidden == true, isSymbolicLink: values?.isSymbolicLink == true,
                              isAlias: values?.isAliasFile == true, size: size, modified: modified)
    }

    private func collectFilesForDeletionScan(codexSortURL: URL) -> ([FileInfo], Set<String>) {
        guard let enumerator = fileManager.enumerator(
            at: codexSortURL,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsPackageDescendants]
        ) else {
            return ([], [])
        }

        var files: [FileInfo] = []
        var names = Set<String>()
        for case let url as URL in enumerator {
            let rel = url.relativePath(from: codexSortURL)
            let top = rel.split(separator: "/").first.map(String.init) ?? ""
            let values = resourceValues(url)

            if values.isDirectory {
                if protectedTopLevel.contains(top.lowercased()) || top == "Folders_Unsorted_Review"
                    || url.lastPathComponent == "Project Folder" {
                    enumerator.skipDescendants()
                } else {
                    names.insert(url.lastPathComponent.lowercased())
                }
                continue
            }

            if protectedTopLevel.contains(top.lowercased()) || !values.isRegularFile || values.isSymbolicLink || values.isAlias {
                continue
            }

            files.append(FileInfo(url: url, relativePath: rel, topLevel: top, ext: url.pathExtension.lowercased(), size: values.size))
        }
        return (files, names)
    }

    private func addExactDuplicateCandidates(files: [FileInfo], candidatesByPath: inout [String: DeletionCandidate], codexSortURL: URL) {
        var bySize: [Int64: [FileInfo]] = [:]
        for file in files where file.size > 0 && file.size <= maxHashSize && !noInternalDuplicateTopLevel.contains(file.topLevel) {
            bySize[file.size, default: []].append(file)
        }

        var byHash: [String: [FileInfo]] = [:]
        for group in bySize.values where group.count > 1 {
            for file in group {
                if let hash = sha256(file.url) {
                    byHash[hash, default: []].append(file)
                }
            }
        }

        for (hash, duplicates) in byHash where duplicates.count > 1 {
            let sorted = duplicates.sorted { lhs, rhs in
                if isSentimentalOrSensitive(lhs) != isSentimentalOrSensitive(rhs) {
                    return !isSentimentalOrSensitive(lhs)
                }
                if lhs.relativePath.count != rhs.relativePath.count {
                    return lhs.relativePath.count < rhs.relativePath.count
                }
                return lhs.relativePath < rhs.relativePath
            }
            guard let keep = sorted.first else { continue }
            for duplicate in sorted.dropFirst() where candidatesByPath[duplicate.url.path] == nil {
                let protected = isSentimentalOrSensitive(duplicate)
                addCandidate(
                    DeletionCandidate(
                        path: duplicate.url,
                        size: duplicate.size,
                        tier: protected ? .manualReview : .probablySafe,
                        reason: "exact duplicate by SHA-256 hash",
                        recommendedAction: protected ? "review manually" : "move to _Delete Review",
                        keepHint: "Keep: \(keep.relativePath)",
                        identity: FileIdentity(duplicate.url),
                        duplicate: DuplicateEvidence(keeper: keep.url, hash: hash)
                    ),
                    to: &candidatesByPath
                )
            }
        }
    }

    private func addLargeManualReviewCandidates(files: [FileInfo], candidatesByPath: inout [String: DeletionCandidate]) {
        let largeExts = Set(["mp4", "mov", "psd", "aep", "prproj"])
        for file in files where largeExts.contains(file.ext) && file.size >= 50 * 1024 * 1024 {
            if candidatesByPath[file.url.path] != nil { continue }
            addCandidate(
                DeletionCandidate(
                    path: file.url,
                    size: file.size,
                    tier: .manualReview,
                    reason: "large media/project file; potential space saver but may be sentimental or source material",
                    recommendedAction: "review manually",
                    keepHint: "",
                    identity: FileIdentity(file.url)
                ),
                to: &candidatesByPath
            )
        }
    }

    private func writeDeletionReport(candidates: [DeletionCandidate], scannedCount: Int, codexSortURL: URL, logsURL: URL) throws {
        try SafeFiles.createDirectory(logsURL)
        let report = logsURL.appendingPathComponent(sortReportName("deletion-candidates", extension: "csv"))
        let rows = candidates.lazy.map { candidate in
            [
                candidate.tier.rawValue,
                String(candidate.size),
                candidate.size.cleanupCrewSizeString,
                candidate.path.path,
                candidate.reason,
                candidate.recommendedAction,
                candidate.keepHint
            ]
        }
        try writeCSV(rows, header: ["tier", "size_bytes", "size", "path", "reason", "recommended_action", "keep_hint"], to: report)

        var lines: [String] = []
        lines.append("# cleanupcrew Deletion Candidate Report")
        lines.append("")
        lines.append("No files were moved or deleted by this report.")
        lines.append("")
        lines.append("- Codex Sort: \(ReportText.markdownCode(codexSortURL.path))")
        lines.append("- Files scanned: \(scannedCount)")
        lines.append("- Candidates: \(candidates.count)")
        lines.append("")
        for tier in DeletionTier.allCases {
            let tierCandidates = candidates.filter { $0.tier == tier }
            let total = tierCandidates.reduce(Int64(0)) { $0 + $1.size }
            lines.append("- `\(tier.rawValue)`: \(tierCandidates.count) items, \(total.cleanupCrewSizeString)")
        }
        for tier in DeletionTier.allCases {
            lines.append("")
            lines.append("## \(tier.displayName)")
            lines.append("")
            let tierCandidates = candidates.filter { $0.tier == tier }
            for candidate in listing(tierCandidates, lines: &lines) {
                let rel = candidate.path.relativePath(from: codexSortURL)
                let hint = candidate.keepHint.isEmpty ? "" : " (\(ReportText.markdownCode(candidate.keepHint)))"
                lines.append("- \(candidate.size.cleanupCrewSizeString) \(ReportText.markdownCode(rel)) — \(candidate.reason)\(hint)")
            }
        }
        let markdown = report.deletingPathExtension().appendingPathExtension("md")
        try SafeFiles.writeNew(Data(lines.joined(separator: "\n").utf8), to: markdown)
    }

    private func writeCSV(_ rows: some Sequence<[String]>, header: [String]? = nil, to url: URL) throws {
        var writer = try ReportWriter(url)
        if let header { try writer.append(header.map(ReportText.csvCell).joined(separator: ",")) }
        for (index, row) in rows.enumerated() {
            if header != nil || index > 0 { try writer.append("\n") }
            try writer.append(row.map(ReportText.csvCell).joined(separator: ","))
        }
        try writer.finish()
    }

    private func addCandidate(_ candidate: DeletionCandidate, to candidatesByPath: inout [String: DeletionCandidate]) {
        if let existing = candidatesByPath[candidate.path.path] {
            if candidate.tier.sortRank < existing.tier.sortRank {
                candidatesByPath[candidate.path.path] = candidate
            }
        } else {
            candidatesByPath[candidate.path.path] = candidate
        }
    }

    private func conflictFreeDestination(_ destination: URL) -> URL {
        if !sortPathExists(destination) {
            return destination
        }
        let directory = destination.deletingLastPathComponent()
        let ext = destination.pathExtension
        let stem = destination.deletingPathExtension().lastPathComponent
        for index in 1..<1000 {
            let filename = ext.isEmpty ? "\(stem) (conflict \(index))" : "\(stem) (conflict \(index)).\(ext)"
            let candidate = directory.appendingPathComponent(filename)
            if !sortPathExists(candidate) {
                return candidate
            }
        }
        return destination
    }

    private func sha256(_ url: URL) -> String? {
        guard let handle = try? SafeFiles.regularFile(url, limit: maxHashSize) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        var bytes: Int64 = 0
        do {
            while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
                bytes += Int64(chunk.count)
                guard bytes <= maxHashSize else { return nil }
                hasher.update(data: chunk)
            }
        } catch { return nil }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }

    private func monthBucket(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM"
        return formatter.string(from: date)
    }

    private func reasonFolderName(_ reason: String) -> String {
        if reason.contains("installer package") { return "Installer Packages" }
        if reason.contains("temporary") || reason.contains("system file") { return "Temporary System Files" }
        if reason.contains("matching extracted folder") { return "Archives With Extracted Folder" }
        if reason.contains("exact duplicate") { return "Exact Duplicates" }
        let cleaned = reason.replacingOccurrences(of: #"[^A-Za-z0-9 ]+"#, with: " ", options: .regularExpression)
        return String(cleaned.prefix(80)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func normalizedArchiveStem(_ url: URL) -> String {
        let name = url.lastPathComponent
        let lower = name.lowercased()
        for suffix in [".tar.gz", ".zip", ".tar", ".gz", ".rar", ".7z"] {
            if lower.hasSuffix(suffix) {
                return String(name.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return url.deletingPathExtension().lastPathComponent
    }

    private func isTemporarySystemFile(_ name: String) -> Bool {
        name == ".DS_Store" || name == ".localized" || name.hasPrefix("~$")
    }

    private func isSentimentalOrSensitive(_ info: FileInfo) -> Bool {
        let name = info.url.lastPathComponent.lowercased()
        if protectedTopLevel.contains(info.topLevel.lowercased()) { return true }
        let patterns = ["img_", "dsc", "dscf", "rh", "photo_", "whatsapp", "birthday", "bday", "family", "friend", "hack", "passport", "nric", "transcript", "resume", "certificate", "award", "timesheet", "statement", "invoice"]
        return patterns.contains { name.hasPrefix($0) || name.contains($0) }
    }
}
