import Foundation
import AVFoundation
import Accelerate
import UniformTypeIdentifiers

/// Result of importing one file into Disco's media library.
struct ImportedAudio {
    var mediaFile: String
    var duration: Double
    var sampleRate: Double
    var channels: Int
    var formatDescription: String
}

enum ImportError: LocalizedError {
    case notFound
    case noAudio
    case needsFFmpeg(String)
    case undecodable(String)

    var errorDescription: String? {
        switch self {
        case .notFound:
            return "The file couldn't be found."
        case .noAudio:
            return "The file doesn't contain any audio."
        case .needsFFmpeg(let ext):
            return "macOS can't decode \(ext) files on its own, and Disco couldn't find ffmpeg. Choose an ffmpeg binary in Settings › Formats."
        case .undecodable(let detail):
            return "Disco couldn't decode this file. It may be damaged or not contain audio.\n\n\(detail)"
        }
    }
}

/// Turns any audio (or video) file into a library-managed file that AVAudioFile can play
/// instantly. Strategy, in order:
///   1. Core Audio (AVAudioFile): MP3, AAC/M4A, ALAC, FLAC, Opus-in-CAF, AIFF, WAV, CAF, AMR…
///      Plain PCM is copied as-is; compressed audio is decoded to 32-bit float CAF.
///   2. AVFoundation (AVAssetReader): audio tracks inside MP4/MOV/M4V video and multichannel files.
///   3. ffmpeg (bundled with Disco): everything else — OGG, Opus, WMA, APE, WavPack, DSD, MKA…
/// Decoding once up front means triggers are instant and trims are sample-accurate.
enum AudioImporter {
    static let knownExtensions: Set<String> = [
        "mp3", "mp2", "mp1", "mpa", "mpga", "wav", "wave", "bwf", "rf64", "w64", "aif", "aiff", "aifc",
        "caf", "caff", "m4a", "m4b", "m4r", "m4p", "aac", "adts", "alac", "flac", "fla", "ogg", "oga",
        "opus", "spx", "wma", "asf", "ape", "wv", "tta", "tak", "mpc", "ofr", "shn", "mka", "webm",
        "ac3", "eac3", "ec3", "dts", "dtshd", "thd", "truehd", "mlp", "amr", "awb", "3gp", "3g2",
        "au", "snd", "voc", "gsm", "sln", "8svx", "iff", "dsf", "dff", "ra", "rm", "sd2", "oma", "aa3",
        "mod", "xm", "it", "s3m", "mp4", "m4v", "mov", "qt", "mkv", "avi", "wmv", "flv", "mpg", "mpeg",
        "vob", "ts", "mts", "m2ts",
    ]

    /// Expands dropped folders into the audio files inside them (sorted by name).
    /// Files given directly are always kept — Disco will try to decode anything.
    static func expand(_ urls: [URL]) -> [URL] {
        let fm = FileManager.default
        var result: [URL] = []
        for url in urls {
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue {
                var found: [URL] = []
                let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey],
                                               options: [.skipsHiddenFiles, .skipsPackageDescendants])
                while let file = enumerator?.nextObject() as? URL {
                    if isLikelyAudio(file) { found.append(file) }
                }
                found.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
                result.append(contentsOf: found)
            } else {
                result.append(url)
            }
        }
        return result
    }

    static func isLikelyAudio(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if knownExtensions.contains(ext) { return true }
        if let type = UTType(filenameExtension: ext) {
            return type.conforms(to: .audio) || type.conforms(to: .audiovisualContent)
        }
        return false
    }

    /// Imports `source` into `folder` (which is created/replaced). Also writes waveform peaks.
    static func importAudio(from source: URL, into folder: URL) async throws -> ImportedAudio {
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path) else { throw ImportError.notFound }
        try? fm.removeItem(at: folder)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            let imported = try await decode(source, into: folder)
            let playable = folder.appendingPathComponent(imported.mediaFile)
            if let peaks = try? WaveformBuilder.buildPeaks(url: playable) {
                WaveformBuilder.save(peaks, in: folder)
            }
            return imported
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }

    private static func decode(_ source: URL, into folder: URL) async throws -> ImportedAudio {
        let fm = FileManager.default
        let ext = source.pathExtension.lowercased()
        let label = ext.isEmpty ? "Audio" : ext.uppercased()
        let decoded = folder.appendingPathComponent("audio.caf")
        var problems: [String] = []

        // 1. Core Audio.
        if let file = try? AVAudioFile(forReading: source), file.length > 0, file.fileFormat.channelCount <= 2 {
            let asbd = file.fileFormat.streamDescription.pointee
            if asbd.mFormatID == kAudioFormatLinearPCM {
                // Already uncompressed: keep the original bytes.
                let copy = folder.appendingPathComponent("audio." + (ext.isEmpty ? "wav" : ext))
                do {
                    try fm.copyItem(at: source, to: copy)
                    let bits = asbd.mBitsPerChannel
                    return try describe(copy, format: bits > 0 ? "\(label) \(bits)-bit" : label)
                } catch {
                    try? fm.removeItem(at: copy)
                    problems.append("Copy: \(error.localizedDescription)")
                }
            }
            do {
                try transcode(file, to: decoded)
                return try describe(decoded, format: label)
            } catch {
                try? fm.removeItem(at: decoded)
                problems.append("Core Audio: \(error.localizedDescription)")
            }
        }

        // 2. AVFoundation (video containers, multichannel audio).
        do {
            try await transcodeAsset(source, to: decoded)
            return try describe(decoded, format: label)
        } catch {
            try? fm.removeItem(at: decoded)
            problems.append("AVFoundation: \(error.localizedDescription)")
        }

        // 3. ffmpeg.
        guard let ffmpeg = FFmpeg.locate() else { throw ImportError.needsFFmpeg(label) }
        do {
            try FFmpeg.decode(source, to: decoded, using: ffmpeg)
            return try describe(decoded, format: "\(label) (via ffmpeg)")
        } catch {
            try? fm.removeItem(at: decoded)
            problems.append("ffmpeg: \(error.localizedDescription)")
        }
        throw ImportError.undecodable(problems.joined(separator: "\n"))
    }

    private static func describe(_ url: URL, format: String) throws -> ImportedAudio {
        let file = try AVAudioFile(forReading: url)
        let sampleRate = file.processingFormat.sampleRate
        guard file.length > 0, sampleRate > 0 else { throw ImportError.noAudio }
        return ImportedAudio(mediaFile: url.lastPathComponent,
                             duration: Double(file.length) / sampleRate,
                             sampleRate: sampleRate,
                             channels: Int(file.processingFormat.channelCount),
                             formatDescription: format)
    }

    /// Decodes anything AVAudioFile can read into a 32-bit float CAF.
    private static func transcode(_ input: AVAudioFile, to destination: URL) throws {
        let format = input.processingFormat
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let output = try AVAudioFile(forWriting: destination, settings: settings,
                                     commonFormat: .pcmFormatFloat32, interleaved: false)
        let capacity: AVAudioFrameCount = 1 << 16
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
            throw ImportError.undecodable("Out of memory.")
        }
        var written: AVAudioFramePosition = 0
        while true {
            do {
                try input.read(into: buffer, frameCount: capacity)
            } catch {
                // Some decoders report end-of-file as an error; anything already written is fine.
                if written > 0 { break }
                throw error
            }
            if buffer.frameLength == 0 { break }
            try output.write(from: buffer)
            written += AVAudioFramePosition(buffer.frameLength)
        }
        guard written > 0 else { throw ImportError.noAudio }
    }

    /// Decodes the first audio track of anything AVFoundation can open (incl. video files).
    private static func transcodeAsset(_ source: URL, to destination: URL) async throws {
        let asset = AVURLAsset(url: source)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard let track = tracks.first else { throw ImportError.noAudio }

        var sampleRate: Double = 48_000
        var channels = 2
        if let description = try await track.load(.formatDescriptions).first,
           let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee {
            if asbd.mSampleRate > 0 { sampleRate = asbd.mSampleRate }
            channels = asbd.mChannelsPerFrame == 1 ? 1 : 2 // multichannel is downmixed to stereo
        }

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderAudioMixOutput(audioTracks: [track], audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ])
        guard reader.canAdd(output) else { throw ImportError.undecodable("AVAssetReader refused the track.") }
        reader.add(output)
        guard reader.startReading() else {
            throw reader.error ?? ImportError.undecodable("AVAssetReader couldn't start.")
        }
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate,
                                         channels: AVAudioChannelCount(channels), interleaved: true) else {
            throw ImportError.undecodable("Unsupported channel layout.")
        }
        let file = try AVAudioFile(forWriting: destination, settings: format.settings,
                                   commonFormat: .pcmFormatFloat32, interleaved: true)
        var written = 0
        while let sample = output.copyNextSampleBuffer() {
            let frames = CMSampleBufferGetNumSamples(sample)
            guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else {
                continue
            }
            buffer.frameLength = AVAudioFrameCount(frames)
            let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frames),
                                                                      into: buffer.mutableAudioBufferList)
            guard status == noErr else { throw ImportError.undecodable("Sample copy failed (\(status)).") }
            try file.write(from: buffer)
            written += frames
        }
        if reader.status == .failed { throw reader.error ?? ImportError.undecodable("Read failed.") }
        guard written > 0 else { throw ImportError.noAudio }
    }
}

// MARK: - ffmpeg

enum FFmpeg {
    static let customPathKey = "ffmpegPath"

    /// Search order: user-chosen path, $DISCO_FFMPEG, the copy bundled in Disco.app, Homebrew/MacPorts.
    static func locate() -> URL? {
        candidates().first.map { URL(fileURLWithPath: $0) }
    }

    static func candidates() -> [String] {
        var paths: [String] = []
        if let custom = UserDefaults.standard.string(forKey: customPathKey), !custom.isEmpty { paths.append(custom) }
        if let env = ProcessInfo.processInfo.environment["DISCO_FFMPEG"], !env.isEmpty { paths.append(env) }
        if let resources = Bundle.main.resourceURL { paths.append(resources.appendingPathComponent("ffmpeg").path) }
        paths += ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/opt/local/bin/ffmpeg"]
        return paths.filter { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static var isBundled: Bool {
        guard let found = locate(), let resources = Bundle.main.resourceURL else { return false }
        return found.path == resources.appendingPathComponent("ffmpeg").path
    }

    static func decode(_ source: URL, to destination: URL, using ffmpeg: URL) throws {
        let output = try run(ffmpeg, arguments: [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y",
            "-i", source.path,
            "-map", "0:a:0", "-vn", "-sn", "-dn",
            "-af", "aformat=sample_fmts=flt:channel_layouts=mono|stereo",
            "-c:a", "pcm_f32le", "-f", "caf", destination.path,
        ])
        if output.status != 0 {
            let message = output.stderr.split(separator: "\n").suffix(3).joined(separator: "\n")
            throw ImportError.undecodable(message.isEmpty ? "ffmpeg exited with code \(output.status)." : message)
        }
    }

    /// First line of `ffmpeg -version`, e.g. "ffmpeg version 9.0.2".
    static func version(of ffmpeg: URL) -> String? {
        guard let output = try? run(ffmpeg, arguments: ["-hide_banner", "-version"]), output.status == 0 else { return nil }
        guard let line = output.stdout.split(separator: "\n").first else { return nil }
        let parts = line.split(separator: " ")
        if parts.count >= 3, parts[1] == "version" {
            let version = parts[2].split(separator: "-").first.map(String.init) ?? String(parts[2])
            return "ffmpeg \(version)"
        }
        return String(line)
    }

    private static func run(_ executable: URL, arguments: [String]) throws -> (status: Int32, stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        try process.run()
        // Drain stderr on a background queue so a chatty process can't deadlock on a full pipe.
        var errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            errData = err.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: outData, as: UTF8.self), String(decoding: errData, as: UTF8.self))
    }
}

// MARK: - Waveform peaks

enum WaveformBuilder {
    static let binCount = 1600
    static let fileName = "peaks.bin"

    /// Max absolute sample value per bin, across all channels.
    static func buildPeaks(url: URL, bins: Int = binCount) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let total = file.length
        guard total > 0, bins > 0 else { return [] }
        let format = file.processingFormat
        let capacity: AVAudioFrameCount = 1 << 16
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return [] }
        var peaks = [Float](repeating: 0, count: bins)
        let channels = Int(format.channelCount)
        let binsI = Int64(bins)
        var position: Int64 = 0

        while position < total {
            do { try file.read(into: buffer, frameCount: capacity) } catch { break }
            let count = Int(buffer.frameLength)
            guard count > 0, let data = buffer.floatChannelData else { break }
            for channel in 0..<channels {
                let samples = data[channel]
                var i = 0
                while i < count {
                    let frame = position + Int64(i)
                    let bin = Int(min(binsI - 1, frame * binsI / total))
                    let binEnd = (Int64(bin + 1) * total + binsI - 1) / binsI
                    let end = min(count, max(i + 1, Int(binEnd - position)))
                    var peak: Float = 0
                    vDSP_maxmgv(samples + i, 1, &peak, vDSP_Length(end - i))
                    if peak > peaks[bin] { peaks[bin] = peak }
                    i = end
                }
            }
            position += Int64(count)
        }
        return peaks
    }

    static func save(_ peaks: [Float], in folder: URL) {
        let data = peaks.withUnsafeBufferPointer { Data(buffer: $0) }
        try? data.write(to: folder.appendingPathComponent(fileName))
    }

    static func load(from folder: URL) -> [Float]? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(fileName)),
              data.count >= MemoryLayout<Float>.size else { return nil }
        let count = data.count / MemoryLayout<Float>.size
        return data.withUnsafeBytes { raw in
            Array(raw.bindMemory(to: Float.self).prefix(count))
        }
    }
}
