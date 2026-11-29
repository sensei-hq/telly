import Foundation
import Testing

@testable import FreeTVCore

private let kmdbFixture = """
{"Data":[{"TotalCount":"1","Result":[
  {"DOCID":"M000123","title":"\\uAE30\\uC0DD\\uCDA9",
   "titleEng":"Parasite","prodYear":"2019",
   "posters":"https://example.com/p1.jpg|https://example.com/p2.jpg",
   "genre":"\\uB4DC\\uB77C\\uB9C8"}]}]}
"""

@Suite("KMDB adapter", .serialized)
struct KMDBTests {
    private func provider() -> KMDBProvider {
        KMDBProvider(apiKey: "k", session: mockSession())
    }

    @Test("searches Korean films with native titles")
    func searchMovies() async throws {
        MockURLProtocol.route("api.koreafilm.or.kr", body: kmdbFixture)
        let titles = try await provider().searchTitles(
            query: "기생충", media: .movie, region: "US")
        #expect(titles.count == 1)
        #expect(titles[0].name == "기생충")
        #expect(titles[0].year == "2019")
        #expect(titles[0].source == .kmdb)
        #expect(titles[0].originalLanguage == "ko")
        #expect(titles[0].posterURL?.absoluteString
            == "https://example.com/p1.jpg")
        let seen = MockURLProtocol.requests(
            matching: "api.koreafilm.or.kr").last
        #expect(seen?.url?.absoluteString.contains(
            "collection=kmdb_new2") == true)
    }

    @Test("tags animation and documentary for format chips")
    func formatGenres() async throws {
        let fixture = """
        {"Data":[{"TotalCount":"2","Result":[
          {"DOCID":"M1","title":"A","titleEng":"","prodYear":"2020",
           "posters":"","genre":"\\uC560\\uB2C8\\uBA54\\uC774\\uC158"},
          {"DOCID":"M2","title":"B","titleEng":"","prodYear":"2020",
           "posters":"","genre":"\\uB2E4\\uD050\\uBA58\\uD130\\uB9AC"}]}]}
        """
        MockURLProtocol.route("api.koreafilm.or.kr", body: fixture)
        let titles = try await provider().searchTitles(
            query: "x", media: .movie, region: "US")
        #expect(titles.count == 2)
        #expect(titles[0].genreIDs.contains(
            TitleFormat.animationGenre))
        #expect(titles[1].genreIDs.contains(
            TitleFormat.documentaryGenre))
    }

    @Test("skips shows: KMDB is film-only")
    func showsEmpty() async throws {
        let titles = try await provider().searchTitles(
            query: "x", media: .show, region: "US")
        #expect(titles.isEmpty)
    }

    @Test("empty key disables the adapter without network")
    func emptyKeyDisabled() async throws {
        let keyless = KMDBProvider(apiKey: "",
                                   session: mockSession())
        #expect(try await keyless.searchTitles(
            query: "x", media: .movie, region: "US").isEmpty)
    }
}
