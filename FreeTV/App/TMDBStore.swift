import Foundation
import FreeTVCore

/// TMDB state: API key (launch arg, keychain BYOK, or bundled build
/// key), region in prefs, search/browse.
@MainActor
final class TMDBStore: ObservableObject {
    @Published private(set) var hasKey = false
    @Published private(set) var hasUserKey = false
    @Published private(set) var hasBundledKey = false
    @Published var region = "US"
    @Published private(set) var results: [TMDBMedia: [TMDBTitle]] = [:]
    @Published private(set) var trendingMovies: [TMDBTitle] = []
    @Published private(set) var trendingShows: [TMDBTitle] = []
    @Published private(set) var movieGenres: [Int: String] = [:]
    @Published private(set) var tvGenres: [Int: String] = [:]
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let keychain = KeychainStore()
    private let defaults = UserDefaults.standard
    private var overrideKey: String?
    private var bundledKey: String?

    private var resolved: (key: String, source: TMDBKeySource)? {
        TMDBKeyResolver.resolve(
            launchOverride: overrideKey,
            userKey: keychain.load(account: "tmdb-api-key"),
            bundledKey: bundledKey)
    }

    var client: TMDBClient? {
        resolved.map { TMDBClient(apiKey: $0.key) }
    }

    private var tmdbAdapter: TMDBAdapter? {
        client.map(TMDBAdapter.init(client:))
    }

    /// TMDB first for discovery; specialists fan in behind it.
    /// Watchmode joins when its build key exists (real prices).
    private var router: MetadataRouter? {
        guard let client else { return nil }
        var providers: [any MetadataProvider] = [
            TMDBAdapter(client: client),
            TVMazeProvider(),
            AniListProvider(),
        ]
        if let key = BundledKeys.watchmodeAPIKey {
            providers.append(WatchmodeProvider(apiKey: key))
        }
        if let key = BundledKeys.kmdbAPIKey {
            providers.append(KMDBProvider(apiKey: key))
        }
        if let key = BundledKeys.omdbAPIKey {
            providers.append(OMDbProvider(apiKey: key))
        }
        if let key = BundledKeys.fanartAPIKey {
            providers.append(FanartProvider(apiKey: key))
        }
        return MetadataRouter(providers: providers)
    }

    init() {
        if LaunchTestHooks.resetData {
            try? keychain.delete(account: "tmdb-api-key")
            defaults.removeObject(forKey: "free-tv-region")
        }
        let args = ProcessInfo.processInfo.arguments
        if let flag = args.firstIndex(of: "-tmdbKey"),
           args.indices.contains(flag + 1) {
            overrideKey = args[flag + 1]
        }
        // UI tests reset to a deterministic keyless slate, so the
        // bundled key stays masked under -resetData.
        bundledKey = LaunchTestHooks.resetData
            ? nil : BundledKeys.tmdbAPIKey
        refreshKeyState()
        region = defaults.string(forKey: "free-tv-region") ?? "US"
    }

    private func refreshKeyState() {
        hasUserKey = keychain.load(account: "tmdb-api-key") != nil
        hasBundledKey = !(bundledKey ?? "").isEmpty
        hasKey = resolved != nil
    }

    func saveKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try? keychain.save(trimmed, account: "tmdb-api-key")
        refreshKeyState()
    }

    func clearKey() {
        try? keychain.delete(account: "tmdb-api-key")
        refreshKeyState()
        if !hasKey {
            results = [:]
            trendingMovies = []
            trendingShows = []
        }
    }

    func saveRegion(_ code: String) {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        guard trimmed.count == 2 else { return }
        region = trimmed
        defaults.set(trimmed, forKey: "free-tv-region")
    }

    func search(media: TMDBMedia, query: String) async {
        guard let router, let tmdbAdapter else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        let found = await router.search(query: query, media: media,
                                        region: region)
        results[media] = await tmdbAdapter.fillMissingPosters(
            found.titles, region: region)
        if let tmdbError = found.errors[.tmdb],
           case TMDBError.invalidKey = tmdbError {
            errorMessage = "TMDB key rejected — check Settings"
        } else if let first = found.errors.values.first {
            errorMessage = first.localizedDescription
        }
    }

    func browse(media: TMDBMedia, year: String, genreID: Int?) async {
        guard let client else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            results[media] = try await client.discover(
                media: media, year: year.isEmpty ? nil : year,
                genreID: genreID, region: region)
        } catch {
            errorMessage = error.localizedDescription
            results[media] = []
        }
    }

    func loadTrending() async {
        guard let client, trendingMovies.isEmpty else { return }
        do {
            async let movies = client.trending(media: .movie)
            async let shows = client.trending(media: .show)
            async let movieGenreList = client.genres(media: .movie)
            async let tvGenreList = client.genres(media: .show)
            trendingMovies = try await movies
            trendingShows = try await shows
            movieGenres = try await movieGenreList
            tvGenres = try await tvGenreList
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Mixed movies + shows for unified search, via the router.
    func titles(matching query: String) async -> [TMDBTitle] {
        guard let router, let tmdbAdapter else { return [] }
        async let movies = router.search(query: query, media: .movie,
                                         region: region)
        async let shows = router.search(query: query, media: .show,
                                        region: region)
        let (foundMovies, foundShows) = await (movies, shows)
        return await tmdbAdapter.fillMissingPosters(
            foundMovies.titles + foundShows.titles, region: region)
    }

    func genres(for media: TMDBMedia) -> [Int: String] {
        media == .movie ? movieGenres : tvGenres
    }

    func providers(for title: TMDBTitle) async -> TMDBProviderGroups? {
        guard let router else { return nil }
        return await router.availability(for: title, region: region)
    }

    func artwork(for title: TMDBTitle) async -> FanartArtwork? {
        guard let router else { return nil }
        return await router.artwork(for: title)
    }
}
