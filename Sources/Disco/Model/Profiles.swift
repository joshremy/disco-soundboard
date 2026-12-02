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
        try makeDecoder().decode(ProfileDocument.self, from: data)
    }

    static func encode(_ document: ProfileDocument) throws -> Data {
        try makeEncoder().encode(document)
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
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

// MARK: - Exported profiles with their audio

/// An exported profile that carries its sounds: the profile, the Library sounds its buttons
/// play, and each one's audio, in a single `.discoprofile` file. Import it on another Mac
/// and the sounds are added to that Library — nothing to download or find again.
///
/// Layout (integers are little-endian):
///   "DISCOPKG"                  8 bytes
///   UInt32 format version       (1)
///   UInt64 manifest length      followed by that many bytes of JSON (`Manifest`)
///   each sound's audio file, back to back, in manifest order (`Entry.size` bytes each)
///
/// The audio is stored as-is (no compression or encoding), so writing and reading stream
/// straight from disk to disk. Profiles in Disco's own Profiles folder stay plain JSON, and
/// plain-JSON `.discoprofile` files (buttons only, from older versions) still import.
enum ProfilePackage {
    static let magic = Data("DISCOPKG".utf8)
    static let formatVersion: UInt32 = 1
    private static let chunkSize = 1 << 20

    struct Entry: Codable {
        var item: LibraryItem
        /// Length of this sound's audio in the file, in bytes.
        var size: UInt64
    }

    struct Manifest: Codable {
        var profile: ProfileDocument
        var sounds: [Entry]
    }

    enum Problem: LocalizedError {
        case damaged
        case newer

        var errorDescription: String? {
            switch self {
            case .damaged: return "It's damaged or incomplete — try exporting it again."
            case .newer: return "It was exported by a newer version of Disco. Update Disco to import it."
            }
        }
    }

    /// True if the file is a profile with its sounds (rather than a plain-JSON profile).
    static func isPackage(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: magic.count)) == magic
    }

    /// Writes `profile` and the audio of `sounds` (a Library sound and its playable file) to
    /// `url`, via a temporary file so a failure never leaves half a file behind.
    static func write(profile: ProfileDocument, sounds: [(item: LibraryItem, file: URL)], to url: URL) throws {
        let fm = FileManager.default
        var entries: [Entry] = []
        for sound in sounds {
            let attributes = try fm.attributesOfItem(atPath: sound.file.path)
            let size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
            var item = sound.item
            // Only the file itself travels (not any Replace File subfolder).
            item.mediaFile = sound.file.lastPathComponent
            entries.append(Entry(item: item, size: size))
        }
        let manifest = try ProfileStore.makeEncoder().encode(Manifest(profile: profile, sounds: entries))

        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).saving")
        try? fm.removeItem(at: temp)
        guard fm.createFile(atPath: temp.path, contents: nil) else { throw CocoaError(.fileWriteNoPermission) }
        do {
            let output = try FileHandle(forWritingTo: temp)
            defer { try? output.close() }
            var header = magic
            header.appendInteger(formatVersion)
            header.appendInteger(UInt64(manifest.count))
            try output.write(contentsOf: header)
            try output.write(contentsOf: manifest)
            for (entry, sound) in zip(entries, sounds) {
                let input = try FileHandle(forReadingFrom: sound.file)
                defer { try? input.close() }
                try copy(entry.size, from: input, to: output)
            }
        } catch {
            try? fm.removeItem(at: temp)
            throw error
        }
        if Foundation.rename(temp.path, url.path) != 0 {
            try? fm.removeItem(at: temp)
            throw CocoaError(.fileWriteUnknown)
        }
    }

    /// Reads a package's profile, and unpacks the audio of the sounds it needs into
    /// `staging/<id>/` — except sounds `skipping` contains (already in this Library).
    /// Returns the profile and the Library sounds that were unpacked.
    static func read(_ url: URL, unpackingInto staging: URL, skipping known: Set<UUID>) throws
        -> (profile: ProfileDocument, unpacked: [LibraryItem]) {
        let fm = FileManager.default
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        guard (try? input.read(upToCount: magic.count)) == magic else { throw Problem.damaged }
        guard try readInteger(input, as: UInt32.self) <= formatVersion else { throw Problem.newer }
        let length = try readInteger(input, as: UInt64.self)
        guard length > 0, length < 64 << 20, let data = try input.read(upToCount: Int(length)), data.count == Int(length)
        else { throw Problem.damaged }
        let manifest: Manifest
        do { manifest = try ProfileStore.makeDecoder().decode(Manifest.self, from: data) } catch { throw Problem.damaged }

        let used = Set(manifest.profile.sounds.map(\.sourceID))
        var handled = known
        var unpacked: [LibraryItem] = []
        for entry in manifest.sounds {
            let id = entry.item.id
            guard used.contains(id), !handled.contains(id) else {
                try skip(entry.size, in: input)
                continue
            }
            handled.insert(id)
            let folder = staging.appendingPathComponent(id.uuidString, isDirectory: true)
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            // A fixed name (keeping a plain extension) rather than whatever the file says.
            let ext = (entry.item.mediaFile as NSString).pathExtension
            let plainExt = !ext.isEmpty && ext.count <= 8 && ext.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) })
            let name = "audio." + (plainExt ? ext : "caf")
            let file = folder.appendingPathComponent(name)
            guard fm.createFile(atPath: file.path, contents: nil) else { throw CocoaError(.fileWriteNoPermission) }
            let output = try FileHandle(forWritingTo: file)
            defer { try? output.close() }
            try copy(entry.size, from: input, to: output)
            var item = entry.item
            item.mediaFile = name
            item.addedAt = Date()
            unpacked.append(item)
        }
        return (manifest.profile, unpacked)
    }

    /// Copies exactly `count` bytes; a source that ends early means a damaged file.
    private static func copy(_ count: UInt64, from input: FileHandle, to output: FileHandle) throws {
        var remaining = count
        while remaining > 0 {
            let chunk = try input.read(upToCount: Int(min(remaining, UInt64(chunkSize)))) ?? Data()
            guard !chunk.isEmpty else { throw Problem.damaged }
            try output.write(contentsOf: chunk)
            remaining -= UInt64(chunk.count)
        }
    }

    private static func skip(_ count: UInt64, in input: FileHandle) throws {
        let (target, overflow) = try input.offset().addingReportingOverflow(count)
        guard !overflow else { throw Problem.damaged }
        try input.seek(toOffset: target)
    }

    private static func readInteger<T: FixedWidthInteger>(_ input: FileHandle, as type: T.Type) throws -> T {
        let size = MemoryLayout<T>.size
        guard let data = try input.read(upToCount: size), data.count == size else { throw Problem.damaged }
        var value: T = 0
        for (index, byte) in data.enumerated() { value |= T(byte) << (8 * index) }
        return value
    }
}

private extension Data {
    mutating func appendInteger<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: Array($0)) }
    }
}
