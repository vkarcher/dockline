import SwiftUI

/// The words, the line being sung lit and kept in the middle.
struct LyricsArea: View {
    let music: MusicPlayer

    var body: some View {
        ZStack {
            if let track = music.track {
                if music.fetchesLyrics {
                    ZStack { lyrics(of: track) }.task(id: track.identity) { await music.lyrics.load(track) }
                } else {
                    QuietNotice(symbol: "text.quote", title: "LRCLIB recevra le titre, l’artiste, l’album et la durée des morceaux", symbolSize: 17) {
                        Button("Afficher les paroles") { music.fetchesLyrics = true }
                    }
                }
            } else {
                nothing
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var nothing: some View { QuietNotice(symbol: "text.quote", title: "Aucune parole disponible", symbolSize: 17) {} }

    @ViewBuilder private func lyrics(of track: NowPlaying) -> some View {
        switch music.lyrics.state {
        case .loading: ProgressView().controlSize(.small)
        case .none: nothing
        case .unreachable: QuietNotice(symbol: "wifi.slash", title: "Paroles injoignables. Vérifie ta connexion.", symbolSize: 17) {}
        case .found(.instrumental): QuietNotice(symbol: "pianokeys", title: "Instrumental", symbolSize: 17) {}
        case .found(.plain(let text)):
            ScrollView {
                Text(verbatim: text).font(.system(size: 12, weight: .medium)).lineSpacing(4).multilineTextAlignment(.center)
                    .textSelection(.enabled).frame(maxWidth: .infinity).padding(.vertical, 12)
            }
            .scrollIndicators(.never)
            .modifier(FadingEnds())
        case .found(.synced(let lines)): SyncedLyrics(lines: lines, track: track).modifier(FadingEnds())
        }
    }
}

private struct FadingEnds: ViewModifier {
    func body(content: Content) -> some View {
        content.mask {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2),
                                   .init(color: .black, location: 0.8), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
        }
    }
}

private struct SyncedLyrics: View {
    let lines: [Lyrics.Line]
    let track: NowPlaying
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Wakes at each line, not at a fixed pace; a paused track wakes nothing.
        TimelineView(.explicit(moments)) { context in
            let current = Lyrics.index(at: track.position(at: max(context.date, track.date)) + 0.05, in: lines)
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 7) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                            Text(verbatim: line.text.isEmpty ? "♪" : line.text)
                                .font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center)
                                .opacity(index == current ? 1 : 0.4)
                                .frame(maxWidth: .infinity)
                                .id(index)
                        }
                    }
                    .padding(.vertical, 34)
                    .animation(.smooth(duration: 0.3), value: current)
                }
                .scrollIndicators(.never)
                .onAppear { if let current { scroll.scrollTo(current, anchor: .center) } }
                .onChange(of: current) {
                    guard let current else { return }
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.4)) { scroll.scrollTo(current, anchor: .center) }
                }
            }
        }
        .id(track.date)
    }

    /// When each line left to sing starts, by the clock.
    private var moments: [Date] {
        guard track.isPlaying else { return [track.date] }
        return [track.date] + lines.filter { $0.time > track.position }.map { track.date + $0.time - track.position }
    }
}
