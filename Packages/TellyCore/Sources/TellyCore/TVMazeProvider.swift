import Foundation

/// TVMaze adapter: free TV schedules and show metadata, no key.
/// Shows only; carries no watch offers.
public final class TVMazeProvider: MetadataProvider, Sendable {
    public let source = MetadataSource.tvmaze
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func searchTitles(query: String, media: TMDBMedia,
                             region: String) async throws -> [TMDBTitle] {
        guard media == .show else { return [] }
        var components = URLComponents(
            string: "https://api.tvmaze.com/search/shows")!
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let url = components.url else {
            throw MetadataError.badResponse
        }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let hits = try? JSONDecoder().decode(
                  [Hit].self, from: data) else {
            throw MetadataError.badResponse
        }
        return hits.map(\.show).map(Self.title)
    }

    private struct Hit: Decodable {
        let show: Show
    }

    private struct Show: Decodable {
        struct Image: Decodable {
            let medium: String?
            let original: String?
        }
        struct Rating: Decodable {
            let average: Double?
        }
        let id: Int
        let name: String
        let premiered: String?
        let image: Image?
        let summary: String?
        let genres: [String]
        let language: String?
        let rating: Rating?
    }

    private static func title(_ show: Show) -> TMDBTitle {
        TMDBTitle(
            id: show.id, mediaType: .show, name: show.name,
            year: show.premiered.map { String($0.prefix(4)) } ?? "",
            posterPath: nil, backdropPath: nil,
            overview: show.summary.map(stripHTML) ?? "",
            genreIDs: show.genres.compactMap(genreID),
            rating: show.rating?.average ?? 0,
            originalLanguage: languageCode(show.language),
            source: .tvmaze,
            posterFullURL: show.image?.medium
                ?? show.image?.original)
    }

    private static func genreID(_ name: String) -> Int? {
        switch name {
        case "Anime", "Animation": return TitleFormat.animationGenre
        case "Documentary": return TitleFormat.documentaryGenre
        default: return nil
        }
    }

    private static func languageCode(_ name: String?) -> String {
        ["English": "en", "Japanese": "ja", "Korean": "ko",
         "Chinese": "zh", "Spanish": "es", "French": "fr",
         "German": "de", "Hindi": "hi"][name ?? ""] ?? ""
    }
}
