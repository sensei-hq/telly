import Foundation

/// AniList adapter (GraphQL): anime series and films with
/// multilingual titles, no key. Carries no watch offers.
public final class AniListProvider: MetadataProvider, Sendable {
    public let source = MetadataSource.anilist
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func searchTitles(query: String, media: TMDBMedia,
                             region: String) async throws -> [TMDBTitle] {
        var request = URLRequest(
            url: URL(string: "https://graphql.anilist.co")!)
        request.httpMethod = "POST"
        request.setValue("application/json",
                         forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "query": """
                query ($q: String) {
                  Page(perPage: 20) {
                    media(search: $q, type: ANIME) {
                      id title { english romaji }
                      startDate { year }
                      coverImage { large }
                      description genres averageScore
                      format countryOfOrigin
                    }
                  }
                }
                """,
            "variables": ["q": query],
        ]
        request.httpBody = try? JSONSerialization.data(
            withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let envelope = try? JSONDecoder().decode(
                  Envelope.self, from: data) else {
            throw MetadataError.badResponse
        }
        return envelope.data.page.media.compactMap {
            Self.title($0, media: media)
        }
    }

    private struct Envelope: Decodable {
        struct Data: Decodable {
            struct Page: Decodable {
                struct Title: Decodable {
                    let english: String?
                    let romaji: String?
                }
                struct StartDate: Decodable {
                    let year: Int?
                }
                struct Cover: Decodable {
                    let large: String?
                }
                struct Medium: Decodable {
                    let id: Int
                    let title: Title
                    let startDate: StartDate?
                    let coverImage: Cover?
                    let description: String?
                    let averageScore: Int?
                    let format: String?
                    let countryOfOrigin: String?
                }
                let media: [Medium]
            }
            let page: Page
            private enum CodingKeys: String, CodingKey {
                case page = "Page"
            }
        }
        let data: Data
    }

    private static func title(_ medium: Envelope.Data.Page.Medium,
                              media: TMDBMedia) -> TMDBTitle? {
        let isFilm = medium.format == "MOVIE"
            || medium.format == "MUSIC"
        guard isFilm == (media == .movie) else { return nil }
        let name = medium.title.english ?? medium.title.romaji
        guard let name, !name.isEmpty else { return nil }
        return TMDBTitle(
            id: medium.id, mediaType: media, name: name,
            year: medium.startDate?.year.map(String.init) ?? "",
            posterPath: nil, backdropPath: nil,
            overview: medium.description.map(stripHTML) ?? "",
            genreIDs: [TitleFormat.animationGenre],
            rating: Double(medium.averageScore ?? 0) / 10,
            originalLanguage: languageCode(medium.countryOfOrigin),
            source: .anilist,
            posterFullURL: medium.coverImage?.large)
    }

    private static func languageCode(_ country: String?) -> String {
        ["JP": "ja", "KR": "ko", "CN": "zh", "TW": "zh",
         "US": "en", "GB": "en"][country ?? ""] ?? ""
    }
}
