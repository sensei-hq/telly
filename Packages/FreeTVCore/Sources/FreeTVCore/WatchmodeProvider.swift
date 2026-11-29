import Foundation

/// Watchmode adapter: where-to-watch with real rent/buy prices.
/// Free tier key (1k calls/month). Known sources map to TMDB
/// provider ids so offers merge; unknown ones keep namespaced
/// negative ids. Prices attach for US only — other regions'
/// currencies are not reported.
public final class WatchmodeProvider: MetadataProvider, Sendable {
    public let source = MetadataSource.watchmode
    private let apiKey: String
    private let session: URLSession

    public init(apiKey: String, session: URLSession = .shared) {
        self.apiKey = apiKey
        self.session = session
    }

    private var enabled: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func searchTitles(query: String, media: TMDBMedia,
                             region: String) async throws -> [TMDBTitle] {
        try await searchHits(query: query, media: media,
                             region: region).compactMap {
            Self.title($0, media: media)
        }
    }

    public func availability(for title: TMDBTitle,
                             region: String) async -> TMDBProviderGroups? {
        guard enabled else { return nil }
        let watchmodeID: Int
        if title.source == .watchmode {
            watchmodeID = title.id
        } else {
            guard let hits = try? await searchHits(
                query: title.name, media: title.mediaType,
                region: region),
                let match = hits.first(where: {
                    Self.squash($0.name) == Self.squash(title.name)
                }) else {
                return nil
            }
            watchmodeID = match.id
        }
        var components = URLComponents(string:
            "https://api.watchmode.com/v1/title/\(watchmodeID)/sources/")!
        components.queryItems = [
            URLQueryItem(name: "apiKey", value: apiKey),
            URLQueryItem(name: "regions", value: region),
        ]
        guard let url = components.url,
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let sources = try? JSONDecoder().decode(
                  [Source].self, from: data) else {
            return nil
        }
        return Self.groups(sources, region: region)
    }

    // MARK: - Mapping

    private func searchHits(query: String, media: TMDBMedia,
                            region: String) async throws -> [SearchHit] {
        guard enabled else { return [] }
        var components = URLComponents(
            string: "https://api.watchmode.com/v1/search/")!
        components.queryItems = [
            URLQueryItem(name: "apiKey", value: apiKey),
            URLQueryItem(name: "search_field", value: "name"),
            URLQueryItem(name: "search_value", value: query),
            URLQueryItem(name: "types",
                         value: media == .movie ? "movie" : "tv"),
        ]
        guard let url = components.url else {
            throw MetadataError.badResponse
        }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let envelope = try? JSONDecoder().decode(
                  SearchEnvelope.self, from: data) else {
            throw MetadataError.badResponse
        }
        return envelope.title_results
    }

    private struct SearchHit: Decodable {
        let id: Int
        let name: String
        let year: Int?
        let type: String
        let tmdb_id: Int?
        let image_url: String?
    }

    private struct SearchEnvelope: Decodable {
        let title_results: [SearchHit]
    }

    private struct Source: Decodable {
        let source_id: Int
        let name: String
        let type: String
        let region: String
        let price: Double?
    }

    /// Watchmode source name → TMDB provider id.
    private static let providerIDs = [
        "iTunes": 2, "Google Play": 3, "Amazon": 10,
        "Amazon Prime": 9, "Netflix": 8, "Hulu": 15,
        "Disney+": 337, "Max": 385, "Paramount+": 531,
        "Peacock": 386, "Apple TV+": 350, "YouTube": 192,
        "Tubi": 73, "Plex": 538, "Pluto TV": 300, "Roku": 207,
        "Kanopy": 191, "Hoopla": 212, "PBS": 209,
    ]

    private static func title(_ hit: SearchHit,
                              media: TMDBMedia) -> TMDBTitle? {
        let isShow = hit.type.hasPrefix("tv")
        guard isShow == (media == .show) else { return nil }
        // Reuse TMDB's id when Watchmode knows it: detail and
        // offers then resolve through the TMDB adapter.
        if let tmdbID = hit.tmdb_id {
            return TMDBTitle(
                id: tmdbID, mediaType: media, name: hit.name,
                year: hit.year.map(String.init) ?? "",
                posterPath: nil, backdropPath: nil, overview: "",
                genreIDs: [], rating: 0, source: .tmdb,
                posterFullURL: hit.image_url)
        }
        return TMDBTitle(
            id: hit.id, mediaType: media, name: hit.name,
            year: hit.year.map(String.init) ?? "",
            posterPath: nil, backdropPath: nil, overview: "",
            genreIDs: [], rating: 0, source: .watchmode,
            posterFullURL: hit.image_url)
    }

    private static func groups(_ sources: [Source],
                               region: String) -> TMDBProviderGroups? {
        // One object per provider across rent/buy so both prices
        // travel together; the API's regions= param scopes region.
        var order: [Int] = []
        var costs: [Int: Set<String>] = [:]
        var rentPrices: [Int: String] = [:]
        var buyPrices: [Int: String] = [:]
        var names: [Int: String] = [:]
        for entry in sources {
            let id = providerIDs[entry.name] ?? -entry.source_id
            guard ["free", "sub", "rent", "buy"].contains(entry.type)
            else { continue }
            if costs[id] == nil { order.append(id) }
            costs[id, default: []].insert(entry.type)
            names[id] = entry.name
            if entry.type == "rent" {
                rentPrices[id] = price(entry.price, region: region)
                    ?? rentPrices[id]
            }
            if entry.type == "buy" {
                buyPrices[id] = price(entry.price, region: region)
                    ?? buyPrices[id]
            }
        }
        func list(_ type: String) -> [TMDBProvider] {
            order.filter { costs[$0]?.contains(type) == true }.map {
                TMDBProvider(
                    id: $0, name: names[$0] ?? "", logoPath: nil,
                    priority: 50, source: .watchmode,
                    rentPrice: rentPrices[$0],
                    buyPrice: buyPrices[$0])
            }
        }
        guard !order.isEmpty else { return nil }
        return TMDBProviderGroups(
            free: list("free"), ads: [], flatrate: list("sub"),
            rent: list("rent"), buy: list("buy"), link: nil)
    }

    private static func price(_ amount: Double?,
                              region: String) -> String? {
        guard region == "US", let amount else { return nil }
        let format = NumberFormatter()
        format.locale = Locale(identifier: "en_US")
        format.numberStyle = .currency
        format.currencyCode = "USD"
        return format.string(from: NSNumber(value: amount))
    }

    private static func squash(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
