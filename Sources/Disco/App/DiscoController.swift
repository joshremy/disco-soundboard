import Foundation
import AppKit
import Observation
import UniformTypeIdentifiers

struct AlertMessage: Identifiable {
    let id = UUID()
    var title: String
    var message: String
}

/// What a pending "Remove…" confirmation will delete.
enum RemovalTarget: Identifiable {
    /// A key / grid pad. Its Library sound stays.
    case button(UUID)
    /// A Library sound, its audio copy and every button that plays it.
    case libraryItem(UUID)

    var id: UUID {
        switch self {
        case .button(let id), .libraryItem(let id): return id
        }
    }
}

/// A profile name being asked for: a new empty profile, a copy of the open one, or a rename.
enum ProfilePrompt: Identifiable, Equatable {
    case new
    case saveAs
    case rename(String)

    var id: String {
        switch self {
        case .new: return "new"
        case .saveAs: return "saveAs"
        case .rename(let name): return "rename-\(name)"
        }
    }
    var title: String {
        switch self {
        case .new: return "New Profile"
        case .saveAs: return "Save Profile As"
        case .rename(let name): return "Rename “\(name)”"
        }
    }
    var message: String {
        switch self {
        case .new: return "Starts with no buttons. Your Library sounds are shared, so you can drag any of them in."
        case .saveAs: return "Saves a copy of this profile's buttons and settings under a new name, then opens it."
        case .rename: return "Enter a new name for this profile."
        }
    }
    var actionTitle: String {
        switch self {
        case .new: return "Create"
        case .saveAs: return "Save"
        case .rename: return "Rename"
        }
    }
}

/// The hub of the app. Every way of triggering a sound — clicks, keyboard shortcuts,
/// global hotkeys and the network remote (Companion) — goes through `trigger/play/stop`.
@MainActor
@Observable
final class DiscoController {
    static let shared = DiscoController()

    let library: SoundLibrary
    let settings = AppSettings()
    let waveforms = WaveformStore()
    @ObservationIgnored let audio = AudioEngine()

    /// Sounds currently playing, in the order they started.
    private(set) var playingSoundIDs: [UUID] = []
    /// The button (key / pad) shown in the editor sidebar and highlighted on the board.
    var selectedSoundID: UUID?
    /// The Library sound highlighted in the Library. When no button is selected, the
    /// editor shows this Library sound and the buttons that use it.
    var selectedLibraryID: UUID?
    var pendingRemoval: RemovalTarget?
    /// Keys physically held down right now (for keycap animation).
    private(set) var pressedKeys: Set<UInt16> = []
    private(set) var importsInProgress = 0
    /// The button on Disco's clipboard (Copy / Paste on keys and pads).
    private(set) var copiedButton: Sound?
    var alert: AlertMessage?
    /// A profile name prompt being shown, and the name typed so far.
    var profilePrompt: ProfilePrompt?
    var profileNameDraft = ""
    /// A profile waiting for "Delete…" to be confirmed.
    var pendingProfileDeletion: String?
    private(set) var remoteState: RemoteServer.State = .stopped
    private(set) var outputDevices: [AudioOutputDevice] = []

    @ObservationIgnored weak var mainWindow: NSWindow?
    @ObservationIgnored private var remote: RemoteServer?
    @ObservationIgnored private let bonjour = BonjourAdvertiser()
    @ObservationIgnored private var keyMonitor: Any?
    @ObservationIgnored private var lastStopAll: Date = .distantPast
    @ObservationIgnored private var started = false
    @ObservationIgnored private var hotkeyCodes: [UInt16] = []
    /// Sounds still playing from a profile that was switched away from (they keep playing,
    /// e.g. walk-in music running into the next profile), so they can still be shown and stopped.
    @ObservationIgnored private var carriedOver: [UUID: (name: String, color: PadColor, fadeOut: Double)] = [:]
    /// True while the editor's shortcut recorder is waiting for a key, so the board
    /// doesn't play the sound on that key instead.
    @ObservationIgnored var isRecordingHotkey = false

    init() {
        library = SoundLibrary()
        library.load()
        if let problem = library.loadError {
            alert = AlertMessage(title: "Your board couldn't be read",
                                 message: "Disco kept a backup of the old file next to Library.json.\n\n\(problem)")
        }
    }

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        started = true
        library.onChange = { [weak self] in self?.libraryDidChange() }
        audio.onVoicesChanged = { [weak self] in self?.refreshPlaying() }
        audio.masterVolume = Float(settings.masterVolume)
        audio.start(deviceUID: settings.outputDeviceUID)
        refreshDevices()
        installKeyMonitor()
        applyRemoteSettings()
        applyGlobalHotkeys()
    }

    func shutdown() {
        library.save()
        remote?.stop()
        bonjour.stop()
        GlobalHotkeys.shared.unregisterAll()
    }

    private func libraryDidChange() {
        // Edits in the sidebar arrive many times a second (sliders, typing); only
        // re-register background hotkeys when the set of keys actually changed.
        let codes = library.sounds.compactMap(\.keyCode).sorted()
        if codes != hotkeyCodes {
            hotkeyCodes = codes
            applyGlobalHotkeys()
        }
        if let id = selectedSoundID, library.sound(id: id) == nil { selectedSoundID = nil }
        if let id = selectedLibraryID, library.item(id: id) == nil { selectedLibraryID = nil }
    }

    private func refreshPlaying() {
        let ids = audio.playingSoundIDs
        if ids != playingSoundIDs { playingSoundIDs = ids }
        if !carriedOver.isEmpty {
            let still = Set(ids)
            carriedOver = carriedOver.filter { still.contains($0.key) }
        }
    }

    func isPlaying(_ id: UUID) -> Bool { playingSoundIDs.contains(id) }

    /// True if a Library sound is being previewed or any of its buttons is playing.
    func isLibraryItemPlaying(_ itemID: UUID) -> Bool {
        playingSoundIDs.contains { id in id == itemID || library.sound(id: id)?.sourceID == itemID }
    }

    /// Takes keyboard focus away from text fields (e.g. sidebar search) so key shortcuts work.
    func focusBoard() {
        guard let window = mainWindow, window.firstResponder is NSText else { return }
        window.makeFirstResponder(nil)
    }

    /// A click on a pad, key or chip: select it and make sure shortcuts work. Plays it too,
    /// unless the editor is open — then a click just picks the sound to edit.
    /// (Keyboard shortcuts and remote triggers always play.)
    func clicked(_ id: UUID) {
        select(id)
        focusBoard()
        if !settings.showEditor { trigger(id) }
    }

    /// Selects a button (and highlights its Library sound).
    func select(_ id: UUID) {
        selectedSoundID = id
        selectedLibraryID = library.sound(id: id)?.sourceID
    }

    /// Selects a Library sound; the editor then shows it and the buttons that use it.
    func selectLibraryItem(_ id: UUID?) {
        selectedLibraryID = id
        selectedSoundID = nil
    }

    // MARK: Triggering

    /// What a key press, click or Companion button does — honours the sound's mode.
    func trigger(_ id: UUID) {
        guard let sound = library.sound(id: id) else { return }
        let playing = audio.isPlaying(id)
        switch sound.settings.mode {
        case .toggle where playing:
            audio.stop(soundID: id, fade: stopFade(for: sound))
            return
        case .restart where playing:
            audio.stop(soundID: id, fade: 0.012)
        default:
            break
        }
        start(sound)
    }

    /// Always (re)starts from the top. Overlap sounds layer another copy.
    func play(_ id: UUID) {
        guard let sound = library.sound(id: id) else { return }
        if sound.settings.mode != .overlap { audio.stop(soundID: id, fade: 0.012) }
        start(sound)
    }

    /// Stops a button with its own fade-out, or `fade` seconds if given (0 cuts).
    func stop(_ id: UUID, fade: Double? = nil) {
        guard let sound = library.sound(id: id) else { return }
        audio.stop(soundID: id, fade: fade ?? stopFade(for: sound))
    }

    func toggle(_ id: UUID) {
        if audio.isPlaying(id) { stop(id) } else { play(id) }
    }

    /// Fades everything out. Pressing it again during the fade cuts immediately. A `fade`
    /// (seconds, e.g. from Companion) overrides the Stop All fade in Settings; 0 cuts.
    func stopAll(fade custom: Double? = nil) {
        let now = Date()
        let fade = custom ?? (now.timeIntervalSince(lastStopAll) < settings.stopAllFade + 0.15 ? 0 : settings.stopAllFade)
        lastStopAll = now
        audio.stopAll(fade: fade)
    }

    private func stopFade(for sound: Sound) -> Double {
        sound.settings.fadeOut > 0 ? sound.settings.fadeOut : 0.02
    }

    private func start(_ sound: Sound, from position: Double? = nil, until end: Double? = nil, forceNoLoop: Bool = false) {
        if sound.settings.stopsOthers {
            audio.stopAll(fade: settings.stopAllFade, except: sound.id)
        }
        let url = library.mediaURL(for: sound)
        guard FileManager.default.fileExists(atPath: url.path) else {
            alert = AlertMessage(title: "“\(sound.name)” is missing its audio",
                                 message: "Disco's copy of this sound was deleted from its Library folder. Use Replace File… in the editor to give it audio again.")
            return
        }
        // `position` and `end` are in playback order (see Sound.playStart). A reversed
        // button plays the mirrored region of the file backwards.
        let from = position ?? sound.playStart
        let to = end ?? sound.playEnd
        let reversed = sound.settings.reverse
        do {
            try audio.play(.init(soundID: sound.id, url: url,
                                 start: reversed ? sound.duration - to : from,
                                 end: reversed ? sound.duration - from : to,
                                 gainDB: sound.settings.gainDB,
                                 fadeIn: position == nil ? sound.settings.fadeIn : 0,
                                 fadeOut: sound.settings.fadeOut,
                                 loop: sound.settings.loop && !forceNoLoop,
                                 reverb: sound.settings.reverbEnabled
                                     ? (sound.settings.reverbSpace, sound.settings.reverbMix) : nil,
                                 effects: sound.settings.engineEffects))
        } catch {
            alert = AlertMessage(title: "Couldn't play “\(sound.name)”", message: error.localizedDescription)
        }
    }

    // MARK: Preview (sound editor)

    /// Auditions a sound from the editor. Never stops other sounds, and playing from a
    /// point (or a short range) doesn't loop. Positions are in playback order, i.e. as
    /// the editor shows them (mirrored for reversed buttons).
    func preview(_ sound: Sound, from position: Double? = nil, until end: Double? = nil) {
        audio.stop(soundID: sound.id, fade: 0.012)
        var sound = sound
        sound.settings.stopsOthers = false
        start(sound, from: position, until: end, forceNoLoop: position != nil)
    }

    func stopPreview(_ id: UUID) {
        audio.stop(soundID: id, fade: 0.03)
    }

    /// Plays (or stops) a Library sound as-is: untrimmed, no fades, unity gain.
    func toggleLibraryPreview(_ itemID: UUID) {
        if audio.isPlaying(itemID) {
            audio.stop(soundID: itemID, fade: 0.05)
            return
        }
        guard let item = library.item(id: itemID) else { return }
        let raw = Sound(id: itemID, sourceID: itemID, name: item.name, gridIndex: nil, duration: item.duration)
        start(raw, forceNoLoop: true)
    }

    /// Stops whatever is playing under this id (a button or a Library preview).
    func stopPlaying(_ id: UUID) {
        if library.sound(id: id) != nil {
            stop(id)
        } else if let carried = carriedOver[id] {
            audio.stop(soundID: id, fade: carried.fadeOut > 0 ? carried.fadeOut : 0.02)
        } else {
            audio.stop(soundID: id, fade: 0.05)
        }
    }

    /// Display name for anything that can be playing.
    func playingName(_ id: UUID) -> (name: String, color: PadColor)? {
        if let sound = library.sound(id: id) { return (sound.name, sound.color) }
        if let item = library.item(id: id) { return (item.name, .slate) }
        if let carried = carriedOver[id] { return (carried.name, carried.color) }
        return nil
    }

    // MARK: Editing

    /// Selects a button and opens the editor sidebar on it.
    func edit(_ id: UUID) {
        select(id)
        settings.showEditor = true
    }

    /// Selects a Library sound and opens the editor on it (and the buttons that use it).
    func editLibraryItem(_ id: UUID) {
        selectLibraryItem(id)
        settings.showEditor = true
    }

    func editSelected() {
        settings.showEditor = true
    }

    func toggleEditor() {
        settings.showEditor.toggle()
    }

    func toggleLibrary() {
        settings.showLibrary.toggle()
    }

    func requestRemoval(_ id: UUID) {
        pendingRemoval = .button(id)
    }

    func requestLibraryRemoval(_ id: UUID) {
        pendingRemoval = .libraryItem(id)
    }

    /// Removes a button. Its Library sound stays in the Library.
    func remove(_ id: UUID) {
        audio.stop(soundID: id, fade: 0)
        library.remove(id: id)
        if selectedSoundID == id { selectedSoundID = nil }
    }

    /// Removes a Library sound, its audio copy and every button that plays it.
    func removeLibraryItem(_ id: UUID) {
        audio.stop(soundID: id, fade: 0)
        for sound in library.sounds(using: id) { audio.stop(soundID: sound.id, fade: 0) }
        waveforms.invalidate(id)
        library.removeItem(id)
    }

    func duplicate(_ id: UUID) {
        if let copy = library.duplicate(id: id) { select(copy.id) }
    }

    // MARK: Undo & redo

    /// ⌘Z: undoes typing while a text field is being edited, otherwise the last board change.
    func undo() {
        if textFieldIsEditing {
            NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
        } else if let changedMedia = library.undo() {
            afterUndoOrRedo(changedMedia)
        } else {
            NSSound.beep()
        }
    }

    /// ⇧⌘Z: redo, the same way.
    func redo() {
        if textFieldIsEditing {
            NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
        } else if let changedMedia = library.redo() {
            afterUndoOrRedo(changedMedia)
        } else {
            NSSound.beep()
        }
    }

    private var textFieldIsEditing: Bool {
        guard let app = NSApp else { return false }
        return app.keyWindow?.firstResponder is NSText
    }

    private func afterUndoOrRedo(_ changedMedia: Set<UUID>) {
        for id in changedMedia { waveforms.invalidate(id) }
        // Silence anything whose button or Library sound no longer exists.
        for id in playingSoundIDs where library.sound(id: id) == nil && library.item(id: id) == nil && carriedOver[id] == nil {
            audio.stop(soundID: id, fade: 0.05)
        }
    }

    // MARK: Profiles

    /// Opens another profile. Sounds already playing keep playing.
    func switchProfile(_ name: String) {
        guard name != library.activeProfile else { return }
        for id in playingSoundIDs {
            if let sound = library.sound(id: id) { carriedOver[id] = (sound.name, sound.color, sound.settings.fadeOut) }
        }
        do {
            try library.switchProfile(to: name)
        } catch {
            alert = AlertMessage(title: "Couldn't open that profile", message: error.localizedDescription)
            return
        }
        pressedKeys.removeAll()
        if let id = selectedSoundID, library.sound(id: id) == nil { selectedSoundID = nil }
        // A carried-over sound whose button is also in this profile is just that button again.
        for id in carriedOver.keys where library.sound(id: id) != nil { carriedOver[id] = nil }
    }

    func beginProfilePrompt(_ prompt: ProfilePrompt) {
        switch prompt {
        case .new: profileNameDraft = library.profiles.uniqueName("New Profile")
        case .saveAs: profileNameDraft = library.profiles.uniqueName(library.activeProfile + " copy")
        case .rename(let name): profileNameDraft = name
        }
        profilePrompt = prompt
    }

    func submitProfilePrompt(_ prompt: ProfilePrompt) {
        let name = profileNameDraft
        profilePrompt = nil
        do {
            switch prompt {
            case .new: try library.createProfile(named: name, copyingCurrent: false)
            case .saveAs: try library.createProfile(named: name, copyingCurrent: true)
            case .rename(let old): try library.renameProfile(old, to: name)
            }
            if case .rename = prompt {} else { selectedSoundID = nil }
        } catch {
            showLater(AlertMessage(title: "Couldn't \(prompt.actionTitle.lowercased()) the profile", message: error.localizedDescription))
        }
    }

    func requestProfileDeletion(_ name: String) {
        guard library.profileNames.count > 1 else {
            alert = AlertMessage(title: "Can't delete the only profile", message: ProfileError.lastProfile.localizedDescription)
            return
        }
        pendingProfileDeletion = name
    }

    func deleteProfile(_ name: String) {
        do {
            try library.deleteProfile(name)
        } catch {
            showLater(AlertMessage(title: "Couldn't delete the profile", message: error.localizedDescription))
        }
    }

    static let profileType = UTType(filenameExtension: ProfileStore.fileExtension, conformingTo: .data) ?? .data

    /// Files opened with Disco (Finder, Dock): profile files open as profiles, the rest are
    /// added as sounds. A profile file already in Disco's Profiles folder just opens.
    func openFiles(_ urls: [URL]) {
        let profileFiles = urls.filter { $0.pathExtension.lowercased() == ProfileStore.fileExtension }
        let audio = urls.filter { $0.pathExtension.lowercased() != ProfileStore.fileExtension }
        for url in profileFiles {
            let ownFolder = library.profiles.folder.standardizedFileURL.path
            if url.deletingLastPathComponent().standardizedFileURL.path == ownFolder {
                switchProfile(url.deletingPathExtension().lastPathComponent)
            } else {
                importProfile(from: url)
            }
        }
        if !audio.isEmpty { importFiles(audio) }
    }

    func presentProfileImporter() {
        let panel = NSOpenPanel()
        panel.title = "Import Profile"
        panel.prompt = "Import"
        panel.message = "Choose a Disco profile (.discoprofile). Sounds that come with it are added to your Library."
        panel.allowedContentTypes = [Self.profileType]
        panel.allowsMultipleSelection = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in self?.importProfile(from: url) }
        }
    }

    func importProfile(from url: URL) {
        do {
            let result = try library.importProfile(from: url)
            selectedSoundID = nil
            if result.skipped > 0 {
                var message = "\(result.skipped) button\(result.skipped == 1 ? " was" : "s were") left out because \(result.skipped == 1 ? "its sound isn't" : "their sounds aren't") in this Library"
                message += result.added > 0 ? " or in the file." : " or in the file. If it came from another Mac, ask for it to be exported again with “Include sounds” ticked."
                if result.added > 0 { message += "\n\n\(result.added) sound\(result.added == 1 ? " was" : "s were") added to your Library." }
                alert = AlertMessage(title: "Imported “\(result.name)”", message: message)
            }
        } catch {
            alert = AlertMessage(title: "Couldn't import that profile", message: error.localizedDescription)
        }
    }

    func presentProfileExporter(_ name: String) {
        let panel = NSSavePanel()
        panel.title = "Export Profile"
        panel.prompt = "Export"
        panel.message = "Saves this profile's buttons and settings — and its sounds — in one file to share or keep."
        panel.nameFieldStringValue = name + "." + ProfileStore.fileExtension
        panel.allowedContentTypes = [Self.profileType]
        let includeSounds = NSButton(checkboxWithTitle: "Include sounds (so it works on a Mac that doesn't have them)",
                                     target: nil, action: nil)
        includeSounds.state = .on
        includeSounds.sizeToFit()
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: includeSounds.fittingSize.width + 40, height: includeSounds.fittingSize.height + 16))
        includeSounds.frame.origin = NSPoint(x: 20, y: 8)
        accessory.addSubview(includeSounds)
        panel.accessoryView = accessory
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                guard let self else { return }
                let includingAudio = includeSounds.state == .on
                do {
                    let missing = try self.library.exportProfile(name, to: url, includingAudio: includingAudio)
                    if missing > 0 {
                        self.alert = AlertMessage(title: "Exported “\(name)” without some sounds",
                                                  message: "\(missing) sound\(missing == 1 ? "'s audio is" : "s' audio is") missing from this Mac, so \(missing == 1 ? "it" : "they") couldn't be included. Buttons that play \(missing == 1 ? "it" : "them") will be left out when the profile is imported elsewhere.")
                    }
                } catch {
                    self.alert = AlertMessage(title: "Couldn't export the profile", message: error.localizedDescription)
                }
            }
        }
    }

    func revealProfiles() {
        library.save()
        NSWorkspace.shared.activateFileViewerSelecting([library.profiles.url(for: library.activeProfile)])
    }

    /// Shows an alert once another (e.g. a name prompt) has finished closing.
    private func showLater(_ message: AlertMessage) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            alert = message
        }
    }

    // MARK: Copy & paste

    func copyButton(_ id: UUID) {
        copiedButton = library.sound(id: id)
    }

    /// True when there's a copied button whose Library sound still exists.
    var canPaste: Bool {
        copiedButton.map { library.item(id: $0.sourceID) != nil } ?? false
    }

    /// Pastes onto a grid pad (the next free one if that pad is taken).
    func pasteButton(gridIndex: Int) {
        guard let template = copiedButton else { return }
        let slot = library.sound(atGrid: gridIndex) == nil ? gridIndex : library.nextFreeGridIndex(from: gridIndex)
        finishPaste(library.addCopy(of: template, gridIndex: slot, keyCode: nil))
    }

    /// Pastes onto a key — and, like any button added on the keyboard, a free grid pad too.
    func pasteButton(keyCode: UInt16) {
        guard let template = copiedButton, KeyboardLayout.isAssignable(keyCode) else { return }
        finishPaste(library.addCopy(of: template, gridIndex: library.nextFreeGridIndex(), keyCode: keyCode))
    }

    /// Pastes onto the next free grid pad (⌘V).
    func pasteButton() {
        pasteButton(gridIndex: library.nextFreeGridIndex())
    }

    /// Replaces a button's sound and settings with the copied button's, keeping its pad and key.
    func pasteOver(_ id: UUID) {
        guard let template = copiedButton, library.item(id: template.sourceID) != nil else {
            if copiedButton != nil { pasteMissingAlert() }
            return
        }
        audio.stop(soundID: id, fade: 0.02)
        library.overwrite(id, with: template)
        select(id)
    }

    private func finishPaste(_ pasted: Sound?) {
        if let pasted { select(pasted.id) } else if copiedButton != nil { pasteMissingAlert() }
    }

    private func pasteMissingAlert() {
        alert = AlertMessage(title: "Can't paste that button",
                             message: "The Library sound it played has been removed.")
    }

    /// A new button for a Library sound on the next free grid pad.
    func addToGrid(_ itemID: UUID) {
        if let button = library.addButton(for: itemID, gridIndex: library.nextFreeGridIndex(), keyCode: nil) {
            select(button.id)
        }
    }

    /// Puts a keyboard-only button on the next free grid pad.
    func addButtonToGrid(_ id: UUID) {
        library.moveToGrid(id, index: library.nextFreeGridIndex())
    }

    func removeFromGrid(_ id: UUID) {
        library.removeFromGrid(id)
    }

    /// A Library sound dropped on a grid pad: a new button there (or on the next free pad
    /// if that one is taken).
    func placeLibraryItem(_ itemID: UUID, gridIndex: Int) {
        let slot = library.sound(atGrid: gridIndex) == nil ? gridIndex : library.nextFreeGridIndex(from: gridIndex)
        if let button = library.addButton(for: itemID, gridIndex: slot, keyCode: nil) { select(button.id) }
    }

    /// A Library sound dropped on a key: a new button on that key, also placed on the next
    /// free grid pad. Any button already on that key gives it up (and keeps or gets a grid
    /// pad, so nothing is lost).
    func placeLibraryItem(_ itemID: UUID, keyCode: UInt16) {
        guard KeyboardLayout.isAssignable(keyCode) else { return }
        if let button = library.addButton(for: itemID, gridIndex: library.nextFreeGridIndex(), keyCode: keyCode) {
            select(button.id)
        }
    }

    func setColor(_ color: PadColor, for id: UUID) {
        guard var sound = library.sound(id: id) else { return }
        sound.color = color
        library.update(sound, undoName: "Change Color")
    }

    func commit(_ draft: Sound) {
        library.update(draft)
    }

    // MARK: Importing

    func presentImporter(gridIndex: Int? = nil, keyCode: UInt16? = nil) {
        let panel = NSOpenPanel()
        panel.title = "Add Sounds"
        panel.prompt = "Add"
        panel.message = "Choose audio or video files, or folders of them. Any format works."
        panel.allowsMultipleSelection = keyCode == nil
        panel.canChooseDirectories = keyCode == nil
        panel.canChooseFiles = true
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            let urls = panel.urls
            Task { @MainActor in self?.importFiles(urls, gridIndex: gridIndex, keyCode: keyCode) }
        }
    }

    /// Imports files (and folders of files). Each becomes a Library sound — Disco copies
    /// the audio into its own Media folder, so the original can be moved or deleted — plus
    /// one button: the first on `keyCode` if given (plus a free grid pad), otherwise on
    /// `gridIndex` or the next free grid pads.
    func importFiles(_ urls: [URL], gridIndex: Int? = nil, keyCode: UInt16? = nil) {
        let files = AudioImporter.expand(urls)
        guard !files.isEmpty else { return }
        importsInProgress += files.count
        // However many files, one Undo removes the whole import.
        library.beginUndoGroup(files.count == 1 ? "Add Sound" : "Add \(files.count) Sounds")
        Task {
            defer { library.endUndoGroup() }
            var failures: [String] = []
            var slot = gridIndex
            var key = keyCode.flatMap { KeyboardLayout.isAssignable($0) ? $0 : nil }
            for file in files {
                let id = UUID()
                let folder = library.folder(for: id)
                do {
                    let imported = try await AudioImporter.importAudio(from: file, into: folder)
                    let item = LibraryItem(id: id,
                                           name: file.deletingPathExtension().lastPathComponent,
                                           originalPath: file.path,
                                           mediaFile: imported.mediaFile,
                                           sourceFormat: imported.formatDescription,
                                           duration: imported.duration,
                                           sampleRate: imported.sampleRate,
                                           channels: imported.channels)
                    library.addItem(item)
                    let button: Sound?
                    if let wantedKey = key {
                        // Dropped on a key: that key, plus the next free grid pad.
                        button = library.addButton(for: id, gridIndex: library.nextFreeGridIndex(), keyCode: wantedKey)
                        key = nil
                    } else {
                        let index: Int
                        if let wanted = slot, library.sound(atGrid: wanted) == nil {
                            index = wanted
                        } else {
                            index = library.nextFreeGridIndex(from: slot ?? 0)
                        }
                        slot = index + 1
                        button = library.addButton(for: id, gridIndex: index, keyCode: nil)
                    }
                    if let button { select(button.id) }
                } catch {
                    failures.append("• \(file.lastPathComponent): \(error.localizedDescription)")
                }
                importsInProgress -= 1
            }
            if !failures.isEmpty {
                alert = AlertMessage(title: failures.count == 1 ? "A file couldn't be added" : "\(failures.count) files couldn't be added",
                                     message: failures.prefix(8).joined(separator: "\n"))
            }
        }
    }

    /// Swaps in a different audio file for a Library sound. Every button that uses it
    /// plays the new audio (with its trim reset). Returns the updated Library sound.
    func replaceAudio(ofLibraryItem id: UUID, with url: URL) async -> LibraryItem? {
        guard let existing = library.item(id: id) else { return nil }
        // The new audio goes in its own subfolder next to the old, which stays until the
        // next launch so Replace File can be undone.
        let subfolder = "r-" + UUID().uuidString.prefix(8).lowercased()
        let destination = library.folder(for: id).appendingPathComponent(subfolder, isDirectory: true)
        importsInProgress += 1
        defer { importsInProgress -= 1 }
        do {
            let imported = try await AudioImporter.importAudio(from: url, into: destination)
            audio.stop(soundID: id, fade: 0)
            for sound in library.sounds(using: id) { audio.stop(soundID: sound.id, fade: 0) }
            let replacement = LibraryItem(id: id, name: existing.name, originalPath: url.path,
                                          mediaFile: subfolder + "/" + imported.mediaFile, sourceFormat: imported.formatDescription,
                                          duration: imported.duration, sampleRate: imported.sampleRate,
                                          channels: imported.channels)
            library.replaceMedia(of: id, with: replacement)
            waveforms.invalidate(id)
            return library.item(id: id)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            alert = AlertMessage(title: "Couldn't use that file", message: error.localizedDescription)
            return nil
        }
    }

    // MARK: Keyboard

    /// The parts of a key event the board needs (plain values, safe to hand to the main actor).
    private struct KeyPress: Sendable {
        var window: ObjectIdentifier?
        var code: UInt16
        var isUp: Bool
        var hasCommandModifier: Bool
        /// ⌘ alone (no ⌃ ⌥ ⇧), for ⌘C / ⌘V.
        var isCommandOnly: Bool
        /// The typed letter, so ⌘C / ⌘V follow the keyboard layout.
        var character: String?
        var isRepeat: Bool
    }

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self else { return event }
            let press = KeyPress(window: event.window.map(ObjectIdentifier.init),
                                 code: event.keyCode,
                                 isUp: event.type == .keyUp,
                                 hasCommandModifier: !event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                                 isCommandOnly: event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command,
                                 character: event.charactersIgnoringModifiers?.lowercased(),
                                 isRepeat: event.isARepeat)
            let handled = MainActor.assumeIsolated { self.handleKey(press) }
            return handled ? nil : event
        }
    }

    /// Returns true if the key was used by the board (and shouldn't reach the rest of the app).
    private func handleKey(_ press: KeyPress) -> Bool {
        // Only the board window, never while a sheet (editor) is open or text is being typed.
        guard let window = mainWindow, press.window == ObjectIdentifier(window), window.attachedSheet == nil else { return false }
        if window.firstResponder is NSText || isRecordingHotkey { return false }
        let code = press.code

        if press.isUp {
            return pressedKeys.remove(code) != nil
        }
        // ⌘C / ⌘V copy and paste buttons (text fields already returned above, so their
        // own copy and paste keep working).
        if press.isCommandOnly, !press.isRepeat {
            if press.character == "c", let id = selectedSoundID {
                copyButton(id)
                return true
            }
            if press.character == "v", canPaste {
                pasteButton()
                return true
            }
        }
        // Leave other ⌘/⌃/⌥ shortcuts to the menus.
        if press.hasCommandModifier { return false }

        if KeyboardLayout.isStopKey(code) {
            if !press.isRepeat { stopAll() }
            return true
        }
        guard let sound = library.sound(forKey: code) else { return false }
        if !press.isRepeat {
            pressedKeys.insert(code)
            trigger(sound.id)
        }
        return true
    }

    func applyGlobalHotkeys() {
        let hotkeys = GlobalHotkeys.shared
        guard settings.globalHotkeysEnabled else {
            hotkeys.unregisterAll()
            return
        }
        hotkeys.onHotKey = { [weak self] code in
            guard let self else { return }
            if KeyboardLayout.isStopKey(code) {
                self.stopAll()
            } else if let sound = self.library.sound(forKey: code) {
                self.trigger(sound.id)
            }
        }
        let codes = library.sounds.compactMap(\.keyCode) + Array(KeyboardLayout.stopKeyCodes)
        hotkeys.register(keyCodes: codes, modifiers: settings.globalModifier.carbonFlags)
    }

    // MARK: Audio settings

    func refreshDevices() {
        outputDevices = AudioDevices.outputDevices()
    }

    func setOutputDevice(_ uid: String?) {
        settings.outputDeviceUID = uid
        audio.setOutputDevice(uid: uid)
    }

    func setMasterVolume(_ value: Double) {
        settings.masterVolume = min(1, max(0, value))
        audio.masterVolume = Float(settings.masterVolume)
    }

    // MARK: Remote control

    func applyRemoteSettings() {
        remote?.stop()
        remote = nil
        guard settings.remoteEnabled else {
            bonjour.stop()
            remoteState = .stopped
            return
        }
        let server = RemoteServer { [weak self] request in
            self?.handleRemote(request) ?? .error("Disco is shutting down", status: 500)
        }
        server.onStateChange = { [weak self] state in
            guard let self else { return }
            self.remoteState = state
            // Announce on the network (for Companion's Disco module) only while listening.
            switch state {
            case .listening(let port): self.bonjour.start(port: port)
            case .starting: break
            case .stopped, .failed: self.bonjour.stop()
            }
        }
        server.start(port: UInt16(clamping: settings.remotePort))
        remote = server
    }
}
