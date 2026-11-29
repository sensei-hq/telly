import Foundation
import Testing

@testable import FreeTVCore

private let tvmazeFixture = """
[{"score":0.9,"show":{
  "id":44933,"name":"Severance","premiered":"2022-02-18",
  "image":{"medium":"https://example.com/m.jpg",
           "original":"https://example.com/o.jpg"},
  "summary":"<p>A thriller.</p>","genres":["Drama"],
  "language":"English","rating":{"average":8.5},
  "officialSite":"https://example.com/s"}}]
"""

private let tvmazeAnimeFixture = """
[{"score":0.9,"show":{
  "id":1,"name":"Frieren","premiered":"2023-09-29",
  "image":null,"summary":null,"genres":["Anime"],
  "language":"Japanese","rating":{"average":null},
  "officialSite":null}}]
"""

@Suite("TVMaze adapter", .serialized)
struct TVMazeTests {
    @Test("searches shows with artwork and clean summary")
    func searchShows() async throws {
        MockURLProtocol.route("api.tvmaze.com/search/shows",
                              body: tvmazeFixture)
        let titles = try await TVMazeProvider(session: mockSession())
            .searchTitles(query: "severance", media: .show,
                          region: "US")
        #expect(titles.count == 1)
        #expect(titles[0].name == "Severance")
        #expect(titles[0].year == "2022")
        #expect(titles[0].source == .tvmaze)
        #expect(titles[0].overview == "A thriller.")
        #expect(titles[0].posterURL?.absoluteString
            == "https://example.com/m.jpg")
        #expect(titles[0].rating == 8.5)
    }

    @Test("tags anime for the format chips")
    func animeFormat() async throws {
        MockURLProtocol.route("api.tvmaze.com/search/shows",
                              body: tvmazeAnimeFixture)
        let titles = try await TVMazeProvider(session: mockSession())
            .searchTitles(query: "frieren", media: .show,
                          region: "US")
        #expect(titles[0].originalLanguage == "ja")
        #expect(titles[0].genreIDs.contains(
            TitleFormat.animationGenre))
        #expect(TitleFormat.of(titles[0]) == .anime)
    }

    @Test("skips movies: TVMaze is shows-only")
    func moviesEmpty() async throws {
        let titles = try await TVMazeProvider(session: mockSession())
            .searchTitles(query: "inception", media: .movie,
                          region: "US")
        #expect(titles.isEmpty)
    }
}
