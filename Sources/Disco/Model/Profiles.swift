import Foundation

enum ProfileError: LocalizedError {
    case invalidName
    case exists(String)
    case lastProfile
    case unreadable(String, String)
    case notFound(String)

    var errorDescription: String? {
        switch self {
        case .invalidName: return "Give the profile a name."
        case .exists(let name): return "There's already a profile called “\(name)”."
        case .lastProfile: return "Disco needs at least one profile. Create another one first."
        case .unreadable(let name, let reason): return "The profile “\(name)” couldn't be read. \(reason)"
        case .notFound(let name): return "There's no profile called “\(name)”."
        }
    }
}

/// Profile files in Disco/Profiles: one "<name>.discoprofile" per profile. The file name is
/// the profile's name, so profiles can also be copied, backed up or renamed in Finder.
struct ProfileStore {
    static let fileExtension = "discoprofile"
    let folder: URL

    init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// Every profile, sorted the way Finder sorts names.
    func names() -> [String] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension.lowercased() == Self.fileExtension }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func url(for name: String) -> URL {
        folder.appendingPathComponent(name).appendingPathExtension(Self.fileExtension)
    }

    /// The stored spelling of a profile name, matched ignoring case (as the Mac's disk does).
    func existing(_ name: String) -> String? {
        names().first { $0.compare(name, options: [.caseInsensitive]) == .orderedSame }
    }

    func read(_ name: String) throws -> ProfileDocument {
        let data: Data
        do { data = try Data(contentsOf: url(for: name)) } catch { throw ProfileError.notFound(name) }
        do { return try Self.decode(data) } catch { throw ProfileError.unreadable(name, error.localizedDescription) }
    }

    func write(_ document: ProfileDocument, as name: String) throws {
        try Self.writeSafely(try Self.encode(document), to: url(for: name))
    }

    func rename(_ old: String, to new: String) throws {
        let fm = FileManager.default
        if old.compare(new, options: .caseInsensitive) == .orderedSame {
            // A change of case only: go via a temporary name (the disk ignores case).
            let temp = folder.appendingPathComponent(".renaming-\(UUID().uuidString)")
            try fm.moveItem(at: url(for: old), to: temp)
            try fm.moveItem(at: temp, to: url(for: new))
        } else {
            try fm.moveItem(at: url(for: old), to: url(for: new))
        }
    }

    /// Moves a profile to the Trash (or, if there's no Trash, a "Deleted Profiles" folder
    /// next to Profiles) so a deletion can always be recovered.
    func remove(_ name: String) throws {
        let fm = FileManager.default
        let file = url(for: name)
        do {
            try fm.trashItem(at: file, resultingItemURL: nil)
        } catch {
            let deleted = folder.deletingLastPathComponent().appendingPathComponent("Deleted Profiles", isDirectory: true)
            try fm.createDirectory(at: deleted, withIntermediateDirectories: true)
            let stamp = Int(Date().timeIntervalSince1970)
            try fm.moveItem(at: file, to: deleted.appendingPathComponent("\(name) \(stamp).\(Self.fileExtension)"))
        }
    }

    /// `base`, or "base 2", "base 3"… — whichever isn't taken.
    func uniqueName(_ base: String) -> String {
        guard existing(base) != nil else { return base }
        var number = 2
        while existing("\(base) \(number)") != nil { number += 1 }
        return "\(base) \(number)"
    }

    /// A name that's safe as a file name: trimmed, no slashes or colons, not hidden, not too
    /// long. Nil if nothing's left.
    static func cleanName(_ raw: String) -> String? {
        var name = raw.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        name = name.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        while name.hasPrefix(".") { name.removeFirst() }
        name = String(name.prefix(80)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    static func decode(_ data: Data) throws -> ProfileDocument {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(ProfileDocument.self, from: data)
    }

    static func encode(_ document: ProfileDocument) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(document)
    }

    /// Writes to a temporary file beside `url`, then swaps it in, so a crash mid-save never
    /// leaves a half-written file.
    static func writeSafely(_ data: Data, to url: URL) throws {
        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).saving")
        do {
            try data.write(to: temp)
            if Foundation.rename(temp.path, url.path) != 0 { try data.write(to: url) }
        } catch {
            try? FileManager.default.removeItem(at: temp)
            try data.write(to: url)
        }
    }
}
