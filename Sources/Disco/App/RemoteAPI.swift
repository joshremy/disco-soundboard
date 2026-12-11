import Foundation

/// HTTP routes for remote control. Every route accepts GET or POST so it works with
/// Companion's "Generic HTTP" module, a browser address bar, or curl.
///
///   GET  /                                → web remote (open on a phone or tablet)
///   GET  /api                             → this list
///   GET  /api/status                      → what's playing
///   GET  /api/sounds                      → every button (key / pad) with pad number, key and state
///   GET  /api/library                     → every Library sound and how many buttons use it
///   GET  /api/layout                      → the keyboard layout (key positions) for remotes
///   GET  /api/profiles                    → every profile, and which is open
///        /api/profiles/{n | name}[/load]  → open a profile (n counts from 1, in the listed order)
///        /api/sounds/{ref}[/{action}]     → ref = pad number, exact name, or id
///        /api/pads/{n}[/{action}]         → pad number as shown on the grid (1-based)
///        /api/grid/{row}/{column}[/{action}]
///        /api/keys/{key}[/{action}]       → Q, F1, Space, Num5…
///        /api/sounds/{ref}/icon.png?size=72[&color=FFFFFF][&layout=top] → the button's icon as a
///                                         transparent PNG (layout=top: in the top half, for a key with a name below)
///        /api/stop-all[?fade=seconds]     → fade everything out (fade=0 cuts)
///        /api/volume[/{0-100} | /up[/step] | /down[/step]] → read, set or nudge master volume
///        /api/profiles/next | /previous   → open the next / previous profile
///   GET  /companion-module                → download Disco's Bitfocus Companion module (.tgz)
///   actions: trigger (default, same as pressing the key), play, stop[?fade=seconds], toggle, status
extension DiscoController {
    func handleRemote(_ request: HTTPRequest) -> HTTPResponse {
        guard ["GET", "POST", "PUT", "HEAD"].contains(request.method) else {
            return .error("Use GET or POST.", status: 405)
        }
        let parts = request.pathComponents
        if parts.isEmpty || parts == ["index.html"] || parts.first?.lowercased() == "remote" {
            return .html(WebRemote.page)
        }
        // Static files for the web remote: Home Screen / tab icons and the icon font.
        switch parts.first?.lowercased() {
        case "apple-touch-icon.png", "apple-touch-icon-precomposed.png": return iconResponse(size: 180)
        case "icon-192.png": return iconResponse(size: 192)
        case "icon-512.png": return iconResponse(size: 512)
        case "favicon.ico", "favicon.png": return iconResponse(size: 64)
        case "qr.png":
            // The same QR code as Settings › Remote (handy for printing or sharing).
            guard let url = QRCode.remoteURL(port: settings.remotePort), let png = QRCode.png(for: url) else {
                return .error("QR code unavailable.", status: 404)
            }
            return HTTPResponse(status: 200, contentType: "image/png", body: png)
        case "fonts":
            if parts[safe: 1] == MaterialIcons.fontFile, let data = Self.materialFontData {
                return .asset(data, type: "font/ttf")
            }
            return .error("Not found.", status: 404)
        case "companion-module", "companion", "companion-module.tgz":
            // So a Companion computer elsewhere on the network can fetch the module directly.
            guard let url = CompanionModule.packageURL, let data = try? Data(contentsOf: url) else {
                return .error("This copy of Disco doesn't include the Companion module.", status: 404)
            }
            return .download(data, type: "application/gzip", filename: url.lastPathComponent)
        default: break
        }
        guard parts.first?.lowercased() == "api" else {
            return .error("Not found. The API lives under /api.", status: 404)
        }
        let rest = Array(parts.dropFirst())
        guard let head = rest.first?.lowercased() else { return .json(apiHelp()) }

        switch head {
        case "status":
            return .json(statusJSON())

        case "layout":
            return .json(layoutJSON())

        case "library":
            return .json(["ok": true, "library": library.sortedItems.map(libraryItemJSON)])

        case "profiles", "profile":
            library.refreshProfileNames()
            guard let reference = rest[safe: 1] else { return .json(profilesJSON()) }
            if ["next", "previous", "prev"].contains(reference.lowercased()) {
                let names = library.profileNames
                if let index = names.firstIndex(of: library.activeProfile), names.count > 1 {
                    let step = reference.lowercased() == "next" ? 1 : names.count - 1
                    switchProfile(names[(index + step) % names.count])
                }
                return .json(profilesJSON())
            }
            guard let name = resolveProfile(reference) else {
                return .error("No profile matches “\(reference)”. Use its number (from 1) or exact name.", status: 404)
            }
            switch (rest[safe: 2] ?? "load").lowercased() {
            case "load", "open", "switch", "activate", "go": switchProfile(name)
            case "status", "info": break
            default: return .error("Unknown action. Use load or status.", status: 400)
            }
            return .json(profilesJSON())

        case "sounds":
            if rest.count == 1 {
                return .json(["ok": true, "gridColumns": library.gridColumns, "gridRows": library.gridRows,
                              "sounds": library.orderedSounds.map(soundJSON)])
            }
            guard let sound = resolveSound(rest[1]) else {
                return .error("No sound matches “\(rest[1])”. Use a pad number, the exact name, or the id.", status: 404)
            }
            if let action = rest[safe: 2]?.lowercased(), action == "icon" || action == "icon.png" {
                return iconResponse(for: sound, size: request.query["size"].flatMap(Int.init) ?? 72, color: request.query["color"],
                                    layout: request.query["layout"].flatMap { IconImage.Layout(rawValue: $0.lowercased()) } ?? .fill)
            }
            return perform(rest[safe: 2], on: sound, fade: request.query["fade"])

        case "pads", "pad":
            guard let number = rest[safe: 1].flatMap(Int.init), number >= 1 else {
                return .error("Use /api/pads/{number}, counting from 1.", status: 400)
            }
            guard let sound = library.sound(atGrid: number - 1) else {
                return .error("Pad \(number) is empty.", status: 404)
            }
            return perform(rest[safe: 2], on: sound, fade: request.query["fade"])

        case "grid":
            guard let row = rest[safe: 1].flatMap(Int.init), let column = rest[safe: 2].flatMap(Int.init),
                  row >= 1, column >= 1, column <= library.gridColumns else {
                return .error("Use /api/grid/{row}/{column}, counting from 1 (the grid has \(library.gridColumns) columns).", status: 400)
            }
            guard let sound = library.sound(atGrid: (row - 1) * library.gridColumns + (column - 1)) else {
                return .error("Row \(row), column \(column) is empty.", status: 404)
            }
            return perform(rest[safe: 3], on: sound, fade: request.query["fade"])

        case "keys", "key":
            guard let name = rest[safe: 1], let code = KeyboardLayout.keyCode(named: name) else {
                return .error("Unknown key “\(rest[safe: 1] ?? "")”. Try Q, F1, Space or Num5.", status: 404)
            }
            guard let sound = library.sound(forKey: code) else {
                return .error("No sound is assigned to \(KeyboardLayout.name(for: code)).", status: 404)
            }
            return perform(rest[safe: 2], on: sound, fade: request.query["fade"])

        case "stop-all", "stopall", "stop", "panic":
            if let raw = request.query["fade"] {
                guard let fade = Double(raw), fade >= 0 else { return .error("fade must be seconds (0 cuts instantly).", status: 400) }
                stopAll(fade: min(fade, 30))
            } else {
                stopAll()
            }
            return .json(["ok": true])

        case "volume":
            if let raw = rest[safe: 1]?.lowercased() {
                let current = settings.masterVolume * 100
                if raw == "up" || raw == "down" {
                    let step = rest[safe: 2].flatMap(Double.init) ?? 5
                    setMasterVolume((current + (raw == "up" ? step : -step)) / 100)
                } else {
                    guard let value = Double(raw) else { return .error("Volume must be 0–100, up or down.", status: 400) }
                    setMasterVolume(value / 100)
                }
            }
            return .json(["ok": true, "volume": Int((settings.masterVolume * 100).rounded())])

        default:
            return .error("Unknown endpoint. GET /api for the list.", status: 404)
        }
    }

    private func perform(_ action: String?, on sound: Sound, fade: String? = nil) -> HTTPResponse {
        switch (action ?? "trigger").lowercased() {
        case "trigger", "press", "fire", "go": trigger(sound.id)
        case "play", "start": play(sound.id)
        case "stop":
            if let fade, let seconds = Double(fade), seconds >= 0 { stop(sound.id, fade: min(seconds, 30)) } else { stop(sound.id) }
        case "toggle": toggle(sound.id)
        case "status", "info", "": break
        default:
            return .error("Unknown action “\(action ?? "")”. Use trigger, play, stop, toggle or status.", status: 400)
        }
        // Read back the fresh state (a stop with a fade still counts as playing until it ends).
        return .json(["ok": true, "sound": soundJSON(library.sound(id: sound.id) ?? sound)])
    }

    private func resolveProfile(_ reference: String) -> String? {
        let trimmed = reference.trimmingCharacters(in: .whitespaces)
        let names = library.profileNames
        if let exact = names.first(where: { $0.compare(trimmed, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
            return exact
        }
        if let number = Int(trimmed), number >= 1, number <= names.count { return names[number - 1] }
        return nil
    }

    private func profilesJSON() -> [String: Any] {
        let names = library.profileNames
        return [
            "ok": true,
            "active": library.activeProfile,
            "profiles": names.enumerated().map { index, name in
                ["number": index + 1, "name": name, "active": name == library.activeProfile] as [String: Any]
            },
        ]
    }

    private func resolveSound(_ reference: String) -> Sound? {
        let trimmed = reference.trimmingCharacters(in: .whitespaces)
        if let id = UUID(uuidString: trimmed) { return library.sound(id: id) }
        if let number = Int(trimmed), number >= 1, let sound = library.sound(atGrid: number - 1) { return sound }
        return library.orderedSounds.first { $0.name.compare(trimmed, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    }

    func soundJSON(_ sound: Sound) -> [String: Any] {
        let columns = max(1, library.gridColumns)
        var json: [String: Any] = [
            "id": sound.id.uuidString,
            "name": sound.name,
            "color": sound.color.rawValue,
            "colorHex": sound.color.hex,
            "textColorHex": sound.color.textHex,
            "mode": sound.settings.mode.rawValue,
            "loop": sound.settings.loop,
            "duration": Self.decimal(sound.playDuration, places: 3),
            "playing": isPlaying(sound.id),
            "libraryId": sound.sourceID.uuidString,
        ]
        // Keyboard-only buttons have no pad / row / column.
        json["pad"] = sound.gridIndex.map { $0 + 1 } ?? NSNull()
        json["row"] = sound.gridIndex.map { $0 / columns + 1 } ?? NSNull()
        json["column"] = sound.gridIndex.map { $0 % columns + 1 } ?? NSNull()
        json["key"] = sound.keyCode.map { KeyboardLayout.name(for: $0) } ?? NSNull()
        json["keyCode"] = sound.keyCode.map { Int($0) } ?? NSNull()
        json["librarySound"] = library.item(id: sound.sourceID)?.name ?? NSNull()
        switch sound.icon {
        case .emoji(let emoji)?: json["icon"] = ["type": "emoji", "value": emoji]
        case .material(let name)?: json["icon"] = ["type": "material", "value": name]
        case nil: json["icon"] = NSNull()
        }
        if let progress = audio.progress(for: sound.id) {
            json["elapsed"] = Self.decimal(progress.elapsed, places: 2)
            json["remaining"] = progress.loop ? NSNull() : Self.decimal(progress.length - progress.elapsed, places: 2)
        }
        return json
    }

    /// A number that serializes exactly as written ("3.741"), not as the nearest
    /// binary double ("3.7410000000000001") — friendlier for Companion variables.
    static func decimal(_ value: Double, places: Int) -> NSDecimalNumber {
        guard value.isFinite else { return .zero }
        return NSDecimalNumber(string: String(format: "%.\(places)f", max(0, value)))
    }

    private func statusJSON() -> [String: Any] {
        let playing = playingSoundIDs.compactMap { library.sound(id: $0) }.map(soundJSON)
        return [
            "ok": true,
            "app": "Disco",
            "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev",
            "sounds": library.sounds.count,
            "profile": library.activeProfile,
            "profiles": library.profileNames,
            "revision": library.revision,
            "playing": playing,
            "volume": Int((settings.masterVolume * 100).rounded()),
            "output": audio.currentDeviceName ?? "System Default",
        ]
    }

    private func apiHelp() -> [String: Any] {
        [
            "ok": true,
            "app": "Disco",
            "endpoints": [
                "GET /api/status",
                "GET /api/sounds",
                "GET /api/library",
                "GET /api/profiles",
                "GET|POST /api/profiles/{number | name}/load",
                "GET|POST /api/sounds/{pad number | name | id}/{trigger|play|stop|toggle|status}",
                "GET|POST /api/pads/{n}/{action}",
                "GET|POST /api/grid/{row}/{column}/{action}",
                "GET|POST /api/keys/{Q | F1 | Space | Num5 …}/{action}",
                "GET|POST /api/stop-all[?fade=seconds]",
                "GET|POST /api/volume/{0-100 | up | down}",
                "GET|POST /api/profiles/{next | previous}",
                "GET /api/sounds/{ref}/icon.png?size=72",
                "GET /companion-module",
            ],
            "actions": [
                "trigger": "Same as pressing the sound's key (respects Restart / Play-Stop / Overlap).",
                "play": "Start from the top.",
                "stop": "Stop, using the sound's fade-out.",
                "toggle": "Stop if playing, otherwise play.",
                "status": "Just report the sound's state.",
            ],
        ]
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

extension DiscoController {
    func libraryItemJSON(_ item: LibraryItem) -> [String: Any] {
        [
            "id": item.id.uuidString,
            "name": item.name,
            "duration": Self.decimal(item.duration, places: 3),
            "format": item.sourceFormat,
            "buttons": library.sounds(using: item.id).map(\.id.uuidString),
        ]
    }
}

extension DiscoController {
    /// Key rectangles in key units, so a remote can draw the same keyboard as the app.
    func layoutJSON() -> [String: Any] {
        let keys: [[String: Any]] = KeyboardLayout.positionedKeys().compactMap { placed in
            guard let code = placed.key.code else { return nil }
            return [
                "code": Int(code),
                "label": placed.key.label,
                "shift": placed.key.shiftLabel ?? NSNull(),
                "name": placed.key.name,
                "assignable": placed.key.assignable,
                "stop": KeyboardLayout.isStopKey(code),
                "x": Self.decimal(Double(placed.x), places: 3),
                "y": Self.decimal(Double(placed.y), places: 3),
                "w": Self.decimal(Double(placed.width), places: 3),
                "h": Self.decimal(Double(placed.height), places: 3),
            ]
        }
        return [
            "ok": true,
            "width": Self.decimal(Double(KeyboardLayout.layoutWidth), places: 3),
            "height": Self.decimal(Double(KeyboardLayout.layoutHeight), places: 3),
            "keys": keys,
        ]
    }
}

extension DiscoController {
    /// The bundled Material Symbols font, read once (it's served to remotes for icons).
    static let materialFontData: Data? = MaterialIcons.resourceURL(MaterialIcons.fontFile).flatMap { try? Data(contentsOf: $0) }

    fileprivate func iconResponse(size: Int) -> HTTPResponse {
        guard let png = TouchIcon.png(size: size) else { return .error("Icon unavailable.", status: 404) }
        return .asset(png, type: "image/png")
    }

    /// A button's icon as a transparent PNG, drawn in the button's text colour (or `color`,
    /// a hex colour like FFFFFF). Emoji keep their own colours.
    fileprivate func iconResponse(for sound: Sound, size: Int, color: String? = nil, layout: IconImage.Layout = .fill) -> HTTPResponse {
        guard let icon = sound.icon else { return .error("“\(sound.name)” has no icon.", status: 404) }
        var ink: (red: Double, green: Double, blue: Double) = sound.color.usesDarkText ? (0.08, 0.07, 0.09) : (1, 1, 1)
        if let hex = color?.trimmingCharacters(in: CharacterSet(charactersIn: "# ")), hex.count == 6, let value = UInt32(hex, radix: 16) {
            ink = (Double((value >> 16) & 255) / 255, Double((value >> 8) & 255) / 255, Double(value & 255) / 255)
        }
        guard let png = IconImage.png(for: icon, size: size, color: ink, layout: layout) else { return .error("Icon unavailable.", status: 404) }
        return .asset(png, type: "image/png")
    }
}
