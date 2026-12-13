import Darwin
import Foundation

/// All app-created files start private. Never resolve a user-controlled link to read, write or move data.
enum SafeFiles {
    private static func path(_ url: URL) throws -> String {
        guard url.isFileURL, !url.pathComponents.contains(".."), !url.path.utf8.contains(0) else {
            throw CleanupError.unsafeSortPath(url)
        }
        return url.localPath
    }

    private static func failure(_ code: Int32 = errno) -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }

    /// Check the closest existing ancestor. When creating, anchor each mkdir to its open parent.
    private static func directory(_ url: URL, create: Bool) throws -> FileHandle {
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC
        let descriptor = open(try path(url), flags)
        if descriptor >= 0 { return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true) }
        guard errno == ENOENT, url.pathComponents.count > 1 else { throw CleanupError.unsafeSortPath(url) }
        let parent = try directory(url.deletingLastPathComponent(), create: create)
        guard create else { return parent }
        let name = url.lastPathComponent
        guard mkdirat(parent.fileDescriptor, name, 0o700) == 0 || errno == EEXIST else { throw failure() }
        let child = openat(parent.fileDescriptor, name, flags)
        guard child >= 0 else { throw CleanupError.unsafeSortPath(url) }
        return FileHandle(fileDescriptor: child, closeOnDealloc: true)
    }

    static func validateDirectory(_ url: URL, under root: URL) throws {
        guard url.localComponents.starts(with: root.localComponents) else { throw CleanupError.unsafeSortPath(url) }
        try directory(url, create: false).close()
    }

    static func createDirectory(_ url: URL) throws {
        try directory(url, create: true).close()
    }

    static func createFile(_ url: URL) throws -> FileHandle {
        let descriptor = open(try path(url), O_WRONLY | O_CLOEXEC | O_CREAT | O_EXCL | O_NOFOLLOW_ANY, 0o600)
        guard descriptor >= 0 else { throw failure() }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }

    static func writeNew(_ data: Data, to url: URL) throws {
        let handle = try createFile(url)
        try handle.write(contentsOf: data)
        try handle.close()
    }

    static func regularFile(_ url: URL, limit: Int64) throws -> FileHandle {
        let fd = open(try path(url), O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard fd >= 0 else { throw failure() }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= limit else {
            try handle.close()
            throw CocoaError(.fileReadCorruptFile)
        }
        return handle
    }

    static func read(_ url: URL, limit: Int) throws -> Data {
        let handle = try regularFile(url, limit: Int64(limit))
        defer { try? handle.close() }
        var data = Data()
        while let chunk = try handle.read(upToCount: min(64 * 1024, limit + 1 - data.count)), !chunk.isEmpty {
            data.append(chunk)
            guard data.count <= limit else { throw CocoaError(.fileReadTooLarge) }
        }
        return data
    }

    /// A single same-volume rename. No fallback to a copy followed by removal.
    static func move(_ source: URL, to destination: URL, expected: FileIdentity?) throws {
        guard let expected, FileIdentity(source) == expected else { throw CocoaError(.fileReadUnknown) }
        let flags = UInt32(RENAME_EXCL | RENAME_NOFOLLOW_ANY)
        guard renamex_np(try path(source), try path(destination), flags) == 0 else { throw failure() }
    }

    /// Only an explicit rule edit can replace a file. Stage it privately in the same directory.
    static func saveProfile(_ data: Data, to url: URL, replacing identity: FileIdentity?) throws {
        let staging = url.deletingLastPathComponent().appendingPathComponent(".rules-\(UUID().uuidString).json")
        try writeNew(data, to: staging)
        guard FileIdentity(url) == identity else { throw RuleStore.StoreError.changed }
        let flags = UInt32(RENAME_NOFOLLOW_ANY | (identity == nil ? RENAME_EXCL : 0))
        guard renamex_np(try path(staging), try path(url), flags) == 0 else { throw failure() }
    }
}
