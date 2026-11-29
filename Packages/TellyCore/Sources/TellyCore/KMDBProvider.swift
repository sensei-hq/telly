import Foundation

/// KMDB adapter (Korean Film Council open API): Korean films with
/// native titles and posters, free key. Film-only; carries no
/// watch offers.
public final class KMDBProvider: MetadataProvider, Sendable {
    public let source = MetadataSource.kmdb
    private let apiKey: String
    private let session: URLSession

    public init(apiKey: String, session: URLSession = .shared) {
        self.apiKey = apiKey
        self.session = session
    }

    public func searchTitles(query: String, media: TMDBMedia,
                             region: String) async throws -> [TMDBTitle] {
        guard media == .movie,
              !apiKey.trimmingCharacters(
                  in: .whitespacesAndNewlines).isEmpty else {
            return []
        }
        var components = URLComponents(string:
            "https://api.koreafilm.or.kr/openapi-data2/wisenut/" +
            "search_api/search_json2.jsp")!
        components.queryItems = [
            URLQueryItem(name: "collection", value: "kmdb_new2"),
            URLQueryItem(name: "ServiceKey", value: apiKey),
            URLQueryItem(name: "detail", value: "Y"),
            URLQueryItem(name: "title", value: query),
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
        return envelope.Data.flatMap(\.Result).compactMap(Self.title)
    }

    private struct Record: Decodable {
        let DOCID: String?
        let title: String?
        let prodYear: String?
        let posters: String?
        let genre: String?
    }

    private struct DataBlock: Decodable {
        let Result: [Record]
    }

    private struct Envelope: Decodable {
        let Data: [DataBlock]
    }

    private static func title(_ record: Record) -> TMDBTitle? {
        guard let name = record.title?.trimmingCharacters(
            in: .whitespacesAndNewlines), !name.isEmpty else {
            return nil
        }
        let poster = record.posters?.split(separator: "|").first
            .map(String.init)
        return TMDBTitle(
            id: Int(record.DOCID?.filter(\.isNumber) ?? "") ?? 0,
            mediaType: .movie, name: name,
            year: record.prodYear ?? "",
            posterPath: nil, backdropPath: nil, overview: "",
            genreIDs: genres(record.genre), rating: 0,
            originalLanguage: "ko", source: .kmdb,
            posterFullURL: poster)
    }

    private static func genres(_ genre: String?) -> [Int] {
        guard let genre else { return [] }
        var out: [Int] = []
        if genre.contains("애니메이션") {
            out.append(TitleFormat.animationGenre)
        }
        if genre.contains("다큐") {
            out.append(TitleFormat.documentaryGenre)
        }
        return out
    }
}
