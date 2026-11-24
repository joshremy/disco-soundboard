import SwiftUI
import AppKit

/// The editor sidebar on the right. It follows the selection:
/// - a key or pad → that button's settings (each button is independent);
/// - a Library sound → its file and every button that plays it.
/// Changes apply (and save) as you make them.
struct SoundInspector: View {
    @Environment(DiscoController.self) private var controller

    var body: some View {
        Group {
            if let id = controller.selectedSoundID, let sound = controller.library.sound(id: id) {
                ScrollView {
                    SoundInspectorContent(sound: Binding(
                        get: { controller.library.sound(id: id) ?? sound },
                        set: { controller.library.update($0) }
                    ))
                    .padding(16)
                }
                .id(id) // fresh state (scroll position, recorder, zoom) per button
            } else if let id = controller.selectedLibraryID, controller.library.item(id: id) != nil {
                ScrollView {
                    LibraryItemInspector(itemID: id).padding(16)
                }
                .id(id)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 30))
                        .foregroundStyle(.tertiary)
                    Text("Nothing selected").font(.headline)
                    Text("Click a key or pad to edit how it plays, or a Library sound to see the buttons that use it.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.panel)
    }
}

/// A button's editor sections, stacked for a narrow column.
struct SoundInspectorContent: View {
    @Binding var sound: Sound
    @Environment(DiscoController.self) private var controller
    @State private var replacing = false

    var body: some View {
        let playing = controller.isPlaying(sound.id)

        VStack(alignment: .leading, spacing: 16) {
            header(playing: playing)
            Divider()
            trimSection(playing: playing)
            Divider()
            playbackSection
            Divider()
            levelSection
            Divider()
            effectsSection
            Divider()
            shortcutSection
            Divider()
            fileSection
            Divider()
            Button(role: .destructive) {
                controller.requestRemoval(sound.id)
            } label: {
                Label("Remove Button…", systemImage: "trash")
            }
            .help("Removes this key / pad. The sound stays in your Library.")
        }
        .task(id: sound.sourceID) {
            await controller.waveforms.load(sound.sourceID, library: controller.library)
            await controller.waveforms.loadDetail(sound.sourceID, library: controller.library)
        }
    }

    // MARK: Header

    private func header(playing: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                IconWell(icon: $sound.icon, tint: sound.color.color)
                TextField("Name", text: $sound.name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 17, weight: .semibold))
                if playing { PlayingIndicator() }
            }
            ColorSwatches(selection: $sound.color)
            HStack(spacing: 8) {
                Text(sound.locationDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if sound.gridIndex == nil {
                    Button("Add to Grid") { controller.addButtonToGrid(sound.id) }
                        .controlSize(.small)
                } else if sound.keyCode != nil {
                    Button("Remove from Grid") { controller.removeFromGrid(sound.id) }
                        .controlSize(.small)
                }
            }
        }
    }

    // MARK: Trim

    private func trimSection(playing: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Trim & fades", detail: "Drag the yellow lines to trim and the round handles to fade. Pinch or use the slider to zoom. Click the waveform to listen from that point.")
            WaveformEditor(
                detailPeaks: controller.waveforms.detailPeaks(for: sound.sourceID),
                overviewPeaks: controller.waveforms.peaks(for: sound.sourceID),
                duration: sound.duration,
                trimStart: trimStartBinding,
                trimEnd: trimEndBinding,
                fadeIn: $sound.settings.fadeIn,
                fadeOut: $sound.settings.fadeOut,
                gain: Float(pow(10, sound.settings.gainDB / 20)),
                tint: sound.color.color,
                playhead: { controller.audio.progress(for: sound.id)?.fileTime },
                onScrub: { time in controller.preview(sound, from: min(max(time, sound.trimStart), sound.trimEnd)) }
            )

            HStack(alignment: .bottom) {
                TimeField(label: "Start", value: trimStartBinding)
                Spacer(minLength: 8)
                TimeField(label: "End", value: trimEndBinding)
            }

            HStack {
                Text("Length \(TimeFormat.precise(sound.playLength))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reset Trim") {
                    sound.settings.trimStart = 0
                    sound.settings.trimEnd = nil
                }
                .controlSize(.small)
                .disabled(!sound.isTrimmed)
            }

            HStack(spacing: 6) {
                Button {
                    if playing { controller.stopPreview(sound.id) } else { controller.preview(sound) }
                } label: {
                    Label(playing ? "Stop" : "Preview", systemImage: playing ? "stop.fill" : "play.fill")
                        .frame(minWidth: 64)
                }
                .help("Play the trimmed sound with its current settings")
                Button {
                    controller.preview(sound, from: sound.trimStart, until: min(sound.trimEnd, sound.trimStart + 3))
                } label: {
                    Label("Start", systemImage: "backward.end.fill")
                }
                .help("Play the first 3 seconds")
                Button {
                    controller.preview(sound, from: max(sound.trimStart, sound.trimEnd - 3))
                } label: {
                    Label("End", systemImage: "forward.end.fill")
                }
                .help("Play the last 3 seconds")
            }
            .controlSize(.small)
        }
    }

    private var trimStartBinding: Binding<Double> {
        Binding(get: { sound.trimStart },
                set: { sound.settings.trimStart = min(max(0, $0), max(0, sound.trimEnd - 0.01)) })
    }

    private var trimEndBinding: Binding<Double> {
        Binding(get: { sound.trimEnd },
                set: { value in
                    let clamped = min(max(value, sound.trimStart + 0.01), sound.duration)
                    sound.settings.trimEnd = clamped >= sound.duration - 0.0005 ? nil : clamped
                })
    }

    // MARK: Playback

    private var playbackSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("When triggered")
            Picker("Mode", selection: $sound.settings.mode) {
                ForEach(PlaybackMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text(sound.settings.mode.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Toggle(isOn: $sound.settings.loop) {
                Label("Loop until stopped", systemImage: "repeat")
            }
            Toggle(isOn: $sound.settings.stopsOthers) {
                Label("Stop other sounds when this plays", systemImage: "speaker.slash")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Level & fades

    private var levelSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Level & fades")
            LabeledSlider(title: "Volume", value: $sound.settings.gainDB, range: -40...12, step: 0.5,
                          display: gainText(sound.settings.gainDB), reset: 0)
            LabeledSlider(title: "Fade in", value: $sound.settings.fadeIn, range: 0...10, step: 0.1,
                          display: fadeText(sound.settings.fadeIn), reset: 0)
            LabeledSlider(title: "Fade out", value: $sound.settings.fadeOut, range: 0...10, step: 0.1,
                          display: fadeText(sound.settings.fadeOut), reset: 0)
            Text("Fade out also applies when you stop the sound early. Double-click a value to reset it.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func gainText(_ db: Double) -> String {
        abs(db) < 0.05 ? "0 dB" : String(format: "%+.1f dB", db)
    }

    private func fadeText(_ seconds: Double) -> String {
        seconds < 0.05 ? "Off" : String(format: "%.1f s", seconds)
    }

    // MARK: Effects

    private var effectsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Effects")
            Toggle(isOn: $sound.settings.reverbEnabled) {
                Label("Reverb", systemImage: "dot.radiowaves.left.and.right")
            }
            if sound.settings.reverbEnabled {
                HStack(spacing: 8) {
                    Text("Space").frame(width: 58, alignment: .leading)
                    Picker("Space", selection: $sound.settings.reverbSpace) {
                        ForEach(ReverbSpace.allCases) { space in
                            Text(space.title).tag(space)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                }
                LabeledSlider(title: "Mix", value: $sound.settings.reverbMix, range: 0...100, step: 1,
                              display: "\(Int(sound.settings.reverbMix.rounded()))%", reset: 30)
                Text("Mix is how much of the sound is reverb. The reverb tail rings out naturally after the sound stops; press Stop All twice to cut it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Shortcut

    private var shortcutSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Keyboard shortcut")
            HotkeyRecorder(keyCode: Binding(
                get: { sound.keyCode },
                // Same as dropping onto a key: if another button had it, they swap keys.
                set: { controller.library.assignKey($0, to: sound.id) }
            ), allowsClear: sound.gridIndex != nil)
            Text(sound.gridIndex == nil
                 ? "This button is only on the keyboard. Add it to the grid if you want to remove its key."
                 : "If another button already uses that key, the two swap keys.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Library sound

    private var fileSection: some View {
        let item = controller.library.item(id: sound.sourceID)
        let users = controller.library.sounds(using: sound.sourceID).count
        return VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Library sound")
            if let item {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).lineLimit(1).truncationMode(.middle)
                    Text("\(item.sourceFormat) · \(TimeFormat.precise(item.duration)) · \(Int(item.sampleRate)) Hz · \(item.channelDescription)")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(users == 1 ? "Only this button uses it." : "\(users) buttons use it — each with its own settings.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button("Show in Library") { controller.editLibraryItem(item.id) }
                    Button("Replace File…") { replaceFile(itemID: item.id, users: users) }
                        .disabled(replacing)
                        .help(users > 1 ? "Changes the audio for all \(users) buttons that use this sound" : "Use a different audio file")
                    if replacing { ProgressView().controlSize(.small) }
                }
                .controlSize(.small)
            } else {
                Text("This button's Library sound is missing.").font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private func replaceFile(itemID: UUID, users: Int) {
        guard let url = chooseReplacement(users: users) else { return }
        replacing = true
        Task {
            if await controller.replaceAudio(ofLibraryItem: itemID, with: url) != nil {
                await controller.waveforms.load(itemID, library: controller.library)
                await controller.waveforms.loadDetail(itemID, library: controller.library)
            }
            replacing = false
        }
    }
}

/// Open panel for Replace File…, noting when other buttons will change too.
@MainActor
private func chooseReplacement(users: Int) -> URL? {
    let panel = NSOpenPanel()
    panel.title = "Replace Audio"
    panel.prompt = "Replace"
    panel.message = users > 1 ? "All \(users) buttons that use this sound will play the new file." : ""
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    return panel.runModal() == .OK ? panel.url : nil
}

// MARK: - Library sound editor

/// Shown when a Library sound (not a button) is selected: its file, a preview, and every
/// button that plays it.
struct LibraryItemInspector: View {
    let itemID: UUID
    @Environment(DiscoController.self) private var controller
    @State private var replacing = false

    var body: some View {
        if let item = controller.library.item(id: itemID) {
            let buttons = controller.library.sounds(using: itemID)
            let previewing = controller.isPlaying(itemID)
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("LIBRARY SOUND")
                        .font(.system(size: 11, weight: .bold)).tracking(0.8).foregroundStyle(.secondary)
                    TextField("Name", text: Binding(get: { item.name },
                                                    set: { controller.library.renameItem(itemID, to: $0) }))
                        .textFieldStyle(.plain)
                        .font(.system(size: 17, weight: .semibold))
                    Text("Renaming here doesn't rename its buttons.")
                        .font(.caption).foregroundStyle(.tertiary)
                }

                Group {
                    if let peaks = controller.waveforms.peaks(for: itemID), !peaks.isEmpty {
                        WaveformShape(peaks: peaks).fill(Color.white.opacity(0.55))
                    } else {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 56)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.35)))

                HStack(spacing: 8) {
                    Button {
                        controller.toggleLibraryPreview(itemID)
                    } label: {
                        Label(previewing ? "Stop" : "Preview", systemImage: previewing ? "stop.fill" : "play.fill")
                    }
                    Button {
                        controller.addToGrid(itemID)
                    } label: {
                        Label("Add to Grid", systemImage: "plus.square")
                    }
                }
                .controlSize(.small)

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("BUTTONS USING THIS SOUND")
                        .font(.system(size: 11, weight: .bold)).tracking(0.8).foregroundStyle(.secondary)
                    if buttons.isEmpty {
                        Text("Not on any key or pad yet. Drag it from the Library onto a key or pad, or click Add to Grid.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        ForEach(buttons) { button in
                            Button {
                                controller.edit(button.id)
                            } label: {
                                HStack(spacing: 8) {
                                    RoundedRectangle(cornerRadius: 4).fill(button.color.color).frame(width: 20, height: 20)
                                        .overlay { if let icon = button.icon { ButtonIconView(icon: icon, size: 13, color: button.color.textColor) } }
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(button.name).lineLimit(1)
                                        Text(buttonSummary(button)).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 6)
                                .padding(.horizontal, 8)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.05)))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Edit this button")
                        }
                        Text("Each button has its own trim, fades, volume and behaviour.")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("AUDIO FILE")
                        .font(.system(size: 11, weight: .bold)).tracking(0.8).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(URL(fileURLWithPath: item.originalPath).lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Text("\(item.sourceFormat) · \(TimeFormat.precise(item.duration)) · \(Int(item.sampleRate)) Hz · \(item.channelDescription)")
                            .font(.caption).foregroundStyle(.secondary)
                        Text("Disco plays its own copy, so moving or deleting the original is fine.")
                            .font(.caption).foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack {
                        Button("Replace File…") { replace(users: buttons.count) }
                            .disabled(replacing)
                        if !item.originalPath.isEmpty, FileManager.default.fileExists(atPath: item.originalPath) {
                            Button("Show Original") {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.originalPath)])
                            }
                        }
                        if replacing { ProgressView().controlSize(.small) }
                    }
                    .controlSize(.small)
                }

                Divider()

                Button(role: .destructive) {
                    controller.requestLibraryRemoval(itemID)
                } label: {
                    Label("Remove from Library…", systemImage: "trash")
                }
            }
            .task(id: itemID) {
                await controller.waveforms.load(itemID, library: controller.library)
            }
        }
    }

    private func buttonSummary(_ button: Sound) -> String {
        var parts = [button.locationDescription, TimeFormat.short(button.playLength)]
        if button.settings.loop { parts.append("loops") }
        if button.settings.mode != .restart { parts.append(button.settings.mode.title) }
        return parts.joined(separator: " · ")
    }

    private func replace(users: Int) {
        guard let url = chooseReplacement(users: users) else { return }
        replacing = true
        Task {
            if await controller.replaceAudio(ofLibraryItem: itemID, with: url) != nil {
                await controller.waveforms.load(itemID, library: controller.library)
            }
            replacing = false
        }
    }
}

// MARK: - Pieces

private struct SectionTitle: View {
    let title: String
    var detail: String?

    init(_ title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(.secondary)
            if let detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct ColorSwatches: View {
    @Binding var selection: PadColor

    var body: some View {
        HStack(spacing: 4) {
            ForEach(PadColor.allCases) { color in
                Circle()
                    .fill(color.color)
                    .frame(width: 17, height: 17)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: selection == color ? 2 : 0))
                    .padding(1)
                    .contentShape(Circle())
                    .onTapGesture { selection = color }
                    .help(color.name)
            }
        }
    }
}

private struct TimeField: View {
    let label: String
    @Binding var value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 2) {
                TextField(label, value: $value, format: .number.precision(.fractionLength(3)))
                    .textFieldStyle(.roundedBorder)
                    .font(.callout.monospacedDigit())
                    .frame(width: 72)
                    .multilineTextAlignment(.trailing)
                Text("s").font(.caption).foregroundStyle(.secondary)
                Stepper("", value: $value, step: 0.01)
                    .labelsHidden()
                    .controlSize(.small)
                    .help("Nudge by 10 ms")
            }
        }
    }
}

private struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let display: String
    let reset: Double

    var body: some View {
        HStack(spacing: 8) {
            Text(title).frame(width: 58, alignment: .leading)
            Slider(value: $value, in: range, step: step)
                .controlSize(.small)
            Text(display)
                .font(.callout.monospacedDigit())
                .frame(width: 58, alignment: .trailing)
                .onTapGesture(count: 2) { value = reset }
                .help("Double-click to reset")
        }
    }
}
