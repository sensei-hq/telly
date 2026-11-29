import SwiftUI
import FreeTVCore

@main
struct FreeTVApp: App {
    @StateObject private var store = CatalogStore()
    @StateObject private var favorites = FavoritesStore()
    @StateObject private var sources = SourceStore()
    @StateObject private var plex = PlexStore()
    @StateObject private var tmdb = TMDBStore()
    @StateObject private var playback = PlaybackStore()
    @StateObject private var epg = EPGStore()
    @StateObject private var trakt = TraktStore()
    @StateObject private var youtube = YouTubeStore()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(store)
                .environmentObject(favorites)
                .environmentObject(sources)
                .environmentObject(plex)
                .environmentObject(tmdb)
                .environmentObject(playback)
                .environmentObject(epg)
                .environmentObject(trakt)
                .environmentObject(youtube)
                .task {
                    try? await store.refresh(sources: sources.sources)
                    if trakt.isSignedIn {
                        await trakt.loadLibrary()
                    }
                    await youtube.refresh()
                }
        }
    }
}
