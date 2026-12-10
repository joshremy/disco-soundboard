import SwiftUI
import AppKit

struct SettingsView: View {
    var body: some View {
        TabView {
            AudioSettings().tabItem { Label("Audio", systemImage: "speaker.wave.2.fill") }
            RemoteSettings().tabItem { Label("Remote", systemImage: "network") }
            ShortcutSettings().tabItem { Label("Shortcuts", systemImage: "keyboard") }
            FormatSettings().tabItem { Label("Formats", systemImage: "waveform") }
            UpdateSettings().tabItem { Label("Updates", systemImage: "arrow.down.circle") }
        }
        .frame(width: 640, height: 640)
    }
}

// MARK: - Audio

private struct AudioSettings: View {
    @Environment(DiscoController.self) private var controller

    var body: some View {
        @Bindable var settings = controller.settings
        Form {
            Section {
                Picker("Output device", selection: Binding(get: { controller.settings.outputDeviceUID },
                                                           set: { controller.setOutputDevice($0) })) {
                    Text("System Default").tag(String?.none)
                    Divider()
                    ForEach(controller.outputDevices) { device in
                        Text(device.name).tag(Optional(device.uid))
                    }
                    if let uid = controller.settings.outputDeviceUID,
                       !controller.outputDevices.contains(where: { $0.uid == uid }) {
                        Text("Disconnected device").tag(Optional(uid))
                    }
                }
                HStack {
                    Text("Playing through \(controller.audio.currentDeviceName ?? "—")")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Refresh Devices") { controller.refreshDevices() }
                }
            } header: {
                Text("Output")
            } footer: {
                Text("Send Disco to a specific interface (e.g. your sound board's USB or Dante device) independent of the Mac's system output.")
            }

            Section("Levels") {
                LabeledContent("Master volume") {
                    HStack {
                        Slider(value: Binding(get: { controller.settings.masterVolume },
                                              set: { controller.setMasterVolume($0) }), in: 0...1)
                        Text("\(Int((controller.settings.masterVolume * 100).rounded()))%")
                            .monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
                LabeledContent("Stop All fade") {
                    HStack {
                        Slider(value: $settings.stopAllFade, in: 0...3, step: 0.1)
                        Text(settings.stopAllFade < 0.05 ? "Cut" : String(format: "%.1f s", settings.stopAllFade))
                            .monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { controller.refreshDevices() }
    }
}

// MARK: - Remote / Companion

private struct RemoteSettings: View {
    @Environment(DiscoController.self) private var controller
    @State private var portText = ""

    var body: some View {
        @Bindable var settings = controller.settings
        let addresses = RemoteServer.localIPv4Addresses()
        let port = controller.settings.remotePort
        let base = "http://\(addresses.first ?? "this-mac-ip"):\(port)"

        Form {
            Section {
                Toggle("Allow remote control over the network", isOn: Binding(
                    get: { controller.settings.remoteEnabled },
                    set: { controller.settings.remoteEnabled = $0; controller.applyRemoteSettings() }))
                LabeledContent("Port") {
                    HStack {
                        TextField("Port", text: $portText)
                            .frame(width: 80)
                            .onSubmit(applyPort)
                        Button("Apply", action: applyPort)
                            .disabled(Int(portText) == port || Int(portText) == nil)
                    }
                }
                LabeledContent("Status") { statusView }
                if !addresses.isEmpty {
                    LabeledContent("Address") {
                        VStack(alignment: .trailing, spacing: 2) {
                            ForEach(addresses, id: \.self) { ip in
                                Text(verbatim: "http://\(ip):\(port)").textSelection(.enabled).monospaced()
                            }
                        }
                    }
                }
                HStack {
                    Spacer()
                    Button("Open Web Remote") {
                        if let url = URL(string: "http://localhost:\(port)/") { NSWorkspace.shared.open(url) }
                    }
                    .disabled(!isListening)
                }
            } header: {
                Text("Remote control")
            } footer: {
                Text("Open the address on any phone or tablet on the same network for a touch remote.")
            }

            if isListening, !addresses.isEmpty {
                Section {
                    RemoteQRCode(addresses: addresses, port: port)
                } header: {
                    Text("Open on iPad")
                } footer: {
                    Text("Point the iPad's Camera at the code and tap the link. In Safari, tap Share › Add to Home Screen to keep Disco on your Home Screen like an app.")
                }
            }

            Section {
                CompanionModuleSetup(address: addresses.first, port: port, listening: isListening)
            } header: {
                Text("Bitfocus Companion")
            }

            Section {
                DisclosureGroup("Use Companion's Generic HTTP module instead") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Add a **Generic: HTTP Requests** connection with base URL:")
                        Text(base).monospaced().textSelection(.enabled)
                        Text("Then give each button a **GET** action, for example:")
                        VStack(alignment: .leading, spacing: 3) {
                            endpoint("/api/pads/1", "play pad 1 (same as clicking it)")
                            endpoint("/api/keys/Q", "the sound on the Q key")
                            endpoint("/api/sounds/Applause/stop", "by name — also play, toggle")
                            endpoint("/api/stop-all", "fade everything out (?fade=0 cuts)")
                            endpoint("/api/volume/up", "master volume — or /80, /down")
                            endpoint("/api/profiles/next", "switch profile — or /2, /Sunday%20Service")
                        }
                        Text("Full list: \(base)/api").font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    .padding(.top, 6)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { portText = String(port) }
    }

    private var isListening: Bool {
        if case .listening = controller.remoteState { return true }
        return false
    }

    @ViewBuilder
    private var statusView: some View {
        switch controller.remoteState {
        case .listening(let port):
            Label("Listening on port \(String(port))", systemImage: "circle.fill").foregroundStyle(.green)
        case .starting:
            Label("Starting…", systemImage: "circle.dotted").foregroundStyle(.secondary)
        case .stopped:
            Label("Off", systemImage: "circle").foregroundStyle(.secondary)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }

    private func endpoint(_ path: String, _ note: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(path).monospaced().textSelection(.enabled)
            Text(note).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func applyPort() {
        guard let value = Int(portText), (1024...65535).contains(value) else {
            portText = String(controller.settings.remotePort)
            NSSound.beep()
            return
        }
        controller.settings.remotePort = value
        controller.applyRemoteSettings()
    }
}

/// Download button and step-by-step setup for Disco's own Companion module.
struct CompanionModuleSetup: View {
    let address: String?
    let port: Int
    let listening: Bool
    @State private var savedTo: URL?
    @State private var problem: String?

    var body: some View {
        let ip = address ?? "this Mac's address"
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "square.grid.3x3.square")
                    .font(.system(size: 28))
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Disco Companion module").font(.headline)
                    Text("Play and stop sounds from a Stream Deck, with each key showing its pad's colour, icon and time left. Includes Stop All, volume, profiles and ready-made presets.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 10) {
                Button {
                    download()
                } label: {
                    Label("Download Module", systemImage: "arrow.down.circle.fill")
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .disabled(CompanionModule.packageURL == nil)
                VStack(alignment: .leading, spacing: 1) {
                    if let savedTo {
                        Label("Saved to Downloads", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.callout)
                        Text(savedTo.lastPathComponent).font(.caption).foregroundStyle(.secondary)
                    } else if let version = CompanionModule.version {
                        Text("Version \(version)").font(.callout)
                        Text("For Companion 4.0 or later").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Not included in this build of Disco").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.caption)
            }

            Divider()
            Text("Set it up").font(.subheadline.weight(.semibold))
            VStack(alignment: .leading, spacing: 9) {
                step(1, "Click **Download Module**. It's saved to your Downloads folder as a .tgz file.")
                if listening, address != nil {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Companion on another computer? Open this in its browser to download it there:")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(verbatim: "http://\(ip):\(port)/companion-module").font(.caption.monospaced()).textSelection(.enabled)
                    }
                    .padding(.leading, 26)
                }
                step(2, "In Companion, open the **Modules** page, click **Import module package** and choose the file.")
                step(3, "On the **Connections** page, search for **Disco** and add **Disco Soundboard**.")
                step(4, "In the connection's settings, pick this Mac under **Disco on the network**. If it isn't listed, choose **Manual** and enter **\(ip)**, port **\(String(port))** (or **127.0.0.1** if Companion runs on this Mac).")
                step(5, "Open the **Presets** tab and drag **Pads**, **Control** and **Profiles** buttons onto your Stream Deck. Pad keys follow Disco, so renaming or recolouring a sound updates them too.")
            }
            if !listening {
                Label("Turn on remote control above so Companion can reach Disco.", systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 6)
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Theme.accent.opacity(0.85)))
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func download() {
        do {
            let url = try CompanionModule.saveToDownloads()
            savedTo = url
            problem = nil
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            problem = "Couldn't save the module: \(error.localizedDescription)"
        }
    }
}

// MARK: - Shortcuts

private struct ShortcutSettings: View {
    @Environment(DiscoController.self) private var controller

    var body: some View {
        Form {
            Section {
                LabeledContent("Play a sound", value: "Its key (e.g. Q)")
                LabeledContent("Stop all sounds", value: "esc or delete  (twice to cut instantly)")
                LabeledContent("Show / hide the sound editor", value: "⌘E")
                LabeledContent("Show / hide the library", value: "⌃⌘S")
                LabeledContent("Keyboard / Grid layout", value: "⌘1 / ⌘2")
                LabeledContent("Add sounds", value: "⌘O")
            } header: {
                Text("While Disco is the active app")
            }

            Section {
                Toggle("Enable background hotkeys", isOn: Binding(
                    get: { controller.settings.globalHotkeysEnabled },
                    set: { controller.settings.globalHotkeysEnabled = $0; controller.applyGlobalHotkeys() }))
                Picker("Modifier keys", selection: Binding(
                    get: { controller.settings.globalModifier },
                    set: { controller.settings.globalModifier = $0; controller.applyGlobalHotkeys() })) {
                    ForEach(GlobalModifier.allCases) { modifier in
                        Text("\(modifier.symbols) + key").tag(modifier)
                    }
                }
                .disabled(!controller.settings.globalHotkeysEnabled)
            } header: {
                Text("While another app is in front")
            } footer: {
                Text("Hold \(controller.settings.globalModifier.symbols) and press a sound's key to play it from any app (e.g. \(controller.settings.globalModifier.symbols)Q). \(controller.settings.globalModifier.symbols)esc stops everything. Plain keys keep working normally in other apps.")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Formats

private struct FormatSettings: View {
    @Environment(DiscoController.self) private var controller
    @State private var version: String?

    var body: some View {
        let ffmpeg = FFmpeg.locate()
        Form {
            Section {
                LabeledContent("Built into macOS") {
                    Text("MP3, WAV, AIFF, M4A/AAC, ALAC, FLAC, CAF, AMR, and the audio in MP4/MOV video")
                        .multilineTextAlignment(.trailing)
                }
                LabeledContent("Through ffmpeg") {
                    Text("OGG, Opus, WMA, APE, WavPack, TTA, AC3/E-AC3, DTS, DSD, MKA/WebM, MKV/AVI and hundreds more")
                        .multilineTextAlignment(.trailing)
                }
            } header: {
                Text("Supported formats")
            } footer: {
                Text("Every sound is decoded once when you add it, so triggers are instant. Your original files are never changed.")
            }

            Section("ffmpeg") {
                LabeledContent("Using") {
                    if let ffmpeg {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(FFmpeg.isBundled ? "Bundled with Disco" : ffmpeg.path).textSelection(.enabled)
                            if let version { Text(version).font(.caption).foregroundStyle(.secondary) }
                        }
                    } else {
                        Text("Not found").foregroundStyle(.orange)
                    }
                }
                HStack {
                    if controller.settings.ffmpegPath != nil {
                        Button("Use Bundled ffmpeg") {
                            controller.settings.ffmpegPath = nil
                            loadVersion()
                        }
                    }
                    Spacer()
                    Button("Choose ffmpeg…") { chooseFFmpeg() }
                }
            }

            Section("Library") {
                LabeledContent("Stored in") {
                    Text(controller.library.rootFolder.path).textSelection(.enabled).truncationMode(.middle).lineLimit(1)
                }
                HStack {
                    Spacer()
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([controller.library.libraryURL])
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task { loadVersion() }
    }

    private func loadVersion() {
        guard let ffmpeg = FFmpeg.locate() else { version = nil; return }
        Task.detached {
            let text = FFmpeg.version(of: ffmpeg)
            await MainActor.run { version = text }
        }
    }

    private func chooseFFmpeg() {
        let panel = NSOpenPanel()
        panel.title = "Choose ffmpeg"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/opt/homebrew/bin")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard FileManager.default.isExecutableFile(atPath: url.path) else {
            NSSound.beep()
            return
        }
        controller.settings.ffmpegPath = url.path
        loadVersion()
    }
}

// MARK: - Updates

private struct UpdateSettings: View {
    @State private var updater = Updater.shared

    var body: some View {
        Form {
            Section {
                LabeledContent("Installed version") {
                    Text(updater.currentVersion).monospacedDigit()
                }
                Toggle("Check for updates automatically", isOn: $updater.checksAutomatically)
                LabeledContent("Status") { statusView }
                HStack {
                    Button("Open Releases Page") { NSWorkspace.shared.open(Updater.releasesPage) }
                    Spacer()
                    if case .available(let release) = updater.status {
                        Button("Install \(release.version)…") { updater.offer(release) }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.accent)
                    }
                    Button("Check for Updates") { updater.checkForUpdates() }
                        .disabled(updater.isBusy)
                }
            } header: {
                Text("Software update")
            } footer: {
                Text("Disco looks for new releases on GitHub when it opens (at most once a day) and asks before installing anything. Updating quits Disco, replaces it with the new version and reopens it. Your sounds, profiles and settings are kept.")
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var statusView: some View {
        switch updater.status {
        case .idle:
            if let date = updater.lastChecked {
                Text("Last checked \(date.formatted(.relative(presentation: .named)))").foregroundStyle(.secondary)
            } else {
                Text("Not checked yet").foregroundStyle(.secondary)
            }
        case .checking:
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Checking…") }
        case .upToDate:
            Label("Disco is up to date", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .available(let release):
            Label("Version \(release.version) is available", systemImage: "arrow.down.circle.fill").foregroundStyle(Theme.accent)
        case .downloading:
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Downloading…") }
        case .installing:
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Installing…") }
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// QR code for the web remote, for scanning with an iPad or phone camera.
private struct RemoteQRCode: View {
    let addresses: [String]
    let port: Int
    @State private var selected: String?

    var body: some View {
        let ip = selected.flatMap { addresses.contains($0) ? $0 : nil } ?? addresses[0]
        let url = "http://\(ip):\(port)/"
        HStack(alignment: .center, spacing: 18) {
            Group {
                if let image = QRCode.image(for: url) {
                    Image(nsImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                } else {
                    Image(systemName: "qrcode").font(.system(size: 60)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 150, height: 150)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))

            VStack(alignment: .leading, spacing: 8) {
                Text("Scan to open the remote").font(.headline)
                Text(url).monospaced().textSelection(.enabled)
                if addresses.count > 1 {
                    Picker("Network address", selection: Binding(get: { ip }, set: { selected = $0 })) {
                        ForEach(addresses, id: \.self) { Text($0).tag($0) }
                    }
                    .frame(maxWidth: 220)
                    Text("This Mac has more than one network address. Pick the one on the same Wi-Fi as the iPad.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 6)
    }
}
