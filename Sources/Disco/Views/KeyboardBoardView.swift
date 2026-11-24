import SwiftUI

/// Buttons shown on a full-size Mac keyboard (main block, navigation cluster, keypad).
/// Drag Library sounds, pads or files onto keys.
struct KeyboardBoardView: View {
    @Environment(DiscoController.self) private var controller

    var body: some View {
        let settings = controller.settings
        let sounds = controller.library.sounds
        let byKey = Dictionary(sounds.compactMap { s in s.keyCode.map { ($0, s) } }, uniquingKeysWith: { first, _ in first })
        let assigned = byKey.count

        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Text("Keyboard").font(.title3.weight(.semibold))
                Text("\(assigned) \(assigned == 1 ? "key" : "keys") in use · "
                     + (settings.showEditor ? "click a key to edit it, press it to play" : "press a key or click to play")
                     + " · esc or delete stops all")
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(-1)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            GeometryReader { geo in
                // Function row + its gap + 5 rows (+ row gaps), across 23 key units.
                let rowsHeight: CGFloat = 0.72 + 0.2 + 5 + 0.4
                let unit = max(20, min((geo.size.width - 48) / KeyboardLayout.totalWidth, (geo.size.height - 32) / rowsHeight, 80))
                let gap = max(2.5, unit * 0.08)
                let functionHeight = unit * 0.72
                let functionGap = unit * 0.2

                HStack(alignment: .top, spacing: unit * KeyboardLayout.blockGap + gap) {
                    // Main block
                    VStack(alignment: .leading, spacing: gap) {
                        KeyRow(keys: KeyboardLayout.functionRow, unit: unit, gap: gap, height: functionHeight, byKey: byKey)
                            .padding(.bottom, functionGap)
                        ForEach(Array(KeyboardLayout.mainRows.enumerated()), id: \.offset) { _, row in
                            KeyRow(keys: row, unit: unit, gap: gap, height: unit, byKey: byKey)
                        }
                    }

                    // Navigation cluster: F13–F15, insert/home/page up, del/end/page down, arrows.
                    VStack(alignment: .leading, spacing: gap) {
                        KeyRow(keys: KeyboardLayout.navFunctionRow, unit: unit, gap: gap, height: functionHeight, byKey: byKey)
                            .padding(.bottom, functionGap)
                        ForEach(Array(KeyboardLayout.navRows.enumerated()), id: \.offset) { _, row in
                            KeyRow(keys: row, unit: unit, gap: gap, height: unit, byKey: byKey)
                        }
                        Color.clear.frame(width: 1, height: unit)
                        KeyRow(keys: [.gap(1, id: "up-l"), KeyboardLayout.upArrow, .gap(1, id: "up-r")],
                               unit: unit, gap: gap, height: unit, byKey: byKey)
                        KeyRow(keys: KeyboardLayout.arrowRow, unit: unit, gap: gap, height: unit, byKey: byKey)
                    }

                    // Numeric keypad with a tall enter key.
                    VStack(alignment: .trailing, spacing: gap) {
                        StatusLights()
                            .frame(width: KeyboardLayout.keypadWidth * unit - gap, height: functionHeight, alignment: .trailing)
                            .padding(.bottom, functionGap)
                        HStack(alignment: .top, spacing: gap) {
                            VStack(alignment: .leading, spacing: gap) {
                                ForEach(Array(KeyboardLayout.keypadRows.enumerated()), id: \.offset) { _, row in
                                    KeyRow(keys: row, unit: unit, gap: gap, height: unit, byKey: byKey)
                                }
                            }
                            VStack(spacing: gap) {
                                ForEach(KeyboardLayout.keypadColumn) { key in
                                    KeyCapView(key: key, sound: key.code.flatMap { byKey[$0] }, width: unit - gap, height: unit)
                                }
                                let enter = KeyboardLayout.keypadEnter
                                KeyCapView(key: enter, sound: enter.code.flatMap { byKey[$0] }, width: unit - gap, height: unit * 2 + gap)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(KeyboardCase())
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)

            UnassignedTray(sounds: sounds.filter { $0.keyCode == nil }.sorted { ($0.gridIndex ?? 0) < ($1.gridIndex ?? 0) })
        }
    }
}

/// The dark case behind the keys (Disco's theme).
private struct KeyboardCase: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color(red: 0.06, green: 0.055, blue: 0.09))
            .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
    }
}

/// The little indicator lights above the keypad.
private struct StatusLights: View {
    var body: some View {
        HStack(spacing: 14) {
            ForEach(0..<3, id: \.self) { _ in
                Circle().fill(Color.black.opacity(0.35)).frame(width: 5, height: 5)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.15), lineWidth: 0.5))
            }
        }
        .padding(.trailing, 8)
    }
}

private struct KeyRow: View {
    let keys: [KeyDef]
    let unit: CGFloat
    let gap: CGFloat
    let height: CGFloat
    let byKey: [UInt16: Sound]

    var body: some View {
        HStack(spacing: gap) {
            ForEach(keys) { key in
                let width = key.width * unit - gap
                if key.isSpacer {
                    Color.clear.frame(width: width, height: height)
                } else {
                    KeyCapView(key: key, sound: key.code.flatMap { byKey[$0] }, width: width, height: height)
                }
            }
        }
    }
}

struct KeyCapView: View {
    let key: KeyDef
    let sound: Sound?
    let width: CGFloat
    let height: CGFloat
    @Environment(DiscoController.self) private var controller
    @State private var dropTargeted = false
    @State private var hovering = false

    /// esc and delete both stop every sound.
    private var isStopKey: Bool { KeyboardLayout.isStopKey(key.code) }

    var body: some View {
        let pressed = key.code.map { controller.pressedKeys.contains($0) } ?? false
        let playing = sound.map { controller.isPlaying($0.id) } ?? false
        let selected = sound.map { controller.selectedSoundID == $0.id } ?? false
        let related = !selected && sound.map { controller.selectedLibraryID == $0.sourceID } == true
        let fill: Color = sound?.color.color ?? (isStopKey ? Theme.stop.opacity(0.85) : (key.assignable ? Theme.keyFace : Theme.keyFaceMuted))
        let text: Color = sound?.color.textColor ?? (key.assignable || isStopKey ? Color.white.opacity(0.75) : Color.white.opacity(0.3))
        let labelSize = max(8, min(13, height * 0.19))

        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: max(4, height * 0.1), style: .continuous)
                .fill(LinearGradient(colors: [fill.opacity(sound == nil ? 1 : (playing ? 1 : 0.95)),
                                              fill.opacity(sound == nil ? 0.85 : (playing ? 0.8 : 0.62))],
                                     startPoint: .top, endPoint: .bottom))
                // Soft drop shadow lifting the key off the case; it tucks in when pressed.
                .shadow(color: .black.opacity(pressed ? 0.35 : 0.65),
                        radius: pressed ? 1 : max(2, height * 0.055),
                        y: pressed ? 0.5 : max(2, height * 0.045))

            // Legend: shifted symbol over the main one on empty keys ("!" over "1").
            // Single words shrink to fit rather than wrapping mid-word.
            VStack(alignment: .leading, spacing: 0) {
                if sound == nil, let shift = key.shiftLabel { Text(shift).lineLimit(1) }
                Text(key.label)
                    .lineLimit(key.label.contains("\n") ? 2 : 1)
                    .minimumScaleFactor(0.6)
            }
            .font(.system(size: labelSize, weight: sound == nil ? .regular : .bold, design: .rounded))
            .foregroundStyle(text.opacity(sound == nil ? 1 : 0.85))
            .frame(maxWidth: max(1, width - 2 * max(4, height * 0.08)), alignment: .leading)
            .padding(.horizontal, max(4, height * 0.08))
            .padding(.top, max(3, height * 0.06))

            if let sound {
                VStack(spacing: max(1, height * 0.03)) {
                    if let icon = sound.icon {
                        ButtonIconView(icon: icon, size: max(10, min(22, height * 0.28)), color: text)
                    }
                    Text(sound.name)
                        .font(.system(size: max(8, min(12.5, height * 0.17)), weight: .semibold))
                        .foregroundStyle(text)
                        .lineLimit(sound.icon == nil ? (height > 50 ? 3 : 2) : (height > 60 ? 2 : 1))
                        .minimumScaleFactor(0.8)
                        .multilineTextAlignment(.center)
                }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 4)
                    .padding(.top, height * 0.22)
                    .padding(.bottom, height * 0.1)
                if playing {
                    VStack {
                        Spacer()
                        PlaybackProgressBar(soundID: sound.id, height: 3, color: text)
                            .padding(.horizontal, 5)
                            .padding(.bottom, max(4, height * 0.08))
                    }
                }
            } else if isStopKey {
                Text("STOP ALL")
                    .font(.system(size: max(7, labelSize * 0.8), weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(5)
            }
        }
        .frame(width: max(1, width), height: height)
        .overlay(
            RoundedRectangle(cornerRadius: max(4, height * 0.1), style: .continuous)
                .strokeBorder(borderColor(playing: playing, selected: selected, related: related), lineWidth: dropTargeted || playing ? 2.5 : 1)
        )
        .shadow(color: playing ? (sound?.color.color ?? .clear).opacity(0.8) : .clear, radius: 10)
        .scaleEffect(pressed ? 0.92 : 1)
        .offset(y: pressed ? 1.5 : 0)
        .animation(.easeOut(duration: 0.07), value: pressed)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { tapped() }
        .soundDrag(sound?.id)
        .modifier(KeyDropModifier(key: key, targeted: $dropTargeted))
        .contextMenu { menu }
        .help(helpText)
    }

    private func borderColor(playing: Bool, selected: Bool, related: Bool) -> Color {
        if dropTargeted { return Theme.accent2 }
        if playing { return .white }
        if selected { return .white.opacity(0.7) }
        if related { return .white.opacity(0.35) }
        if hovering && key.assignable { return .white.opacity(0.25) }
        return .white.opacity(0.06)
    }

    private func tapped() {
        if let sound {
            controller.clicked(sound.id)
        } else if isStopKey {
            controller.stopAll()
        }
    }

    @ViewBuilder
    private var menu: some View {
        if let sound {
            SoundMenuItems(sound: sound)
        } else if key.assignable, let code = key.code {
            MenuItem("Paste", systemImage: "doc.on.clipboard") { controller.pasteButton(keyCode: code) }
                .disabled(!controller.canPaste)
            Divider()
            let items = controller.library.sortedItems
            if !items.isEmpty {
                Menu {
                    ForEach(items) { item in
                        MenuItem(item.name, systemImage: "music.note") { controller.placeLibraryItem(item.id, keyCode: code) }
                    }
                } label: {
                    Label("Add Library Sound", systemImage: "music.note.list").labelStyle(.titleAndIcon)
                }
            }
            let buttons = controller.library.orderedSounds
            if !buttons.isEmpty {
                Menu {
                    ForEach(buttons) { candidate in
                        Button {
                            controller.library.assignKey(code, to: candidate.id)
                        } label: {
                            Label {
                                Text(candidate.keyCode.map { "\(candidate.name)  (now on \(KeyboardLayout.name(for: $0)))" } ?? candidate.name)
                            } icon: {
                                Image(nsImage: candidate.color.swatch)
                            }
                            .labelStyle(.titleAndIcon)
                        }
                    }
                } label: {
                    Label("Move a Button Here", systemImage: "arrow.right.square").labelStyle(.titleAndIcon)
                }
            }
            MenuItem("Add a File to \(key.name)…", systemImage: "doc.badge.plus") { controller.presentImporter(keyCode: code) }
        }
    }

    private var helpText: String {
        if let sound { return "\(key.name): \(sound.name)" }
        if isStopKey { return "\(key.code == KeyboardLayout.escapeKeyCode ? "Esc" : "Delete") stops every sound (press twice to cut instantly)" }
        if key.assignable { return "\(key.name) — drop a Library sound, pad or file here" }
        return key.name
    }
}

/// Only assignable keys accept drops.
private struct KeyDropModifier: ViewModifier {
    let key: KeyDef
    @Binding var targeted: Bool
    @Environment(DiscoController.self) private var controller

    func body(content: Content) -> some View {
        if key.assignable, let code = key.code {
            content.onDrop(of: DropSupport.types, isTargeted: $targeted) { providers in
                DropSupport.handle(providers,
                                   sound: { id in controller.library.assignKey(code, to: id) },
                                   library: { id in controller.placeLibraryItem(id, keyCode: code) },
                                   files: { urls in controller.importFiles(urls, keyCode: code) })
            }
        } else {
            content
        }
    }
}

/// Grid pads without a key — drag them onto the keyboard to give them one.
private struct UnassignedTray: View {
    let sounds: [Sound]
    @Environment(DiscoController.self) private var controller

    var body: some View {
        if !sounds.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Pads without a key — drag onto a key to give them a shortcut, or drag a Library sound onto a key for a new button")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(sounds) { sound in
                            let playing = controller.isPlaying(sound.id)
                            HStack(spacing: 6) {
                                Circle().fill(sound.color.color).frame(width: 8, height: 8)
                                Text(sound.name).lineLimit(1)
                                if playing { PlayingIndicator().font(.caption2) }
                            }
                            .font(.callout)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.white.opacity(playing ? 0.16 : 0.07)))
                            .overlay(Capsule().strokeBorder(controller.selectedSoundID == sound.id ? Color.white.opacity(0.6) : .clear))
                            .contentShape(Capsule())
                            .onTapGesture { controller.clicked(sound.id) }
                            .soundDrag(sound.id)
                            .contextMenu { SoundMenuItems(sound: sound) }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel)
        }
    }
}
