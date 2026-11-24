import Foundation
import CoreText
import SwiftUI

/// Google's Material Symbols (Rounded), bundled as a font. Icons are drawn as text in that
/// font; `MaterialSymbolsRounded.codepoints` maps each icon name to its character.
enum MaterialIcons {
    static let fontFile = "MaterialSymbolsRounded.ttf"
    static let codepointsFile = "MaterialSymbolsRounded.codepoints"
    static let postScriptName = "MaterialSymbolsRounded-Regular"

    /// Where the font lives: inside Disco.app, or (for tests and harnesses) the Vendor folder.
    static func resourceURL(_ name: String) -> URL? {
        var folders: [URL] = []
        if let resources = Bundle.main.resourceURL { folders.append(resources) }
        if let env = ProcessInfo.processInfo.environment["DISCO_RESOURCES"] { folders.append(URL(fileURLWithPath: env)) }
        folders.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Vendor/material-symbols"))
        return folders.map { $0.appendingPathComponent(name) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Registers the font with this process (once).
    static let isAvailable: Bool = {
        guard let url = resourceURL(fontFile) else { return false }
        var error: Unmanaged<CFError>?
        if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) { return true }
        // Already registered counts as success.
        return (CTFontCopyPostScriptName(CTFontCreateWithName(postScriptName as CFString, 12, nil)) as String) == postScriptName
    }()

    /// Icon name → character, e.g. "celebration" → "\u{ea65}".
    static let codepoints: [String: String] = {
        guard let url = resourceURL(codepointsFile), let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var map: [String: String] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ")
            guard parts.count == 2, let value = UInt32(parts[1], radix: 16), let scalar = Unicode.Scalar(value) else { continue }
            map[String(parts[0])] = String(Character(scalar))
        }
        return map
    }()

    static let allNames: [String] = codepoints.keys.sorted()

    static func glyph(_ name: String) -> String? { codepoints[name] }

    /// The icon font, filled (bolder and easier to read on small pads).
    static func font(size: CGFloat, filled: Bool = true) -> Font {
        guard isAvailable else { return .system(size: size) }
        let base = CTFontDescriptorCreateWithNameAndSize(postScriptName as CFString, size)
        // 'FILL' variation axis: 0 = outlined, 1 = filled.
        let fillAxis = NSNumber(value: 0x46494C4C as UInt32)
        let descriptor = CTFontDescriptorCreateCopyWithVariation(base, fillAxis, filled ? 1 : 0)
        return Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))
    }

    /// Names matching a search ("party", "music note"), best matches first.
    static func search(_ query: String, limit: Int = 240) -> [String] {
        let wanted = query.lowercased().trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "_")
        guard !wanted.isEmpty else { return suggested }
        let prefix = allNames.filter { $0.hasPrefix(wanted) }
        let contains = allNames.filter { !$0.hasPrefix(wanted) && $0.contains(wanted) }
        return Array((prefix + contains).prefix(limit))
    }

    /// A starting set that suits a soundboard (only names present in the font are kept).
    static let suggested: [String] = [
        "music_note", "queue_music", "graphic_eq", "album", "piano", "mic", "mic_external_on", "headphones",
        "volume_up", "campaign", "notifications_active", "celebration", "auto_awesome", "star", "favorite",
        "thumb_up", "front_hand", "waving_hand", "sentiment_very_satisfied", "mood", "sentiment_dissatisfied",
        "theater_comedy", "emoji_events", "cake", "local_fire_department", "bolt", "rocket_launch", "air",
        "water_drop", "thunderstorm", "pets", "child_care", "groups", "record_voice_over", "church",
        "menu_book", "lightbulb", "movie", "videocam", "tv", "sports_esports", "sports_score", "flag",
        "timer", "alarm", "door_open", "directions_walk", "handshake", "volunteer_activism", "check_circle",
        "cancel", "warning", "help", "priority_high", "play_arrow", "pause", "stop", "skip_next", "replay",
        "light_mode", "dark_mode", "cloud",
    ].filter { codepoints[$0] != nil }
}
