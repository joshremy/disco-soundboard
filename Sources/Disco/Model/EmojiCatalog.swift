import Foundation

/// Every emoji, in Apple's emoji-picker order and categories, with names for searching.
/// Built from Unicode's emoji-test.txt (see Vendor/unicode-emoji), then trimmed to the emoji
/// this Mac can actually draw.
enum EmojiCatalog {
    struct Entry: Hashable {
        let emoji: String
        let name: String
    }

    struct Group: Identifiable {
        let name: String
        let entries: [Entry]
        var id: String { name }
    }

    static let listFile = "emoji-list.txt"

    static let groups: [Group] = {
        guard let url = resourceURL(listFile), let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let supported = supportedEmoji()
        var groups: [Group] = []
        var currentName: String?
        var current: [Entry] = []
        func flush() {
            if let currentName, !current.isEmpty { groups.append(Group(name: currentName, entries: current)) }
            current = []
        }
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            if line.hasPrefix("# ") {
                flush()
                currentName = String(line.dropFirst(2))
                continue
            }
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let emoji = String(parts[0])
            if let supported, !supported.contains(stripVariation(emoji)) { continue }
            current.append(Entry(emoji: emoji, name: String(parts[1])))
        }
        flush()
        return groups
    }()

    static var count: Int { groups.reduce(0) { $0 + $1.entries.count } }

    /// Emoji whose name (or category) contains every word of the query.
    static func search(_ query: String, limit: Int = 400) -> [Entry] {
        let words = query.lowercased().split(whereSeparator: { $0 == " " || $0 == "_" }).map(String.init)
        guard !words.isEmpty else { return [] }
        var results: [Entry] = []
        for group in groups {
            let groupName = group.name.lowercased()
            for entry in group.entries {
                let haystack = entry.name.lowercased() + " " + groupName
                if words.allSatisfy({ haystack.contains($0) }) {
                    results.append(entry)
                    if results.count >= limit { return results }
                }
            }
        }
        return results
    }

    // MARK: Helpers

    static func resourceURL(_ name: String) -> URL? {
        var folders: [URL] = []
        if let resources = Bundle.main.resourceURL { folders.append(resources) }
        if let env = ProcessInfo.processInfo.environment["DISCO_RESOURCES"] { folders.append(URL(fileURLWithPath: env)) }
        folders.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Vendor/unicode-emoji"))
        return folders.map { $0.appendingPathComponent(name) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Emoji this Mac knows (from the names macOS ships for its emoji picker), or nil if that
    /// list isn't available — then everything is shown.
    private static func supportedEmoji() -> Set<String>? {
        let path = "/System/Library/PrivateFrameworks/CoreEmoji.framework/Versions/A/Resources/en.lproj/AppleName.strings"
        guard let names = NSDictionary(contentsOfFile: path) as? [String: String], names.count > 1000 else { return nil }
        return Set(names.keys.map(stripVariation))
    }

    /// Drops the invisible "show as emoji" selector so ☕ and ☕️ compare equal.
    private static func stripVariation(_ emoji: String) -> String {
        String(String.UnicodeScalarView(emoji.unicodeScalars.filter { $0.value != 0xFE0F }))
    }
}
