import Foundation
import Testing

@testable import FreeTVCore

private let watchmodeSearchFixture = """
{"title_results":[
  {"id":12345,"name":"Inception","year":2010,"type":"movie",
   "tmdb_id":27205,"tmdb_type":"movie",
   "image_url":"https://example.com/w.jpg"},
  {"id":999,"name":"Obscure Indie","year":2021,"type":"movie",
   "tmdb_id":null,"tmdb_type":"","image_url":null}],
 "total_results":2}
"""

private let watchmodeSourcesFixture = """
[{"source_id":349,"name":"iTunes","type":"rent","region":"US",
  "price":3.99,"format":"HD","web_url":"https://example.com/r"},
 {"source_id":349,"name":"iTunes","type":"buy","region":"US",
  "price":9.99,"format":"HD","web_url":"https://example.com/b"},
 {"source_id":203,"name":"Netflix","type":"sub","region":"US",
  "price":null,"format":"4K","web_url":"https://example.com/n"},
 {"source_id":9999,"name":"Obscure TV","type":"free","region":"US",
  "price":null,"format":"SD","web_url":"https://example.com/f"}]
"""

@Suite("Watchmode adapter", .serialized)
struct WatchmodeTests {
    private func provider() -> WatchmodeProvider {
        WatchmodeProvider(apiKey: "k", session: mockSession())
    }

    @Test("search keeps Watchmode ids (their TMDB ids err)")
    func searchKeepsWatchmodeIDs() async throws {
        MockURLProtocol.route("api.watchmode.com/v1/search",
                              body: watchmodeSearchFixture)
        let titles = try await provider().searchTitles(
            query: "inception", media: .movie, region: "US")
        #expect(titles.count == 2)
        #expect(titles[0].id == 12345)
        #expect(titles[0].source == .watchmode)
        #expect(titles[1].id == 999)
        #expect(titles[1].source == .watchmode)
        let seen = MockURLProtocol.requests(
            matching: "api.watchmode.com/v1/search").last
        #expect(seen?.url?.absoluteString.contains("search_value=inception")
            == true)
    }

    @Test("maps offers to TMDB providers with US prices")
    func offersMapped() async {
        MockURLProtocol.route("api.watchmode.com/v1/search",
                              body: watchmodeSearchFixture)
        MockURLProtocol.route("/sources/", body: watchmodeSourcesFixture)
        let title = TMDBTitle(
            id: 27205, mediaType: .movie, name: "Inception",
            year: "2010", posterPath: nil, backdropPath: nil,
            overview: "", genreIDs: [], rating: 0)
        let groups = await provider().availability(for: title,
                                                   region: "US")
        let apple = groups?.rent.first { $0.id == 2 }
        #expect(apple?.rentPrice == "$3.99")
        #expect(apple?.buyPrice == "$9.99")
        #expect(groups?.flatrate.map(\.id) == [8])
        // Unknown sources keep their own card, namespaced aside.
        let obscure = groups?.free.first
        #expect(obscure?.id == -9999)
        #expect(obscure?.name == "Obscure TV")
    }

    @Test("prices stay off outside the US")
    func pricesUSOnly() async {
        MockURLProtocol.route("api.watchmode.com/v1/search",
                              body: watchmodeSearchFixture)
        MockURLProtocol.route("/sources/", body: watchmodeSourcesFixture)
        let title = TMDBTitle(
            id: 27205, mediaType: .movie, name: "Inception",
            year: "2010", posterPath: nil, backdropPath: nil,
            overview: "", genreIDs: [], rating: 0)
        let groups = await provider().availability(for: title,
                                                   region: "IN")
        #expect(groups?.rent.first?.rentPrice == nil)
        #expect(groups?.rent.isEmpty == false)
    }

    @Test("empty key disables the adapter without network")
    func emptyKeyDisabled() async throws {
        let keyless = WatchmodeProvider(apiKey: "  ",
                                        session: mockSession())
        #expect(try await keyless.searchTitles(
            query: "x", media: .movie, region: "US").isEmpty)
        #expect(await keyless.availability(
            for: title("x"), region: "US") == nil)
    }

    private func title(_ name: String) -> TMDBTitle {
        TMDBTitle(id: 1, mediaType: .movie, name: name, year: "",
                  posterPath: nil, backdropPath: nil, overview: "",
                  genreIDs: [], rating: 0)
    }
}
