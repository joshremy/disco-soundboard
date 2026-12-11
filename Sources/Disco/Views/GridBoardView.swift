import SwiftUI

/// Buttons laid out as pads — the same numbering Companion / Stream Deck buttons use.
struct GridBoardView: View {
    @Environment(DiscoController.self) private var controller

    var body: some View {
        @Bindable var library = controller.library
        let columns = max(1, library.gridColumns)
        let byIndex = Dictionary(library.sounds.compactMap { s in s.gridIndex.map { ($0, s) } }, uniquingKeysWith: { first, _ in first })

        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Text("Grid").font(.title3.weight(.semibold))
                Text(controller.settings.showEditor
                     ? "Click a pad to edit it · drag pads to rearrange · drop files or Library sounds on any pad"
                     : "Click a pad to play · drag pads to rearrange · drop files or Library sounds on any pad")
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(-1)
                Spacer()
                Stepper("Columns: \(library.gridColumns)", value: $library.gridColumns, in: 1...16)
                    .fixedSize()
                Stepper("Rows: \(library.gridRows)", value: $library.gridRows, in: 1...32)
                    .fixedSize()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 60), spacing: 10), count: columns),
                          spacing: 10) {
                    ForEach(0..<library.displayCellCount, id: \.self) { index in
                        if let sound = byIndex[index] {
                            PadView(sound: sound)
                        } else {
                            EmptyPadView(index: index)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
        }
    }
}

struct PadView: View {
    let sound: Sound
    @Environment(DiscoController.self) private var controller
    @State private var hovering = false
    @State private var dropTargeted = false
    /// Height of the open space between the top row and the name.
    @State private var iconSpace: CGFloat = 0

    /// The icon sits centred in the pad when there's room; on very small pads it goes
    /// beside the name instead. The open space never depends on the icon, so this is stable.
    private var centresIcon: Bool { iconSpace >= 22 }
    private var centredIconSize: CGFloat { min(46, iconSpace * 0.88) }

    var body: some View {
        let playing = controller.isPlaying(sound.id)
        let selected = controller.selectedSoundID == sound.id
        // Other buttons playing the same Library sound get a faint outline.
        let related = !selected && controller.selectedLibraryID == sound.sourceID
        let missing = controller.library.isMissing(sound)
        let base = sound.color.color
        let text = sound.color.textColor

        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(LinearGradient(colors: [base.opacity(playing ? 1 : 0.92), base.opacity(playing ? 0.8 : 0.58)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))

            MiniWaveform(sound: sound)
                .foregroundStyle(text.opacity(playing ? 0.32 : 0.18))
                .padding(.horizontal, 8)
                .padding(.vertical, 22)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 4) {
                    if let code = sound.keyCode { KeyBadge(code: code, compact: true) }
                    Spacer(minLength: 0)
                    if hovering {
                        Button {
                            controller.edit(sound.id)
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 11, weight: .semibold))
                                .padding(4)
                                .background(Circle().fill(Color.black.opacity(0.35)))
                        }
                        .buttonStyle(.plain)
                        .help("Edit")
                    } else {
                        Text(sound.gridIndex.map { "\($0 + 1)" } ?? "")
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .opacity(0.65)
                    }
                }
                Color.clear
                    .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { iconSpace = $0 }
                    .overlay {
                        if let icon = sound.icon, centresIcon {
                            ButtonIconView(icon: icon, size: centredIconSize, color: text)
                        }
                    }
                HStack(alignment: .center, spacing: 5) {
                    if let icon = sound.icon, !centresIcon {
                        ButtonIconView(icon: icon, size: 15, color: text)
                    }
                    Text(sound.name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(sound.icon == nil ? 2 : 1)
                        .multilineTextAlignment(.leading)
                }
                HStack(spacing: 4) {
                    if sound.settings.loop { Image(systemName: "repeat") }
                    if sound.settings.mode != .restart { Image(systemName: sound.settings.mode.symbol) }
                    if sound.settings.stopsOthers { Image(systemName: "speaker.slash.fill") }
                    if sound.settings.reverbEnabled { Image(systemName: "dot.radiowaves.left.and.right") }
                    if sound.settings.reverse { Image(systemName: "backward.fill") }
                    if sound.settings.pitchOn || sound.settings.speedOn || sound.settings.delayEnabled
                        || sound.settings.distortion != .off || sound.settings.toneOn {
                        Image(systemName: "wand.and.stars")
                    }
                    Spacer(minLength: 0)
                    if playing {
                        RemainingTimeText(soundID: sound.id)
                    } else {
                        Text(TimeFormat.short(sound.playDuration))
                    }
                }
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .opacity(0.8)
            }
            .foregroundStyle(text)
            .padding(8)

            if playing {
                VStack {
                    Spacer()
                    PlaybackProgressBar(soundID: sound.id, height: 3, color: text)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 3)
                }
            }
            if missing {
                Label("Missing audio", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2.weight(.semibold))
                    .padding(6)
                    .background(Capsule().fill(Color.black.opacity(0.6)))
                    .foregroundStyle(.yellow)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .aspectRatio(1.35, contentMode: .fit)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(dropTargeted ? Theme.accent2 : (playing ? Color.white : (selected ? Color.white.opacity(0.7) : (related ? Color.white.opacity(0.35) : Color.white.opacity(0.06)))),
                              lineWidth: dropTargeted || playing ? 3 : (selected ? 2 : 1))
        )
        .shadow(color: playing ? base.opacity(0.7) : .black.opacity(0.25), radius: playing ? 12 : 3, y: playing ? 0 : 2)
        .scaleEffect(playing ? 1.0 : 0.985)
        .animation(.easeOut(duration: 0.12), value: playing)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture { controller.clicked(sound.id) }
        .onHover { hovering = $0 }
        .soundDrag(sound.id)
        .onDrop(of: DropSupport.types, isTargeted: $dropTargeted) { providers in
            let index = sound.gridIndex ?? controller.library.nextFreeGridIndex()
            return DropSupport.handle(providers,
                                      sound: { id in controller.library.moveToGrid(id, index: index) },
                                      library: { id in controller.placeLibraryItem(id, gridIndex: index) },
                                      files: { urls in controller.importFiles(urls, gridIndex: index) })
        }
        .contextMenu { SoundMenuItems(sound: sound) }
        .help(sound.name)
    }
}

struct EmptyPadView: View {
    let index: Int
    @Environment(DiscoController.self) private var controller
    @State private var hovering = false
    @State private var dropTargeted = false

    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.white.opacity(dropTargeted ? 0.10 : (hovering ? 0.05 : 0.02)))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(dropTargeted ? Theme.accent2 : Color.white.opacity(0.10),
                                  style: StrokeStyle(lineWidth: dropTargeted ? 2.5 : 1.2, dash: [5, 4]))
            )
            .overlay {
                VStack(spacing: 3) {
                    Image(systemName: "plus").font(.system(size: 15, weight: .medium))
                    Text("\(index + 1)").font(.system(size: 10).monospacedDigit())
                }
                .foregroundStyle(Color.white.opacity(hovering || dropTargeted ? 0.55 : 0.18))
            }
            .aspectRatio(1.35, contentMode: .fit)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .onTapGesture { controller.presentImporter(gridIndex: index) }
            .contextMenu {
                MenuItem("Paste", systemImage: "doc.on.clipboard") { controller.pasteButton(gridIndex: index) }
                    .disabled(!controller.canPaste)
                MenuItem("Add a Sound to Pad \(index + 1)…", systemImage: "plus") { controller.presentImporter(gridIndex: index) }
            }
            .onDrop(of: DropSupport.types, isTargeted: $dropTargeted) { providers in
                DropSupport.handle(providers,
                                   sound: { id in controller.library.moveToGrid(id, index: index) },
                                   library: { id in controller.placeLibraryItem(id, gridIndex: index) },
                                   files: { urls in controller.importFiles(urls, gridIndex: index) })
            }
            .help("Pad \(index + 1) — click to add a sound, or drop a file, pad or Library sound here")
    }
}

/// "-0:07" countdown for a playing sound.
struct RemainingTimeText: View {
    let soundID: UUID
    @Environment(DiscoController.self) private var controller

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            if let progress = controller.audio.progress(for: soundID) {
                if progress.loop {
                    Image(systemName: "repeat")
                } else {
                    Text(TimeFormat.remaining(progress.length - progress.elapsed))
                }
            } else {
                Text(" ")
            }
        }
    }
}
