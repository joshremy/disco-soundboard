import Foundation
import SwiftUI

// MARK: - Playback behaviour

enum PlaybackMode: String, Codable, CaseIterable, Identifiable {
    case restart
    case toggle
    case overlap

    var id: String { rawValue }

    var title: String {
        switch self {
        case .restart: return "Restart"
        case .toggle: return "Play / Stop"
        case .overlap: return "Overlap"
        }
    }

    var detail: String {
        switch self {
        case .restart: return "Every trigger starts the sound again from the top."
        case .toggle: return "The first trigger plays it; the next trigger stops it."
        case .overlap: return "Every trigger plays another copy on top of any already playing."
        }
    }

    var symbol: String {
        switch self {
        case .restart: return "arrow.counterclockwise"
        case .toggle: return "playpause.fill"
        case .overlap: return "square.stack.fill"
        }
    }
}

enum PadColor: String, Codable, CaseIterable, Identifiable {
    case slate, red, orange, yellow, green, mint, teal, blue, indigo, purple, pink, brown

    var id: String { rawValue }
    var name: String { rawValue.capitalized }

    /// The pad colour as 0…1 red, green, blue.
    var rgb: (red: Double, green: Double, blue: Double) {
        switch self {
        case .slate: return (0.36, 0.39, 0.47)
        case .red: return (0.89, 0.24, 0.27)
        case .orange: return (0.95, 0.52, 0.16)
        case .yellow: return (0.96, 0.79, 0.20)
        case .green: return (0.27, 0.74, 0.36)
        case .mint: return (0.22, 0.80, 0.69)
        case .teal: return (0.16, 0.62, 0.78)
        case .blue: return (0.23, 0.46, 0.95)
        case .indigo: return (0.40, 0.34, 0.90)
        case .purple: return (0.66, 0.33, 0.90)
        case .pink: return (0.93, 0.32, 0.64)
        case .brown: return (0.62, 0.45, 0.32)
        }
    }

    var color: Color { Color(red: rgb.red, green: rgb.green, blue: rgb.blue) }

    /// True for light colours, which need dark text.
    var usesDarkText: Bool { self == .yellow || self == .mint }

    /// Text colour that stays readable on top of the pad colour.
    var textColor: Color { usesDarkText ? Color.black.opacity(0.85) : .white }

    /// "#5C6378" — for remotes and Companion.
    var hex: String {
        String(format: "#%02X%02X%02X", Int((rgb.red * 255).rounded()), Int((rgb.green * 255).rounded()), Int((rgb.blue * 255).rounded()))
    }

    var textHex: String { usesDarkText ? "#141218" : "#FFFFFF" }
}

// MARK: - Effects

/// The room a button's reverb simulates.
enum ReverbSpace: String, Codable, CaseIterable, Identifiable {
    case smallRoom, mediumRoom, largeRoom, chamber, mediumHall, largeHall, plate, cathedral

    var id: String { rawValue }

    var title: String {
        switch self {
        case .smallRoom: return "Small Room"
        case .mediumRoom: return "Medium Room"
        case .largeRoom: return "Large Room"
        case .chamber: return "Chamber"
        case .mediumHall: return "Medium Hall"
        case .largeHall: return "Large Hall"
        case .plate: return "Plate"
        case .cathedral: return "Cathedral"
        }
    }

    /// Roughly how long the reverb keeps ringing after the sound ends, in seconds.
    var tail: Double {
        switch self {
        case .smallRoom: return 1.0
        case .mediumRoom: return 1.5
        case .largeRoom: return 2.0
        case .chamber: return 2.0
        case .mediumHall: return 2.5
        case .largeHall: return 3.5
        case .plate: return 2.5
        case .cathedral: return 6.0
        }
    }
}

/// Character presets for a button's distortion (Apple's built-in distortion unit).
enum DistortionStyle: String, Codable, CaseIterable, Identifiable {
    case off, telephone, radio, bitcrush, overdrive, blownSpeaker, alien

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Off"
        case .telephone: return "Telephone"
        case .radio: return "Radio"
        case .bitcrush: return "Bitcrush"
        case .overdrive: return "Overdrive"
        case .blownSpeaker: return "Blown Speaker"
        case .alien: return "Alien"
        }
    }
}

/// The shape of one EQ band.
enum EQBandKind: String, Codable, CaseIterable {
    case lowCut, lowShelf, bell, highShelf, highCut

    var title: String {
        switch self {
        case .lowCut: return "Low Cut"
        case .lowShelf: return "Low Shelf"
        case .bell: return "Bell"
        case .highShelf: return "High Shelf"
        case .highCut: return "High Cut"
        }
    }

    /// Cuts only have a frequency; shelves and bells also have a gain.
    var hasGain: Bool { self != .lowCut && self != .highCut }
    /// Only bells have a width (Q).
    var hasQ: Bool { self == .bell }
}

/// One band of a button's parametric EQ.
struct EQBand: Codable, Hashable {
    var kind: EQBandKind
    var enabled: Bool = false
    /// Hz, 20 … 20 000.
    var frequency: Double
    /// dB, -18 … 18 (ignored by cuts).
    var gain: Double = 0
    /// Width of a bell, 0.3 (wide) … 10 (narrow).
    var q: Double = 1

    static let frequencyRange: ClosedRange<Double> = 20...20_000
    static let gainRange: ClosedRange<Double> = -18...18
    static let qRange: ClosedRange<Double> = 0.3...10

    /// True when the band changes the sound.
    var isActive: Bool { enabled && (!kind.hasGain || abs(gain) > 0.05) }

    /// Low cut, low shelf, three bells, high shelf, high cut — all off to start with.
    static let defaults: [EQBand] = [
        EQBand(kind: .lowCut, frequency: 40),
        EQBand(kind: .lowShelf, frequency: 120),
        EQBand(kind: .bell, frequency: 300),
        EQBand(kind: .bell, frequency: 1_000),
        EQBand(kind: .bell, frequency: 3_500),
        EQBand(kind: .highShelf, frequency: 8_000),
        EQBand(kind: .highCut, frequency: 16_000),
    ]
}

// MARK: - Sound

struct PlaybackSettings: Codable, Hashable {
    /// Seconds into the file where playback starts.
    var trimStart: Double = 0
    /// Seconds into the file where playback ends. `nil` means the end of the file.
    var trimEnd: Double? = nil
    /// Volume adjustment in decibels (-60 … +24).
    var gainDB: Double = 0
    var fadeIn: Double = 0
    var fadeOut: Double = 0
    var loop: Bool = false
    var mode: PlaybackMode = .restart
    /// Stop every other sound when this one is triggered.
    var stopsOthers: Bool = false
    // Effects
    var reverbEnabled: Bool = false
    var reverbSpace: ReverbSpace = .mediumHall
    /// Wet / dry balance, 0 (all dry) … 100 (all reverb).
    var reverbMix: Double = 30
    /// Play the trimmed region backwards.
    var reverse: Bool = false
    /// Left / right placement, -1 (left) … 0 (centre) … 1 (right).
    var pan: Double = 0
    /// Pitch shift in semitones (-12 … 12).
    var pitch: Double = 0
    /// Playback speed, 0.5× … 2×.
    var speed: Double = 1
    /// Tape-style speed: pitch rises and falls with the speed (varispeed). When off, the
    /// speed changes without changing the pitch.
    var tapeSpeed: Bool = false
    /// Echo.
    var delayEnabled: Bool = false
    var delayTime: Double = 0.3
    /// How much of each echo feeds the next, 0 … 90 %.
    var delayFeedback: Double = 35
    var delayMix: Double = 30
    var distortion: DistortionStyle = .off
    var distortionMix: Double = 100
    /// Parametric EQ, always `EQBand.defaults.count` bands in the same order.
    var eq: [EQBand] = EQBand.defaults

    var eqOn: Bool { eq.contains { $0.isActive } }
    var pitchOn: Bool { abs(pitch) > 0.005 }
    var speedOn: Bool { abs(speed - 1) > 0.005 }

    /// True when anything `resetEffects()` would reset is changed from its default.
    var hasEffects: Bool {
        reverbEnabled || pitchOn || speedOn || tapeSpeed || delayEnabled || distortion != .off || eq != EQBand.defaults
    }

    /// Puts every effect (reverb included) back to its default; trim, level and fades stay.
    mutating func resetEffects() {
        let d = PlaybackSettings()
        reverbEnabled = d.reverbEnabled; reverbSpace = d.reverbSpace; reverbMix = d.reverbMix
        pitch = d.pitch; speed = d.speed; tapeSpeed = d.tapeSpeed
        delayEnabled = d.delayEnabled; delayTime = d.delayTime
        delayFeedback = d.delayFeedback; delayMix = d.delayMix
        distortion = d.distortion; distortionMix = d.distortionMix
        eq = d.eq
    }

    init() {}

    enum CodingKeys: String, CodingKey {
        case trimStart, trimEnd, gainDB, fadeIn, fadeOut, loop, mode, stopsOthers
        case reverbEnabled, reverbSpace, reverbMix
        case reverse, pan, pitch, speed, tapeSpeed
        case delayEnabled, delayTime, delayFeedback, delayMix
        case distortion, distortionMix
        case eq
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PlaybackSettings()
        trimStart = c.value(.trimStart, default: d.trimStart)
        trimEnd = (try? c.decodeIfPresent(Double.self, forKey: .trimEnd)) ?? nil
        gainDB = c.value(.gainDB, default: d.gainDB)
        fadeIn = c.value(.fadeIn, default: d.fadeIn)
        fadeOut = c.value(.fadeOut, default: d.fadeOut)
        loop = c.value(.loop, default: d.loop)
        mode = c.value(.mode, default: d.mode)
        stopsOthers = c.value(.stopsOthers, default: d.stopsOthers)
        reverbEnabled = c.value(.reverbEnabled, default: d.reverbEnabled)
        reverbSpace = c.value(.reverbSpace, default: d.reverbSpace)
        reverbMix = c.value(.reverbMix, default: d.reverbMix)
        reverse = c.value(.reverse, default: d.reverse)
        pan = c.value(.pan, default: d.pan)
        pitch = c.value(.pitch, default: d.pitch)
        speed = c.value(.speed, default: d.speed)
        tapeSpeed = c.value(.tapeSpeed, default: d.tapeSpeed)
        delayEnabled = c.value(.delayEnabled, default: d.delayEnabled)
        delayTime = c.value(.delayTime, default: d.delayTime)
        delayFeedback = c.value(.delayFeedback, default: d.delayFeedback)
        delayMix = c.value(.delayMix, default: d.delayMix)
        distortion = c.value(.distortion, default: d.distortion)
        distortionMix = c.value(.distortionMix, default: d.distortionMix)
        let bands = c.value(.eq, default: d.eq)
        eq = bands.count == d.eq.count ? bands : d.eq
    }
}

// MARK: - Library sound (the audio itself)

/// One audio file in the Library. Disco plays its own copy in `Media/<id>/`, so the
/// original can be moved or deleted without affecting anything.
struct LibraryItem: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    /// Where the file was imported from (for reference only).
    var originalPath: String
    /// File name of Disco's playable copy inside `Media/<id>/`.
    var mediaFile: String
    /// Human readable description of the source format, e.g. "MP3" or "OGG (via ffmpeg)".
    var sourceFormat: String
    var duration: Double
    var sampleRate: Double
    var channels: Int
    var addedAt: Date

    init(id: UUID = UUID(), name: String, originalPath: String, mediaFile: String, sourceFormat: String,
         duration: Double, sampleRate: Double, channels: Int, addedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.originalPath = originalPath
        self.mediaFile = mediaFile
        self.sourceFormat = sourceFormat
        self.duration = duration
        self.sampleRate = sampleRate
        self.channels = channels
        self.addedAt = addedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, name, originalPath, mediaFile, sourceFormat, duration, sampleRate, channels, addedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        mediaFile = try c.decode(String.self, forKey: .mediaFile)
        name = c.value(.name, default: "Untitled")
        originalPath = c.value(.originalPath, default: "")
        sourceFormat = c.value(.sourceFormat, default: "Audio")
        duration = c.value(.duration, default: 0)
        sampleRate = c.value(.sampleRate, default: 48_000)
        channels = c.value(.channels, default: 2)
        addedAt = c.value(.addedAt, default: Date())
    }

    var channelDescription: String {
        switch channels {
        case 1: return "Mono"
        case 2: return "Stereo"
        default: return "\(channels) ch"
        }
    }
}

// MARK: - Button icon

/// An optional icon shown on a button: an Apple emoji or a Google Material Symbol.
enum ButtonIcon: Codable, Hashable {
    case emoji(String)
    /// A Material Symbols icon name, e.g. "celebration".
    case material(String)

    private enum CodingKeys: String, CodingKey { case type, value }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let value = try c.decode(String.self, forKey: .value)
        switch try c.decode(String.self, forKey: .type) {
        case "emoji": self = .emoji(value)
        case "material": self = .material(value)
        default: throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Unknown icon type")
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .emoji(let value): try c.encode("emoji", forKey: .type); try c.encode(value, forKey: .value)
        case .material(let name): try c.encode("material", forKey: .type); try c.encode(name, forKey: .value)
        }
    }
}

// MARK: - Button (a key and/or grid pad that plays a Library sound)

/// A button on the keyboard and/or grid. Several buttons can play the same Library
/// sound, each with its own name, colour, trim, fades, volume and behaviour.
struct Sound: Identifiable, Codable, Hashable {
    var id: UUID
    /// The Library sound this button plays.
    var sourceID: UUID
    var name: String
    var color: PadColor
    /// macOS virtual key code of the assigned keyboard shortcut.
    var keyCode: UInt16?
    /// Zero-based position on the grid (row-major), or nil for a keyboard-only button.
    var gridIndex: Int?
    var settings: PlaybackSettings
    /// Optional emoji or Material icon shown on the button.
    var icon: ButtonIcon?
    /// Length of the Library sound (cached here for trim maths; kept in sync).
    var duration: Double
    var addedAt: Date

    init(id: UUID = UUID(), sourceID: UUID, name: String, color: PadColor = .slate, keyCode: UInt16? = nil,
         gridIndex: Int?, settings: PlaybackSettings = PlaybackSettings(), duration: Double) {
        self.id = id
        self.sourceID = sourceID
        self.name = name
        self.color = color
        self.keyCode = keyCode
        self.gridIndex = gridIndex
        self.settings = settings
        self.duration = duration
        self.addedAt = Date()
    }

    enum CodingKeys: String, CodingKey {
        case id, sourceID, name, color, keyCode, gridIndex, settings, icon, duration, addedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        sourceID = try c.decode(UUID.self, forKey: .sourceID)
        name = c.value(.name, default: "Untitled")
        color = c.value(.color, default: .slate)
        keyCode = (try? c.decodeIfPresent(UInt16.self, forKey: .keyCode)) ?? nil
        gridIndex = (try? c.decodeIfPresent(Int.self, forKey: .gridIndex)) ?? nil
        settings = c.value(.settings, default: PlaybackSettings())
        icon = (try? c.decodeIfPresent(ButtonIcon.self, forKey: .icon)) ?? nil
        duration = c.value(.duration, default: 0)
        addedAt = c.value(.addedAt, default: Date())
    }

    // Trim helpers, always clamped to the real file length.
    var trimStart: Double { min(max(0, settings.trimStart), duration) }
    var trimEnd: Double { min(duration, max(trimStart, settings.trimEnd ?? duration)) }
    var playLength: Double { max(0, trimEnd - trimStart) }
    var isTrimmed: Bool { trimStart > 0.0005 || trimEnd < duration - 0.0005 }

    /// The trimmed region in playback order: the same as trimStart / trimEnd, but mirrored
    /// (measured from the end of the file) when the button plays backwards. The editor
    /// shows reversed sounds flipped, so these are the times it displays.
    var playStart: Double { settings.reverse ? duration - trimEnd : trimStart }
    var playEnd: Double { settings.reverse ? duration - trimStart : trimEnd }
    /// How long one pass actually takes, after the speed setting.
    var playDuration: Double { playLength / min(4, max(0.25, settings.speed)) }

    /// "Pad 3 · Q", "Pad 3", "Q key", for lists.
    var locationDescription: String {
        let pad = gridIndex.map { "Pad \($0 + 1)" }
        let key = keyCode.map { KeyboardLayout.name(for: $0) }
        switch (pad, key) {
        case let (pad?, key?): return "\(pad) · \(key)"
        case let (pad?, nil): return pad
        case let (nil, key?): return "\(key) key"
        default: return "Not placed"
        }
    }
}

// MARK: - Library document (Library.json)

/// Library.json: the shared Library sounds, plus which profile is open. Since version 3 the
/// buttons live in profile files (see `ProfileDocument`); versions 1 and 2 kept one set of
/// buttons here, which is read once and turned into the first profile.
struct BoardDocument: Codable {
    static let currentVersion = 3

    var version: Int = BoardDocument.currentVersion
    var library: [LibraryItem] = []
    /// The open profile's name (its file name in Profiles/).
    var activeProfile: String?
    /// Buttons and grid size from a version 1–2 file (before profiles). Never written.
    var sounds: [Sound] = []
    var gridColumns: Int = 8
    var gridRows: Int = 4

    init() {}

    enum CodingKeys: String, CodingKey { case version, library, activeProfile, sounds, gridColumns, gridRows }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = c.value(.version, default: 1)
        activeProfile = (try? c.decodeIfPresent(String.self, forKey: .activeProfile)) ?? nil
        gridColumns = c.value(.gridColumns, default: 8)
        gridRows = c.value(.gridRows, default: 4)
        if version >= 2 {
            library = c.value(.library, default: [])
            sounds = c.value(.sounds, default: [])
        } else {
            // Version 1 stored one combined "sound" per button. Each becomes a Library sound
            // plus one button with the same id, so its media folder (Media/<id>) stays valid.
            let legacy = c.value(.sounds, default: [LegacySound]())
            library = legacy.map {
                LibraryItem(id: $0.id, name: $0.name, originalPath: $0.originalPath, mediaFile: $0.mediaFile,
                            sourceFormat: $0.sourceFormat, duration: $0.duration, sampleRate: $0.sampleRate,
                            channels: $0.channels, addedAt: $0.addedAt)
            }
            sounds = legacy.map {
                var button = Sound(id: $0.id, sourceID: $0.id, name: $0.name, color: $0.color, keyCode: $0.keyCode,
                                   gridIndex: $0.gridIndex, settings: $0.settings, duration: $0.duration)
                button.addedAt = $0.addedAt
                return button
            }
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(BoardDocument.currentVersion, forKey: .version)
        try c.encode(library, forKey: .library)
        try c.encodeIfPresent(activeProfile, forKey: .activeProfile)
    }
}

// MARK: - Profile document (Profiles/<name>.discoprofile)

/// One profile: a whole set of buttons — which keys and pads they're on, and each button's
/// name, colour, icon, trim, fades, level, effects and behaviour — plus the grid size.
/// Buttons point at Library sounds by id; the Library itself is shared by every profile.
struct ProfileDocument: Codable {
    static let format = "disco-profile"
    static let currentVersion = 1

    var name: String
    var gridColumns: Int = 8
    var gridRows: Int = 4
    var sounds: [Sound] = []

    init(name: String, gridColumns: Int = 8, gridRows: Int = 4, sounds: [Sound] = []) {
        self.name = name
        self.gridColumns = gridColumns
        self.gridRows = gridRows
        self.sounds = sounds
    }

    enum CodingKeys: String, CodingKey { case format, version, name, gridColumns, gridRows, sounds }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let format = (try? c.decodeIfPresent(String.self, forKey: .format)) ?? nil
        guard format == ProfileDocument.format, c.contains(.sounds) else {
            throw DecodingError.dataCorruptedError(forKey: .format, in: c, debugDescription: "Not a Disco profile")
        }
        name = c.value(.name, default: "Profile")
        gridColumns = c.value(.gridColumns, default: 8)
        gridRows = c.value(.gridRows, default: 4)
        sounds = try c.decode([Sound].self, forKey: .sounds)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(ProfileDocument.format, forKey: .format)
        try c.encode(ProfileDocument.currentVersion, forKey: .version)
        try c.encode(name, forKey: .name)
        try c.encode(gridColumns, forKey: .gridColumns)
        try c.encode(gridRows, forKey: .gridRows)
        try c.encode(sounds, forKey: .sounds)
    }
}

/// The version-1 sound record, only used to read old Library.json files.
private struct LegacySound: Decodable {
    var id: UUID
    var name: String
    var originalPath: String
    var mediaFile: String
    var sourceFormat: String
    var duration: Double
    var sampleRate: Double
    var channels: Int
    var color: PadColor
    var keyCode: UInt16?
    var gridIndex: Int
    var settings: PlaybackSettings
    var addedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, name, originalPath, mediaFile, sourceFormat, duration, sampleRate, channels
        case color, keyCode, gridIndex, settings, addedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        mediaFile = try c.decode(String.self, forKey: .mediaFile)
        name = c.value(.name, default: "Untitled")
        originalPath = c.value(.originalPath, default: "")
        sourceFormat = c.value(.sourceFormat, default: "Audio")
        duration = c.value(.duration, default: 0)
        sampleRate = c.value(.sampleRate, default: 48_000)
        channels = c.value(.channels, default: 2)
        color = c.value(.color, default: .slate)
        keyCode = (try? c.decodeIfPresent(UInt16.self, forKey: .keyCode)) ?? nil
        gridIndex = c.value(.gridIndex, default: 0)
        settings = c.value(.settings, default: PlaybackSettings())
        addedAt = c.value(.addedAt, default: Date())
    }
}

extension KeyedDecodingContainer {
    /// Decodes a value if present and valid, otherwise returns the default. Keeps old
    /// library files loading after new settings are added.
    func value<T: Decodable>(_ key: Key, default fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }
}

// MARK: - Formatting

enum TimeFormat {
    /// Compact duration: "7.2s", "1:05".
    static func short(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--" }
        if seconds < 10 { return String(format: "%.1fs", seconds) }
        let total = Int(seconds.rounded())
        if total >= 3600 { return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60) }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// Countdown style: "-0:07".
    static func remaining(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "--" }
        let total = Int(max(0, seconds).rounded(.up))
        return String(format: "-%d:%02d", total / 60, total % 60)
    }

    /// Millisecond precision: "1:05.250".
    static func precise(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "--" }
        let s = max(0, seconds)
        let minutes = Int(s / 60)
        return String(format: "%d:%06.3f", minutes, s - Double(minutes) * 60)
    }
}
