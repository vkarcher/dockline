import SwiftUI

/// The words of the track over its modes and its progress.
struct MusicGlance: View {
    let music: MusicPlayer

    var body: some View {
        VStack(spacing: 8) {
            LyricsArea(music: music)
                .overlay(alignment: .topTrailing) { if let track = music.track { extras(track) } }
            if music.permission == .denied || music.track != nil && music.permission != .granted {
                permission.frame(height: 22)
            } else {
                modes
            }
        }
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 8)
        .task(id: (music.track?.identity ?? []) + ["\(music.permission)"]) { await music.readControls() }
    }

    private var modes: some View {
        HStack(spacing: 16) {
            mode("shuffle", music.isShuffling == true ? "Désactiver la lecture aléatoire" : "Lecture aléatoire", isOn: music.isShuffling, music.toggleShuffle)
            TrackProgress(music: music)
            mode(music.repeatMode == .one ? "repeat.1" : "repeat", repeatTitle, isOn: music.repeatMode.map { $0 != .off }, music.advanceRepeatMode)
        }
    }

    private var repeatTitle: LocalizedStringResource {
        switch music.repeatMode {
        case .all: "Répéter ce morceau"
        case .one: "Ne plus répéter"
        case .off, nil: "Répéter la playlist"
        }
    }

    /// Nil when nothing is loaded or the player has no such mode: the symbol stays, without effect.
    private func mode(_ symbol: String, _ title: LocalizedStringResource, isOn: Bool?, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 10, weight: .medium)).foregroundStyle(isOn == true ? .primary : .secondary)
                .contentTransition(.symbolEffect(.replace)).frame(width: 22, height: 22).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(isOn != nil)
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(isOn == true ? .isSelected : [])
        .accessibilityHidden(isOn == nil)
        .help(Text(title))
    }

    /// The favourite and the way to the player, in a corner the transport leaves empty.
    private func extras(_ track: NowPlaying) -> some View {
        HStack(spacing: 0) {
            if let isFavorite = music.isFavorite {
                extra(isFavorite ? "heart.fill" : "heart", isFavorite ? "Retirer des favoris" : "Ajouter aux favoris", music.toggleFavorite)
                    .foregroundStyle(isFavorite ? AnyShapeStyle(.pink) : AnyShapeStyle(.tertiary))
            }
            if let url = track.app.url {
                extra("arrow.up.forward.app", "Ouvrir \(track.app.title)") { NSWorkspace.shared.open(url) }.foregroundStyle(.tertiary)
            }
        }
        .offset(x: 8, y: -4)
    }

    private func extra(_ symbol: String, _ title: LocalizedStringResource, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 10, weight: .medium)).contentTransition(.symbolEffect(.replace))
                .frame(width: 20, height: 20).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .help(Text(title))
    }

    private var permission: some View {
        Button(music.permission == .denied ? "Ouvrir Réglages Système…" : "Autoriser les commandes de \(music.track?.app.title ?? PlayerApp.music.title)…") {
            if music.permission == .denied { PrivacySettings.automation.open() } else { music.requestPermission() }
        }
        .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small)
    }
}

/// Carried on by the clock once a second, only while the drawer is open and the track plays.
private struct TrackProgress: View {
    let music: MusicPlayer
    @State private var dragged: Double?

    var body: some View {
        TimelineView(.animation(minimumInterval: 1, paused: music.track?.isPlaying != true || dragged != nil)) { context in
            let duration = music.track?.duration ?? 0
            let position = dragged ?? music.track?.position(at: context.date) ?? 0
            HStack(spacing: 6) {
                Text(verbatim: NowPlaying.clock(position))
                bar(position, duration)
                Text(verbatim: (duration > 0 ? "-" : "") + NowPlaying.clock(duration - position))
            }
            .font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary)
        }
    }

    private func bar(_ position: Double, _ duration: Double) -> some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Rectangle().fill(.primary.opacity(0.13))
                Rectangle().fill(.primary.opacity(0.85)).frame(width: duration > 0 ? width * position / duration : 0)
            }
            .frame(height: 4).clipShape(.capsule)
            .frame(height: 22).contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { dragged = min(max($0.location.x / max(width, 1), 0), 1) * duration }
                .onEnded { _ in
                    if let dragged { music.seek(to: dragged) }
                    dragged = nil
                }, isEnabled: duration > 0)
        }
        .frame(height: 22)
        .accessibilityRepresentation {
            Slider(value: Binding(get: { position }, set: { music.seek(to: $0) }), in: 0...max(duration, 1)) { Text("Position") }.disabled(duration == 0)
        }
    }
}
