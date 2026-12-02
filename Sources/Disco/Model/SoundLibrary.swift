import Foundation
import Observation

/// The Library (audio files) and the buttons that play them, plus grid settings.
/// Stored in ~/Library/Application Support/Disco/:
/// - Library.json — the Library sounds, shared by every profile. Each sound's audio is
///   copied into Media/<id>/, so Disco never plays the original file.
/// - Profiles/<name>.discoprofile — one per profile: its buttons (keys, pads and every
///   button's settings) and grid size. `sounds` and the grid size are the open profile's.
///
/// Rules for buttons:
/// - A button lives on a grid pad, a key, or both. One with neither is removed.
/// - Moving keys or pads never silently deletes a button: if a button is bumped off its
///   only key, it's given a free grid pad instead.
///
/// Undo: every change records the board as it was just before, so it can be undone and
/// redone. Audio for removed or replaced sounds stays on disk until the next launch (when
/// unused media is cleaned up), so undoing a removal brings the sound back intact.
@MainActor
@Observable
final class SoundLibrary {
    /// Library sounds (one per imported audio file).
    private(set) var items: [LibraryItem] = []
    /// Buttons on the keyboard and grid.
    private(set) var sounds: [Sound] = []
    var gridColumns: Int = 8 {
        willSet { if newValue != gridColumns { recordUndo("Change Grid Size", coalesce: "grid") } }
        didSet { if gridColumns != oldValue { changed() } }
    }
    var gridRows: Int = 4 {
        willSet { if newValue != gridRows { recordUndo("Change Grid Size", coalesce: "grid") } }
        didSet { if gridRows != oldValue { changed() } }
    }
    /// Set if Library.json existed but couldn't be read (a backup is kept).
    private(set) var loadError: String?
    /// The open profile (its file name) and every profile, sorted.
    private(set) var activeProfile = "Main"
    private(set) var profileNames: [String] = []

    /// Names for the Edit menu: "Undo Remove Button", "Redo Add Sound".
    private(set) var undoActionName: String?
    private(set) var redoActionName: String?

    @ObservationIgnored let rootFolder: URL
    @ObservationIgnored let mediaFolder: URL
    @ObservationIgnored let profiles: ProfileStore
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var isLoading = false
    /// Bumped on every change, so the web remote knows when to reload.
    @ObservationIgnored private(set) var revision = 0

    // Undo history
    private struct Snapshot {
        var items: [LibraryItem]
        var sounds: [Sound]
        var gridColumns: Int
        var gridRows: Int
    }
    private struct UndoStep {
        var name: String
        var before: Snapshot
    }
    @ObservationIgnored private var undoStack: [UndoStep] = []
    @ObservationIgnored private var redoStack: [UndoStep] = []
    @ObservationIgnored private var restoring = false
    @ObservationIgnored private var coalesceKey: String?
    @ObservationIgnored private var lastRecorded = Date.distantPast
    @ObservationIgnored private var groupDepth = 0
    @ObservationIgnored private var groupName: String?
    @ObservationIgnored private var groupRecorded = false
    private let undoLimit = 200

    init(rootFolder: URL? = nil) {
        let fm = FileManager.default
        let override = ProcessInfo.processInfo.environment["DISCO_LIBRARY_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        let base = rootFolder ?? override ?? {
            let support = (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
                ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
            return support.appendingPathComponent("Disco", isDirectory: true)
        }()
        self.rootFolder = base
        self.mediaFolder = base.appendingPathComponent("Media", isDirectory: true)
        self.profiles = ProfileStore(folder: base.appendingPathComponent("Profiles", isDirectory: true))
        try? fm.createDirectory(at: mediaFolder, withIntermediateDirectories: true)
    }

    static let defaultProfileName = "Main"

    var libraryURL: URL { rootFolder.appendingPathComponent("Library.json") }

    // MARK: Persistence

    func load() {
        isLoading = true
        defer { isLoading = false }
        var wantedProfile: String?
        var legacyBoard: ProfileDocument?
        if let data = try? Data(contentsOf: libraryURL) {
            do {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                // Keep a copy of a board saved by an older Disco before it's converted.
                struct VersionProbe: Decodable { var version: Int? }
                let savedVersion = (try? decoder.decode(VersionProbe.self, from: data))?.version ?? 1
                if savedVersion < BoardDocument.currentVersion {
                    let backup = rootFolder.appendingPathComponent("Library-v\(savedVersion)-backup.json")
                    if !FileManager.default.fileExists(atPath: backup.path) {
                        try? data.write(to: backup)
                    }
                }
                let document = try decoder.decode(BoardDocument.self, from: data)
                items = document.library
                wantedProfile = document.activeProfile
                if savedVersion < 3 {
                    // From before profiles: that board becomes the first profile.
                    legacyBoard = ProfileDocument(name: Self.defaultProfileName, gridColumns: document.gridColumns,
                                                  gridRows: document.gridRows, sounds: document.sounds)
                }
                removeUnusedMedia()
            } catch {
                loadError = error.localizedDescription
                let backup = rootFolder.appendingPathComponent("Library-unreadable-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.copyItem(at: libraryURL, to: backup)
            }
        }

        // (An old-format file with no buttons next to existing profiles was rewritten by an
        // older Disco; there's nothing to convert, so don't add an empty profile.)
        if var board = legacyBoard, !(board.sounds.isEmpty && !profiles.names().isEmpty) {
            let name = profiles.uniqueName(Self.defaultProfileName)
            board.name = name
            try? profiles.write(board, as: name)
            wantedProfile = name
        }
        if profiles.names().isEmpty {
            try? profiles.write(ProfileDocument(name: Self.defaultProfileName), as: Self.defaultProfileName)
        }
        profileNames = profiles.names()
        activeProfile = wantedProfile.flatMap(profiles.existing) ?? profileNames.first ?? Self.defaultProfileName
        do {
            apply(try profiles.read(activeProfile))
        } catch {
            // Keep the unreadable file (as a backup Disco won't list) and start it empty.
            let file = profiles.url(for: activeProfile)
            let backup = file.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970))")
            try? FileManager.default.copyItem(at: file, to: backup)
            loadError = loadError ?? error.localizedDescription
        }
        if legacyBoard != nil { save() }   // finish the conversion on disk right away
    }

    /// Puts a profile's buttons and grid on the board.
    private func apply(_ document: ProfileDocument) {
        sounds = document.sounds
        gridColumns = min(16, max(1, document.gridColumns))
        gridRows = min(32, max(1, document.gridRows))
        // Buttons for Library sounds that were removed are dropped — unless the Library
        // itself couldn't be read, when everything would look missing.
        normalize(dropMissing: loadError == nil)
    }

    func save() {
        saveTask?.cancel()
        saveTask = nil
        var document = BoardDocument()
        document.library = items
        document.activeProfile = activeProfile
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(document) {
            try? ProfileStore.writeSafely(data, to: libraryURL)
        }
        try? profiles.write(currentProfileDocument, as: activeProfile)
    }

    private var currentProfileDocument: ProfileDocument {
        ProfileDocument(name: activeProfile, gridColumns: gridColumns, gridRows: gridRows, sounds: sounds)
    }

    private func changed() {
        guard !isLoading else { return }
        revision &+= 1
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.save()
        }
        onChange?()
    }

    /// Repairs anything a hand-edited (or very old) file could contain: buttons pointing
    /// at missing Library sounds, duplicate pads or keys, buttons with nowhere to live.
    private func normalize(dropMissing: Bool = true) {
        let known = Set(items.map(\.id))
        if dropMissing { sounds.removeAll { !known.contains($0.sourceID) } }
        var usedSlots = Set<Int>()
        var usedKeys = Set<UInt16>()
        for i in sounds.indices {
            if let slot = sounds[i].gridIndex, slot < 0 || usedSlots.contains(slot) { sounds[i].gridIndex = nil }
            if let slot = sounds[i].gridIndex { usedSlots.insert(slot) }
            if let key = sounds[i].keyCode {
                if usedKeys.contains(key) || !KeyboardLayout.isAssignable(key) { sounds[i].keyCode = nil } else { usedKeys.insert(key) }
            }
            if let item = item(id: sounds[i].sourceID) { sounds[i].duration = item.duration }
        }
        for i in sounds.indices where sounds[i].gridIndex == nil && sounds[i].keyCode == nil {
            sounds[i].gridIndex = nextFreeGridIndex()
        }
    }

    /// At launch, deletes audio no Library sound uses any more — kept until now so removals
    /// and Replace File could be undone during the last session.
    private func removeUnusedMedia() {
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(at: mediaFolder, includingPropertiesForKeys: nil) else { return }
        var byID: [String: LibraryItem] = [:]
        for item in items { byID[item.id.uuidString] = item }
        for folder in folders {
            guard let item = byID[folder.lastPathComponent] else {
                try? fm.removeItem(at: folder)
                continue
            }
            // Inside a sound's folder keep only its current audio (and its waveform cache).
            let parts = item.mediaFile.split(separator: "/").map(String.init)
            let keep: Set<String> = parts.count > 1 ? [parts[0]] : [item.mediaFile, WaveformBuilder.fileName]
            for child in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            where !keep.contains(child.lastPathComponent) {
                try? fm.removeItem(at: child)
            }
        }
    }

    // MARK: Undo / redo

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    private var snapshot: Snapshot {
        Snapshot(items: items, sounds: sounds, gridColumns: gridColumns, gridRows: gridRows)
    }

    /// Call just before changing the board. Rapid edits with the same `coalesce` key (a
    /// slider drag, typing a name) become one undo step; so does everything inside a group.
    private func recordUndo(_ name: String, coalesce key: String? = nil) {
        guard !isLoading, !restoring else { return }
        let now = Date()
        if groupDepth > 0 {
            if groupRecorded { return }
            groupRecorded = true
        } else if let key, key == coalesceKey, now.timeIntervalSince(lastRecorded) < 1.5 {
            lastRecorded = now
            return
        }
        coalesceKey = groupDepth > 0 ? nil : key
        lastRecorded = now
        undoStack.append(UndoStep(name: groupDepth > 0 ? (groupName ?? name) : name, before: snapshot))
        if undoStack.count > undoLimit { undoStack.removeFirst(undoStack.count - undoLimit) }
        redoStack.removeAll()
        refreshActionNames()
    }

    /// Makes everything until `endUndoGroup()` a single undo step (e.g. importing many files).
    func beginUndoGroup(_ name: String) {
        if groupDepth == 0 {
            groupName = name
            groupRecorded = false
        }
        groupDepth += 1
    }

    func endUndoGroup() {
        groupDepth = max(0, groupDepth - 1)
        if groupDepth == 0 { groupName = nil }
    }

    /// Returns the ids of Library sounds whose audio changed, so callers can refresh waveforms.
    @discardableResult
    func undo() -> Set<UUID>? {
        guard let step = undoStack.popLast() else { return nil }
        redoStack.append(UndoStep(name: step.name, before: snapshot))
        return restore(step.before)
    }

    @discardableResult
    func redo() -> Set<UUID>? {
        guard let step = redoStack.popLast() else { return nil }
        undoStack.append(UndoStep(name: step.name, before: snapshot))
        return restore(step.before)
    }

    private func restore(_ target: Snapshot) -> Set<UUID> {
        let oldMedia = Dictionary(items.map { ($0.id, $0.mediaFile) }, uniquingKeysWith: { a, _ in a })
        restoring = true
        items = target.items
        sounds = target.sounds
        gridColumns = target.gridColumns
        gridRows = target.gridRows
        restoring = false
        coalesceKey = nil
        refreshActionNames()
        changed()
        return Set(items.filter { oldMedia[$0.id] != nil && oldMedia[$0.id] != $0.mediaFile }.map(\.id))
    }

    private func refreshActionNames() {
        undoActionName = undoStack.last?.name
        redoActionName = redoStack.last?.name
    }

    /// Undo history belongs to one profile's buttons, so it's cleared when another opens.
    private func clearUndoHistory() {
        undoStack.removeAll()
        redoStack.removeAll()
        coalesceKey = nil
        refreshActionNames()
    }

    // MARK: Profiles

    /// Saves the open profile, then opens another. Throws (and stays put) if it can't be read.
    func switchProfile(to name: String) throws {
        guard let stored = profiles.existing(name) else { throw ProfileError.notFound(name) }
        guard stored != activeProfile else { return }
        let document = try profiles.read(stored)
        save()
        isLoading = true
        apply(document)
        activeProfile = stored
        isLoading = false
        clearUndoHistory()
        profileNames = profiles.names()
        changed()
    }

    /// Creates a profile — empty, or a copy of the open one's buttons — and opens it.
    @discardableResult
    func createProfile(named raw: String, copyingCurrent: Bool) throws -> String {
        guard let name = ProfileStore.cleanName(raw) else { throw ProfileError.invalidName }
        if let taken = profiles.existing(name) { throw ProfileError.exists(taken) }
        save()
        let document = copyingCurrent
            ? ProfileDocument(name: name, gridColumns: gridColumns, gridRows: gridRows, sounds: sounds)
            : ProfileDocument(name: name, gridColumns: gridColumns, gridRows: gridRows)
        try profiles.write(document, as: name)
        try switchProfile(to: name)
        return name
    }

    @discardableResult
    func renameProfile(_ old: String, to raw: String) throws -> String {
        guard let stored = profiles.existing(old) else { throw ProfileError.notFound(old) }
        guard let name = ProfileStore.cleanName(raw) else { throw ProfileError.invalidName }
        guard name != stored else { return stored }
        if let taken = profiles.existing(name), taken.compare(stored, options: .caseInsensitive) != .orderedSame {
            throw ProfileError.exists(taken)
        }
        let isActive = stored == activeProfile
        if isActive { save() }
        try profiles.rename(stored, to: name)
        profileNames = profiles.names()
        if isActive {
            activeProfile = name
            changed()
        } else {
            revision &+= 1
        }
        return name
    }

    /// Moves a profile to the Trash. Deleting the open one opens another first.
    func deleteProfile(_ name: String) throws {
        guard let stored = profiles.existing(name) else { throw ProfileError.notFound(name) }
        let others = profiles.names().filter { $0 != stored }
        guard let fallback = others.first else { throw ProfileError.lastProfile }
        if stored == activeProfile { try switchProfile(to: fallback) }
        try profiles.remove(stored)
        profileNames = profiles.names()
        revision &+= 1
    }

    /// Adds a profile file (exported from Disco, here or on another Mac) and opens it. Sounds
    /// that come with it and aren't in this Library yet are added to the Library; buttons
    /// whose sounds are in neither are left out. Returns how many sounds were added and how
    /// many buttons were left out.
    func importProfile(from url: URL) throws -> (name: String, added: Int, skipped: Int) {
        let fm = FileManager.default
        let fileName = url.deletingPathExtension().lastPathComponent
        var document: ProfileDocument
        var added: [LibraryItem] = []
        if ProfilePackage.isPackage(url) {
            // Unpack next to Media/ first, so a damaged file adds nothing.
            let staging = mediaFolder.appendingPathComponent(".importing-\(UUID().uuidString)", isDirectory: true)
            defer { try? fm.removeItem(at: staging) }
            do {
                let package = try ProfilePackage.read(url, unpackingInto: staging, skipping: Set(items.map(\.id)))
                document = package.profile
                added = package.unpacked
            } catch let problem as ProfilePackage.Problem {
                throw ProfileError.unreadable(fileName, problem.localizedDescription)
            }
            for item in added {
                let destination = folder(for: item.id)
                // Left over from a removed sound (kept for Undo); the new copy replaces it.
                try? fm.removeItem(at: destination)
                try fm.moveItem(at: staging.appendingPathComponent(item.id.uuidString, isDirectory: true), to: destination)
            }
        } else {
            let data = try Data(contentsOf: url)
            do { document = try ProfileStore.decode(data) } catch {
                throw ProfileError.unreadable(fileName, "It isn't a Disco profile file.")
            }
        }
        let base = ProfileStore.cleanName(fileName) ?? ProfileStore.cleanName(document.name) ?? "Imported Profile"
        let name = profiles.uniqueName(base)
        if !added.isEmpty { items.append(contentsOf: added) }
        let known = Set(items.map(\.id))
        let skipped = document.sounds.filter { !known.contains($0.sourceID) }.count
        document.sounds.removeAll { !known.contains($0.sourceID) }
        document.name = name
        save()
        try profiles.write(document, as: name)
        try switchProfile(to: name)
        return (name, added.count, skipped)
    }

    /// Writes a profile to a file for another Mac (or a backup). With `includingAudio`, the
    /// file also carries the audio of every sound its buttons play, so it works on a Mac that
    /// doesn't have those sounds; without, it's the buttons and settings only. Returns how
    /// many sounds were left out because their audio is missing from this Mac.
    @discardableResult
    func exportProfile(_ name: String, to url: URL, includingAudio: Bool = true) throws -> Int {
        guard let stored = profiles.existing(name) else { throw ProfileError.notFound(name) }
        if stored == activeProfile { save() }
        guard includingAudio else {
            try ProfileStore.writeSafely(try Data(contentsOf: profiles.url(for: stored)), to: url)
            return 0
        }
        let document = try profiles.read(stored)
        var sounds: [(item: LibraryItem, file: URL)] = []
        var seen = Set<UUID>()
        var missing = 0
        for button in document.sounds where seen.insert(button.sourceID).inserted {
            guard let item = self.item(id: button.sourceID) else { continue }
            let file = mediaURL(for: item)
            if FileManager.default.fileExists(atPath: file.path) { sounds.append((item, file)) } else { missing += 1 }
        }
        try ProfilePackage.write(profile: document, sounds: sounds, to: url)
        return missing
    }

    /// Other profiles with buttons for a Library sound, and how many each has.
    func otherProfilesUsing(_ itemID: UUID) -> [(name: String, count: Int)] {
        profiles.names().filter { $0 != activeProfile }.compactMap { name in
            guard let document = try? profiles.read(name) else { return nil }
            let count = document.sounds.filter { $0.sourceID == itemID }.count
            return count > 0 ? (name, count) : nil
        }
    }

    /// Picks up profiles added, renamed or removed outside Disco (e.g. in Finder).
    func refreshProfileNames() {
        let names = profiles.names()
        if names != profileNames { profileNames = names }
    }

    // MARK: Lookup

    func item(id: UUID) -> LibraryItem? { items.first { $0.id == id } }
    func sound(id: UUID) -> Sound? { sounds.first { $0.id == id } }
    func sound(atGrid index: Int) -> Sound? { sounds.first { $0.gridIndex == index } }
    func sound(forKey code: UInt16) -> Sound? { sounds.first { $0.keyCode == code } }
    func sounds(using itemID: UUID) -> [Sound] { orderedSounds.filter { $0.sourceID == itemID } }

    /// Library sounds, alphabetical.
    var sortedItems: [LibraryItem] {
        items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Buttons: grid pads in order, then keyboard-only buttons by key.
    var orderedSounds: [Sound] {
        sounds.sorted { a, b in
            switch (a.gridIndex, b.gridIndex) {
            case let (x?, y?): return x < y
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return (a.keyCode ?? 0) < (b.keyCode ?? 0)
            }
        }
    }

    func folder(for itemID: UUID) -> URL { mediaFolder.appendingPathComponent(itemID.uuidString, isDirectory: true) }
    /// The playable file. `mediaFile` may include a subfolder (audio swapped in by Replace File).
    func mediaURL(for item: LibraryItem) -> URL { folder(for: item.id).appendingPathComponent(item.mediaFile) }

    func mediaURL(for sound: Sound) -> URL {
        if let item = item(id: sound.sourceID) { return mediaURL(for: item) }
        return folder(for: sound.sourceID).appendingPathComponent("missing")
    }

    func isMissing(_ sound: Sound) -> Bool { !FileManager.default.fileExists(atPath: mediaURL(for: sound).path) }

    // MARK: Grid

    /// Cells to draw: at least rows × columns, growing to fit any button placed further down.
    var displayCellCount: Int {
        let columns = max(1, gridColumns)
        let lastUsed = sounds.compactMap(\.gridIndex).max() ?? -1
        let rows = max(gridRows, lastUsed / columns + 1)
        return rows * columns
    }

    func nextFreeGridIndex(from start: Int = 0, excluding extra: Int? = nil) -> Int {
        var used = Set(sounds.compactMap(\.gridIndex))
        if let extra { used.insert(extra) }
        var index = max(0, start)
        while used.contains(index) { index += 1 }
        return index
    }

    /// Puts a button on a grid pad. Whatever was there swaps into the button's old pad
    /// (or, if the button had no pad, moves to the next free one).
    func moveToGrid(_ id: UUID, index: Int) {
        guard let from = sounds.firstIndex(where: { $0.id == id }), index >= 0 else { return }
        let oldIndex = sounds[from].gridIndex
        guard oldIndex != index else { return }
        recordUndo(oldIndex == nil ? "Add to Grid" : "Move Button")
        if let other = sounds.firstIndex(where: { $0.gridIndex == index }) {
            sounds[other].gridIndex = oldIndex ?? nextFreeGridIndex(excluding: index)
        }
        sounds[from].gridIndex = index
        changed()
    }

    /// Takes a button off the grid. A button that isn't on a key is removed instead.
    func removeFromGrid(_ id: UUID) {
        guard let index = sounds.firstIndex(where: { $0.id == id }) else { return }
        recordUndo(sounds[index].keyCode == nil ? "Remove Button" : "Remove from Grid")
        if sounds[index].keyCode == nil {
            sounds.remove(at: index)
        } else {
            sounds[index].gridIndex = nil
        }
        changed()
    }

    // MARK: Keys

    /// Gives a button a key (nil removes it). If another button had that key, it takes this
    /// button's previous key — or, if that leaves it with nowhere to live, a free grid pad.
    /// Removing the key from a keyboard-only button removes the button.
    func assignKey(_ code: UInt16?, to id: UUID) {
        guard let target = sounds.firstIndex(where: { $0.id == id }) else { return }
        let previous = sounds[target].keyCode
        guard previous != code else { return }
        recordUndo(code == nil ? "Remove Shortcut" : "Assign Key")
        if let code, let other = sounds.firstIndex(where: { $0.keyCode == code && $0.id != id }) {
            sounds[other].keyCode = previous
            placeIfHomeless(other)
        }
        sounds[target].keyCode = code
        if code == nil && sounds[target].gridIndex == nil {
            sounds.remove(at: target)
        }
        changed()
    }

    private func placeIfHomeless(_ index: Int) {
        if sounds[index].keyCode == nil && sounds[index].gridIndex == nil {
            sounds[index].gridIndex = nextFreeGridIndex()
        }
    }

    // MARK: Library sounds

    func addItem(_ item: LibraryItem) {
        recordUndo("Add Sound")
        items.append(item)
        changed()
    }

    func renameItem(_ id: UUID, to name: String) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].name != name else { return }
        recordUndo("Rename", coalesce: "rename-\(id)")
        items[index].name = name
        changed()
    }

    /// Swaps in new audio for a Library sound; every button using it follows (trims reset).
    /// The old audio stays on disk (until the next launch) so this can be undone.
    func replaceMedia(of id: UUID, with replacement: LibraryItem) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        recordUndo("Replace File")
        var updated = replacement
        updated.id = id
        updated.addedAt = items[index].addedAt
        items[index] = updated
        for i in sounds.indices where sounds[i].sourceID == id {
            sounds[i].duration = updated.duration
            sounds[i].settings.trimStart = 0
            sounds[i].settings.trimEnd = nil
        }
        changed()
    }

    /// Removes a Library sound and every button that plays it. Its audio is kept until the
    /// next launch, so Undo brings it all back.
    func removeItem(_ id: UUID) {
        guard items.contains(where: { $0.id == id }) else { return }
        recordUndo("Remove from Library")
        items.removeAll { $0.id == id }
        sounds.removeAll { $0.sourceID == id }
        changed()
    }

    // MARK: Buttons

    /// Adds a button. It takes over its key from any other button (which keeps a home),
    /// and its grid pad if free (otherwise the next free pad).
    func add(_ sound: Sound, undoName: String = "Add Button") {
        recordUndo(undoName)
        var sound = sound
        if let slot = sound.gridIndex, slot < 0 || sounds.contains(where: { $0.gridIndex == slot }) {
            sound.gridIndex = nextFreeGridIndex(from: max(0, slot))
        }
        if sound.gridIndex == nil && sound.keyCode == nil { sound.gridIndex = nextFreeGridIndex() }
        if let key = sound.keyCode {
            for i in sounds.indices where sounds[i].keyCode == key {
                sounds[i].keyCode = nil
                placeIfHomeless(i)
            }
        }
        if let item = item(id: sound.sourceID) { sound.duration = item.duration }
        sounds.append(sound)
        changed()
    }

    /// A new button for a Library sound, named after it, with default settings.
    @discardableResult
    func addButton(for itemID: UUID, gridIndex: Int?, keyCode: UInt16?, color: PadColor? = nil) -> Sound? {
        guard let item = item(id: itemID) else { return nil }
        let slot = gridIndex ?? (keyCode == nil ? nextFreeGridIndex() : nil)
        let palette = PadColor.allCases.dropFirst()
        let chosen = color ?? palette[palette.index(palette.startIndex, offsetBy: (slot ?? sounds.count) % palette.count)]
        let button = Sound(sourceID: itemID, name: item.name, color: chosen, keyCode: keyCode,
                           gridIndex: slot, duration: item.duration)
        add(button)
        return sound(id: button.id)
    }

    /// Replaces a button's settings. A key another button used is taken from it.
    /// Live edits to the same button (sliders, typing) coalesce into one undo step.
    func update(_ sound: Sound, undoName: String = "Edit") {
        guard let index = sounds.firstIndex(where: { $0.id == sound.id }), sounds[index] != sound else { return }
        recordUndo(undoName, coalesce: "\(undoName)-\(sound.id)")
        if let key = sound.keyCode {
            for i in sounds.indices where i != index && sounds[i].keyCode == key {
                sounds[i].keyCode = nil
                placeIfHomeless(i)
            }
        }
        sounds[index] = sound
        changed()
    }

    /// Removes a button. Its Library sound stays.
    func remove(id: UUID) {
        guard sounds.contains(where: { $0.id == id }) else { return }
        recordUndo("Remove Button")
        sounds.removeAll { $0.id == id }
        changed()
    }

    /// A new button made from a copied one (same Library sound, name, colour, icon and
    /// settings) at a grid pad and/or key. Returns nil if its Library sound is gone.
    @discardableResult
    func addCopy(of template: Sound, gridIndex: Int?, keyCode: UInt16?) -> Sound? {
        guard item(id: template.sourceID) != nil else { return nil }
        var copy = template
        copy.id = UUID()
        copy.gridIndex = gridIndex
        copy.keyCode = keyCode
        copy.addedAt = Date()
        add(copy, undoName: "Paste")
        return sound(id: copy.id)
    }

    /// Makes an existing button play and behave like a copied one, keeping its own pad and key.
    func overwrite(_ id: UUID, with template: Sound) {
        guard let index = sounds.firstIndex(where: { $0.id == id }), let item = item(id: template.sourceID) else { return }
        recordUndo("Paste Over")
        sounds[index].sourceID = template.sourceID
        sounds[index].name = template.name
        sounds[index].color = template.color
        sounds[index].icon = template.icon
        sounds[index].settings = template.settings
        sounds[index].duration = item.duration
        changed()
    }

    /// Another button playing the same Library sound with the same settings, on the next free pad.
    func duplicate(id: UUID) -> Sound? {
        guard let original = sound(id: id) else { return nil }
        var copy = original
        copy.id = UUID()
        copy.name = original.name + " copy"
        copy.keyCode = nil
        copy.gridIndex = nextFreeGridIndex(from: original.gridIndex ?? 0)
        copy.addedAt = Date()
        add(copy, undoName: "Duplicate Button")
        return copy
    }
}
