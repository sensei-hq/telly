import Foundation
import Testing

@testable import FreeTVCore

private let omdbFixture = """
{"Search":[
  {"Title":"Inception","Year":"2010","imdbID":"tt1375666",
   "Type":"movie","Poster":"https://example.com/i.jpg"},
  {"Title":"Obscure Thing","Year":"1999","imdbID":"tt0000001",
   "Type":"movie","Poster":"N/A"}],
 "totalResults":"2","Response":"True"}
"""

@Suite("OMDb adapter", .serialized)
struct OMDbTests {
    private func provider() -> OMDbProvider {
        OMDbProvider(apiKey: "k", session: mockSession())
    }

    @Test("searches titles with IMDb ids and posters")
    func search() async throws {
        MockURLProtocol.route("omdbapi.com", body: omdbFixture)
        let titles = try await provider().searchTitles(
            query: "inception", media: .movie, region: "US")
        #expect(titles.count == 2)
        #expect(titles[0].name == "Inception")
        #expect(titles[0].imdbID == "tt1375666")
        #expect(titles[0].source == .omdb)
        #expect(titles[0].posterURL?.absoluteString
            == "https://example.com/i.jpg")
        #expect(titles[1].posterURL == nil)
        let seen = MockURLProtocol.requests(
            matching: "omdbapi.com").last
        #expect(seen?.url?.absoluteString.contains("type=movie")
            == true)
    }

    @Test("maps series to shows and trims year ranges")
    func series() async throws {
        MockURLProtocol.route(
            "omdbapi.com",
            body: """
            {"Search":[{"Title":"Severance","Year":"2022–",
             "imdbID":"tt11280740","Type":"series","Poster":"N/A"}],
             "Response":"True"}
            """)
        let titles = try await provider().searchTitles(
            query: "severance", media: .show, region: "US")
        #expect(titles.count == 1)
        #expect(titles[0].mediaType == .show)
        #expect(titles[0].year == "2022")
    }

    @Test("empty results return no titles")
    func noResults() async throws {
        MockURLProtocol.route(
            "omdbapi.com",
            body: "{\"Response\":\"False\",\"Error\":\"Movie not found!\"}")
        #expect(try await provider().searchTitles(
            query: "zzzz", media: .movie, region: "US").isEmpty)
    }

    @Test("bad keys surface instead of empty results")
    func invalidKey() async {
        MockURLProtocol.route(
            "omdbapi.com",
            body: "{\"Response\":\"False\",\"Error\":\"Invalid API key!\"}")
        await #expect(throws: MetadataError.self) {
            _ = try await self.provider().searchTitles(
                query: "x", media: .movie, region: "US")
        }
    }

    @Test("empty key disables the adapter without network")
    func emptyKeyDisabled() async throws {
        let keyless = OMDbProvider(apiKey: " ",
                                   session: mockSession())
        #expect(try await keyless.searchTitles(
            query: "x", media: .movie, region: "US").isEmpty)
    }
}
