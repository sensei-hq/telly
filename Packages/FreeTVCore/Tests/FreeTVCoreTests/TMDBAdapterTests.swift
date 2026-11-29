import Foundation
import Testing

@testable import FreeTVCore

@Suite("TMDB adapter", .serialized)
struct TMDBAdapterTests {
    private func adapter() -> TMDBAdapter {
        TMDBAdapter(client: TMDBClient(apiKey: "k",
                                      session: mockSession()))
    }

    @Test("search filters to the requested media")
    func searchFilters() async throws {
        MockURLProtocol.route("search/multi", body: tmdbSearchFixture)
        let movies = try await adapter().searchTitles(
            query: "incept", media: .movie, region: "US")
        #expect(movies.map(\.name) == ["Inception"])
        #expect(movies.first?.source == .tmdb)
    }

    @Test("availability uses the TMDB id directly")
    func directID() async {
        MockURLProtocol.route("movie/27205/watch/providers",
                              body: tmdbProvidersFixture)
        let title = TMDBTitle(
            id: 27205, mediaType: .movie, name: "Inception",
            year: "2010", posterPath: nil, backdropPath: nil,
            overview: "", genreIDs: [], rating: 0)
        let groups = await adapter().availability(for: title,
                                                  region: "US")
        #expect(groups?.free.map(\.name) == ["Tubi"])
    }

    @Test("fills missing posters from TMDB name matches")
    func fillsPosters() async {
        MockURLProtocol.route("search/multi", body: tmdbSearchFixture)
        let bare = TMDBTitle(
            id: 999, mediaType: .movie, name: "Inception",
            year: "2010", posterPath: nil, backdropPath: nil,
            overview: "", genreIDs: [], rating: 0,
            source: .watchmode)
        let filled = await adapter().fillMissingPosters([bare], region: "US")
        #expect(filled.first?.posterURL?.absoluteString.contains(
            "/p.jpg") == true)
        #expect(filled.first?.source == .watchmode)
    }

    @Test("skips poster fill without a name match")
    func skipsMismatchedFill() async {
        MockURLProtocol.route("search/multi", body: tmdbSearchFixture)
        let bare = TMDBTitle(
            id: 999, mediaType: .movie, name: "No Such Film",
            year: "2010", posterPath: nil, backdropPath: nil,
            overview: "", genreIDs: [], rating: 0,
            source: .watchmode)
        let filled = await adapter().fillMissingPosters([bare], region: "US")
        #expect(filled.first?.posterURL == nil)
    }

    @Test("availability resolves foreign titles by name")
    func foreignFallback() async {
        MockURLProtocol.route("search/multi", body: tmdbSearchFixture)
        MockURLProtocol.route("movie/27205/watch/providers",
                              body: tmdbProvidersFixture)
        let title = TMDBTitle(
            id: 1, mediaType: .movie, name: "Inception",
            year: "2010", posterPath: nil, backdropPath: nil,
            overview: "", genreIDs: [], rating: 0, source: .itunes)
        let groups = await adapter().availability(for: title,
                                                  region: "US")
        #expect(groups?.free.map(\.name) == ["Tubi"])
        #expect(MockURLProtocol.requests(
            matching: "search/multi").isEmpty == false)
    }
}
