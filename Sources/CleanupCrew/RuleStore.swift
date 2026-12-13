import Foundation

struct RuleStore {
    private struct Profile: Codable {
        let version: Int
        let rules: [SortRule]
    }

    enum StoreError: LocalizedError {
        case unreadable
        case newerVersion
        case duplicateIDs
        case changed

        var errorDescription: String? {
            switch self {
            case .unreadable: "Cleanup Crew could not read the local rules. Check the profile file and try again."
            case .newerVersion: "This rules file uses an unsupported version. Check for an updated app."
            case .duplicateIDs: "Each rule needs a unique identifier."
            case .changed: "Rules changed in another window. Reload the rules and try again."
            }
        }
    }

    static let local = RuleStore(fileURL: URL.applicationSupportDirectory
        .appending(path: "CleanupCrew/Profiles/Sorting Rules.json"))

    let fileURL: URL

    func load() throws -> [SortRule] {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
        guard let profile = try? JSONDecoder().decode(Profile.self, from: data) else {
            throw StoreError.unreadable
        }
        guard profile.version == 1 else { throw StoreError.newerVersion }
        return try validated(profile.rules)
    }

    func save(_ rules: [SortRule], replacing previous: [SortRule]? = nil) throws {
        let profile = Profile(version: 1, rules: try validated(rules))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(profile)
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        if let previous, try load() != previous { throw StoreError.changed }
        try data.write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    private func validated(_ rules: [SortRule]) throws -> [SortRule] {
        guard Set(rules.map(\.id)).count == rules.count else { throw StoreError.duplicateIDs }
        return try rules.map { try $0.validated() }
    }
}
