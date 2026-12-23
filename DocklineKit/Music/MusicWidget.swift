import SwiftUI

/// Compact: the cover alone, edge to edge. Full: cover, title and controls, which stay when nothing plays.
struct MusicWidget: View {
    let music: MusicPlayer
    let isCompact: Bool
    @Environment(\.dockScale) private var scale

    var body: some View {
        if isCompact {
            if let track = music.track {
                Cover(image: music.artwork, radius: 0)
                    .accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: "\(track.title), \(track.artist)"))
            } else {
                WidgetNotice(symbol: "music.note", text: "Aucune lecture", isCompact: true)
            }
        } else {
            HStack(spacing: 8 * scale) {
                if music.track != nil {
                    Cover(image: music.artwork, radius: 7 * scale).frame(width: 32 * scale, height: 32 * scale)
                } else {
                    Image(systemName: "music.note").dockFont(13).foregroundStyle(.secondary).frame(width: 32 * scale, height: 32 * scale).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 1 * scale) {
                    if let track = music.track {
                        Text(verbatim: track.title).dockFont(11, .semibold)
                        Text(verbatim: track.subtitle).dockFont(10).foregroundStyle(.secondary)
                    } else {
                        Text("Aucune lecture").dockFont(11, .semibold)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                TransportButtons(music: music, isPlaying: music.track?.isPlaying == true)
            }
            .padding(.leading, 8 * scale).padding(.trailing, 5 * scale)
        }
    }
}

extension NowPlaying {
    var subtitle: String { MusicSong.subtitle(artist, album) }
}

/// The cover of the track, or a note until it comes.
private struct Cover: View {
    let image: CGImage?
    let radius: CGFloat

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let image {
                    Image(decorative: image, scale: 2).resizable().scaledToFill()
                } else {
                    Rectangle().fill(.quaternary)
                    Image(systemName: "music.note").font(.system(size: proxy.size.height * 0.4)).foregroundStyle(.secondary)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipShape(.rect(cornerRadius: radius, style: .continuous))
        }
        .accessibilityHidden(true)
    }
}

private struct TransportButtons: View {
    let music: MusicPlayer
    let isPlaying: Bool
    @Environment(\.dockScale) private var scale

    var body: some View {
        HStack(spacing: 6 * scale) {
            button("backward.fill", "Morceau précédent", .previous).opacity(0.9)
            button(isPlaying ? "pause.fill" : "play.fill", isPlaying ? "Pause" : "Lecture", .playPause, size: 16)
            button("forward.fill", "Morceau suivant", .next).opacity(0.9)
        }
    }

    private func button(_ symbol: String, _ title: LocalizedStringResource, _ command: PlayerApp.Command, size: CGFloat = 14) -> some View {
        Button { music.send(command) } label: {
            Image(systemName: symbol).dockFont(size).contentTransition(.symbolEffect(.replace))
                .frame(width: 26 * scale, height: 30 * scale).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
    }
}
