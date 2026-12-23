import SwiftUI

nonisolated enum MusicPage: String, DrawerPage {
    case upNext, playlists, artists, recents, added

    var title: LocalizedStringResource {
        switch self {
        case .upNext: "À suivre"
        case .playlists: "Playlists"
        case .artists: "Artistes"
        case .recents: "Récents"
        case .added: "Ajouts"
        }
    }

    var symbol: String {
        switch self {
        case .upNext: "list.bullet"
        case .playlists: "music.note.list"
        case .artists: "person.fill"
        case .recents: "clock.arrow.circlepath"
        case .added: "rectangle.stack.badge.plus"
        }
    }
}

struct MusicDrawer: View {
    let music: MusicPlayer
    @Bindable var options: DockWidgetOptions
    @Environment(DockDrawerPresentation.self) private var presentation: DockDrawerPresentation?

    var body: some View {
        VStack(spacing: 8) {
            if music.isCommandRefused {
                QuietNotice(symbol: "lock", title: "\(HostApp.name) n’a pas le droit de piloter le lecteur") {
                    Button("Ouvrir Réglages Système…") { PrivacySettings.automation.open() }
                }
            } else if let query = presentation?.query {
                MusicSearch(music: music, query: query) { presentation?.query = nil }
            } else {
                DrawerTabs(selection: $options.musicPage, onSearch: search) {
                    DrawerTool(symbol: "magnifyingglass", title: "Rechercher", action: search)
                }
                .padding(.horizontal, DockWidgetMetrics.drawerPadding)
                ZStack { page }.frame(maxHeight: .infinity)
            }
        }
        .padding(.top, DockWidgetMetrics.drawerPadding).padding(.bottom, MediaMetrics.bottomInset)
        // Allowed since in System Settings, perhaps: the next click asks again.
        .onAppear { music.isCommandRefused = false }
        .onDisappear { music.library.close() }
    }

    @ViewBuilder private var page: some View {
        switch options.musicPage {
        case .upNext: UpNextPage(music: music).transition(.opacity)
        case .playlists:
            LibraryPage(music: music) { catalog in
                CollectionBrowser(music: music) { open in
                    CollectionList(collections: catalog.playlists, library: music.library, none: "Aucune playlist", open: open)
                }
            }
            .transition(.opacity)
        case .artists:
            LibraryPage(music: music) { catalog in
                CollectionBrowser(music: music) { open in
                    CollectionList(collections: catalog.artists, library: music.library, none: "Aucun artiste", open: open)
                }
            }
            .transition(.opacity)
        case .recents:
            LibraryPage(music: music) { catalog in
                if catalog.recents.isEmpty {
                    QuietNotice(symbol: "clock.arrow.circlepath", title: "Aucune écoute récente") {}
                } else {
                    MediaList {
                        ForEach(catalog.recents) { song in SongRow(song: song, library: music.library) { music.play(song) } }
                        ListFootnote("D’après la bibliothèque de ce Mac")
                    }
                }
            }
            .transition(.opacity)
        case .added:
            LibraryPage(music: music) { catalog in
                CollectionBrowser(music: music) { open in
                    CollectionList(collections: catalog.added, library: music.library, none: "Aucun ajout récent", open: open)
                }
            }
            .transition(.opacity)
        }
    }

    private func search() { presentation?.query = "" }
}
