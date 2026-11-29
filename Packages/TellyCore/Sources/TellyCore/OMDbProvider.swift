import Foundation

/// OMDb adapter: IMDb-backed title search with posters and IMDb
/// ids for bridging. Free key (1k calls/day). Carries no watch
/// offers and no ratings at search scope.
public final class OMDbProvider: MetadataProvider, Sendable {
    public let source = MetadataSource.omdb
    private let apiKey: String
    private let session: URLSession

    public init(apiKey: String, session: URLSession = .shared) {
        self.apiKey = apiKey
        self.session = session
    }

    public func searchTitles(query: String, media: TMDBMedia,
                             region: String) async throws -> [TMDBTitle] {
        guard !apiKey.trimmingCharacters(
            in: .whitespacesAndNewlines).isEmpty else {
            return []
        }
        var components = URLComponents(
            string: "https://www.omdbapi.com/")!
        components.queryItems = [
            URLQueryItem(name: "apikey", value: apiKey),
            URLQueryItem(name: "s", value: query),
            URLQueryItem(name: "type",
                         value: media == .movie ? "movie" : "series"),
        ]
        guard let url = components.url else {
            throw MetadataError.badResponse
        }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let envelope = try? JSONDecoder().decode(
                  Envelope.self, from: data) else {
            throw MetadataError.badResponse
        }
        guard envelope.Response == "True" else {
            if (envelope.Error ?? "").contains("Invalid API key") {
                throw MetadataError.invalidKey
            }
            return []
        }
        return (envelope.Search ?? []).compactMap {
            Self.title($0, media: media)
        }
    }

    private struct Hit: Decodable {
        let Title: String?
        let Year: String?
        let imdbID: String?
        let Poster: String?
    }

    private struct Envelope: Decodable {
        let Search: [Hit]?
        let Response: String?
        let Error: String?
    }

    private static func title(_ hit: Hit, media: TMDBMedia)
        -> TMDBTitle? {
        guard let name = hit.Title, !name.isEmpty,
              let imdbID = hit.imdbID, !imdbID.isEmpty else {
            return nil
        }
        let poster = hit.Poster.flatMap {
            $0 == "N/A" ? nil : $0
        }
        return TMDBTitle(
            id: Int(imdbID.filter(\.isNumber)) ?? 0,
            mediaType: media, name: name,
            year: String((hit.Year ?? "").prefix(4)),
            posterPath: nil, backdropPath: nil, overview: "",
            genreIDs: [], rating: 0, source: .omdb,
            posterFullURL: poster, imdbID: imdbID)
    }
}
