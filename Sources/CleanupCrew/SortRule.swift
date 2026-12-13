import CoreServices
import Foundation

enum RuleGroup: String, CaseIterable, Identifiable, Codable, Sendable {
    case project = "Projects"
    case subject = "School"
    case custom = "My Folders"

    var id: String { rawValue }
}

struct SortRule: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var enabled = true
    var group: RuleGroup = .project
    var folder = ""
    var phrases: [String] = []
    var extensions: [String] = []
    var domains: [String] = []
    var start: Date?
    var end: Date?

    private struct InvalidRule: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    func validated() throws -> SortRule {
        var rule = self
        rule.folder = folder.trimmingCharacters(in: .whitespaces)
        let reserved = ["codex sort", "_cleanupcrew logs", "_delete review", "start here.txt"]
        guard !rule.folder.isEmpty, !rule.folder.hasPrefix("."), rule.folder.utf8.count <= 255,
              !reserved.contains(rule.folder.lowercased()),
              rule.folder.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil,
              !rule.folder.contains(where: { "/\\:".contains($0) }) else {
            throw InvalidRule("Choose one visible folder name without path separators or reserved names.")
        }

        rule.phrases = phrases.map { $0.trimmingCharacters(in: .whitespaces) }
        for phrase in rule.phrases {
            guard phrase.contains(where: { $0.isLetter || $0.isNumber }),
                  phrase.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil else {
                throw InvalidRule("Each filename phrase needs a letter or number and must fit on one line.")
            }
        }
        rule.extensions = try extensions.map { value in
            var ext = value.trimmingCharacters(in: .whitespaces).lowercased()
            if ext.hasPrefix(".") { ext.removeFirst() }
            guard !ext.isEmpty, ext.allSatisfy({ $0.isLetter || $0.isNumber || "-_+".contains($0) }) else {
                throw InvalidRule("Enter individual file extensions such as pdf or jpg.")
            }
            return ext
        }
        rule.domains = try domains.map { value in
            var domain = value.trimmingCharacters(in: .whitespaces).lowercased()
            if domain.hasSuffix(".") { domain.removeLast() }
            let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
            guard labels.count > 1, domain.utf8.count <= 253,
                  labels.allSatisfy({ label in
                      (1...63).contains(label.count) && label.first != "-" && label.last != "-" &&
                      label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
                  }) else {
                throw InvalidRule("Enter a website domain such as example.com without a URL or path.")
            }
            return domain
        }
        rule.start = start.map(\.startOfMinute)
        rule.end = end.map(\.startOfMinute)
        if let start = rule.start, let end = rule.end, end < start {
            throw InvalidRule("The end must be at or after the start.")
        }
        guard !phrases.isEmpty || !extensions.isEmpty || !domains.isEmpty || start != nil || end != nil else {
            throw InvalidRule("Add at least one condition for this folder.")
        }
        return rule
    }
}

private extension Date {
    var startOfMinute: Date {
        Date(timeIntervalSinceReferenceDate: (timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }
}

enum RuleMatch: Equatable, Sendable {
    case folder(RuleGroup, String, String)
    case review(String)
}

struct DownloadMetadata: Sendable {
    var hosts: [String] = []
    var date: Date?
    var usedDateAdded = false

    static func read(_ url: URL, includeHosts: Bool = true, includeDate: Bool = true) -> Self {
        let item = MDItemCreateWithURL(nil, url as CFURL)
        var download = DownloadMetadata()
        if includeHosts, let item,
           let sources = MDItemCopyAttribute(item, kMDItemWhereFroms) as? [String] {
            download.hosts = webHosts(from: sources)
        }
        if includeDate {
            if let item {
                let value = MDItemCopyAttribute(item, kMDItemDownloadedDate)
                download.date = (value as? Date) ?? (value as? [Date])?.max()
            }
            if download.date == nil {
                download.date = try? url.resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate
                download.usedDateAdded = true
            }
        }
        return download
    }

    static func webHosts(from sources: [String]) -> [String] {
        var hosts: [String] = []
        for source in sources {
            guard let origin = URL(string: source), let scheme = origin.scheme?.lowercased(),
                  scheme == "http" || scheme == "https", let host = origin.host?.lowercased(),
                  !host.isEmpty, !hosts.contains(host) else { continue }
            hosts.append(host)
        }
        return hosts
    }
}

struct RuleMatcher: Sendable {
    private struct CompiledRule: Sendable {
        let rule: SortRule
        let phrases: [String]
    }

    private let rules: [CompiledRule]
    private let requiresHosts: Bool
    private let requiresDate: Bool

    init(rules: [SortRule]) throws {
        let compiled = try rules.filter(\.enabled).map { raw in
            let rule = try raw.validated()
            return CompiledRule(rule: rule, phrases: rule.phrases.map { Self.words($0).joined() })
        }
        self.rules = compiled
        self.requiresHosts = compiled.contains { !$0.rule.domains.isEmpty }
        self.requiresDate = compiled.contains { $0.rule.start != nil || $0.rule.end != nil }
    }

    func match(_ url: URL) -> RuleMatch? {
        match(url) {
            DownloadMetadata.read(url, includeHosts: requiresHosts, includeDate: requiresDate)
        }
    }

    func match(_ url: URL, host: String?, downloadedAt: Date?) -> RuleMatch? {
        match(url) { DownloadMetadata(hosts: host.map { [$0.lowercased()] } ?? [], date: downloadedAt) }
    }

    private func match(_ url: URL, metadata: () -> DownloadMetadata) -> RuleMatch? {
        guard !rules.isEmpty else { return nil }
        let ext = url.pathExtension.lowercased()
        let words = Self.words(url.deletingPathExtension().lastPathComponent)
        var download: DownloadMetadata?
        var result: RuleMatch?
        for compiled in rules {
            let rule = compiled.rule
            var reasons: [String] = []
            if !rule.extensions.isEmpty {
                guard rule.extensions.contains(ext) else { continue }
                reasons.append(".\(ext)")
            }
            if !compiled.phrases.isEmpty {
                guard let index = compiled.phrases.firstIndex(where: { Self.contains($0, in: words) }) else { continue }
                reasons.append("filename “\(rule.phrases[index])”")
            }
            if download == nil && (!rule.domains.isEmpty || rule.start != nil || rule.end != nil) {
                download = metadata()
            }
            if !rule.domains.isEmpty {
                guard let domain = rule.domains.first(where: { domain in
                    download?.hosts.contains { $0 == domain || $0.hasSuffix("." + domain) } == true
                }) else { continue }
                reasons.append("source \(domain)")
            }
            if rule.start != nil || rule.end != nil {
                guard let date = download?.date else { continue }
                if let start = rule.start, date < start { continue }
                if let end = rule.end, date.startOfMinute > end { continue }
                let label = download?.usedDateAdded == true ? "added" : "downloaded"
                reasons.append("\(label) \(date.formatted(date: .abbreviated, time: .shortened))")
            }
            if case let .folder(group, folder, _) = result {
                if group == rule.group && folder == rule.folder { continue }
                return .review("Two rules matched \(group.rawValue)/\(folder) and \(rule.group.rawValue)/\(rule.folder).")
            }
            let reason = "Matched \(rule.folder) by \(reasons.joined(separator: ", "))."
            result = .folder(rule.group, rule.folder, reason)
        }
        return result
    }

    private static func words(_ text: String) -> [String] {
        let folded = text.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        var words: [String] = []
        var token = ""
        for index in folded.indices {
            let character = folded[index]
            let after = folded.index(after: index)
            let startsWord = character.isUppercase && (token.last?.isLowercase == true ||
                (token.last?.isUppercase == true && after < folded.endIndex && folded[after].isLowercase))
            let separator = !character.isLetter && !character.isNumber
            if (startsWord || separator) && !token.isEmpty {
                words.append(token.lowercased())
                token = ""
            }
            if !separator { token.append(character) }
        }
        if !token.isEmpty { words.append(token.lowercased()) }
        return words
    }

    private static func contains(_ phrase: String, in words: [String]) -> Bool {
        for start in words.indices {
            var remaining = phrase[...]
            for word in words[start...] {
                guard remaining.hasPrefix(word) else { break }
                remaining = remaining.dropFirst(word.count)
                if remaining.isEmpty { return true }
            }
        }
        return false
    }
}
