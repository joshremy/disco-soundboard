import Foundation
import Observation
import Carbon.HIToolbox

enum BoardViewMode: String, CaseIterable, Identifiable {
    case keyboard, grid
    var id: String { rawValue }
}

/// Modifier combo for background (global) hotkeys.
enum GlobalModifier: String, CaseIterable, Identifiable {
    case controlOption, controlShift, optionShift, controlOptionCommand

    var id: String { rawValue }

    var symbols: String {
        switch self {
        case .controlOption: return "⌃⌥"
        case .controlShift: return "⌃⇧"
        case .optionShift: return "⌥⇧"
        case .controlOptionCommand: return "⌃⌥⌘"
        }
    }

    var carbonFlags: UInt32 {
        switch self {
        case .controlOption: return UInt32(controlKey | optionKey)
        case .controlShift: return UInt32(controlKey | shiftKey)
        case .optionShift: return UInt32(optionKey | shiftKey)
        case .controlOptionCommand: return UInt32(controlKey | optionKey | cmdKey)
        }
    }
}

/// App-wide preferences stored in UserDefaults (the board itself lives in Library.json).
@MainActor
@Observable
final class AppSettings {
    @ObservationIgnored private let defaults = UserDefaults.standard

    var viewMode: BoardViewMode { didSet { defaults.set(viewMode.rawValue, forKey: "viewMode") } }
    /// Whether the sound editor sidebar (right side) is open.
    var showEditor: Bool { didSet { defaults.set(showEditor, forKey: "showEditor") } }
    /// Whether the Library sidebar (left side) is open.
    var showLibrary: Bool { didSet { defaults.set(showLibrary, forKey: "showLibrary") } }
    var libraryWidth: Double { didSet { defaults.set(libraryWidth, forKey: "libraryWidth") } }
    var editorWidth: Double { didSet { defaults.set(editorWidth, forKey: "editorWidth") } }
    var masterVolume: Double { didSet { defaults.set(masterVolume, forKey: "masterVolume") } }
    /// nil = follow the system default output.
    var outputDeviceUID: String? { didSet { defaults.set(outputDeviceUID, forKey: "outputDeviceUID") } }
    /// Fade used by Stop All and by "stop other sounds".
    var stopAllFade: Double { didSet { defaults.set(stopAllFade, forKey: "stopAllFade") } }
    var remoteEnabled: Bool { didSet { defaults.set(remoteEnabled, forKey: "remoteEnabled") } }
    var remotePort: Int { didSet { defaults.set(remotePort, forKey: "remotePort") } }
    var globalHotkeysEnabled: Bool { didSet { defaults.set(globalHotkeysEnabled, forKey: "globalHotkeysEnabled") } }
    var globalModifier: GlobalModifier { didSet { defaults.set(globalModifier.rawValue, forKey: "globalModifier") } }
    /// Optional user-chosen ffmpeg (Disco ships its own).
    var ffmpegPath: String? { didSet { defaults.set(ffmpegPath, forKey: FFmpeg.customPathKey) } }

    static let defaultRemotePort = 34726 // "DISCO" on a phone keypad

    init() {
        let d = UserDefaults.standard
        viewMode = BoardViewMode(rawValue: d.string(forKey: "viewMode") ?? "") ?? .keyboard
        showEditor = d.object(forKey: "showEditor") as? Bool ?? false
        showLibrary = d.object(forKey: "showLibrary") as? Bool ?? true
        libraryWidth = d.object(forKey: "libraryWidth") as? Double ?? 260
        editorWidth = d.object(forKey: "editorWidth") as? Double ?? 340
        masterVolume = d.object(forKey: "masterVolume") as? Double ?? 1.0
        outputDeviceUID = d.string(forKey: "outputDeviceUID")
        stopAllFade = d.object(forKey: "stopAllFade") as? Double ?? 0.4
        remoteEnabled = d.object(forKey: "remoteEnabled") as? Bool ?? true
        remotePort = d.object(forKey: "remotePort") as? Int ?? AppSettings.defaultRemotePort
        globalHotkeysEnabled = d.object(forKey: "globalHotkeysEnabled") as? Bool ?? false
        globalModifier = GlobalModifier(rawValue: d.string(forKey: "globalModifier") ?? "") ?? .controlOption
        ffmpegPath = d.string(forKey: FFmpeg.customPathKey)
    }
}
