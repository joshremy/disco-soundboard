import Foundation
import AVFoundation
import Accelerate

/// Sample-level measurements behind the editor's Normalize, Trim Silence and Snap to Zero
/// tools. Times are in seconds into the file. These read from disk, so call them off the
/// main thread.
enum AudioAnalysis {
    private struct Region {
        let file: AVAudioFile
        let rate: Double
        let startFrame: AVAudioFramePosition
        let endFrame: AVAudioFramePosition
    }

    private static func open(_ url: URL, from start: Double, to end: Double) throws -> Region {
        let file = try AVAudioFile(forReading: url)
        let rate = file.processingFormat.sampleRate
        let total = file.length
        let first = max(0, min(total, AVAudioFramePosition((start * rate).rounded(.down))))
        let last = max(first, min(total, AVAudioFramePosition((end * rate).rounded(.up))))
        return Region(file: file, rate: rate, startFrame: first, endFrame: last)
    }

    /// Reads the region in chunks. `body` gets each chunk and the file frame of its first
    /// sample, and returns false to stop early.
    private static func read(_ region: Region, _ body: (AVAudioPCMBuffer, AVAudioFramePosition) -> Bool) {
        let capacity: AVAudioFrameCount = 1 << 16
        guard let buffer = AVAudioPCMBuffer(pcmFormat: region.file.processingFormat, frameCapacity: capacity) else { return }
        region.file.framePosition = region.startFrame
        var position = region.startFrame
        while position < region.endFrame {
            let want = AVAudioFrameCount(min(Int64(capacity), region.endFrame - position))
            do { try region.file.read(into: buffer, frameCount: want) } catch { return }
            guard buffer.frameLength > 0, buffer.floatChannelData != nil else { return }
            if !body(buffer, position) { return }
            position += AVAudioFramePosition(buffer.frameLength)
        }
    }

    /// The loudest sample in the region across all channels (1 = full scale).
    static func peak(url: URL, from start: Double, to end: Double) throws -> Float {
        let region = try open(url, from: start, to: end)
        var loudest: Float = 0
        read(region) { buffer, _ in
            guard let data = buffer.floatChannelData else { return false }
            for channel in 0..<Int(buffer.format.channelCount) {
                var peak: Float = 0
                vDSP_maxmgv(data[channel], 1, &peak, vDSP_Length(buffer.frameLength))
                loudest = max(loudest, peak)
            }
            return true
        }
        return loudest
    }

    /// Where sound first and last rises above `threshold` (linear, 1 = full scale) in the
    /// region, or nil if the whole region is quieter than that.
    static func soundBounds(url: URL, from start: Double, to end: Double,
                            threshold: Float) throws -> (start: Double, end: Double)? {
        let region = try open(url, from: start, to: end)
        var first: AVAudioFramePosition?
        var last: AVAudioFramePosition?
        read(region) { buffer, position in
            guard let data = buffer.floatChannelData else { return false }
            let count = Int(buffer.frameLength)
            let channels = Int(buffer.format.channelCount)
            for i in 0..<count {
                var loud = false
                for channel in 0..<channels where abs(data[channel][i]) > threshold {
                    loud = true
                    break
                }
                if loud {
                    let frame = position + AVAudioFramePosition(i)
                    if first == nil { first = frame }
                    last = frame
                }
            }
            return true
        }
        guard let first, let last else { return nil }
        return (Double(first) / region.rate, Double(last + 1) / region.rate)
    }

    /// The zero crossing (channels summed) nearest `time`, looking up to `window` seconds
    /// either side. Returns `time` unchanged if there's none in reach.
    static func nearestZeroCrossing(url: URL, near time: Double, window: Double = 0.01) throws -> Double {
        let region = try open(url, from: time - window, to: time + window)
        var samples: [Float] = []
        read(region) { buffer, _ in
            guard let data = buffer.floatChannelData else { return false }
            let count = Int(buffer.frameLength)
            let channels = Int(buffer.format.channelCount)
            samples.reserveCapacity(samples.count + count)
            for i in 0..<count {
                var sum: Float = 0
                for channel in 0..<channels { sum += data[channel][i] }
                samples.append(sum)
            }
            return true
        }
        guard samples.count > 1 else { return time }
        let center = time * region.rate - Double(region.startFrame)
        var best: Double?
        for i in 1..<samples.count {
            let before = samples[i - 1]
            let after = samples[i]
            // A sample of exactly zero, or a sign change between two samples.
            guard before == 0 || (before < 0) != (after < 0) else { continue }
            let frame = before == 0 ? Double(i - 1) : Double(i)
            if let current = best, abs(current - center) <= abs(frame - center) { continue }
            best = frame
        }
        guard let best else { return time }
        return (Double(region.startFrame) + best) / region.rate
    }
}
