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
    /// Normalize / Trim Silence / Snap to Zero are reading the file.
    @State private var analyzing = false

    var body: some View {
        let playing = controller.isPlaying(sound.id)
        let settings = sound.settings

        VStack(alignment: .leading, spacing: 10) {
            header(playing: playing)
                .padding(.bottom, 4)

            InspectorSection("Trim & Fades", icon: "scissors", key: "trim", summary: trimSummary) {
                trimContent(playing: playing)
            }
            InspectorSection("Playback", icon: "play.square", key: "playback", summary: playbackSummary) {
                playbackContent
            }
            InspectorSection("Level", icon: "speaker.wave.2", key: "level", summary: levelSummary) {
                levelContent
            }
            InspectorSection("Effects", icon: "wand.and.stars", key: "effects",
                             summary: activeEffects.isEmpty ? "None" : activeEffects.joined(separator: ", "),
                             active: settings.hasEffects) {
                effectsContent
            }
            InspectorSection("Keyboard Shortcut", icon: "keyboard", key: "shortcut",
                             summary: sound.keyCode.map { KeyboardLayout.name(for: $0) } ?? "None",
                             expandedByDefault: false) {
                shortcutContent
            }
            InspectorSection("Library Sound", icon: "music.note", key: "file",
                             summary: controller.library.item(id: sound.sourceID)?.name ?? "Missing",
                             expandedByDefault: false) {
                fileContent
            }

            Button(role: .destructive) {
                controller.requestRemoval(sound.id)
            } label: {
                Label("Remove Button…", systemImage: "trash")
            }
            .padding(.top, 6)
            .help("Removes this key / pad. The sound stays in your Library.")
        }
        .task(id: sound.sourceID) {
            await controller.waveforms.load(sound.sourceID, library: controller.library)
            await controller.waveforms.loadDetail(sound.sourceID, library: controller.library)
        }
    }

    // MARK: Summaries (shown when a section is collapsed)

    private var trimSummary: String {
        var parts = [TimeFormat.short(sound.playDuration)]
        if sound.isTrimmed { parts.append("trimmed") }
        if sound.settings.fadeIn >= 0.005 || sound.settings.fadeOut >= 0.005 { parts.append("fades") }
        return parts.joined(separator: " · ")
    }

    private var playbackSummary: String {
        var parts = [sound.settings.mode.title]
        if sound.settings.loop { parts.append("Loop") }
        if sound.settings.reverse { parts.append("Backwards") }
        if sound.settings.stopsOthers { parts.append("Stops others") }
        return parts.joined(separator: " · ")
    }

    private var levelSummary: String {
        let pan = abs(sound.settings.pan) > 0.005 ? " · " + panText(sound.settings.pan) : ""
        return gainText(sound.settings.gainDB) + pan
    }

    private var activeEffects: [String] {
        let s = sound.settings
        var names: [String] = []
        if s.pitchOn || s.speedOn { names.append("Pitch/Speed") }
        if s.eqOn { names.append("EQ") }
        if s.delayEnabled { names.append("Echo") }
        if s.distortion != .off { names.append(s.distortion.title) }
        if s.reverbEnabled { names.append("Reverb") }
        return names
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

    // MARK: Trim & fades

    @ViewBuilder
    private func trimContent(playing: Bool) -> some View {
        // Reversed buttons are shown back to front, so every time here is in playback
        // order (Sound.playStart / playEnd) rather than file order.
        let reversed = sound.settings.reverse
        let duration = sound.duration
        WaveformEditor(
            detailPeaks: controller.waveforms.detailPeaks(for: sound.sourceID),
            overviewPeaks: controller.waveforms.peaks(for: sound.sourceID),
            duration: duration,
            trimStart: trimStartBinding,
            trimEnd: trimEndBinding,
            fadeIn: $sound.settings.fadeIn,
            fadeOut: $sound.settings.fadeOut,
            gain: Float(pow(10, sound.settings.gainDB / 20)),
            tint: sound.color.color,
            reversed: reversed,
            playhead: {
                guard let fileTime = controller.audio.progress(for: sound.id)?.fileTime else { return nil }
                return reversed ? duration - fileTime : fileTime
            },
            onScrub: { time in controller.preview(sound, from: min(max(time, sound.playStart), sound.playEnd)) }
        )
        .id(reversed) // reset zoom when flipping

        HStack(spacing: 6) {
            Button {
                if playing { controller.stopPreview(sound.id) } else { controller.preview(sound) }
            } label: {
                Label(playing ? "Stop" : "Preview", systemImage: playing ? "stop.fill" : "play.fill")
                    .frame(minWidth: 64)
            }
            .help("Play the trimmed sound with its current settings")
            Button {
                controller.preview(sound, from: sound.playStart, until: min(sound.playEnd, sound.playStart + 3))
            } label: {
                Image(systemName: "backward.end.fill")
            }
            .help("Play the first 3 seconds")
            Button {
                controller.preview(sound, from: max(sound.playStart, sound.playEnd - 3))
            } label: {
                Image(systemName: "forward.end.fill")
            }
            .help("Play the last 3 seconds")
            Spacer(minLength: 4)
            if analyzing { ProgressView().controlSize(.small) }
            Menu {
                Button("Trim Silence") { trimSilence() }
                Button("Snap to Zero Crossings") { snapToZero() }
                Divider()
                Button("Reset Trim") {
                    sound.settings.trimStart = 0
                    sound.settings.trimEnd = nil
                }
                .disabled(!sound.isTrimmed)
            } label: {
                Label("Tools", systemImage: "wand.and.rays")
            }
            .fixedSize()
            .disabled(analyzing)
            .help("Trim Silence moves IN / OUT to where the sound starts and stops. Snap to Zero Crossings stops clicks at the edges.")
        }
        .controlSize(.small)

        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow {
                TimeField(label: "Start", value: trimStartBinding)
                TimeField(label: "End", value: trimEndBinding)
            }
            GridRow {
                TimeField(label: "Fade in", value: fadeBinding(\.fadeIn), step: 0.1, decimals: 2)
                TimeField(label: "Fade out", value: fadeBinding(\.fadeOut), step: 0.1, decimals: 2)
            }
        }

        Text(lengthText)
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        Text(reversed
             ? "Plays backwards, so the waveform is shown back to front. Drag the yellow lines to trim and the round handles to fade; click to listen from a point. Fade out also applies when you stop the sound early."
             : "Drag the yellow lines to trim and the round handles to fade; click to listen from a point. Fade out also applies when you stop the sound early.")
            .font(.caption)
            .foregroundStyle(.tertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A fade length, 0 … 10 s, in hundredths.
    private func fadeBinding(_ keyPath: WritableKeyPath<PlaybackSettings, Double>) -> Binding<Double> {
        Binding(get: { sound.settings[keyPath: keyPath] },
                set: { sound.settings[keyPath: keyPath] = (min(10, max(0, $0)) * 100).rounded() / 100 })
    }

    /// IN point in playback order (for reversed buttons that's the file's trim end, mirrored).
    private var trimStartBinding: Binding<Double> {
        Binding(get: { sound.playStart },
                set: { value in
                    if sound.settings.reverse { setFileEnd(sound.duration - value) } else { setFileStart(value) }
                })
    }

    /// OUT point in playback order.
    private var trimEndBinding: Binding<Double> {
        Binding(get: { sound.playEnd },
                set: { value in
                    if sound.settings.reverse { setFileStart(sound.duration - value) } else { setFileEnd(value) }
                })
    }

    private func setFileStart(_ value: Double) {
        sound.settings.trimStart = min(max(0, value), max(0, sound.trimEnd - 0.01))
    }

    private func setFileEnd(_ value: Double) {
        let clamped = min(max(value, sound.trimStart + 0.01), sound.duration)
        sound.settings.trimEnd = clamped >= sound.duration - 0.0005 ? nil : clamped
    }

    private var lengthText: String {
        let length = "Length \(TimeFormat.precise(sound.playLength))"
        return sound.settings.speedOn ? length + " · plays in \(TimeFormat.precise(sound.playDuration))" : length
    }

    // MARK: Editing tools

    /// Moves IN / OUT in to the first and last moments louder than -48 dB.
    private func trimSilence() {
        let url = controller.library.mediaURL(for: sound)
        let start = sound.trimStart
        let end = sound.trimEnd
        analyzing = true
        Task {
            let found = await Task.detached(priority: .userInitiated) {
                try? AudioAnalysis.soundBounds(url: url, from: start, to: end, threshold: 0.004)
            }.value
            analyzing = false
            guard let found else { return }
            // A little room either side so attacks and tails aren't clipped.
            let newStart = max(start, found.start - 0.005)
            let newEnd = min(end, found.end + 0.03)
            guard newEnd - newStart > 0.01 else { return }
            sound.settings.trimStart = newStart
            setFileEnd(newEnd)
        }
    }

    /// Moves IN / OUT (where they're trimmed) to the nearest zero crossing.
    private func snapToZero() {
        let url = controller.library.mediaURL(for: sound)
        let start: Double? = sound.trimStart > 0.0005 ? sound.trimStart : nil
        let end: Double? = sound.settings.trimEnd != nil ? sound.trimEnd : nil
        guard start != nil || end != nil else { return }
        analyzing = true
        Task {
            let snapped = await Task.detached(priority: .userInitiated) { () -> (Double?, Double?) in
                (start.flatMap { try? AudioAnalysis.nearestZeroCrossing(url: url, near: $0) },
                 end.flatMap { try? AudioAnalysis.nearestZeroCrossing(url: url, near: $0) })
            }.value
            analyzing = false
            if let newStart = snapped.0 { setFileStart(newStart) }
            if let newEnd = snapped.1 { setFileEnd(newEnd) }
        }
    }

    /// Sets the volume so the trimmed region's loudest sample peaks at -1 dB.
    private func normalize() {
        let url = controller.library.mediaURL(for: sound)
        let start = sound.trimStart
        let end = sound.trimEnd
        analyzing = true
        Task {
            let peak = await Task.detached(priority: .userInitiated) {
                (try? AudioAnalysis.peak(url: url, from: start, to: end)) ?? 0
            }.value
            analyzing = false
            guard peak > 0.000_01 else { return }
            let gain = -1 - 20 * log10(Double(peak))
            sound.settings.gainDB = (min(24, max(-40, gain)) * 2).rounded() / 2
        }
    }

    // MARK: Playback

    @ViewBuilder
    private var playbackContent: some View {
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
        Toggle(isOn: $sound.settings.reverse) {
            Label("Play backwards", systemImage: "backward")
        }
        Toggle(isOn: $sound.settings.stopsOthers) {
            Label("Stop other sounds when this plays", systemImage: "speaker.slash")
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Level

    @ViewBuilder
    private var levelContent: some View {
        LabeledSlider(title: "Volume", value: $sound.settings.gainDB, range: -40...24, step: 0.5,
                      display: gainText(sound.settings.gainDB), reset: 0)
        LabeledSlider(title: "Pan", value: $sound.settings.pan, range: -1...1, step: 0.05,
                      display: panText(sound.settings.pan), reset: 0)
        HStack(alignment: .top) {
            Text(sound.settings.gainDB > 12
                 ? "Big boosts can clip (distort) loud sounds."
                 : "Double-click a value to reset it.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            Button("Normalize") { normalize() }
                .controlSize(.small)
                .disabled(analyzing)
                .help("Sets the volume so the loudest moment of the trimmed sound peaks at -1 dB")
        }
    }

    private func gainText(_ db: Double) -> String {
        abs(db) < 0.05 ? "0 dB" : String(format: "%+.1f dB", db)
    }

    private func fadeText(_ seconds: Double) -> String {
        seconds < 0.05 ? "Off" : String(format: "%.1f s", seconds)
    }

    private func panText(_ pan: Double) -> String {
        let amount = Int((abs(pan) * 100).rounded())
        return amount == 0 ? "Center" : (pan < 0 ? "L \(amount)" : "R \(amount)")
    }

    // MARK: Effects

    @ViewBuilder
    private var effectsContent: some View {
        let s = sound.settings
        InspectorSection("Pitch & Speed", icon: "tuningfork", key: "fx.pitch", style: .nested,
                         summary: s.pitchOn || s.speedOn
                            ? "\(pitchText(s.pitch)) · \(String(format: "%.2f×", s.speed))" : "Off",
                         active: s.pitchOn || s.speedOn, expandedByDefault: false) {
            LabeledSlider(title: "Pitch", value: $sound.settings.pitch, range: -12...12, step: 1,
                          display: pitchText(s.pitch), reset: 0)
            LabeledSlider(title: "Speed", value: $sound.settings.speed, range: 0.5...2, step: 0.05,
                          display: String(format: "%.2f×", s.speed), reset: 1)
            Toggle(isOn: $sound.settings.tapeSpeed) {
                Label("Tape-style speed", systemImage: "recordingtape")
            }
            .help("On: the pitch goes up and down with the speed, like a record or tape. Off: the speed changes without changing the pitch.")
        }

        InspectorSection("EQ", icon: "slider.vertical.3", key: "fx.eq", style: .nested,
                         summary: s.eqOn ? "\(s.eq.filter(\.isActive).count) bands" : "Off",
                         active: s.eqOn, expandedByDefault: false) {
            EQGraphView(bands: $sound.settings.eq, tint: sound.color.color)
            HStack(alignment: .top) {
                Text("Drag a point: left / right for frequency, up / down for gain. Double-click to turn it on or off.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Button("Reset EQ") { sound.settings.eq = EQBand.defaults }
                    .controlSize(.small)
                    .disabled(s.eq == EQBand.defaults)
            }
        }

        InspectorSection("Echo", icon: "wave.3.right", key: "fx.echo", style: .nested,
                         summary: s.delayEnabled ? String(format: "%.2f s", s.delayTime) : "Off",
                         active: s.delayEnabled, expandedByDefault: false) {
            Toggle("Echo on", isOn: $sound.settings.delayEnabled)
            Group {
                LabeledSlider(title: "Time", value: $sound.settings.delayTime, range: 0.05...2, step: 0.01,
                              display: String(format: "%.2f s", s.delayTime), reset: 0.3)
                LabeledSlider(title: "Repeats", value: $sound.settings.delayFeedback, range: 0...90, step: 1,
                              display: "\(Int(s.delayFeedback.rounded()))%", reset: 35)
                LabeledSlider(title: "Mix", value: $sound.settings.delayMix, range: 0...100, step: 1,
                              display: "\(Int(s.delayMix.rounded()))%", reset: 30)
            }
            .disabled(!s.delayEnabled)
        }

        InspectorSection("Distortion", icon: "bolt.horizontal", key: "fx.distortion", style: .nested,
                         summary: s.distortion.title,
                         active: s.distortion != .off, expandedByDefault: false) {
            HStack(spacing: 8) {
                Text("Style").frame(width: 58, alignment: .leading)
                Picker("Style", selection: $sound.settings.distortion) {
                    ForEach(DistortionStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
            }
            LabeledSlider(title: "Mix", value: $sound.settings.distortionMix, range: 0...100, step: 1,
                          display: "\(Int(s.distortionMix.rounded()))%", reset: 100)
                .disabled(s.distortion == .off)
        }

        InspectorSection("Reverb", icon: "dot.radiowaves.left.and.right", key: "fx.reverb", style: .nested,
                         summary: s.reverbEnabled ? s.reverbSpace.title : "Off",
                         active: s.reverbEnabled, expandedByDefault: false) {
            Toggle("Reverb on", isOn: $sound.settings.reverbEnabled)
            Group {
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
                              display: "\(Int(s.reverbMix.rounded()))%", reset: 30)
            }
            .disabled(!s.reverbEnabled)
        }

        HStack(alignment: .top) {
            Text("Effects apply the next time the sound plays. Echoes and reverb ring out after it stops; press Stop All twice to cut them.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            Button("Reset All") { sound.settings.resetEffects() }
                .controlSize(.small)
                .disabled(!s.hasEffects)
                .help("Turns every effect off and puts its settings back to the defaults")
        }
    }

    private func pitchText(_ semitones: Double) -> String {
        let value = Int(semitones.rounded())
        return value == 0 ? "0 st" : String(format: "%+d st", value)
    }

    // MARK: Shortcut

    @ViewBuilder
    private var shortcutContent: some View {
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

    // MARK: Library sound

    @ViewBuilder
    private var fileContent: some View {
        let item = controller.library.item(id: sound.sourceID)
        let users = controller.library.sounds(using: sound.sourceID).count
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
        var parts = [button.locationDescription, TimeFormat.short(button.playDuration)]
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

/// A collapsible card in the editor. Remembers whether it's open (per section, for every
/// button), and shows a one-line summary while closed so you can see what's set without
/// opening it. `.nested` is the smaller style used for each effect inside Effects.
private struct InspectorSection<Content: View>: View {
    enum Style { case section, nested }

    let title: String
    let icon: String
    let style: Style
    let summary: String?
    let active: Bool
    let content: Content
    @AppStorage private var expanded: Bool

    init(_ title: String, icon: String, key: String, style: Style = .section, summary: String? = nil,
         active: Bool = false, expandedByDefault: Bool = true, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.style = style
        self.summary = summary
        self.active = active
        self.content = content()
        _expanded = AppStorage(wrappedValue: expandedByDefault, "inspector.section.\(key)")
    }

    var body: some View {
        let nested = style == .nested
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { expanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: icon)
                        .font(.system(size: nested ? 11 : 12, weight: .semibold))
                        .foregroundStyle(active ? Theme.accent : Color.secondary)
                        .frame(width: 18)
                    Text(title)
                        .font(.system(size: nested ? 12 : 13, weight: .semibold))
                    if active {
                        Circle().fill(Theme.accent).frame(width: 6, height: 6)
                            .help("On")
                    }
                    Spacer(minLength: 6)
                    if !expanded, let summary {
                        Text(summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }
                .padding(.horizontal, nested ? 10 : 12)
                .padding(.vertical, nested ? 8 : 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(expanded ? "Hide \(title)" : "Show \(title)")

            if expanded {
                VStack(alignment: .leading, spacing: 10) {
                    content
                }
                .padding(.horizontal, nested ? 10 : 12)
                .padding(.bottom, nested ? 10 : 12)
            }
        }
        .background(RoundedRectangle(cornerRadius: nested ? 8 : 10)
            .fill(Color.white.opacity(nested ? 0.035 : 0.045)))
        .overlay(RoundedRectangle(cornerRadius: nested ? 8 : 10)
            .strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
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
    var step: Double = 0.01
    var decimals: Int = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 2) {
                TextField(label, value: $value, format: .number.precision(.fractionLength(decimals)))
                    .textFieldStyle(.roundedBorder)
                    .font(.callout.monospacedDigit())
                    .frame(width: 68)
                    .multilineTextAlignment(.trailing)
                Text("s").font(.caption).foregroundStyle(.secondary)
                Stepper("", value: $value, step: step)
                    .labelsHidden()
                    .controlSize(.small)
                    .help(step < 0.05 ? "Nudge by 10 ms" : String(format: "Nudge by %.1f s", step))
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
