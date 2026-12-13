import Foundation

struct RuleStore {
    private struct Profile: Codable {
        let version: Int
        let rules: [SortRule]
    }

    enum StoreError: LocalizedError {
        case unreadable
        case tooLarge
        case newerVersion
        case duplicateIDs
        case changed

        var errorDescription: String? {
            switch self {
            case .unreadable: "Cleanup Crew could not read the local rules. Check the profile file and try again."
            case .tooLarge: "Keep the local rules profile within 4 MB."
            case .newerVersion: "This rules file uses an unsupported version. Check for an updated app."
            case .duplicateIDs: "Each rule needs a unique identifier."
            case .changed: "Rules changed in another window. Reload the rules and try again."
            }
        }
    }

    static let local = RuleStore(fileURL: URL.applicationSupportDirectory
        .appending(path: "CleanupCrew/Profiles/Sorting Rules.json"))

    private static let maximumBytes = 4 * 1024 * 1024
    let fileURL: URL

    func load() throws -> [SortRule] {
        let data: Data
        do {
            data = try SafeFiles.read(fileURL, limit: Self.maximumBytes)
        } catch POSIXError.ENOENT {
            return []
        } catch {
            throw StoreError.unreadable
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
        guard data.count <= Self.maximumBytes else { throw StoreError.tooLarge }
        try SafeFiles.createDirectory(directory)
        let identity = FileIdentity(fileURL)
        let current = try load()
        if let previous, current != previous { throw StoreError.changed }
        try SafeFiles.saveProfile(data, to: fileURL, replacing: identity)
    }

    private func validated(_ rules: [SortRule]) throws -> [SortRule] {
        guard Set(rules.map(\.id)).count == rules.count else { throw StoreError.duplicateIDs }
        return try rules.map { try $0.validated() }
    }
}
