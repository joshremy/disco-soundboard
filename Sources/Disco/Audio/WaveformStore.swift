import Foundation
import Observation

/// Lazily loads waveform peaks per Library sound (shared by every button that plays it).
/// - `peaks`: 1,600 bins across the file (cached on disk) for pads and overviews.
/// - `detail`: a much finer set built when a sound is opened in the editor, so the
///   waveform stays sharp when zoomed in.
@MainActor
@Observable
final class WaveformStore {
    private(set) var peaks: [UUID: [Float]] = [:]
    private(set) var detail: [UUID: [Float]] = [:]
    @ObservationIgnored private var loading = Set<UUID>()
    @ObservationIgnored private var loadingDetail = Set<UUID>()

    func peaks(for itemID: UUID) -> [Float]? { peaks[itemID] }
    func detailPeaks(for itemID: UUID) -> [Float]? { detail[itemID] }

    /// ~0.5 ms per bin for clips up to 20 s; longer files get coarser (max 40k bins).
    static func detailBinCount(duration: Double) -> Int {
        Int(min(40_000, max(Double(WaveformBuilder.binCount), duration * 2_000)))
    }

    func load(_ itemID: UUID, library: SoundLibrary) async {
        guard peaks[itemID] == nil, !loading.contains(itemID), let item = library.item(id: itemID) else { return }
        loading.insert(itemID)
        let audio = library.mediaURL(for: item)
        // The waveform cache sits next to the audio file it describes.
        let folder = audio.deletingLastPathComponent()
        let result = await Task.detached(priority: .utility) { () -> [Float] in
            if let cached = WaveformBuilder.load(from: folder), cached.count == WaveformBuilder.binCount { return cached }
            guard let built = try? WaveformBuilder.buildPeaks(url: audio) else { return [] }
            WaveformBuilder.save(built, in: folder)
            return built
        }.value
        peaks[itemID] = result
        loading.remove(itemID)
    }

    func loadDetail(_ itemID: UUID, library: SoundLibrary) async {
        guard detail[itemID] == nil, !loadingDetail.contains(itemID), let item = library.item(id: itemID) else { return }
        loadingDetail.insert(itemID)
        let audio = library.mediaURL(for: item)
        let bins = WaveformStore.detailBinCount(duration: item.duration)
        let result = await Task.detached(priority: .userInitiated) { () -> [Float] in
            (try? WaveformBuilder.buildPeaks(url: audio, bins: bins)) ?? []
        }.value
        detail[itemID] = result
        loadingDetail.remove(itemID)
    }

    func invalidate(_ itemID: UUID) {
        peaks[itemID] = nil
        detail[itemID] = nil
    }
}
