import Foundation
import AVFoundation
import AudioToolbox
import CoreAudio
import QuartzCore
import Accelerate

enum AudioEngineError: LocalizedError {
    case emptySegment
    case engineUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .emptySegment: return "The trimmed region is empty."
        case .engineUnavailable(let detail): return "The audio output couldn't start. \(detail)"
        }
    }
}

/// Plays trimmed segments of library files through one AVAudioEngine.
/// Each trigger becomes a `Voice` (an AVAudioPlayerNode on its own mixer input), so any
/// number of sounds can play and overlap. Fades and position tracking run on a 100 Hz timer.
@MainActor
final class AudioEngine {
    struct PlayRequest {
        var soundID: UUID
        var url: URL
        var start: Double
        var end: Double
        var gainDB: Double
        var fadeIn: Double
        var fadeOut: Double
        var loop: Bool
        /// Reverb to add, or nil for none.
        var reverb: (space: ReverbSpace, mix: Double)? = nil
        var effects = Effects()
    }

    /// Everything besides level, fades and reverb that changes how a voice sounds.
    struct Effects {
        /// Play the segment backwards.
        var reverse = false
        /// -1 (left) … 1 (right).
        var pan: Double = 0
        /// Semitones.
        var pitch: Double = 0
        /// Playback rate (1 = normal).
        var speed: Double = 1
        /// Speed changes the pitch too (varispeed) instead of keeping it.
        var tapeSpeed = false
        var delay: (time: Double, feedback: Double, mix: Double)? = nil
        var distortion: (style: DistortionStyle, mix: Double)? = nil
        /// Hz, or nil for off.
        var lowCut: Double? = nil
        var highCut: Double? = nil
        /// Shelf gains in dB.
        var bass: Double = 0
        var treble: Double = 0

        var rate: Double { min(4, max(0.25, speed)) }
        var usesTimePitch: Bool { abs(pitch) > 0.005 || (!tapeSpeed && abs(rate - 1) > 0.005) }
        var usesVarispeed: Bool { tapeSpeed && abs(rate - 1) > 0.005 }
        var usesTone: Bool { lowCut != nil || highCut != nil || abs(bass) > 0.05 || abs(treble) > 0.05 }
        var usesPan: Bool { abs(pan) > 0.005 }

        /// Roughly how long the echoes keep going after the sound stops, in seconds.
        var delayTail: Double {
            guard let delay else { return 0 }
            let feedback = min(0.95, max(0, delay.feedback / 100))
            let repeats = feedback > 0.01 ? ceil(log(0.001) / log(feedback)) : 1
            return min(10, delay.time * repeats)
        }
    }

    /// What the UI needs to draw progress for a playing sound.
    struct Progress {
        var elapsed: Double      // seconds into the trimmed segment
        var length: Double       // trimmed segment length
        var fileTime: Double     // absolute position in the file (for playheads)
        var loop: Bool
        var fraction: Double { length > 0 ? min(1, max(0, elapsed / length)) : 0 }
    }

    final class Voice {
        let id = UUID()
        let soundID: UUID
        let player: AVAudioPlayerNode
        /// The effect nodes after the player, in order (removed with the voice).
        let nodes: [AVAudioNode]
        /// Seconds the reverb / echoes keep ringing after the sound stops.
        let tail: Double
        let file: AVAudioFile
        /// The segment, reversed in memory, when the voice plays backwards.
        let buffer: AVAudioPCMBuffer?
        /// Playback rate, so progress can be reported in real seconds.
        let speed: Double
        let sampleRate: Double
        let startFrame: AVAudioFramePosition
        let frameCount: AVAudioFrameCount
        let loop: Bool
        let fadeIn: Double
        let fadeOut: Double
        let baseVolume: Float
        var stopFade: (began: CFTimeInterval, duration: Double)?
        var ended = false

        init(soundID: UUID, player: AVAudioPlayerNode, nodes: [AVAudioNode], tail: Double,
             file: AVAudioFile, buffer: AVAudioPCMBuffer?, speed: Double,
             startFrame: AVAudioFramePosition, frameCount: AVAudioFrameCount, loop: Bool,
             fadeIn: Double, fadeOut: Double, baseVolume: Float) {
            self.soundID = soundID
            self.player = player
            self.nodes = nodes
            self.tail = tail
            self.file = file
            self.buffer = buffer
            self.speed = speed
            self.sampleRate = file.processingFormat.sampleRate
            self.startFrame = startFrame
            self.frameCount = frameCount
            self.loop = loop
            self.fadeIn = fadeIn
            self.fadeOut = fadeOut
            self.baseVolume = baseVolume
        }

        var segmentStart: Double { Double(startFrame) / sampleRate }
        var segmentLength: Double { Double(frameCount) / sampleRate }
        var reversed: Bool { buffer != nil }
    }

    private let engine = AVAudioEngine()
    private(set) var voices: [Voice] = []
    /// Voices that have stopped but whose reverb is still ringing out.
    private var tails: [Voice] = []
    private var timer: Timer?
    private var configObserver: NSObjectProtocol?
    private var preferredDeviceUID: String?
    /// The engine's nodes are only touched once we know an output unit exists — otherwise
    /// AVAudioEngine raises an Objective-C exception that would crash the app.
    private var configured = false
    private var volume: Float = 1
    /// Recently reversed segments, so retriggering a reversed button doesn't re-read it.
    private var reversedCache: [(key: String, buffer: AVAudioPCMBuffer)] = []

    /// Called whenever the set of playing voices changes.
    var onVoicesChanged: (() -> Void)?
    private(set) var lastError: String?

    init() {
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleConfigurationChange() }
        }
    }

    // MARK: Engine & device

    static func outputUnitAvailable() -> Bool {
        var description = AudioComponentDescription(componentType: kAudioUnitType_Output,
                                                    componentSubType: kAudioUnitSubType_HALOutput,
                                                    componentManufacturer: kAudioUnitManufacturer_Apple,
                                                    componentFlags: 0, componentFlagsMask: 0)
        return AudioComponentFindNext(nil, &description) != nil
    }

    private func configureIfNeeded() -> Bool {
        if configured { return true }
        guard AudioEngine.outputUnitAvailable(), AudioDevices.defaultOutputDeviceID() != nil else {
            lastError = "This Mac has no audio output available."
            return false
        }
        engine.mainMixerNode.outputVolume = volume // builds mixer → output
        configured = true
        return true
    }

    var masterVolume: Float {
        get { volume }
        set {
            volume = max(0, min(1, newValue))
            if configured { engine.mainMixerNode.outputVolume = volume }
        }
    }

    var isRunning: Bool { configured && engine.isRunning }

    /// Name of the device actually in use.
    var currentDeviceName: String? {
        currentDeviceID().flatMap(AudioDevices.name(of:))
    }

    func start(deviceUID: String?) {
        preferredDeviceUID = deviceUID
        guard configureIfNeeded() else { return }
        applyOutputDevice()
        startEngineIfNeeded()
    }

    func setOutputDevice(uid: String?) {
        preferredDeviceUID = uid
        stopAll(fade: 0)
        guard configureIfNeeded() else { return }
        if engine.isRunning { engine.stop() }
        applyOutputDevice()
        startEngineIfNeeded()
    }

    @discardableResult
    private func startEngineIfNeeded() -> Bool {
        guard configureIfNeeded() else { return false }
        if engine.isRunning { return true }
        do {
            engine.prepare()
            try engine.start()
            lastError = nil
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    private func targetDeviceID() -> AudioDeviceID? {
        if let uid = preferredDeviceUID, let id = AudioDevices.deviceID(forUID: uid) { return id }
        return AudioDevices.defaultOutputDeviceID()
    }

    private func currentDeviceID() -> AudioDeviceID? {
        guard configured, let unit = engine.outputNode.audioUnit else { return nil }
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, &size)
        return status == noErr ? id : nil
    }

    /// Points the engine's output unit at the chosen device. The engine must be stopped.
    private func applyOutputDevice() {
        guard configured, var target = targetDeviceID(), let unit = engine.outputNode.audioUnit else { return }
        if currentDeviceID() != target {
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                 &target, UInt32(MemoryLayout<AudioDeviceID>.size))
        }
        // Re-link the main mixer at the new hardware rate so nothing gets resampled twice.
        let hardware = engine.outputNode.outputFormat(forBus: 0)
        if hardware.sampleRate > 0,
           let format = AVAudioFormat(standardFormatWithSampleRate: hardware.sampleRate,
                                      channels: min(2, max(1, hardware.channelCount))) {
            engine.connect(engine.mainMixerNode, to: engine.outputNode, format: format)
        }
    }

    /// Device unplugged, sample rate changed, default output switched, etc.
    private func handleConfigurationChange() {
        guard configured else { return }
        for voice in voices { teardown(voice) }
        voices.removeAll()
        cutTails()
        stopTimer()
        if engine.isRunning { engine.stop() }
        applyOutputDevice()
        startEngineIfNeeded()
        onVoicesChanged?()
    }

    // MARK: Playback

    @discardableResult
    func play(_ request: PlayRequest) throws -> UUID {
        let file = try AVAudioFile(forReading: request.url)
        let format = file.processingFormat
        let rate = format.sampleRate
        let total = file.length
        let startFrame = max(0, min(total, AVAudioFramePosition((request.start * rate).rounded())))
        let endFrame = max(startFrame, min(total, AVAudioFramePosition((request.end * rate).rounded())))
        let frameCount = AVAudioFrameCount(clamping: endFrame - startFrame)
        guard frameCount > 0 else { throw AudioEngineError.emptySegment }
        guard startEngineIfNeeded() else { throw AudioEngineError.engineUnavailable(lastError ?? "") }

        let effects = request.effects
        var buffer: AVAudioPCMBuffer?
        if effects.reverse {
            buffer = try reversedSegment(file: file, url: request.url, startFrame: startFrame, frameCount: frameCount)
        }

        // Chain: player → [stereo converter] → [EQ: boost & tone] → [distortion] →
        // [pitch / time stretch] → [varispeed] → [echo] → [reverb] → main mixer.
        // The converter is a small mixer that turns mono/stereo into the stereo the effects
        // expect; it's also where the player's pan and fade volume apply, so echoes and
        // reverb tails ring out naturally. Nodes are wired up before the last link joins
        // the running graph.
        let mixer = engine.mainMixerNode
        let player = AVAudioPlayerNode()
        engine.attach(player)
        let bus = mixer.nextAvailableInputBus
        var nodes: [AVAudioNode] = []

        let boostDB = request.gainDB > 0.01 ? Float(min(24, request.gainDB)) : 0
        let needsStereo = effects.usesPan || effects.usesTone || effects.usesTimePitch || effects.usesVarispeed
            || effects.delay != nil || effects.distortion != nil || request.reverb != nil
        let stereo = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)
        var converter: AVAudioMixerNode?
        if needsStereo, stereo != nil {
            let mix = AVAudioMixerNode()
            nodes.append(mix)
            converter = mix
        }
        if boostDB > 0 || effects.usesTone {
            // Player volume tops out at unity, so boosts go through an EQ's global gain.
            let eq = AVAudioUnitEQ(numberOfBands: effects.usesTone ? 4 : 0)
            eq.globalGain = boostDB
            if effects.usesTone {
                configureTone(eq, effects)
            }
            nodes.append(eq)
        }
        if let distortion = effects.distortion {
            let unit = AVAudioUnitDistortion()
            unit.loadFactoryPreset(distortion.style.preset)
            unit.wetDryMix = Float(min(100, max(0, distortion.mix)))
            nodes.append(unit)
        }
        if effects.usesTimePitch {
            let unit = AVAudioUnitTimePitch()
            unit.pitch = Float(min(24, max(-24, effects.pitch)) * 100)
            unit.rate = Float(effects.tapeSpeed ? 1 : effects.rate)
            nodes.append(unit)
        }
        if effects.usesVarispeed {
            let unit = AVAudioUnitVarispeed()
            unit.rate = Float(effects.rate)
            nodes.append(unit)
        }
        if let delay = effects.delay {
            let unit = AVAudioUnitDelay()
            unit.delayTime = min(2, max(0.01, delay.time))
            unit.feedback = Float(min(95, max(0, delay.feedback)))
            unit.wetDryMix = Float(min(100, max(0, delay.mix)))
            unit.lowPassCutoff = 12_000
            nodes.append(unit)
        }
        if let effect = request.reverb {
            let unit = AVAudioUnitReverb()
            unit.loadFactoryPreset(effect.space.preset)
            unit.wetDryMix = Float(min(100, max(0, effect.mix)))
            nodes.append(unit)
        }

        var upstream: AVAudioNode = player
        var linkFormat = format
        for node in nodes {
            engine.attach(node)
            engine.connect(upstream, to: node, format: linkFormat)
            if node === converter, let stereo { linkFormat = stereo }
            upstream = node
        }
        engine.connect(upstream, to: mixer, fromBus: 0, toBus: bus, format: linkFormat)
        player.pan = converter != nil ? Float(min(1, max(-1, effects.pan))) : 0

        let tail = max(request.reverb?.space.tail ?? 0, effects.delayTail)
        let baseVolume: Float = request.gainDB > 0 ? 1 : Float(pow(10, max(-96, request.gainDB) / 20))
        let voice = Voice(soundID: request.soundID, player: player, nodes: nodes, tail: tail,
                          file: file, buffer: buffer, speed: effects.rate,
                          startFrame: startFrame, frameCount: frameCount, loop: request.loop,
                          fadeIn: max(0, request.fadeIn), fadeOut: max(0, request.fadeOut), baseVolume: baseVolume)
        voices.append(voice)

        if let buffer {
            let voiceID = voice.id
            if voice.loop {
                player.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
            } else {
                player.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
                    Task { @MainActor in self?.voiceDidFinish(voiceID) }
                }
            }
        } else if voice.loop {
            // Keep two passes queued so the loop point is seamless.
            scheduleLoopPass(voice)
            scheduleLoopPass(voice)
        } else {
            let voiceID = voice.id
            player.scheduleSegment(file, startingFrame: startFrame, frameCount: frameCount, at: nil,
                                   completionCallbackType: .dataPlayedBack) { [weak self] _ in
                Task { @MainActor in self?.voiceDidFinish(voiceID) }
            }
        }
        player.volume = voice.fadeIn > 0 ? 0 : baseVolume
        player.play()
        startTimer()
        onVoicesChanged?()
        return voice.id
    }

    /// Reads `frameCount` frames from `startFrame` and reverses them in memory.
    private func reversedSegment(file: AVAudioFile, url: URL, startFrame: AVAudioFramePosition,
                                 frameCount: AVAudioFrameCount) throws -> AVAudioPCMBuffer {
        // The modification date keeps the cache honest after Replace File….
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate?.timeIntervalSince1970 ?? 0
        let key = "\(url.path)|\(modified)|\(startFrame)|\(frameCount)"
        if let cached = reversedCache.first(where: { $0.key == key }) { return cached.buffer }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frameCount) else {
            throw AudioEngineError.emptySegment
        }
        file.framePosition = startFrame
        try file.read(into: buffer, frameCount: frameCount)
        let length = vDSP_Length(buffer.frameLength)
        guard length > 0, let channels = buffer.floatChannelData else { throw AudioEngineError.emptySegment }
        for channel in 0..<Int(buffer.format.channelCount) {
            vDSP_vrvrs(channels[channel], 1, length)
        }
        reversedCache.append((key, buffer))
        if reversedCache.count > 8 { reversedCache.removeFirst() }
        return buffer
    }

    /// Low cut, bass shelf, treble shelf and high cut on a 4-band EQ.
    private func configureTone(_ eq: AVAudioUnitEQ, _ effects: Effects) {
        let bands = eq.bands
        guard bands.count >= 4 else { return }
        bands[0].filterType = .highPass
        bands[0].frequency = Float(effects.lowCut ?? 20)
        bands[0].bypass = effects.lowCut == nil
        bands[1].filterType = .lowShelf
        bands[1].frequency = 150
        bands[1].gain = Float(min(12, max(-12, effects.bass)))
        bands[1].bypass = abs(effects.bass) <= 0.05
        bands[2].filterType = .highShelf
        bands[2].frequency = 5_000
        bands[2].gain = Float(min(12, max(-12, effects.treble)))
        bands[2].bypass = abs(effects.treble) <= 0.05
        bands[3].filterType = .lowPass
        bands[3].frequency = Float(effects.highCut ?? 20_000)
        bands[3].bypass = effects.highCut == nil
    }

    private func scheduleLoopPass(_ voice: Voice) {
        guard !voice.ended else { return }
        let voiceID = voice.id
        voice.player.scheduleSegment(voice.file, startingFrame: voice.startFrame, frameCount: voice.frameCount,
                                     at: nil, completionCallbackType: .dataConsumed) { [weak self] _ in
            Task { @MainActor in
                guard let self, let voice = self.voices.first(where: { $0.id == voiceID }), !voice.ended else { return }
                self.scheduleLoopPass(voice)
            }
        }
    }

    func stop(soundID: UUID, fade: Double) {
        for voice in voices where voice.soundID == soundID { beginStop(voice, fade: fade) }
    }

    func stopAll(fade: Double, except keep: UUID? = nil) {
        for voice in voices where voice.soundID != keep { beginStop(voice, fade: fade) }
        // An instant stop (e.g. pressing Stop All twice) silences reverb tails too.
        if fade <= 0.005 && keep == nil { cutTails() }
    }

    private func beginStop(_ voice: Voice, fade: Double) {
        guard !voice.ended else { return }
        if fade <= 0.005 {
            finish(voice, cutTail: true)
            return
        }
        let now = CACurrentMediaTime()
        if let current = voice.stopFade {
            // Already fading: only ever make it faster.
            let remaining = current.duration - (now - current.began)
            if remaining <= fade { return }
        }
        voice.stopFade = (now, fade)
        startTimer()
    }

    private func voiceDidFinish(_ id: UUID) {
        if let voice = voices.first(where: { $0.id == id }) { finish(voice) }
    }

    /// Ends a voice. With reverb, the player stops but the reverb keeps ringing for its
    /// tail before the nodes are removed — unless `cutTail` asks for silence now.
    private func finish(_ voice: Voice, cutTail: Bool = false) {
        guard !voice.ended else { return }
        voices.removeAll { $0 === voice }
        if voice.tail > 0 && !cutTail {
            voice.ended = true
            voice.player.stop()
            tails.append(voice)
            let id = voice.id
            DispatchQueue.main.asyncAfter(deadline: .now() + voice.tail) { [weak self] in
                MainActor.assumeIsolated { self?.releaseTail(id) }
            }
        } else {
            teardown(voice)
        }
        if voices.isEmpty { stopTimer() }
        onVoicesChanged?()
    }

    private func releaseTail(_ id: UUID) {
        guard let index = tails.firstIndex(where: { $0.id == id }) else { return }
        teardown(tails.remove(at: index))
    }

    private func cutTails() {
        for voice in tails { teardown(voice) }
        tails.removeAll()
    }

    private func teardown(_ voice: Voice) {
        voice.ended = true
        voice.player.stop()
        for node in [voice.player as AVAudioNode] + voice.nodes {
            engine.disconnectNodeOutput(node)
            engine.detach(node)
        }
    }

    // MARK: Queries

    func isPlaying(_ soundID: UUID) -> Bool {
        voices.contains { $0.soundID == soundID && !$0.ended }
    }

    /// Sound IDs in the order they started (each listed once).
    var playingSoundIDs: [UUID] {
        var seen = Set<UUID>()
        return voices.compactMap { voice in
            guard !voice.ended, seen.insert(voice.soundID).inserted else { return nil }
            return voice.soundID
        }
    }

    /// Progress of the most recently started voice of a sound.
    func progress(for soundID: UUID) -> Progress? {
        guard let voice = voices.last(where: { $0.soundID == soundID && !$0.ended }) else { return nil }
        let length = voice.segmentLength
        var elapsed = elapsedSeconds(voice)
        if voice.loop, length > 0 { elapsed = elapsed.truncatingRemainder(dividingBy: length) }
        elapsed = min(elapsed, length)
        // Reversed voices move backwards through the file. Elapsed and length are reported
        // in real seconds (a 2× voice takes half as long); fileTime stays in the file.
        let fileTime = voice.reversed ? voice.segmentStart + length - elapsed : voice.segmentStart + elapsed
        let speed = max(0.01, voice.speed)
        return Progress(elapsed: elapsed / speed, length: length / speed, fileTime: fileTime, loop: voice.loop)
    }

    private func elapsedSeconds(_ voice: Voice) -> Double {
        guard let nodeTime = voice.player.lastRenderTime, nodeTime.isSampleTimeValid,
              let playerTime = voice.player.playerTime(forNodeTime: nodeTime), playerTime.sampleRate > 0 else {
            return 0
        }
        return max(0, Double(playerTime.sampleTime) / playerTime.sampleRate)
    }

    // MARK: Fades

    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.01, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        let now = CACurrentMediaTime()
        for voice in voices where !voice.ended {
            let played = elapsedSeconds(voice)
            let length = voice.segmentLength
            var envelope = 1.0
            if voice.fadeIn > 0 {
                envelope *= curve(played / voice.fadeIn)
            }
            if !voice.loop && voice.fadeOut > 0 {
                envelope *= curve((length - min(played, length)) / voice.fadeOut)
            }
            if let fade = voice.stopFade {
                let progress = (now - fade.began) / fade.duration
                if progress >= 1 {
                    finish(voice)
                    continue
                }
                envelope *= curve(1 - progress)
            }
            // Safety net in case a completion callback never arrives.
            if !voice.loop && played > length + 1 {
                finish(voice)
                continue
            }
            voice.player.volume = Float(envelope) * voice.baseVolume
        }
    }

    /// Fade shape: quadratic amplitude sounds smoother than linear.
    private func curve(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t
    }
}

extension DistortionStyle {
    /// Apple's built-in distortion preset for this style (`.off` is never played).
    var preset: AVAudioUnitDistortionPreset {
        switch self {
        case .off, .overdrive: return .multiDistortedCubed
        case .telephone: return .multiCellphoneConcert
        case .radio: return .speechRadioTower
        case .bitcrush: return .multiDecimated2
        case .blownSpeaker: return .multiBrokenSpeaker
        case .alien: return .speechAlienChatter
        }
    }
}

extension PlaybackSettings {
    /// The engine's view of this button's effects.
    var engineEffects: AudioEngine.Effects {
        var effects = AudioEngine.Effects()
        effects.reverse = reverse
        effects.pan = pan
        effects.pitch = pitch
        effects.speed = speed
        effects.tapeSpeed = tapeSpeed
        if delayEnabled { effects.delay = (delayTime, delayFeedback, delayMix) }
        if distortion != .off { effects.distortion = (distortion, distortionMix) }
        effects.lowCut = lowCutOn ? lowCut : nil
        effects.highCut = highCutOn ? highCut : nil
        effects.bass = bass
        effects.treble = treble
        return effects
    }
}

extension ReverbSpace {
    /// Apple's built-in reverb preset for this space.
    var preset: AVAudioUnitReverbPreset {
        switch self {
        case .smallRoom: return .smallRoom
        case .mediumRoom: return .mediumRoom
        case .largeRoom: return .largeRoom
        case .chamber: return .mediumChamber
        case .mediumHall: return .mediumHall
        case .largeHall: return .largeHall
        case .plate: return .plate
        case .cathedral: return .cathedral
        }
    }
}
