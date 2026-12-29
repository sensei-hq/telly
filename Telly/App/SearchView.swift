import SwiftUI
import TellyCore

/// One search across live channels, TMDB titles, and Plex items
/// (mock: Search). Type and format chips filter one result grid.
struct SearchView: View {
    @EnvironmentObject private var store: CatalogStore
    @EnvironmentObject private var tmdb: TMDBStore
    @EnvironmentObject private var plex: PlexStore
    @State private var query = ""
    @State private var scope: SearchScope = .all
    @State private var format: TitleFormat = .all
    @State private var tmdbTitles: [TMDBTitle] = []
    @State private var plexHits: [PlexItem] = []
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var fieldFocused: Bool

    private var scoped: UnifiedResults {
        let channels = search(channels: store.channels, query: query)
        var results = applyScope(scope, channels: channels,
                                 titles: tmdbTitles)
        if scope == .all {
            results = UnifiedResults(channels: results.channels,
                                     titles: results.titles,
                                     plexItems: plexHits)
        }
        return results
    }

    /// Format chips only describe titles: picking one hides channels
    /// and Plex items, which carry no format.
    private var hits: [SearchHit] {
        let results = scoped
        let titles = results.titles.filter { format.matches($0) }
            .map(SearchHit.title)
        guard format == .all else { return titles }
        return titles
            + results.channels.map(SearchHit.channel)
            + results.plexItems.map(SearchHit.plex)
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespaces)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 18) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 30))
                    .foregroundStyle(Theme.secondaryText)
                TextField("Movies, shows, channels", text: $query)
                    .focused($fieldFocused)
                    .onChange(of: query) { _, new in runSearch(query: new) }
            }
            .padding(.horizontal, 60)
            .padding(.top, 16)
            HStack(spacing: 12) {
                ForEach(SearchScope.allCases, id: \.self) { item in
                    Button(item.rawValue) { scope = item }
                        .buttonStyle(PillStyle(selected: scope == item))
                }
                Rectangle()
                    .fill(Color.white.opacity(0.15))
                    .frame(width: 2, height: 36)
                    .padding(.horizontal, 16)
                ForEach(TitleFormat.allCases.filter { $0 != .all },
                        id: \.self) { item in
                    Button(item.rawValue) {
                        format = format == item ? .all : item
                    }
                    .buttonStyle(PillStyle(selected: format == item))
                }
            }
            .padding(.horizontal, 60)
            if !trimmedQuery.isEmpty {
                Text("\(hits.count) results for “\(trimmedQuery)”")
                    .font(.system(size: 22))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 60)
                ScrollView {
                    if hits.isEmpty {
                        Text("Nothing matches. Try another word or "
                            + "clear a filter.")
                            .font(.system(size: 26))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 60)
                    } else {
                        LazyVGrid(columns: Array(
                            repeating: GridItem(.fixed(360), spacing: 40),
                            count: 4),
                                  alignment: .leading, spacing: 40) {
                            ForEach(hits) { hit in
                                SearchHitCard(hit: hit)
                            }
                        }
                        .padding(.horizontal, 60)
                        .padding(.vertical, 20)
                    }
                }
            } else {
                // 10-foot pad (§3 RemoteKeypad) owns the empty state;
                // the TextField above stays for direct typing.
                RemoteKeypadView(query: $query)
                Text("Type to search \(store.channels.count) channels" +
                    (tmdb.hasKey ? ", movies and shows" : ""))
                    .font(.system(size: 24))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 60)
            }
            Spacer(minLength: 0)
        }
        .onAppear { fieldFocused = true }
    }

    private func runSearch(query: String) {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            tmdbTitles = []
            plexHits = []
            return
        }
        searchTask = Task {
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled else { return }
            async let titles = fetchTitles(trimmed)
            async let plexHits = fetchPlex(trimmed)
            tmdbTitles = await titles
            self.plexHits = await plexHits
        }
    }

    private func fetchTitles(_ query: String) async -> [TMDBTitle] {
        guard tmdb.hasKey else { return [] }
        return await tmdb.titles(matching: query)
    }

    private func fetchPlex(_ query: String) async -> [PlexItem] {
        guard plex.isSignedIn, let server = plex.serverURL,
              let token = plex.serverToken else { return [] }
        return (try? await plex.client.searchTitles(
            server: server, query: query, token: token)) ?? []
    }
}

/// A search result of any kind, for one mixed grid.
enum SearchHit: Identifiable {
    case title(TMDBTitle)
    case channel(Channel)
    case plex(PlexItem)

    var id: String {
        switch self {
        case .title(let title):
            return "t\(title.source.rawValue)\(title.mediaType.rawValue)\(title.id)"
        case .channel(let channel): return "c\(channel.id)"
        case .plex(let item): return "p\(item.key ?? item.title)"
        }
    }
}

/// 16:9 result card: artwork with type and format badges, name below.
struct SearchHitCard: View {
    let hit: SearchHit

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            link
            VStack(alignment: .leading, spacing: 4) {
                Text(name)
                    .font(.system(size: 22, weight: .semibold))
                    .lineLimit(1)
                Text(meta)
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            .frame(width: 360, alignment: .leading)
        }
    }

    @ViewBuilder
    private var link: some View {
        switch hit {
        case .title(let title):
            NavigationLink(value: title) {
                art(url: title.backdropURL ?? title.posterURL, fill: true,
                    badges: [title.mediaType == .movie ? "Movie" : "Show",
                             TitleFormat.of(title).rawValue])
            }
            .buttonStyle(.card)
        case .channel(let channel):
            NavigationLink(value: channel) {
                art(url: channel.logoURL, fill: false,
                    badges: ["Channel", channel.category])
            }
            .buttonStyle(.card)
        case .plex(let item):
            NavigationLink(value: item) {
                art(url: item.thumbURL, fill: true,
                    badges: ["On your Plex"])
            }
            .buttonStyle(.card)
        }
    }

    private var name: String {
        switch hit {
        case .title(let title): return title.name
        case .channel(let channel): return channel.name
        case .plex(let item): return item.title
        }
    }

    private var meta: String {
        switch hit {
        case .title(let title):
            return title.year.isEmpty ? "TMDB" : title.year
        case .channel(let channel):
            return channel.country.map { "Live · \($0)" } ?? "Live"
        case .plex:
            return "Plex"
        }
    }

    private func art(url: URL?, fill: Bool, badges: [String]) -> some View {
        ZStack(alignment: .topLeading) {
            Theme.surface
            if let url {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        if fill {
                            image.resizable().scaledToFill()
                        } else {
                            image.resizable().scaledToFit().padding(44)
                        }
                    }
                }
                .frame(width: 360, height: 203)
            }
            HStack(spacing: 8) {
                ForEach(badges, id: \.self) { Badge(text: $0) }
            }
            .padding(16)
        }
        .frame(width: 360, height: 203)
        .clipped()
    }
}

/// Compact title tile for search rows.
struct TitleCardSmall: View {
    let title: TMDBTitle
    @EnvironmentObject private var trakt: TraktStore

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.white.opacity(0.08))
                if let poster = title.posterURL {
                    AsyncImage(url: poster) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFit()
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    if trakt.library.isWatched(id: title.id) {
                        Badge(text: "✓")
                    }
                    if let mine = trakt.library.rating(id: title.id) {
                        Badge(text: "★\(mine)")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: .topLeading)
                .padding(8)
            }
            .frame(width: 160, height: 240)
            Text(title.name).font(.caption).lineLimit(1).frame(width: 160)
        }
    }
}

struct PlexCardSmall: View {
    let item: PlexItem

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.white.opacity(0.08))
                if let thumb = item.thumbURL {
                    AsyncImage(url: thumb) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFit().padding(8)
                        }
                    }
                }
            }
            .frame(width: 220, height: 124)
            Text(item.title).font(.caption).lineLimit(1).frame(width: 220)
        }
    }
}


