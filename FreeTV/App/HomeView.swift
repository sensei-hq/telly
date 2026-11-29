import SwiftUI
import FreeTVCore

/// Test hooks: `-tab <name>` starts on a tab, `-resetData` wipes
/// saved sources, favorites, and Plex state (keychain included).
enum LaunchTestHooks {
    static var initialTab: Int {
        let args = ProcessInfo.processInfo.arguments
        guard let flag = args.firstIndex(of: "-tab"),
              args.indices.contains(flag + 1) else { return 0 }
        return ["home", "movies", "shows", "channels", "search",
                "settings"]
            .firstIndex(of: args[flag + 1]) ?? 0
    }

    static var resetData: Bool {
        ProcessInfo.processInfo.arguments.contains("-resetData")
    }
}

struct HomeView: View {
    @EnvironmentObject private var store: CatalogStore
    @State private var tab = LaunchTestHooks.initialTab
    @State private var visited: Set<Int> = []
    @State private var paths: [Int: NavigationPath] = [:]

    /// Standard tvOS behavior: the tab bar hides on pushed detail so
    /// content gets the full screen and focus stays in context (a
    /// visible bar steals Menu presses to the home screen).
    private var barHidden: Bool {
        !(paths[tab]?.isEmpty ?? true)
    }

    var body: some View {
        VStack(spacing: 0) {
            if !barHidden {
                PillBar(selection: $tab)
            }
            ZStack {
                if visited.contains(0) { tabPage(0) { HomeContentView() } }
                if visited.contains(1) {
                    tabPage(1) { MoviesView(media: .movie) }
                }
                if visited.contains(2) {
                    tabPage(2) { MoviesView(media: .show) }
                }
                if visited.contains(3) { tabPage(3) { EPGGridView() } }
                if visited.contains(4) {
                    tabPage(4) {
                        SearchView()
                            .navigationDestination(for: Channel.self) {
                                ChannelDetailView(channel: $0)
                            }
                            .navigationDestination(for: TMDBTitle.self) {
                                TitleDetailView(title: $0)
                            }
                            .navigationDestination(for: PlexItem.self) {
                                PlexDetailView(item: $0)
                            }
                    }
                }
                if visited.contains(5) { tabPage(5) { SettingsView() } }
            }
            .onAppear { visited.insert(tab) }
            .onChange(of: tab) { _, next in visited.insert(next) }
        }
        .background(Theme.background.ignoresSafeArea())
        .foregroundStyle(Theme.primaryText)
        .preferredColorScheme(.dark)
    }

    /// All tabs stay mounted (state preserved); only the selected one
    /// is visible and focusable. Each tab owns its navigation path so
    /// the bar can hide on pushed detail.
    private func tabPage<Content: View>(_ tag: Int,
                                       @ViewBuilder content: () -> Content)
        -> some View {
        NavigationStack(path: Binding(
            get: { paths[tag] ?? NavigationPath() },
            set: { paths[tag] = $0 }
        )) {
            content()
        }
        .opacity(tab == tag ? 1 : 0)
        .disabled(tab != tag)
        .accessibilityHidden(tab != tag)
    }
}

/// Tab bar from the mocks: four text tabs plus search and settings.
/// Focused = white platter, selected = translucent platter.
struct PillBar: View {
    @Binding var selection: Int

    private let tabs = [(0, "Home"), (1, "Movies"), (2, "Shows"),
                        (3, "Channels")]

    var body: some View {
        HStack(spacing: 12) {
            ForEach(tabs, id: \.0) { tag, label in
                Button(label) { selection = tag }
                    .buttonStyle(TabPillStyle(selected: selection == tag))
            }
            Button {
                selection = 4
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(TabPillStyle(selected: selection == 4, icon: true))
            .accessibilityLabel("Search")
            Button {
                selection = 5
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .buttonStyle(TabPillStyle(selected: selection == 5, icon: true))
            .accessibilityLabel("Settings")
        }
        .padding(.top, 40)
        .padding(.bottom, 12)
    }
}

/// Home tab: hero, continue watching, then category shelves.
struct HomeContentView: View {
    @EnvironmentObject private var store: CatalogStore
    @EnvironmentObject private var playback: PlaybackStore
    @EnvironmentObject private var tmdb: TMDBStore
    @EnvironmentObject private var favorites: FavoritesStore
    @EnvironmentObject private var youtube: YouTubeStore
    @State private var playing: WatchProgress?

    private var favoriteChannels: [Channel] {
        store.channels.filter { favorites.isFavorite($0) }
    }

    var body: some View {
        ScrollView {
            if store.shelves.isEmpty {
                VStack(spacing: 16) {
                    ProgressView()
                    Text("Loading channels…")
                        .foregroundStyle(Theme.secondaryText)
                }
                .frame(maxWidth: .infinity, minHeight: 400)
            } else {
                LazyVStack(alignment: .leading, spacing: 48) {
                    if hero != nil || !playback.items.isEmpty {
                        HeroView(hero: hero, onPlay: play)
                    }
                    if !playback.items.isEmpty {
                        ContinueRow(items: playback.items, onPlay: play)
                    }
                    if !favoriteChannels.isEmpty {
                        ChannelTileRow(title: "Favorites",
                                       channels: favoriteChannels)
                    }
                    ForEach(store.shelves, id: \.title) { shelf in
                        ShelfRow(shelf: shelf)
                    }
                    ForEach(youtube.shelves) { shelf in
                        YouTubeShelfRow(shelf: shelf)
                    }
                }
                .padding(.bottom, 60)
            }
        }
        .navigationDestination(for: Channel.self) { channel in
            ChannelDetailView(channel: channel)
        }
        .navigationDestination(for: TMDBTitle.self) { title in
            TitleDetailView(title: title)
        }
        .navigationDestination(for: PlexItem.self) { item in
            PlexDetailView(item: item)
        }
        .navigationDestination(for: YouTubeVideo.self) { video in
            VideoDetailView(video: video)
        }
        .fullScreenCover(item: $playing) { item in
            PlayerView(title: item.title, url: item.url,
                       resumeFrom: item.resumeFrom,
                       onProgress: { position, duration in
                           playback.record(WatchProgress(
                               id: item.id, title: item.title, kind: item.kind,
                               url: item.url, tmdbID: item.tmdbID,
                               artwork: item.artwork, position: position,
                               duration: duration, updatedAt: Date()))
                       },
                       onFinished: { playback.clear(id: item.id) })
        }
    }

    private var hero: HeroModel? {
        if let top = playback.items.first {
            return HeroModel(progress: top)
        }
        if let trending = tmdb.trendingMovies.first {
            return HeroModel(trending: trending)
        }
        return nil
    }

    private func play(_ progress: WatchProgress) {
        playback.record(WatchProgress(
            id: progress.id, title: progress.title, kind: progress.kind,
            url: progress.url, tmdbID: progress.tmdbID,
            artwork: progress.artwork, position: progress.position,
            duration: progress.duration, updatedAt: Date()))
        playing = progress
    }
}

struct HeroModel {
    let badge: String
    let title: String
    let meta: String
    let summary: String?
    let artURL: URL?
    let playLabel: String?
    let progress: WatchProgress?
    let trending: TMDBTitle?

    init(progress: WatchProgress) {
        badge = progress.kind == .live ? "Live TV" : "On your Plex"
        title = progress.title
        meta = progress.remainingText
        summary = nil
        artURL = progress.artwork
        playLabel = progress.kind == .live ? "Watch" : "Resume"
        self.progress = progress
        trending = nil
    }

    init(trending: TMDBTitle) {
        badge = "Trending"
        title = trending.name
        var parts = [trending.mediaType == .movie ? "Movie" : "Show"]
        if !trending.year.isEmpty { parts.append(trending.year) }
        parts.append(TitleFormat.of(trending).rawValue)
        meta = parts.joined(separator: " · ")
        summary = trending.overview.isEmpty ? nil : trending.overview
        artURL = trending.backdropURL ?? trending.posterURL
        playLabel = nil
        progress = nil
        self.trending = trending
    }
}

/// Top shelf from the mocks: full-bleed backdrop with a left scrim,
/// badge, big title, meta, summary, then Resume and More info.
struct HeroView: View {
    let hero: HeroModel?
    var onPlay: (WatchProgress) -> Void
    @EnvironmentObject private var store: CatalogStore

    var body: some View {
        if let hero {
            ZStack(alignment: .leading) {
                backdrop(hero)
                VStack(alignment: .leading, spacing: 18) {
                    Text(hero.badge)
                        .font(.system(size: 20, weight: .semibold))
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(Color.white.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    Text(hero.title)
                        .font(.system(size: 76, weight: .bold))
                        .lineLimit(2)
                    Text(hero.meta)
                        .font(.system(size: 22))
                        .foregroundStyle(Theme.secondaryText)
                    if let summary = hero.summary {
                        Text(summary)
                            .font(.system(size: 26))
                            .foregroundStyle(Theme.bodyText)
                            .lineLimit(3)
                    }
                    HStack(spacing: 20) {
                        if let progress = hero.progress,
                           progress.url != nil {
                            Button {
                                onPlay(progress)
                            } label: {
                                Label(hero.playLabel ?? "Play",
                                      systemImage: "play.fill")
                            }
                            .buttonStyle(ActionStyle())
                        }
                        detailsLink(hero)
                    }
                    .padding(.top, 8)
                }
                .frame(maxWidth: 820, alignment: .leading)
                .padding(.horizontal, 60)
                .padding(.vertical, 60)
            }
            .frame(height: 620)
        }
    }

    private func backdrop(_ hero: HeroModel) -> some View {
        ZStack {
            Theme.surface
            if let art = hero.artURL {
                AsyncImage(url: art) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    }
                }
            }
            LinearGradient(colors: [Theme.background,
                                    Theme.background.opacity(0.35),
                                    .clear],
                           startPoint: .leading, endPoint: .trailing)
            LinearGradient(colors: [.clear, Theme.background],
                           startPoint: .center, endPoint: .bottom)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 620)
        .clipped()
    }

    @ViewBuilder
    private func detailsLink(_ hero: HeroModel) -> some View {
        if let progress = hero.progress,
           let channel = store.channels.first(where: {
               $0.url == progress.id
           }) {
            NavigationLink("More info", value: channel)
                .buttonStyle(ActionStyle())
        } else if let trending = hero.trending {
            NavigationLink("More info", value: trending)
                .buttonStyle(ActionStyle())
        } else if let progress = hero.progress,
                  progress.kind == .vod,
                  let url = progress.url {
            NavigationLink("More info", value: PlexItem(
                key: progress.id, title: progress.title,
                thumbURL: progress.artwork, durationMS: nil,
                playURL: url))
                .buttonStyle(ActionStyle())
        }
    }
}

/// 16:9 cards with the title and progress drawn on the artwork.
struct ContinueRow: View {
    let items: [WatchProgress]
    var onPlay: (WatchProgress) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionTitle("Continue watching")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 40) {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 12) {
                            Button {
                                onPlay(item)
                            } label: {
                                artwork(item)
                            }
                            .buttonStyle(.card)
                            Text(item.remainingText)
                                .font(.system(size: 20))
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 20)
            }
        }
    }

    private func artwork(_ item: WatchProgress) -> some View {
        ZStack(alignment: .bottomLeading) {
            Theme.surface
            if let art = item.artwork {
                AsyncImage(url: art) { phase in
                    if case .success(let image) = phase {
                        if item.kind == .vod {
                            image.resizable().scaledToFill()
                        } else {
                            image.resizable().scaledToFit().padding(40)
                        }
                    }
                }
            }
            LinearGradient(colors: [.clear, .black.opacity(0.7)],
                           startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 10) {
                Text(item.title)
                    .font(.system(size: 22, weight: .semibold))
                    .lineLimit(1)
                if item.kind == .vod {
                    ProgressView(value: item.fraction)
                        .progressViewStyle(.linear)
                        .tint(Theme.primaryText)
                }
            }
            .padding(20)
        }
        .frame(width: 360, height: 203)
        .clipped()
    }
}

struct ShelfRow: View {
    let shelf: Shelf

    var body: some View {
        ChannelTileRow(title: shelf.title, channels: shelf.channels)
    }
}

/// "Live channels" row from the mocks: logo tile, name, category.
struct ChannelTileRow: View {
    let title: String
    let channels: [Channel]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionTitle(title)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 40) {
                    ForEach(channels) { channel in
                        NavigationLink(value: channel) {
                            ChannelTile(channel: channel)
                        }
                        .buttonStyle(TileStyle())
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 20)
            }
        }
    }
}

/// One channel's latest videos: 16:9 thumbnail, title, duration.
struct YouTubeShelfRow: View {
    let shelf: YouTubeShelf

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionTitle(shelf.channelTitle)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 40) {
                    ForEach(shelf.videos) { video in
                        NavigationLink(value: video) {
                            YouTubeCard(video: video)
                        }
                        .buttonStyle(TileStyle())
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 20)
            }
        }
    }
}

struct YouTubeCard: View {
    let video: YouTubeVideo

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.white.opacity(0.08))
                if let thumb = video.thumbnailURL {
                    AsyncImage(url: thumb) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                        }
                    }
                }
                if let duration = video.duration {
                    Text(duration)
                        .font(.system(size: 16, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.7))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .padding(12)
                }
            }
            .frame(width: 320, height: 180)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 12))
            Text(video.title)
                .font(.system(size: 20, weight: .semibold))
                .lineLimit(2)
                .frame(width: 320, alignment: .leading)
        }
    }
}

/// Video details: thumbnail, meta, then handoff to the YouTube app.
struct VideoDetailView: View {
    let video: YouTubeVideo
    @Environment(\.dismiss) private var dismiss
    @State private var canPlay = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18)
                        .fill(Color.white.opacity(0.08))
                    if let thumb = video.thumbnailURL {
                        AsyncImage(url: thumb) { phase in
                            if case .success(let image) = phase {
                                image.resizable().scaledToFill()
                            }
                        }
                    }
                }
                .frame(width: 640, height: 360)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 18))
                Text(video.title)
                    .font(.system(size: 44, weight: .bold))
                    .lineLimit(3)
                Text(metaLine)
                    .font(.system(size: 22))
                    .foregroundStyle(Theme.secondaryText)
                Button("Play in YouTube") {
                    AppLauncher.openFirst(video.playCandidates)
                }
                .buttonStyle(ActionStyle())
                .disabled(!canPlay)
                if !canPlay {
                    Text("Requires the YouTube app on this Apple TV.")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 60)
        }
        .task {
            canPlay = video.playCandidates.contains {
                AppLauncher.canOpen($0)
            }
        }
        .onExitCommand { dismiss() }
    }

    private var metaLine: String {
        var parts = [video.channelTitle]
        if !video.publishedAt.isEmpty {
            parts.append(String(video.publishedAt.prefix(10)))
        }
        if let duration = video.duration {
            parts.append(duration)
        }
        return parts.filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

struct ChannelTile: View {
    let channel: Channel

    var body: some View {
        HStack(spacing: 20) {
            ChannelLogo(channel: channel, size: 72)
            VStack(alignment: .leading, spacing: 4) {
                Text(channel.name)
                    .font(.system(size: 22, weight: .semibold))
                    .lineLimit(1)
                Text(channel.category)
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .frame(width: 360, height: 140)
    }
}

/// Rounded logo square with a monogram fallback.
struct ChannelLogo: View {
    let channel: Channel
    var size: CGFloat = 72

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size / 6)
                .fill(Color.white.opacity(0.1))
            if let logoURL = channel.logoURL {
                AsyncImage(url: logoURL) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFit().padding(size / 8)
                    } else {
                        monogram
                    }
                }
            } else {
                monogram
            }
        }
        .frame(width: size, height: size)
    }

    private var monogram: some View {
        Text(String(channel.name.prefix(2)).uppercased())
            .font(.system(size: size * 0.3, weight: .bold))
            .foregroundStyle(Theme.secondaryText)
    }
}

struct SectionTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 28, weight: .semibold))
            .foregroundStyle(Theme.bodyText)
            .padding(.horizontal, 60)
    }
}

// MARK: - Theme (from the tvOS mockups, style A)

enum Theme {
    static let background = Color(red: 11 / 255, green: 11 / 255,
                                  blue: 13 / 255)
    static let surface = Color(red: 28 / 255, green: 28 / 255,
                               blue: 31 / 255)
    static let primaryText = Color(red: 242 / 255, green: 242 / 255,
                                   blue: 247 / 255)
    static let bodyText = Color(red: 209 / 255, green: 209 / 255,
                                blue: 214 / 255)
    static let secondaryText = Color(red: 161 / 255, green: 161 / 255,
                                     blue: 168 / 255)
    static let positive = Color(red: 127 / 255, green: 209 / 255,
                                blue: 160 / 255)
    static let caution = Color(red: 240 / 255, green: 160 / 255,
                               blue: 122 / 255)
    static let live = Color(red: 217 / 255, green: 58 / 255,
                            blue: 58 / 255)
}

/// Top tab: white platter when focused, translucent when selected.
struct TabPillStyle: ButtonStyle {
    var selected: Bool
    var icon = false

    func makeBody(configuration: Configuration) -> some View {
        StyledLabel(configuration: configuration, selected: selected,
                    icon: icon)
    }

    private struct StyledLabel: View {
        let configuration: ButtonStyleConfiguration
        let selected: Bool
        let icon: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .font(.system(size: 26, weight: .medium))
                .padding(.horizontal, icon ? 0 : 30)
                .padding(.vertical, icon ? 0 : 12)
                .frame(width: icon ? 60 : nil, height: icon ? 60 : nil)
                .foregroundStyle(focused ? Theme.background
                    : (selected ? Color.white : Theme.secondaryText))
                .background(focused ? Color.white
                    : (selected ? Color.white.opacity(0.18) : Color.clear))
                .clipShape(Capsule())
                .scaleEffect(focused ? 1.08 : 1)
                .animation(.easeOut(duration: 0.15), value: focused)
        }
    }
}

/// Filter chip. Selected = light fill; focused = white and lifted.
struct PillStyle: ButtonStyle {
    var selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        StyledLabel(configuration: configuration, selected: selected)
    }

    private struct StyledLabel: View {
        let configuration: ButtonStyleConfiguration
        let selected: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .font(.system(size: 22, weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, 26)
                .padding(.vertical, 12)
                .foregroundStyle(focused || selected ? Theme.background
                    : Theme.bodyText)
                .background(focused ? Color.white
                    : (selected ? Theme.bodyText : Theme.surface))
                .clipShape(Capsule())
                .scaleEffect(focused ? 1.08 : 1)
                .animation(.easeOut(duration: 0.15), value: focused)
        }
    }
}

/// Primary and secondary actions: white when focused, translucent
/// otherwise, the standard Apple TV button treatment.
struct ActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyledLabel(configuration: configuration)
    }

    private struct StyledLabel: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .font(.system(size: 25, weight: .semibold))
                .padding(.horizontal, 34)
                .padding(.vertical, 18)
                .foregroundStyle(focused ? Theme.background
                    : Theme.primaryText)
                .background(focused ? Color.white
                    : Color.white.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .scaleEffect(focused ? 1.06 : 1)
                .animation(.easeOut(duration: 0.15), value: focused)
        }
    }
}

/// Info tiles (channels, providers, guide cells): white focus ring.
struct TileStyle: ButtonStyle {
    var dimmed = false
    var cornerRadius: CGFloat = 18
    var focusScale: CGFloat = 1.04

    func makeBody(configuration: Configuration) -> some View {
        StyledLabel(configuration: configuration, dimmed: dimmed,
             cornerRadius: cornerRadius, focusScale: focusScale)
    }

    private struct StyledLabel: View {
        let configuration: ButtonStyleConfiguration
        let dimmed: Bool
        let cornerRadius: CGFloat
        let focusScale: CGFloat
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .foregroundStyle(Theme.primaryText)
                .background(focused ? Color.white.opacity(0.16)
                    : Color.white.opacity(dimmed ? 0.04 : 0.08))
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius + 4)
                        .stroke(Color.white, lineWidth: focused ? 4 : 0)
                        .padding(-5))
                .opacity(dimmed && !focused ? 0.7 : 1)
                .scaleEffect(focused ? focusScale : 1)
                .animation(.easeOut(duration: 0.15), value: focused)
        }
    }
}
