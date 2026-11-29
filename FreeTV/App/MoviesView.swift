import SwiftUI
import FreeTVCore

/// Browse for movies or shows (mock: Browse). Format chips filter the
/// grid; genre and search sit on the same row. TMDB-backed, with
/// where-to-watch and Plex matching on the detail screen.
struct MoviesView: View {
    let media: TMDBMedia
    @EnvironmentObject private var tmdb: TMDBStore
    @State private var query = ""
    @State private var genreID: Int?
    @State private var format: TitleFormat = .all
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var fieldFocused: Bool

    private var trending: [TMDBTitle] {
        media == .movie ? tmdb.trendingMovies : tmdb.trendingShows
    }

    private var noun: String { media == .movie ? "movies" : "shows" }

    /// Search or genre results when present, otherwise trending.
    private var baseTitles: [TMDBTitle] {
        let results = tmdb.results[media] ?? []
        return results.isEmpty ? trending : results
    }

    private var shown: [TMDBTitle] {
        baseTitles.filter { format.matches($0) }
    }

    private var heading: String {
        (tmdb.results[media] ?? []).isEmpty ? "Trending \(noun)" : "Results"
    }

    var body: some View {
        if !tmdb.hasKey {
            VStack(spacing: 16) {
                Text("TMDB key needed")
                    .font(.title2)
                Text("Add your free TMDB API key in Settings")
                    .foregroundStyle(Theme.secondaryText)
            }
            .frame(maxWidth: .infinity, minHeight: 400)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    controlsRow
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text(heading)
                            .font(.system(size: 28, weight: .semibold))
                        Text("\(shown.count) \(noun)")
                            .font(.system(size: 22))
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .padding(.horizontal, 60)
                    if tmdb.isLoading {
                        ProgressView().padding(.horizontal, 60)
                    } else if shown.isEmpty {
                        Text("Nothing in this format yet. Try another chip.")
                            .font(.system(size: 24))
                            .foregroundStyle(Theme.secondaryText)
                            .padding(.horizontal, 60)
                    } else {
                        titleGrid(shown)
                    }
                    if let message = tmdb.errorMessage {
                        Text(message).foregroundStyle(Theme.caution)
                            .padding(.horizontal, 60)
                    }
                }
                .padding(.vertical, 24)
            }
            .navigationDestination(for: TMDBTitle.self) { title in
                TitleDetailView(title: title)
            }
            .task { await tmdb.loadTrending() }
            .onAppear { fieldFocused = true }
        }
    }

    private var controlsRow: some View {
        HStack(spacing: 14) {
            ForEach(TitleFormat.allCases, id: \.self) { item in
                Button(item.rawValue) { format = item }
                    .buttonStyle(PillStyle(selected: format == item))
            }
            Spacer(minLength: 24)
            genreMenu
            TextField("Search \(noun)", text: $query)
                .accessibilityIdentifier("TitleSearchField")
                .focused($fieldFocused)
                .frame(width: 380)
                .onSubmit {
                    Task { await tmdb.search(media: media, query: query) }
                }
                .onChange(of: query) { _, new in runSearch(new) }
        }
        .padding(.horizontal, 60)
    }

    private var genreMenu: some View {
        Menu {
            Button("All genres") { pickGenre(nil) }
            ForEach(tmdb.genres(for: media).sorted(by: {
                $0.value < $1.value
            }), id: \.key) { id, name in
                Button(name) { pickGenre(id) }
            }
        } label: {
            Text(genreID.flatMap { tmdb.genres(for: media)[$0] }
                ?? "All genres")
        }
        .menuStyle(.button)
        .buttonStyle(PillStyle(selected: genreID != nil))
    }

    private func pickGenre(_ id: Int?) {
        genreID = id
        Task {
            if id == nil {
                await tmdb.loadTrending()
            } else {
                await tmdb.browse(media: media, year: "", genreID: id)
            }
        }
    }

    private func runSearch(_ text: String) {
        searchTask?.cancel()
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        searchTask = Task {
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled else { return }
            await tmdb.search(media: media, query: trimmed)
        }
    }

    private func titleGrid(_ titles: [TMDBTitle]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(220),
                                                     spacing: 40),
                                 count: 6),
                  alignment: .leading, spacing: 56) {
            ForEach(titles, id: \.id) { title in
                TitleCard(title: title)
            }
        }
        .padding(.horizontal, 60)
    }
}

/// 2:3 poster with a format badge; title and meta below (mock: Browse).
struct TitleCard: View {
    let title: TMDBTitle
    @EnvironmentObject private var trakt: TraktStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink(value: title) {
                ZStack(alignment: .topLeading) {
                    Theme.surface
                    if let poster = title.posterURL {
                        AsyncImage(url: poster) { phase in
                            if case .success(let image) = phase {
                                image.resizable().scaledToFill()
                            } else {
                                placeholder
                            }
                        }
                    } else {
                        placeholder
                    }
                    Badge(text: TitleFormat.of(title).rawValue)
                        .padding(16)
                    traktBadges
                        .frame(maxWidth: .infinity,
                               maxHeight: .infinity,
                               alignment: .topTrailing)
                        .padding(16)
                }
                .frame(width: 220, height: 330)
                .clipped()
            }
            .buttonStyle(.card)
            VStack(alignment: .leading, spacing: 4) {
                Text(title.name)
                    .font(.system(size: 22, weight: .semibold))
                    .lineLimit(1)
                Text(metaLine)
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            .frame(width: 220, alignment: .leading)
        }
    }

    private var placeholder: some View {
        Text(title.name)
            .font(.system(size: 26, weight: .bold))
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: .bottomLeading)
    }

    private var metaLine: String {
        var parts = [title.mediaType == .movie ? "Movie" : "Show"]
        if !title.year.isEmpty { parts.append(title.year) }
        if title.rating > 0 {
            parts.append(String(format: "★ %.1f", title.rating))
        }
        return parts.joined(separator: " · ")
    }

    /// Watched check and the user's own rating (empty when signed out).
    private var traktBadges: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if trakt.library.isWatched(id: title.id) {
                Badge(text: "✓ Watched")
            }
            if let mine = trakt.library.rating(id: title.id) {
                Badge(text: "★ \(mine)")
            }
        }
    }
}

/// Small dark label used on artwork.
struct Badge: View {
    let text: String
    var outlined = false

    var body: some View {
        Text(text)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Theme.primaryText)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(outlined ? Color.clear : Color.black.opacity(0.45))
            .overlay(RoundedRectangle(cornerRadius: 6)
                .stroke(Color.white.opacity(outlined ? 0.35 : 0),
                        lineWidth: 1.5))
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

/// One place to watch: a provider with every way it offers the title.
struct WatchOption: Identifiable {
    let id: Int
    let provider: TMDBProvider
    let costs: [WatchCost]
    let adSupported: Bool

    var bestCost: WatchCost { costs.min { $0.rank < $1.rank } ?? .buy }

    /// "Free", "Free with ads", "Subscription", "Rent $3.99" …
    var offerText: String {
        costs.sorted { $0.rank < $1.rank }.map { cost in
            switch cost {
            case .owned: return "Owned"
            case .free: return adSupported ? "Free with ads" : "Free"
            case .subscription: return "Subscription"
            case .rent:
                return ["Rent", provider.rentPrice]
                    .compactMap { $0 }.joined(separator: " ")
            case .buy:
                return ["Buy", provider.buyPrice]
                    .compactMap { $0 }.joined(separator: " ")
            }
        }.joined(separator: " · ")
    }

    /// Merge TMDB's per-cost lists into one card per provider,
    /// ordered free → subscription → rent → buy.
    static func build(from groups: TMDBProviderGroups?) -> [WatchOption] {
        guard let groups else { return [] }
        var order: [Int] = []
        var costs: [Int: [WatchCost]] = [:]
        var providers: [Int: TMDBProvider] = [:]
        var ads: Set<Int> = []
        let lists: [(WatchCost, [TMDBProvider], Bool)] = [
            (.free, groups.free, false), (.free, groups.ads, true),
            (.subscription, groups.flatrate, false),
            (.rent, groups.rent, false), (.buy, groups.buy, false),
        ]
        for (cost, list, isAds) in lists {
            for provider in list {
                if providers[provider.id] == nil {
                    providers[provider.id] = provider
                    order.append(provider.id)
                }
                if isAds { ads.insert(provider.id) }
                if !(costs[provider.id] ?? []).contains(cost) {
                    costs[provider.id, default: []].append(cost)
                }
            }
        }
        return order.compactMap { id in
            guard let provider = providers[id] else { return nil }
            return WatchOption(id: id, provider: provider,
                               costs: costs[id] ?? [],
                               adSupported: ads.contains(id))
        }
        .sorted { $0.bestCost.rank < $1.bestCost.rank }
    }
}

/// Title details (mock: Details): backdrop, poster, chips, title,
/// summary, actions, then one "Where to watch" card per provider.
struct TitleDetailView: View {
    let title: TMDBTitle
    @EnvironmentObject private var tmdb: TMDBStore
    @EnvironmentObject private var plex: PlexStore
    @EnvironmentObject private var trakt: TraktStore
    @State private var options: [WatchOption] = []
    @State private var plexMatch: PlexItem?
    @State private var plexLocal = true
    @State private var playing = false
    @State private var artwork: FanartArtwork?

    private var genreNames: [String] {
        let names = tmdb.genres(for: title.mediaType)
        return title.genreIDs.compactMap { names[$0] }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            backdrop
            ScrollView {
                VStack(alignment: .leading, spacing: 56) {
                    HStack(alignment: .top, spacing: 56) {
                        poster
                        info
                    }
                    whereToWatch
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 60)
            }
        }
        .task {
            async let groups = tmdb.providers(for: title)
            async let art = tmdb.artwork(for: title)
            options = WatchOption.build(from: await groups)
            artwork = await art
            await matchPlex()
        }
        .fullScreenCover(isPresented: $playing) {
            PlayerView(title: title.name, url: plexMatch?.playURL)
        }
    }

    private var backdrop: some View {
        ZStack {
            Theme.background
            if let url = title.backdropURL {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    }
                }
            }
            LinearGradient(colors: [Theme.background,
                                    Theme.background.opacity(0.55),
                                    Theme.background.opacity(0.2)],
                           startPoint: .leading, endPoint: .trailing)
            LinearGradient(colors: [.clear, Theme.background],
                           startPoint: .center, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }

    private var poster: some View {
        ZStack(alignment: .bottomLeading) {
            Theme.surface
            Text(title.name)
                .font(.system(size: 30, weight: .bold))
                .padding(24)
            if let url = title.posterURL {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    }
                }
            }
        }
        .frame(width: 300, height: 450)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let logo = artwork?.logoURL {
                AsyncImage(url: logo) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFit()
                            .frame(height: 120)
                    }
                }
            }
            HStack(spacing: 10) {
                Badge(text: title.mediaType == .movie ? "Movie" : "Show")
                Badge(text: TitleFormat.of(title).rawValue)
                if title.rating > 0 {
                    Badge(text: String(format: "★ %.1f", title.rating),
                          outlined: true)
                }
                if trakt.library.isWatched(id: title.id) {
                    Badge(text: "Watched", outlined: true)
                }
                if let mine = trakt.library.rating(id: title.id) {
                    Badge(text: String(format: "You ★ %d", mine),
                          outlined: true)
                }
            }
            Text(title.name)
                .font(.system(size: 72, weight: .bold))
                .lineLimit(2)
            Text(metaLine)
                .font(.system(size: 22))
                .foregroundStyle(Theme.secondaryText)
            Text(title.overview)
                .font(.system(size: 26))
                .foregroundStyle(Theme.bodyText)
                .lineLimit(4)
            HStack(spacing: 18) {
                if let match = plexMatch, match.playURL != nil {
                    Button {
                        playing = true
                    } label: {
                        Label("Play on Plex", systemImage: "play.fill")
                    }
                    .buttonStyle(ActionStyle())
                }
            }
            .padding(.top, 10)
        }
        .frame(maxWidth: 1000, alignment: .leading)
    }

    private var metaLine: String {
        var parts: [String] = []
        if !title.year.isEmpty { parts.append(title.year) }
        parts += genreNames.prefix(3)
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var whereToWatch: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                Text("Where to watch")
                    .font(.system(size: 28, weight: .semibold))
                Text("Apple TV app status shown on every card.")
                    .font(.system(size: 19))
                    .foregroundStyle(Theme.secondaryText)
            }
            if plexMatch == nil && options.isEmpty {
                Text("No streaming options found in \(tmdb.region).")
                    .font(.system(size: 22))
                    .foregroundStyle(Theme.secondaryText)
            }
            optionRows
        }
    }

    /// Eager rows (not LazyVGrid): every card exists for focus,
    /// so remote navigation and scrolling always work.
    private var optionRows: some View {
        let perRow = 5
        let total = options.count + (plexMatch == nil ? 0 : 1)
        let rows = stride(from: 0, to: total, by: perRow).map {
            Array($0 ..< min($0 + perRow, total))
        }
        return VStack(alignment: .leading, spacing: 32) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(spacing: 32) {
                    ForEach(rows[row], id: \.self) { index in
                        card(at: index)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func card(at index: Int) -> some View {
        if let match = plexMatch, index == 0 {
            PlexWatchCard(local: plexLocal,
                          playable: match.playURL != nil) {
                playing = true
            }
        } else {
            let offset = plexMatch == nil ? index : index - 1
            ProviderCard(option: options[offset])
        }
    }

    private func matchPlex() async {
        guard plex.isSignedIn,
              let server = plex.serverURL,
              let token = plex.serverToken else { return }
        let items = (try? await plex.client.searchTitles(
            server: server, query: title.name, token: token)) ?? []
        plexMatch = items.first {
            $0.title.localizedCaseInsensitiveContains(title.name)
                || title.name.localizedCaseInsensitiveContains($0.title)
        } ?? items.first
        plexLocal = !(server.absoluteString.contains("plex.direct")
            || server.absoluteString.hasPrefix("https"))
    }
}

/// Shared card body for "Where to watch".
struct WatchCardBody<Logo: View>: View {
    let name: String
    let offer: String
    let headline: String
    let status: AppStatus
    @ViewBuilder let logo: () -> Logo

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                logo()
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.system(size: 23, weight: .semibold))
                        .lineLimit(1)
                    Text(offer)
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
            }
            Text(headline)
                .font(.system(size: 28, weight: .bold))
                .lineLimit(1)
                .padding(.top, 14)
            Label(status.text, systemImage: status.symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(status.isGood ? Theme.positive
                    : Theme.caution)
        }
        .padding(22)
        .frame(width: 300, height: 210, alignment: .topLeading)
    }
}

/// Whether the provider can be opened on this Apple TV.
enum AppStatus {
    case inThisApp
    case installed
    case notInstalled
    case noKnownApp

    var text: String {
        switch self {
        case .inThisApp: return "Plays in this app"
        case .installed: return "Apple TV app"
        case .notInstalled: return "App not installed"
        case .noKnownApp: return "No Apple TV app"
        }
    }

    var symbol: String {
        switch self {
        case .inThisApp, .installed: return "checkmark"
        case .notInstalled: return "arrow.down.circle"
        case .noKnownApp: return "xmark"
        }
    }

    var isGood: Bool { self == .inThisApp || self == .installed }
}

struct PlexWatchCard: View {
    let local: Bool
    let playable: Bool
    var onPlay: () -> Void

    var body: some View {
        Button(action: onPlay) {
            WatchCardBody(name: "Plex",
                          offer: local ? "Your server (local)"
                              : "Your server (remote)",
                          headline: "Owned",
                          status: .inThisApp) {
                ZStack {
                    Color(red: 138 / 255, green: 106 / 255, blue: 18 / 255)
                    Text("PX").font(.system(size: 18, weight: .bold))
                }
            }
        }
        .buttonStyle(TileStyle(dimmed: !playable))
        .accessibilityLabel("Plex, owned, plays in this app")
    }
}

/// One provider card. Opens the provider's app when installed;
/// cards without an app stay focusable but dimmed.
struct ProviderCard: View {
    let option: WatchOption
    @State private var status: AppStatus = .noKnownApp

    var body: some View {
        Button(action: open) {
            WatchCardBody(name: option.provider.name,
                          offer: option.offerText,
                          headline: headline,
                          status: status) {
                ZStack {
                    Color.white.opacity(0.1)
                    if let logo = option.provider.logoURL {
                        AsyncImage(url: logo) { phase in
                            if case .success(let image) = phase {
                                image.resizable().scaledToFit()
                            }
                        }
                    }
                }
            }
        }
        .buttonStyle(TileStyle(dimmed: !status.isGood))
        .accessibilityLabel(
            "\(option.provider.name), \(option.offerText), \(status.text)")
        .task { checkAvailability() }
    }

    /// Cheapest offer, with the real price when a source has one.
    private var headline: String {
        switch option.bestCost {
        case .owned: return "Owned"
        case .free: return "Free"
        case .subscription: return "Included"
        case .rent:
            return ["Rent", option.provider.rentPrice]
                .compactMap { $0 }.joined(separator: " ")
        case .buy:
            return ["Buy", option.provider.buyPrice]
                .compactMap { $0 }.joined(separator: " ")
        }
    }

    private func open() {
        guard let links = ProviderLink.links(for: option.provider.id)
        else { return }
        AppLauncher.openFirst(links.candidates)
    }

    private func checkAvailability() {
        guard let links = ProviderLink.links(for: option.provider.id) else {
            status = .noKnownApp
            return
        }
        status = links.candidates.contains { AppLauncher.canOpen($0) }
            ? .installed : .notInstalled
    }
}
