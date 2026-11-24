import SwiftUI

/// Bottom bar: what's playing, master volume, Stop All.
struct TransportBar: View {
    @Environment(DiscoController.self) private var controller

    var body: some View {
        // Buttons and Library previews that are playing.
        let playing = controller.playingSoundIDs.compactMap { id in
            controller.playingName(id).map { NowPlaying(id: id, name: $0.name, color: $0.color) }
        }

        HStack(spacing: 14) {
            if playing.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "speaker.zzz").foregroundStyle(.tertiary)
                    Text("Nothing playing").foregroundStyle(.secondary)
                }
                .font(.callout)
                Spacer()
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(playing) { item in NowPlayingChip(item: item) }
                    }
                    .padding(.vertical, 2)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "speaker.fill").font(.caption).foregroundStyle(.secondary)
                Slider(value: Binding(get: { controller.settings.masterVolume },
                                      set: { controller.setMasterVolume($0) }), in: 0...1)
                    .frame(width: 120)
                Image(systemName: "speaker.wave.3.fill").font(.caption).foregroundStyle(.secondary)
                Text("\(Int((controller.settings.masterVolume * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 36, alignment: .trailing)
            }
            .help("Master volume")

            Button {
                controller.stopAll()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "stop.fill")
                    Text("Stop All").fontWeight(.semibold)
                    Text("esc")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.2)))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(playing.isEmpty ? Theme.stop.opacity(0.45) : Theme.stop))
            }
            .buttonStyle(.plain)
            .help("Fade out everything. Press twice to cut instantly.")
        }
        .padding(.horizontal, 16)
        .frame(height: 58)
        .background(Theme.panel)
    }
}

private struct NowPlaying: Identifiable {
    let id: UUID
    let name: String
    let color: PadColor
}

private struct NowPlayingChip: View {
    let item: NowPlaying
    @Environment(DiscoController.self) private var controller

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 3).fill(item.color.color).frame(width: 6, height: 30)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.name).font(.callout.weight(.medium)).lineLimit(1)
                    RemainingTimeText(soundID: item.id)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                PlaybackProgressBar(soundID: item.id, height: 3, color: item.color.color)
                    .frame(width: 150)
            }
            Button {
                controller.stopPlaying(item.id)
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Stop")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
    }
}
