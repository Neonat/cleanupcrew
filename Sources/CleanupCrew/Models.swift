import Darwin
import Foundation

enum SortCategory: String, CaseIterable, Identifiable {
    case projects = "Projects"
    case personalAdmin = "Personal and Admin"
    case school = "School"
    case custom = "My Folders"
    case creative = "Creative"
    case documents = "Documents"
    case images = "Photos and Images"
    case recordings = "Screenshots and Recordings"
    case media = "Audio and Video"
    case installers = "Installers"
    case archives = "Archives"
    case review = "Needs Review"
    case excluded = "Skipped"

    var id: String { rawValue }

    var description: String {
        switch self {
        case .personalAdmin: "Documents with a clear personal or admin keyword, such as invoices, résumés and identity records."
        case .projects: "Files matched by a project rule, grouped by your project name."
        case .school: "Files matched by your subject rules, plus coursework identified by filename."
        case .custom: "Files grouped into the folders you defined under Rules."
        case .creative: "Design source files and media with a clear creative project or generator in the filename."
        case .documents: "PDFs, office files, ebooks and common text or code files."
        case .images: "Photos, graphics and other image formats."
        case .recordings: "Images or videos with a screenshot or screen recording filename."
        case .media: "Audio and video files without a more specific match."
        case .installers: "Mac disk images, installer packages and app bundles."
        case .archives: "Compressed downloads such as ZIP, TAR and 7z files."
        case .review: "Ordinary folders, unknown file types and files with conflicting rules. They stay in the selected folder."
        case .excluded: "Hidden items, incomplete downloads, links and the sort folder. They stay in place."
        }
    }

    var sortsIntoFolder: Bool {
        self != .review && self != .excluded
    }
}

struct SortPlanItem: Identifiable, Hashable {
    let id = UUID()
    let source: URL
    let destination: URL?
    let category: SortCategory
    let note: String
    let size: Int64
    let modified: Date
    let identity: FileIdentity?

    var filename: String { source.lastPathComponent }
    var isMovable: Bool { destination != nil }
    var displayCategory: String {
        if let destination, [.projects, .school, .custom].contains(category) {
            return destination.deletingLastPathComponent().lastPathComponent
        }
        return category.rawValue
    }
}

struct FileIdentity: Hashable {
    let volume: dev_t
    let file: ino_t
    let size: off_t
    let changeSeconds: time_t
    let changeNanoseconds: Int

    init?(_ url: URL) {
        var info = stat()
        let found = url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return false }
            return lstat(path, &info) == 0
        }
        guard found, [S_IFREG, S_IFDIR].contains(info.st_mode & S_IFMT) else { return nil }
        volume = info.st_dev
        file = info.st_ino
        size = info.st_size
        changeSeconds = info.st_ctimespec.tv_sec
        changeNanoseconds = info.st_ctimespec.tv_nsec
    }
}

enum DeletionTier: String, CaseIterable, Identifiable {
    case veryLikelySafe = "very likely safe"
    case probablySafe = "probably safe"
    case manualReview = "manual review"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .veryLikelySafe: "Very Likely Safe"
        case .probablySafe: "Probably Safe"
        case .manualReview: "Manual Review"
        }
    }

    var sortRank: Int {
        switch self {
        case .veryLikelySafe: 0
        case .probablySafe: 1
        case .manualReview: 2
        }
    }
}

struct DeletionCandidate: Identifiable, Hashable {
    let id = UUID()
    let path: URL
    let size: Int64
    let tier: DeletionTier
    let reason: String
    let recommendedAction: String
    let keepHint: String
    let identity: FileIdentity?
    var duplicate: DuplicateEvidence?

    var filename: String { path.lastPathComponent }
}

struct DuplicateEvidence: Hashable {
    let keeper: URL
    let hash: String
}

struct AppLeftoverCandidate: Identifiable, Hashable {
    let id = UUID()
    let path: URL
    let size: Int64
    let tier: DeletionTier
    let reason: String
    let evidence: String
    let identity: FileIdentity?

    var filename: String { path.lastPathComponent }
}

struct QuarantinedAppLeftover: Identifiable, Hashable {
    var id: String { quarantinePath.path }
    let quarantinePath: URL
    let originalPath: URL
    let size: Int64
    let tier: DeletionTier
    let identity: FileIdentity?

    var filename: String { originalPath.lastPathComponent }
}

struct OperationSummary {
    var title: String
    var scanned: Int = 0
    var moved: Int = 0
    var skipped: Int = 0
    var conflicts: Int = 0
    var errors: Int = 0
    var message: String = ""
    var logURL: URL?
}

struct LogEntry: Identifiable {
    let id = UUID()
    let date: Date
    let message: String
}

extension Int64 {
    var cleanupCrewSizeString: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}

extension URL {
    func child(_ components: String...) -> URL {
        components.reduce(self) { partial, component in
            partial.appendingPathComponent(component, isDirectory: false)
        }
    }

    // Directory enumeration expands the system links /var and /tmp even if the picker doesn't.
    // Do not resolve any other links when checking a folder boundary.
    var localPath: String {
        let value = path
        if value == "/var" || value.hasPrefix("/var/") || value == "/tmp" || value.hasPrefix("/tmp/") {
            return "/private" + value
        }
        return value
    }

    var localComponents: [String] { (localPath as NSString).pathComponents }

    func relativePath(from root: URL) -> String {
        let rootComponents = root.localComponents
        let components = localComponents
        guard components.starts(with: rootComponents) else { return lastPathComponent }
        return components.dropFirst(rootComponents.count).joined(separator: "/")
    }
}
