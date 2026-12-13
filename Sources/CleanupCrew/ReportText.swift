import Foundation

enum ReportText {
    /// Keep paths readable on one line, including the actual extension. Preserve ordinary RTL text.
    static func visible(_ value: String) -> String {
        var result = ""
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0...31, 127...159, 0x061C, 0x200E...0x200F, 0x2028...0x202E, 0x2066...0x2069, 0xFEFF:
                result += "\\u{\(String(scalar.value, radix: 16, uppercase: true))}"
            default:
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    static func csvCell(_ value: String) -> String {
        let text = visible(value)
        let first = text.unicodeScalars.first { !$0.properties.isWhitespace }
        let prefix = first.map { "=+-@＝＋－＠".unicodeScalars.contains($0) } == true ? "\t" : ""
        return "\"\(prefix)\(text.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    /// Use a code span longer than any run of backticks in the filename.
    static func markdownCode(_ value: String) -> String {
        let text = visible(value)
        var fence = "`"
        while text.contains(fence) { fence.append("`") }
        return "\(fence) \(text) \(fence)"
    }
}

/// Flush in chunks so a large report never needs a second, joined copy in memory.
struct ReportWriter {
    private let handle: FileHandle
    private var buffer = Data()

    init(_ url: URL) throws {
        handle = try SafeFiles.createFile(url)
    }

    mutating func append(_ text: String) throws {
        buffer.append(contentsOf: text.utf8)
        if buffer.count >= 64 * 1024 { try flush() }
    }

    private mutating func flush() throws {
        try handle.write(contentsOf: buffer)
        buffer.removeAll(keepingCapacity: true)
    }

    mutating func finish() throws {
        try flush()
        try handle.close()
    }
}
