import Foundation

/// Fanart.tv adapter: clear logos and extra backdrops for movies,
/// free key. The movie endpoint takes TMDB ids; the TV endpoint
/// needs TVDB ids we do not carry, so shows are skipped.
public final class FanartProvider: MetadataProvider, Sendable {
    public let source = MetadataSource.fanart
    private let apiKey: String
    private let session: URLSession

    public init(apiKey: String, session: URLSession = .shared) {
        self.apiKey = apiKey
        self.session = session
    }

    public func searchTitles(query: String, media: TMDBMedia,
                             region: String) async throws -> [TMDBTitle] {
        []
    }

    public func artwork(tmdbID: Int, media: TMDBMedia) async
        -> FanartArtwork? {
        guard media == .movie,
              !apiKey.trimmingCharacters(
                  in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        var components = URLComponents(string:
            "https://webservice.fanart.tv/v3/movies/\(tmdbID)")!
        components.queryItems = [URLQueryItem(name: "api_key",
                                              value: apiKey)]
        guard let url = components.url,
              let (data, response) = try? await session.data(
                  from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let envelope = try? JSONDecoder().decode(
                  Envelope.self, from: data) else {
            return nil
        }
        return FanartArtwork(
            logoURL: envelope.hdmovielogo?.first?.url
                .flatMap(URL.init(string:)),
            backdropURL: envelope.moviebackground?.first?.url
                .flatMap(URL.init(string:)))
    }

    private struct Image: Decodable {
        let url: String?
    }

    private struct Envelope: Decodable {
        let hdmovielogo: [Image]?
        let moviebackground: [Image]?
    }
}
