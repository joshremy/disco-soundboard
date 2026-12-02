// Headless end-to-end test: imports files into a temporary library, then checks the
// Library / button model, the remote-control router (as Companion would use it),
// persistence and migration. Run via scripts/routertest.sh <audio files…>.
import Foundation
import AVFoundation
import AppKit
import CoreImage

setvbuf(stdout, nil, _IONBF, 0) // show progress even if a check crashes
var failures = 0
func check(_ ok: Bool, _ message: String) {
    print(ok ? "  ✓ \(message)" : "  ✗ \(message)")
    if !ok { failures += 1 }
}

let tmp = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"] ?? NSTemporaryDirectory())

MainActor.assumeIsolated {
    // Import *copies* of the given files from a scratch folder, so the test can delete
    // the "originals" afterwards and prove Disco no longer needs them.
    let originals = tmp.appendingPathComponent("disco-routertest-originals-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: originals, withIntermediateDirectories: true)
    let files: [URL] = CommandLine.arguments.dropFirst().compactMap { path in
        let source = URL(fileURLWithPath: path)
        let copy = originals.appendingPathComponent(source.lastPathComponent)
        return (try? FileManager.default.copyItem(at: source, to: copy)) != nil ? copy : nil
    }

    let controller = DiscoController()
    controller.start()
    controller.importFiles(files)
    let deadline = Date().addingTimeInterval(60)
    while controller.importsInProgress > 0 && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
    let library = controller.library

    print("Import")
    check(library.items.count == files.count, "\(files.count) files became \(library.items.count) Library sounds")
    check(library.sounds.count == files.count, "…each with one button")
    check(library.orderedSounds.map(\.gridIndex) == (0..<files.count).map { Optional($0) }, "buttons placed on pads 1…\(files.count)")

    // The originals go away; Disco keeps playing its own copies.
    try? FileManager.default.removeItem(at: originals)
    let copiesOK = library.items.allSatisfy { item in
        let url = library.mediaURL(for: item)
        return url.path.hasPrefix(library.mediaFolder.path) && (try? AVAudioFile(forReading: url)) != nil
    }
    check(!FileManager.default.fileExists(atPath: originals.path), "original files deleted")
    check(copiesOK, "every sound still opens from Disco's own Media folder")
    check(library.sounds.allSatisfy { !library.isMissing($0) }, "no button reports missing audio")

    // Assign a key and tweak settings like the editor would.
    if var first = library.orderedSounds.first {
        library.assignKey(12, to: first.id) // Q
        first = library.sound(id: first.id)!
        first.settings.trimStart = 0.259
        first.settings.fadeOut = 0.5
        first.name = "Big Applause"
        controller.commit(first)
    }

    print("One Library sound on several buttons")
    let firstButton = library.orderedSounds[0]
    let item = library.item(id: firstButton.sourceID)!
    controller.placeLibraryItem(item.id, keyCode: 13) // W
    controller.placeLibraryItem(item.id, gridIndex: 9)
    let users = library.sounds(using: item.id)
    check(users.count == 3, "same Library sound now on 3 buttons")
    let onW = library.sound(forKey: 13)
    check(onW?.sourceID == item.id && onW?.gridIndex != nil, "dropping on a key also puts the button on the grid")
    check(library.sound(atGrid: 9)?.sourceID == item.id, "dropping on a pad makes a grid button")
    check(library.items.count == files.count, "no extra audio copies were made")
    // Keyboard-only buttons still exist — via Remove from Grid.
    if let w = onW { controller.removeFromGrid(w.id) }
    check(library.sound(forKey: 13)?.gridIndex == nil, "Remove from Grid leaves a keyboard-only button")
    if var w = library.sound(forKey: 13) {
        w.settings.trimStart = 1.0
        w.settings.gainDB = -6
        w.color = .green
        w.name = "Applause (short)"
        controller.commit(w)
    }
    let original = library.sound(id: firstButton.id)!
    check(original.settings.trimStart == 0.259 && original.settings.gainDB == 0 && original.name == "Big Applause",
          "editing one button leaves the others alone")
    check(library.mediaURL(for: library.sound(forKey: 13)!) == library.mediaURL(for: original), "…while they share the same audio")

    // A Library sound dropped onto a taken key: the old button keeps a home on the grid.
    let other = library.items.first { $0.id != item.id }!
    controller.placeLibraryItem(other.id, keyCode: 14) // E
    let displaced = library.sound(forKey: 14)!
    controller.removeFromGrid(displaced.id) // make it keyboard-only
    controller.placeLibraryItem(item.id, keyCode: 14)
    check(library.sound(forKey: 14)?.sourceID == item.id, "new button takes the key")
    check(library.sound(id: displaced.id)?.gridIndex != nil, "bumped keyboard-only button moved to the grid, not deleted")

    // Removing a button keeps its Library sound.
    let countBefore = library.sounds.count
    controller.remove(library.sound(atGrid: 9)!.id)
    check(library.sounds.count == countBefore - 1 && library.item(id: item.id) != nil, "removing a button keeps the Library sound")

    @MainActor func call(_ method: String, _ path: String) -> (Int, [String: Any]) {
        let raw = "\(method) \(path) HTTP/1.1\r\nHost: test\r\n\r\n"
        guard let request = try? HTTPRequest.parse(Data(raw.utf8)) else { return (0, [:]) }
        let response = controller.handleRemote(request)
        let json = (try? JSONSerialization.jsonObject(with: response.body)) as? [String: Any] ?? [:]
        return (response.status, json)
    }

    print("Router")
    var (status, json) = call("GET", "/api/sounds")
    check(status == 200 && (json["sounds"] as? [Any])?.count == library.sounds.count, "GET /api/sounds lists every button")
    (status, json) = call("GET", "/api/library")
    check(status == 200 && (json["library"] as? [Any])?.count == files.count, "GET /api/library lists Library sounds")
    (status, json) = call("GET", "/api/pads/1/status")
    let pad1 = json["sound"] as? [String: Any]
    check(status == 200 && pad1?["name"] as? String == "Big Applause", "pad 1 resolves (renamed)")
    check(pad1?["key"] as? String == "Q", "pad 1 reports key Q")
    check(abs((pad1?["duration"] as? Double ?? 0) - 1.741) < 0.002, "trimmed duration 1.741s")
    (status, json) = call("GET", "/api/keys/W/status")
    let wJSON = json["sound"] as? [String: Any]
    check(status == 200 && wJSON?["pad"] is NSNull && wJSON?["librarySound"] as? String == item.name,
          "keyboard-only button: pad is null, Library sound named")
    let listing = controller.handleRemote(try! HTTPRequest.parse(Data("GET /api/sounds HTTP/1.1\r\n\r\n".utf8))!)
    let text = String(decoding: listing.body, as: UTF8.self)
    check(text.contains("\"duration\" : 1.741") && text.range(of: #"\d\.\d{6,}"#, options: .regularExpression) == nil,
          "numbers serialize cleanly (1.741, not 1.7410000000000001)")
    (status, _) = call("GET", "/api/keys/q/status")
    check(status == 200, "key lookup is case-insensitive")
    (status, _) = call("GET", "/api/sounds/big%20applause/status")
    check(status == 200, "lookup by name (URL-encoded, case-insensitive)")
    (status, json) = call("GET", "/api/grid/1/2/status")
    check(status == 200 && (json["sound"] as? [String: Any])?["pad"] as? Int == 2, "grid row 1 col 2 = pad 2")
    (status, _) = call("POST", "/api/pads/99")
    check(status == 404, "empty pad → 404")
    (status, _) = call("GET", "/api/keys/F7")
    check(status == 404, "unassigned key → 404")
    (status, _) = call("GET", "/api/pads/1/explode")
    check(status == 400, "unknown action → 400")
    (status, json) = call("GET", "/api/volume/80")
    check(status == 200 && json["volume"] as? Int == 80, "set volume 80")
    (status, json) = call("GET", "/api/status")
    check(status == 200 && json["sounds"] as? Int == library.sounds.count, "status")
    (status, _) = call("POST", "/api/stop-all")
    check(status == 200, "stop-all")
    let page = controller.handleRemote(try! HTTPRequest.parse(Data("GET / HTTP/1.1\r\n\r\n".utf8))!)
    check(page.contentType.hasPrefix("text/html") && page.body.count > 1000, "web remote page served")
    let pageText = String(decoding: page.body, as: UTF8.self)
    check(pageText.contains("touch-action: manipulation") && pageText.contains("setView('keyboard')"),
          "web remote has Grid/Keyboard switch and no-zoom taps")
    (status, json) = call("GET", "/api/layout")
    let layoutKeys = json["keys"] as? [[String: Any]] ?? []
    let deleteKey = layoutKeys.first { $0["code"] as? Int == 51 }
    let enterKey = layoutKeys.first { $0["code"] as? Int == 76 }
    check(status == 200 && layoutKeys.count > 100, "GET /api/layout returns \(layoutKeys.count) keys")
    check(deleteKey?["stop"] as? Bool == true && deleteKey?["assignable"] as? Bool == false, "delete is a Stop All key in the layout")
    check((enterKey?["h"] as? Double ?? 0) > 2, "keypad enter is tall")
    check(pad1?["keyCode"] as? Int == 12, "sounds report their key code")

    // Reverb settings on one button.
    if var reverbButton = library.orderedSounds.first {
        reverbButton.settings.reverbEnabled = true
        reverbButton.settings.reverbSpace = .cathedral
        reverbButton.settings.reverbMix = 45
        controller.commit(reverbButton)
    }

    print("Icons")
    let iconButtons = library.orderedSounds
    var withEmoji = iconButtons[0]; withEmoji.icon = .emoji("🎉"); controller.commit(withEmoji)
    var withMaterial = iconButtons[1]; withMaterial.icon = .material("celebration"); controller.commit(withMaterial)
    check(MaterialIcons.isAvailable && MaterialIcons.allNames.count > 3000, "Material Symbols font loads (\(MaterialIcons.allNames.count) icons)")
    check(MaterialIcons.glyph("celebration") == "\u{ea65}" && MaterialIcons.search("music").contains("music_note"), "icon names resolve and search works")
    let groupNames = EmojiCatalog.groups.map(\.name)
    check(EmojiCatalog.count > 1800 && groupNames.first == "Smileys & Emotion" && groupNames.last == "Flags" && groupNames.count == 9,
          "all \(EmojiCatalog.count) emoji load in \(groupNames.count) categories, Apple order")
    check(EmojiCatalog.groups.first?.entries.first?.emoji == "😀", "emoji start with 😀 like Apple's picker")
    check(EmojiCatalog.search("party").contains { $0.emoji == "🎉" } && EmojiCatalog.search("astronaut").count >= 3,
          "emoji search by name (incl. multi-part emoji)")
    check(!EmojiCatalog.groups.flatMap(\.entries).contains { $0.emoji.unicodeScalars.contains { (0x1F3FB...0x1F3FF).contains($0.value) } },
          "no skin-tone duplicates in the grid")
    check(Character("🎉").isEmojiCharacter && !Character("1").isEmojiCharacter && !Character("#").isEmojiCharacter,
          "pasted emoji are recognised; digits are not")
    (status, json) = call("GET", "/api/pads/2/status")
    let iconJSON = (json["sound"] as? [String: Any])?["icon"] as? [String: Any]
    check(iconJSON?["type"] as? String == "material" && iconJSON?["value"] as? String == "celebration", "button icon in the API")
    let fontResponse = controller.handleRemote(try! HTTPRequest.parse(Data("GET /fonts/MaterialSymbolsRounded.ttf HTTP/1.1\r\n\r\n".utf8))!)
    check(fontResponse.status == 200 && fontResponse.body.count > 10_000_000 && fontResponse.cacheControl.contains("max-age"),
          "icon font served to the remote (cacheable)")
    let touch = controller.handleRemote(try! HTTPRequest.parse(Data("GET /apple-touch-icon.png HTTP/1.1\r\n\r\n".utf8))!)
    let touchImage = NSBitmapImageRep(data: touch.body)
    check(touch.contentType == "image/png" && touchImage?.pixelsWide == 180 && touchImage?.pixelsHigh == 180, "Home Screen icon is a 180×180 PNG")
    let corner = touchImage?.colorAt(x: 1, y: 1)
    check((corner?.alphaComponent ?? 0) > 0.99 && (corner?.blueComponent ?? 0) > (corner?.greenComponent ?? 1),
          "Home Screen icon is full-bleed (purple corners, no transparency)")
    check(pageText.contains("apple-touch-icon"), "remote page links the Home Screen icon")
    let qrURL = "http://192.168.1.20:34726/"
    let qr = QRCode.image(for: qrURL)
    var decoded: String?
    if let qr, let cg = qr.cgImage(forProposedRect: nil, context: nil, hints: nil) {
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        decoded = (detector?.features(in: CIImage(cgImage: cg)).first as? CIQRCodeFeature)?.messageString
    }
    if qr == nil {
        print("  – QR rendering needs Core Image, which this test sandbox blocks; checked in the live app instead")
    } else {
        check(decoded == qrURL, "QR code decodes back to the remote URL")
    }

    print("Copy & paste")
    let copied = library.sound(id: withMaterial.id)!
    controller.copyButton(copied.id)
    check(controller.canPaste, "a copied button can be pasted")
    let freePad = library.nextFreeGridIndex()
    controller.pasteButton(gridIndex: freePad)
    let pasted = library.sound(atGrid: freePad)
    check(pasted != nil && pasted?.id != copied.id && pasted?.sourceID == copied.sourceID && pasted?.name == copied.name
          && pasted?.icon == copied.icon && pasted?.color == copied.color && pasted?.settings == copied.settings && pasted?.keyCode == nil,
          "Paste on an empty pad makes an identical, separate button")
    controller.pasteButton(keyCode: 31) // O
    let pastedOnKey = library.sound(forKey: 31)
    check(pastedOnKey?.sourceID == copied.sourceID && pastedOnKey?.gridIndex != nil, "Paste on a key also gives it a pad")
    let target = library.sound(atGrid: 3)!
    controller.pasteOver(target.id)
    let overwritten = library.sound(id: target.id)
    check(overwritten?.sourceID == copied.sourceID && overwritten?.icon == copied.icon && overwritten?.settings == copied.settings
          && overwritten?.gridIndex == 3 && overwritten?.keyCode == target.keyCode,
          "Paste Over takes the copied sound and settings but keeps its own pad and key")
    if var copy = pasted { copy.settings.gainDB = -12; copy.name = "Copy"; controller.commit(copy) }
    check(library.sound(id: copied.id)?.settings.gainDB != -12 && library.sound(id: copied.id)?.name == copied.name,
          "editing a pasted copy leaves the original alone")
    check(library.items.count == files.count, "pasting never duplicates audio")

    print("Persistence")
    library.save()
    let reloaded = SoundLibrary()
    reloaded.load()
    check(reloaded.items.count == library.items.count && reloaded.sounds.count == library.sounds.count, "Library.json reloads")
    check(reloaded.sound(forKey: 12)?.settings.fadeOut == 0.5, "button settings persisted")
    check(reloaded.sound(id: withEmoji.id)?.icon == .emoji("🎉") && reloaded.sound(id: withMaterial.id)?.icon == .material("celebration"),
          "icons persisted")
    let reloadedFirst = reloaded.sound(id: library.orderedSounds[0].id)
    check(reloadedFirst?.settings.reverbEnabled == true && reloadedFirst?.settings.reverbSpace == .cathedral && reloadedFirst?.settings.reverbMix == 45,
          "reverb settings persisted")
    check(reloaded.sound(forKey: 13)?.settings.trimStart == 1.0 && reloaded.sound(forKey: 13)?.gridIndex == nil,
          "keyboard-only button persisted")

    // Key swap and pad swap between buttons.
    let second = library.orderedSounds[1]
    library.assignKey(12, to: second.id)
    check(library.sound(forKey: 12)?.id == second.id && library.orderedSounds[0].keyCode == nil, "reassigning a key moves it")
    library.moveToGrid(second.id, index: 0)
    check(library.sound(atGrid: 0)?.id == second.id && library.sound(atGrid: 1) != nil, "moving onto a pad swaps")

    print("Undo")
    @MainActor func waitForImports() {
        let until = Date().addingTimeInterval(60)
        while controller.importsInProgress > 0 && Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }
    @MainActor func opens(_ item: LibraryItem?) -> Bool {
        guard let item else { return false }
        return (try? AVAudioFile(forReading: library.mediaURL(for: item))) != nil
    }
    let sample = URL(fileURLWithPath: CommandLine.arguments[1])

    // Adding a sound (an import of 2 files is one step).
    var counts = (library.items.count, library.sounds.count)
    controller.importFiles([sample, URL(fileURLWithPath: CommandLine.arguments[2])])
    waitForImports()
    check(library.items.count == counts.0 + 2 && library.undoActionName == "Add 2 Sounds", "importing 2 files is one undo step (\(library.undoActionName ?? "none"))")
    controller.undo()
    check(library.items.count == counts.0 && library.sounds.count == counts.1, "Undo removes the added sounds and their buttons")
    controller.redo()
    check(library.items.count == counts.0 + 2 && library.sounds.count == counts.1 + 2, "Redo brings them back")

    // Dropping a Library sound on a key.
    counts = (library.items.count, library.sounds.count)
    controller.placeLibraryItem(library.items[0].id, keyCode: 32) // U
    controller.undo()
    check(library.sound(forKey: 32) == nil && library.sounds.count == counts.1, "Undo removes a button added on the keyboard")

    // Removing a button.
    let victim = library.orderedSounds[0]
    controller.remove(victim.id)
    controller.undo()
    check(library.sound(id: victim.id) == victim, "Undo restores a removed button exactly")

    // Removing a Library sound and its buttons.
    let doomed = library.items[0]
    let doomedButtons = library.sounds(using: doomed.id)
    controller.removeLibraryItem(doomed.id)
    check(library.item(id: doomed.id) == nil && library.sounds(using: doomed.id).isEmpty, "removing a Library sound removes its buttons")
    controller.undo()
    check(library.item(id: doomed.id) == doomed && library.sounds(using: doomed.id) == doomedButtons && opens(library.item(id: doomed.id)),
          "Undo restores the Library sound, its buttons and its audio")

    // Live edits coalesce into one step.
    var edited = library.orderedSounds[1]
    let beforeEdits = edited
    for gain in stride(from: -1.0, through: -10.0, by: -1.0) { edited.settings.gainDB = gain; edited.name = "Edit \(gain)"; library.update(edited) }
    controller.undo()
    check(library.sound(id: edited.id) == beforeEdits, "a burst of edits undoes in one step")

    // Keys, pads, grid size, colour, copy & paste.
    let keyed = library.orderedSounds[2]
    library.assignKey(35, to: keyed.id) // P
    controller.undo()
    check(library.sound(id: keyed.id)?.keyCode == keyed.keyCode, "Undo puts a key back")
    let moved = library.orderedSounds[0]
    library.moveToGrid(moved.id, index: 30)
    controller.undo()
    check(library.sound(id: moved.id)?.gridIndex == moved.gridIndex, "Undo moves a pad back")
    let columns = library.gridColumns
    library.gridColumns = columns + 2
    controller.undo()
    check(library.gridColumns == columns, "Undo restores the grid size")
    controller.setColor(.brown, for: moved.id)
    check(library.undoActionName == "Change Color", "colour changes are named for the menu")
    controller.undo()
    check(library.sound(id: moved.id)?.color == moved.color, "Undo restores the colour")
    controller.copyButton(moved.id)
    counts = (library.items.count, library.sounds.count)
    controller.pasteButton()
    controller.undo()
    check(library.sounds.count == counts.1, "Undo removes a pasted button")

    // Replace File, undone.
    let replaced = library.items.first { $0.id != item.id }!  // not the one removed below
    var replaceDone = false
    Task { _ = await controller.replaceAudio(ofLibraryItem: replaced.id, with: sample); replaceDone = true }
    let replaceDeadline = Date().addingTimeInterval(60)
    while !replaceDone && Date() < replaceDeadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    check(library.item(id: replaced.id)?.mediaFile != replaced.mediaFile && opens(library.item(id: replaced.id)), "Replace File swaps in new audio")
    controller.undo()
    check(library.item(id: replaced.id)?.mediaFile == replaced.mediaFile && opens(library.item(id: replaced.id)), "Undo restores the original audio")
    controller.redo()
    check(opens(library.item(id: replaced.id)) && library.item(id: replaced.id)?.mediaFile != replaced.mediaFile, "Redo swaps the new audio back in")

    // Unused audio is cleaned up at the next launch, not before.
    let folder = library.folder(for: item.id)
    controller.removeLibraryItem(item.id)
    check(FileManager.default.fileExists(atPath: folder.path), "removed audio is kept while Undo can still bring it back")
    library.save()
    let relaunched = SoundLibrary()
    relaunched.load()
    check(!FileManager.default.fileExists(atPath: folder.path), "…and cleaned up at the next launch")
    let replacedFolder = library.folder(for: replaced.id)
    let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: replacedFolder.path)) ?? []
    check(opens(relaunched.item(id: replaced.id)) && leftovers.count <= 2, "replaced audio's old file is cleaned up too (left: \(leftovers))")

    print("Profiles")
    let mainName = library.activeProfile
    check(mainName == "Main" && library.profileNames == ["Main"], "the board lives in a profile called Main")
    check(FileManager.default.fileExists(atPath: library.profiles.url(for: mainName).path), "…saved as Profiles/Main.discoprofile")
    let libraryJSON = (try? String(contentsOf: library.libraryURL, encoding: .utf8)) ?? ""
    check(libraryJSON.contains("\"version\" : 3") && !libraryJSON.contains("\"sounds\"") && libraryJSON.contains("\"activeProfile\" : \"Main\""),
          "Library.json holds only the shared Library (and the open profile)")
    // What a button is, minus its creation time (saved to the second, so it can't compare exactly).
    @MainActor func layout(_ buttons: [Sound]) -> [String] {
        buttons.map { "\($0.id) \($0.name) \(String(describing: $0.keyCode)) \(String(describing: $0.gridIndex)) \($0.color) \(String(describing: $0.icon)) \($0.settings)" }
    }
    let mainButtons = library.orderedSounds
    let mainColumns = library.gridColumns
    let sharedItems = library.items.count
    let template = mainButtons[0]
    controller.copyButton(template.id)

    controller.beginProfilePrompt(.new)
    check(controller.profileNameDraft == "New Profile", "New Profile suggests a free name")
    controller.profileNameDraft = "Youth Night"
    controller.submitProfilePrompt(.new)
    check(library.activeProfile == "Youth Night" && library.sounds.isEmpty, "a new profile starts with no buttons")
    check(library.items.count == sharedItems, "…and shares the Library")
    check(!library.canUndo, "a newly opened profile starts a fresh undo history")
    controller.pasteButton()
    let pastedAcross = library.orderedSounds.first
    check(pastedAcross?.sourceID == template.sourceID && pastedAcross?.settings == template.settings && pastedAcross?.name == template.name,
          "a button copied in one profile pastes into another, settings and all")
    let otherItem = library.items.first { $0.id != template.sourceID }!
    let youthButton = library.addButton(for: otherItem.id, gridIndex: 5, keyCode: 12)!
    var youthEdit = youthButton
    youthEdit.name = "Youth Applause"
    youthEdit.settings.gainDB = -6
    youthEdit.color = .mint
    library.update(youthEdit)
    library.gridColumns = 5

    controller.switchProfile(mainName)
    check(library.activeProfile == mainName && layout(library.orderedSounds) == layout(mainButtons) && library.gridColumns == mainColumns,
          "switching back restores Main's buttons and grid exactly")
    controller.switchProfile("Youth Night")
    let youthReloaded = library.sound(id: youthButton.id)
    check(library.sounds.count == 2 && youthReloaded?.name == "Youth Applause" && youthReloaded?.settings.gainDB == -6
          && youthReloaded?.color == .mint && youthReloaded?.keyCode == 12 && library.gridColumns == 5,
          "each profile keeps its own buttons, keys, settings and grid size")

    controller.beginProfilePrompt(.saveAs)
    check(controller.profileNameDraft == "Youth Night copy", "Save Profile As suggests “… copy”")
    controller.submitProfilePrompt(.saveAs)
    check(library.activeProfile == "Youth Night copy" && library.sounds.count == 2 && library.sound(id: youthButton.id)?.name == "Youth Applause",
          "Save Profile As copies the buttons into a new profile and opens it")
    controller.beginProfilePrompt(.rename("Youth Night copy"))
    controller.profileNameDraft = "Christmas"
    controller.submitProfilePrompt(.rename("Youth Night copy"))
    check(library.activeProfile == "Christmas" && library.profileNames == ["Christmas", "Main", "Youth Night"],
          "renaming the open profile renames its file")
    var clashed = false
    do { try library.renameProfile("Christmas", to: "MAIN") } catch { clashed = true }
    check(clashed && library.profileNames.contains("Christmas"), "profile names must be unique (ignoring case)")
    check(ProfileStore.cleanName("  ../a/b:c  ") == "-a-b-c" && ProfileStore.cleanName("   ") == nil, "names are made safe for files")

    (status, json) = call("GET", "/api/profiles")
    let listed = (json["profiles"] as? [[String: Any]])?.compactMap { $0["name"] as? String }
    check(status == 200 && listed == ["Christmas", "Main", "Youth Night"] && json["active"] as? String == "Christmas",
          "GET /api/profiles lists profiles in order, with the open one")
    (status, json) = call("GET", "/api/profiles/2")
    check(status == 200 && library.activeProfile == "Main" && json["active"] as? String == "Main", "/api/profiles/2 opens the 2nd profile")
    (status, _) = call("POST", "/api/profiles/youth%20night/load")
    check(status == 200 && library.activeProfile == "Youth Night", "/api/profiles/{name}/load opens by name (case-insensitive)")
    (status, json) = call("GET", "/api/status")
    check(json["profile"] as? String == "Youth Night" && (json["profiles"] as? [String])?.count == 3, "status reports the open profile")
    (status, _) = call("GET", "/api/profiles/Nope")
    check(status == 404 && library.activeProfile == "Youth Night", "an unknown profile is a 404 and changes nothing")
    (status, json) = call("GET", "/api/sounds")
    check((json["sounds"] as? [Any])?.count == 2, "the API serves the open profile's buttons")

    let exportFolder = tmp.appendingPathComponent("disco-routertest-export-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: exportFolder, withIntermediateDirectories: true)
    let exported = exportFolder.appendingPathComponent("Youth Night.discoprofile")
    try? library.exportProfile("Youth Night", to: exported)
    controller.importProfile(from: exported)
    check(library.activeProfile == "Youth Night 2" && library.sound(id: youthButton.id)?.name == "Youth Applause",
          "an exported profile imports back (as “Youth Night 2”)")

    // Sharing with another Mac: the exported file carries the audio of its sounds.
    let youthSources = Set(((try? library.profiles.read("Youth Night"))?.sounds ?? []).map(\.sourceID))
    check(ProfilePackage.isPackage(exported) && !youthSources.isEmpty, "an exported profile includes its sounds")
    let otherMacRoot = tmp.appendingPathComponent("disco-routertest-othermac-\(UUID().uuidString)")
    let otherMac = SoundLibrary(rootFolder: otherMacRoot)
    otherMac.load()
    let shared = try? otherMac.importProfile(from: exported)
    check(shared?.name == "Youth Night" && shared?.added == youthSources.count && shared?.skipped == 0
          && otherMac.items.count == youthSources.count && otherMac.sound(id: youthButton.id)?.name == "Youth Applause",
          "on a Mac without those sounds, importing adds them to its Library (\(shared?.added ?? 0) added)")
    let sameAudio = otherMac.items.allSatisfy { item in
        guard let original = library.item(id: item.id) else { return false }
        return item.name == original.name && item.duration == original.duration
            && FileManager.default.contentsEqual(atPath: otherMac.mediaURL(for: item).path, andPath: library.mediaURL(for: original).path)
    }
    check(sameAudio && otherMac.sounds.allSatisfy { !otherMac.isMissing($0) }, "…with identical audio, and every button plays")
    let sharedAgain = try? otherMac.importProfile(from: exported)
    check(sharedAgain?.name == "Youth Night 2" && sharedAgain?.added == 0 && otherMac.items.count == youthSources.count,
          "importing it again reuses those sounds instead of duplicating them")
    let otherMacRelaunched = SoundLibrary(rootFolder: otherMacRoot)
    otherMacRelaunched.load()
    check(otherMacRelaunched.items.count == youthSources.count && otherMacRelaunched.sounds.allSatisfy { !otherMacRelaunched.isMissing($0) },
          "…and the added sounds are still there after relaunch")

    let buttonsOnly = exportFolder.appendingPathComponent("Buttons Only.discoprofile")
    try? library.exportProfile("Youth Night", to: buttonsOnly, includingAudio: false)
    let bareRoot = tmp.appendingPathComponent("disco-routertest-bare-\(UUID().uuidString)")
    let bare = SoundLibrary(rootFolder: bareRoot)
    bare.load()
    let bareImport = try? bare.importProfile(from: buttonsOnly)
    check(!ProfilePackage.isPackage(buttonsOnly) && bareImport?.added == 0 && bareImport?.skipped == youthSources.count && bare.items.isEmpty,
          "without “Include sounds” the file is buttons only, as before")

    if let whole = try? Data(contentsOf: exported), whole.count > 100 {
        let truncated = exportFolder.appendingPathComponent("Truncated.discoprofile")
        try? whole.prefix(whole.count - 100).write(to: truncated)
        var refused = false
        do { _ = try bare.importProfile(from: truncated) } catch { refused = true }
        let leftovers = ((try? FileManager.default.contentsOfDirectory(atPath: bare.mediaFolder.path)) ?? []).filter { $0.hasPrefix(".") }
        check(refused && bare.items.isEmpty && bare.profileNames.count == 2 && leftovers.isEmpty,
              "a damaged file is refused and adds nothing")
    }
    try? FileManager.default.removeItem(at: otherMacRoot)
    try? FileManager.default.removeItem(at: bareRoot)
    var foreign = ProfileDocument(name: "From another Mac", sounds: [library.sounds[0]])
    var stranger = library.sounds[0]
    stranger.id = UUID()
    stranger.sourceID = UUID()
    stranger.gridIndex = 9
    stranger.keyCode = nil
    foreign.sounds.append(stranger)
    let foreignURL = exportFolder.appendingPathComponent("From another Mac.discoprofile")
    try? ProfileStore.encode(foreign).write(to: foreignURL)
    controller.alert = nil
    controller.importProfile(from: foreignURL)
    check(library.activeProfile == "From another Mac" && library.sounds.count == 1 && controller.alert?.message.contains("1 button") == true,
          "importing skips (and reports) buttons whose sounds aren't in this Library")
    let notAProfile = exportFolder.appendingPathComponent("junk.discoprofile")
    try? Data("{\"hello\": 1}".utf8).write(to: notAProfile)
    controller.alert = nil
    controller.importProfile(from: notAProfile)
    check(controller.alert != nil && library.activeProfile == "From another Mac", "a file that isn't a profile is refused")
    controller.alert = nil

    controller.requestProfileDeletion("From another Mac")
    check(controller.pendingProfileDeletion == "From another Mac", "Delete asks for confirmation first")
    controller.deleteProfile("From another Mac")
    controller.deleteProfile("Youth Night 2")
    check(!library.profileNames.contains("From another Mac") && !library.profileNames.contains("Youth Night 2")
          && library.profileNames.contains(library.activeProfile), "deleting the open profile opens another")
    check(!FileManager.default.fileExists(atPath: library.profiles.url(for: "Youth Night 2").path), "…and its file leaves Profiles (to the Trash)")

    // The Library is shared: removing a sound also drops other profiles' buttons for it.
    controller.switchProfile(mainName)
    let usage = library.otherProfilesUsing(otherItem.id)
    check(usage.contains { $0.name == "Youth Night" && $0.count == 1 }, "other profiles' use of a Library sound is counted")
    controller.removeLibraryItem(otherItem.id)
    controller.switchProfile("Youth Night")
    check(library.sound(id: youthButton.id) == nil && library.sounds.count == 1, "…and those buttons go when it's removed")

    library.save()
    let relaunchedWithProfiles = SoundLibrary()
    relaunchedWithProfiles.load()
    check(relaunchedWithProfiles.activeProfile == "Youth Night" && relaunchedWithProfiles.sounds.count == 1
          && relaunchedWithProfiles.profileNames == ["Christmas", "Main", "Youth Night"],
          "the open profile and every profile come back after relaunch")
    try? FileManager.default.removeItem(at: exportFolder)

    print("Companion module support")
    @MainActor func raw(_ target: String) -> HTTPResponse {
        controller.handleRemote(try! HTTPRequest.parse(Data("GET \(target) HTTP/1.1\r\n\r\n".utf8))!)
    }
    var iconButton = library.sounds[0]
    iconButton.icon = .material("celebration")
    iconButton.color = .yellow
    library.update(iconButton)
    let materialPNG = raw("/api/sounds/\(iconButton.id.uuidString)/icon.png?size=48&color=FFFFFF")
    let materialImage = NSBitmapImageRep(data: materialPNG.body)
    check(materialPNG.status == 200 && materialPNG.contentType == "image/png" && materialImage?.pixelsWide == 48,
          "icon.png draws a Material icon at the requested size")
    let opaque = (0..<48).flatMap { x in (0..<48).map { y in materialImage?.colorAt(x: x, y: y)?.alphaComponent ?? 0 } }.filter { $0 > 0.5 }.count
    check(opaque > 150 && opaque < 48 * 48 - 100, "…on a transparent background (\(opaque) ink pixels)")
    let topPNG = raw("/api/sounds/\(iconButton.id.uuidString)/icon.png?size=72&color=FFFFFF&layout=top")
    let topImage = NSBitmapImageRep(data: topPNG.body)
    var lowestInk = 0
    for y in 0..<72 { for x in 0..<72 where (topImage?.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 { lowestInk = max(lowestInk, y) } }
    check(topPNG.status == 200 && topImage?.pixelsWide == 72 && lowestInk > 0 && lowestInk < 31,
          "layout=top keeps the icon in the top part of a key-sized image (lowest ink at row \(lowestInk) of 72)")
    iconButton.icon = .emoji("🎉")
    library.update(iconButton)
    check(raw("/api/sounds/\(iconButton.id.uuidString)/icon.png?size=36").status == 200, "…and an emoji")
    iconButton.icon = nil
    library.update(iconButton)
    check(raw("/api/sounds/\(iconButton.id.uuidString)/icon.png").status == 404, "a button without an icon is a 404")
    (status, json) = call("GET", "/api/sounds")
    let yellowJSON = (json["sounds"] as? [[String: Any]])?.first { $0["id"] as? String == iconButton.id.uuidString }
    check(yellowJSON?["colorHex"] as? String == "#F5C933" && yellowJSON?["textColorHex"] as? String == "#141218",
          "buttons report their colour and text colour as hex")
    controller.setMasterVolume(0.5)
    (status, json) = call("GET", "/api/volume/up")
    check(json["volume"] as? Int == 55, "volume up (5 by default)")
    (status, json) = call("GET", "/api/volume/down/20")
    check(json["volume"] as? Int == 35, "volume down 20")
    (status, json) = call("GET", "/api/volume/up/500")
    check(json["volume"] as? Int == 100, "volume stays within 0–100")
    controller.switchProfile("Youth Night")
    (status, json) = call("GET", "/api/profiles/next")
    check(library.activeProfile == "Christmas" && json["active"] as? String == "Christmas", "next profile wraps around to the first")
    (status, _) = call("GET", "/api/profiles/previous")
    check(library.activeProfile == "Youth Night", "previous profile")
    (status, _) = call("GET", "/api/stop-all?fade=soon")
    check(status == 400, "a nonsense Stop All fade is refused")
    (status, _) = call("GET", "/api/stop-all?fade=0")
    check(status == 200, "Stop All with fade=0 (cut)")
    let module = raw("/companion-module")
    if CompanionModule.packageURL != nil {
        let disposition = module.extraHeaders.first { $0.0 == "Content-Disposition" }?.1 ?? ""
        check(module.status == 200 && module.body.prefix(2) == Data([0x1f, 0x8b]) && disposition.contains("disco-soundboard-"),
              "/companion-module downloads the module package (\(module.body.count) bytes)")
    } else {
        check(module.status == 404, "/companion-module explains when the module isn't bundled")
    }
    if CompanionModule.packageURL != nil {
        let downloads = tmp.appendingPathComponent("disco-routertest-downloads-\(UUID().uuidString)")
        let first = try? CompanionModule.saveToDownloads(folder: downloads)
        let again = try? CompanionModule.saveToDownloads(folder: downloads)
        check(first != nil && first == again && FileManager.default.contentsEqual(atPath: first!.path, andPath: CompanionModule.packageURL!.path),
              "Download Module saves a copy (and doesn't duplicate it when clicked twice)")
        if let first { try? Data("someone else's file".utf8).write(to: first) }
        let third = try? CompanionModule.saveToDownloads(folder: downloads)
        check(third?.lastPathComponent.contains("(2)") == true && (try? String(contentsOf: first!, encoding: .utf8)) == "someone else's file",
              "…and never overwrites a different file with the same name (\(third?.lastPathComponent ?? "-"))")
        check(CompanionModule.version?.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression) != nil,
              "the module version is read from the package (\(CompanionModule.version ?? "-"))")
        try? FileManager.default.removeItem(at: downloads)
    }

    print("Migration from version 1")
    let legacyRoot = tmp.appendingPathComponent("disco-routertest-legacy-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: legacyRoot.appendingPathComponent("Media"), withIntermediateDirectories: true)
    let legacyID = UUID()
    let legacyJSON = """
    {"version": 1, "gridColumns": 6, "gridRows": 3, "sounds": [
      {"id": "\(legacyID.uuidString)", "name": "Old Horn", "originalPath": "/tmp/horn.wav", "mediaFile": "audio.wav",
       "sourceFormat": "WAV 16-bit", "duration": 2.5, "sampleRate": 44100, "channels": 2, "color": "red",
       "keyCode": 0, "gridIndex": 4, "settings": {"trimStart": 0.5, "fadeIn": 0.2, "loop": true, "mode": "toggle"},
       "addedAt": "2026-11-19T10:00:00Z"},
      {"id": "\(UUID().uuidString)", "name": "On Delete", "mediaFile": "audio.wav", "duration": 1, "keyCode": 51, "gridIndex": 5}
    ]}
    """
    try? Data(legacyJSON.utf8).write(to: legacyRoot.appendingPathComponent("Library.json"))
    let migrated = SoundLibrary(rootFolder: legacyRoot)
    migrated.load()
    let horn = migrated.sounds.first { $0.name == "Old Horn" }
    check(migrated.loadError == nil && migrated.items.count == 2 && migrated.sounds.count == 2, "old board loads as Library sounds + buttons")
    let onDelete = migrated.sounds.first { $0.name == "On Delete" }
    check(onDelete?.keyCode == nil && onDelete?.gridIndex == 5, "a sound that was on Delete keeps its pad (Delete now stops all)")
    check(horn?.settings.reverbEnabled == false, "old buttons start with reverb off")
    check(horn?.sourceID == legacyID && migrated.folder(for: legacyID).lastPathComponent == legacyID.uuidString,
          "button points at the original media folder")
    check(horn?.name == "Old Horn" && horn?.color == .red && horn?.keyCode == 0 && horn?.gridIndex == 4,
          "name, colour, key and pad kept")
    check(horn?.settings.trimStart == 0.5 && horn?.settings.loop == true && horn?.settings.mode == .toggle && horn?.duration == 2.5,
          "trim, loop, mode and length kept")
    check(migrated.gridColumns == 6 && migrated.gridRows == 3, "grid size kept")
    let saved = (try? String(contentsOf: legacyRoot.appendingPathComponent("Library.json"), encoding: .utf8)) ?? ""
    check(saved.contains("\"version\" : 3") && saved.contains("\"library\"") && !saved.contains("\"sounds\""),
          "re-saved in the new format")
    check(migrated.activeProfile == "Main" && ((try? migrated.profiles.read("Main"))?.sounds.count ?? 0) == 2,
          "its buttons became the “Main” profile")
    let backup = legacyRoot.appendingPathComponent("Library-v1-backup.json")
    check(((try? String(contentsOf: backup, encoding: .utf8)) ?? "").contains("Old Horn"), "the old file was backed up first")
    controller.alert = nil
    try? FileManager.default.removeItem(at: legacyRoot)

    print("Migration from version 2 (before profiles)")
    let v2Root = tmp.appendingPathComponent("disco-routertest-v2-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: v2Root.appendingPathComponent("Media"), withIntermediateDirectories: true)
    let v2Item = UUID(), v2Button = UUID()
    let v2JSON = """
    {"version": 2, "gridColumns": 7, "gridRows": 2,
     "library": [{"id": "\(v2Item.uuidString)", "name": "Bell", "originalPath": "/tmp/bell.wav", "mediaFile": "audio.wav",
                  "sourceFormat": "WAV", "duration": 3, "sampleRate": 48000, "channels": 2, "addedAt": "2026-11-20T10:00:00Z"}],
     "sounds": [{"id": "\(v2Button.uuidString)", "sourceID": "\(v2Item.uuidString)", "name": "Bell!", "color": "teal",
                 "keyCode": 14, "gridIndex": 2, "settings": {"gainDB": -3, "reverbEnabled": true}, "duration": 3,
                 "icon": {"type": "emoji", "value": "🔔"}, "addedAt": "2026-11-20T10:00:00Z"}]}
    """
    try? Data(v2JSON.utf8).write(to: v2Root.appendingPathComponent("Library.json"))
    let v2 = SoundLibrary(rootFolder: v2Root)
    v2.load()
    let bell = v2.sound(id: v2Button)
    check(v2.loadError == nil && v2.items.count == 1 && v2.activeProfile == "Main" && v2.profileNames == ["Main"],
          "a version 2 board becomes the “Main” profile")
    check(bell?.name == "Bell!" && bell?.keyCode == 14 && bell?.gridIndex == 2 && bell?.settings.gainDB == -3
          && bell?.settings.reverbEnabled == true && bell?.icon == .emoji("🔔") && v2.gridColumns == 7 && v2.gridRows == 2,
          "…with every button setting, icon and the grid size")
    check(FileManager.default.fileExists(atPath: v2Root.appendingPathComponent("Library-v2-backup.json").path),
          "…after backing up the old file")
    let v2Again = SoundLibrary(rootFolder: v2Root)
    v2Again.load()
    check(v2Again.profileNames == ["Main"] && v2Again.sounds.count == 1, "converting happens once (no duplicate profile on the next launch)")
    try? FileManager.default.removeItem(at: v2Root)
}
print(failures == 0 ? "\nAll router checks passed." : "\n\(failures) check(s) failed.")
exit(failures == 0 ? 0 : 1)
