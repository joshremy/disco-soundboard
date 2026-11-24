import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Theme

enum Theme {
    static let background = Color(red: 0.075, green: 0.067, blue: 0.11)
    static let panel = Color(red: 0.11, green: 0.10, blue: 0.16)
    static let keyFace = Color(red: 0.17, green: 0.16, blue: 0.23)
    static let keyFaceMuted = Color(red: 0.12, green: 0.11, blue: 0.16)
    static let accent = Color(red: 0.98, green: 0.36, blue: 0.80)
    static let accent2 = Color(red: 0.24, green: 0.80, blue: 1.0)
    static let stop = Color(red: 0.90, green: 0.28, blue: 0.30)
    static let discoGradient = LinearGradient(colors: [Color(red: 1, green: 0.37, blue: 0.82),
                                                       Color(red: 0.48, green: 0.36, blue: 1),
                                                       Color(red: 0.18, green: 0.83, blue: 1)],
                                              startPoint: .leading, endPoint: .trailing)
}

// MARK: - Drag & drop

/// Buttons are dragged as "disco-sound:<uuid>", Library sounds as "disco-library:<uuid>";
/// files arrive as file URLs.
enum DropSupport {
    static let buttonPrefix = "disco-sound:"
    static let libraryPrefix = "disco-library:"
    static let types: [UTType] = [.fileURL, .plainText]

    static func provider(for id: UUID) -> NSItemProvider {
        NSItemProvider(object: (buttonPrefix + id.uuidString) as NSString)
    }

    static func libraryProvider(for id: UUID) -> NSItemProvider {
        NSItemProvider(object: (libraryPrefix + id.uuidString) as NSString)
    }

    @discardableResult
    static func handle(_ providers: [NSItemProvider],
                       sound: @escaping @MainActor (UUID) -> Void,
                       library: @escaping @MainActor (UUID) -> Void = { _ in },
                       files: @escaping @MainActor ([URL]) -> Void) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        if !fileProviders.isEmpty {
            loadURLs(fileProviders) { urls in
                Task { @MainActor in files(urls) }
            }
            return true
        }
        guard let textProvider = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return false }
        _ = textProvider.loadObject(ofClass: String.self) { string, _ in
            guard let string else { return }
            if string.hasPrefix(buttonPrefix), let id = UUID(uuidString: String(string.dropFirst(buttonPrefix.count))) {
                Task { @MainActor in sound(id) }
            } else if string.hasPrefix(libraryPrefix), let id = UUID(uuidString: String(string.dropFirst(libraryPrefix.count))) {
                Task { @MainActor in library(id) }
            }
        }
        return true
    }

    private static func loadURLs(_ providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) {
        let group = DispatchGroup()
        let lock = NSLock()
        var results = [URL?](repeating: nil, count: providers.count)
        for (index, provider) in providers.enumerated() {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                lock.lock()
                results[index] = url
                lock.unlock()
                group.leave()
            }
        }
        group.notify(queue: .main) { completion(results.compactMap { $0 }) }
    }
}

extension View {
    /// Makes a view draggable as a button (or not at all when `id` is nil).
    @ViewBuilder
    func soundDrag(_ id: UUID?) -> some View {
        if let id {
            onDrag { DropSupport.provider(for: id) }
        } else {
            self
        }
    }

    /// Makes a view draggable as a Library sound (dropping it makes a new button).
    func libraryDrag(_ id: UUID) -> some View {
        onDrag { DropSupport.libraryProvider(for: id) }
    }
}

// MARK: - Window access

/// Hands the hosting NSWindow to the controller so keyboard shortcuts know which window is the board.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { if let window = view.window { onWindow(window) } }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let window = nsView.window { onWindow(window) }
    }
}

// MARK: - Small pieces

struct KeyBadge: View {
    let code: UInt16
    var compact = false

    var body: some View {
        Text(KeyboardLayout.name(for: code))
            .font(.system(size: compact ? 10 : 11, weight: .semibold, design: .rounded))
            .padding(.horizontal, compact ? 4 : 6)
            .padding(.vertical, compact ? 1 : 2)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.32)))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
            .foregroundStyle(.white)
            .lineLimit(1)
    }
}

/// Animated speaker icon shown next to playing sounds.
struct PlayingIndicator: View {
    var body: some View {
        Image(systemName: "speaker.wave.2.fill")
            .symbolEffect(.variableColor.iterative, options: .repeating)
            .foregroundStyle(Theme.accent)
    }
}

/// Progress bar for a playing sound; only redraws while the sound plays.
struct PlaybackProgressBar: View {
    let soundID: UUID
    var height: CGFloat = 4
    var color: Color = .white
    @Environment(DiscoController.self) private var controller

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { _ in
            let fraction = controller.audio.progress(for: soundID)?.fraction ?? 0
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.25))
                    Capsule().fill(color).frame(width: max(height, geo.size.width * fraction))
                }
            }
            .frame(height: height)
        }
    }
}

/// A menu item with an SF Symbol icon (shown beside the title in macOS menus).
struct MenuItem: View {
    let title: String
    let systemImage: String
    var role: ButtonRole?
    let action: () -> Void

    init(_ title: String, systemImage: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.role = role
        self.action = action
    }

    var body: some View {
        Button(role: role, action: action) {
            Label(title, systemImage: systemImage)
        }
        .labelStyle(.titleAndIcon)
    }
}

/// Context menu for a button (grid pad / key).
struct SoundMenuItems: View {
    let sound: Sound
    @Environment(DiscoController.self) private var controller

    var body: some View {
        let playing = controller.isPlaying(sound.id)
        MenuItem(playing ? "Stop" : "Play", systemImage: playing ? "stop.fill" : "play.fill") { controller.toggle(sound.id) }
        MenuItem("Edit…", systemImage: "slider.horizontal.3") { controller.edit(sound.id) }
        Divider()
        MenuItem("Copy", systemImage: "doc.on.doc") { controller.copyButton(sound.id) }
        if controller.canPaste, controller.copiedButton?.id != sound.id {
            MenuItem("Paste Over This Button", systemImage: "doc.on.clipboard") { controller.pasteOver(sound.id) }
        }
        MenuItem("Duplicate Button", systemImage: "plus.square.on.square") { controller.duplicate(sound.id) }
        Divider()
        ColorMenu(selection: sound.color) { controller.setColor($0, for: sound.id) }
        Divider()
        if sound.gridIndex == nil {
            MenuItem("Add to Grid", systemImage: "plus.square") { controller.addButtonToGrid(sound.id) }
        }
        if let code = sound.keyCode, sound.gridIndex != nil {
            MenuItem("Remove Shortcut (\(KeyboardLayout.name(for: code)))", systemImage: "keyboard") {
                controller.library.assignKey(nil, to: sound.id)
            }
        }
        if sound.gridIndex != nil, sound.keyCode != nil {
            MenuItem("Remove from Grid", systemImage: "square.dashed") { controller.removeFromGrid(sound.id) }
        }
        MenuItem("Show in Library", systemImage: "music.note.list") { controller.editLibraryItem(sound.sourceID) }
        Divider()
        MenuItem("Remove Button…", systemImage: "trash", role: .destructive) { controller.requestRemoval(sound.id) }
    }
}

/// "Color" submenu: every pad colour with a coloured dot; the current one is ticked.
struct ColorMenu: View {
    let selection: PadColor
    let choose: (PadColor) -> Void

    var body: some View {
        Menu {
            Picker("Color", selection: Binding(get: { selection }, set: { choose($0) })) {
                ForEach(PadColor.allCases) { color in
                    Label {
                        Text(color.name)
                    } icon: {
                        Image(nsImage: color.swatch)
                    }
                    .labelStyle(.titleAndIcon)
                    .tag(color)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Label("Color", systemImage: "paintpalette")
                .labelStyle(.titleAndIcon)
        }
    }
}

extension PadColor {
    private static var swatches: [PadColor: NSImage] = [:]

    /// A small filled circle in this colour, for menus (kept in colour, not tinted).
    var swatch: NSImage {
        if let cached = Self.swatches[self] { return cached }
        let size = NSSize(width: 12, height: 12)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor(self.color).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
            return true
        }
        image.isTemplate = false
        Self.swatches[self] = image
        return image
    }
}

/// Context menu for a Library sound.
struct LibraryItemMenuItems: View {
    let item: LibraryItem
    @Environment(DiscoController.self) private var controller

    var body: some View {
        let previewing = controller.isPlaying(item.id)
        MenuItem(previewing ? "Stop Preview" : "Preview", systemImage: previewing ? "stop.fill" : "play.fill") {
            controller.toggleLibraryPreview(item.id)
        }
        MenuItem("Edit…", systemImage: "slider.horizontal.3") { controller.editLibraryItem(item.id) }
        MenuItem("Add to Grid", systemImage: "plus.square") { controller.addToGrid(item.id) }
        if !item.originalPath.isEmpty, FileManager.default.fileExists(atPath: item.originalPath) {
            MenuItem("Show Original in Finder", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.originalPath)])
            }
        }
        Divider()
        MenuItem("Remove from Library…", systemImage: "trash", role: .destructive) { controller.requestLibraryRemoval(item.id) }
    }
}

// MARK: - Hotkey recorder

/// Click, then press any key to make it the sound's shortcut. Esc cancels.
struct HotkeyRecorder: View {
    @Binding var keyCode: UInt16?
    /// False for keyboard-only buttons, where removing the key would remove the button.
    var allowsClear = true
    @Environment(DiscoController.self) private var controller
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Button {
                recording ? stopRecording() : startRecording()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: recording ? "record.circle" : "keyboard")
                        .foregroundStyle(recording ? Theme.accent : .secondary)
                    Text(recording ? "Press a key…" : keyCode.map { KeyboardLayout.name(for: $0) } ?? "Click to set")
                        .frame(minWidth: 96, alignment: .leading)
                }
            }
            .help("Click, then press the key that should play this sound. Esc cancels.")
            if keyCode != nil && !recording && allowsClear {
                Button {
                    keyCode = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Remove the shortcut")
            }
        }
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        recording = true
        controller.isRecordingHotkey = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == KeyboardLayout.escapeKeyCode {
                stopRecording()
            } else if KeyboardLayout.isAssignable(event.keyCode) {
                keyCode = event.keyCode
                stopRecording()
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func stopRecording() {
        if recording { controller.isRecordingHotkey = false }
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
