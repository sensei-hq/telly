import Foundation
import Testing

@testable import FreeTVCore

private let anilistFixture = """
{"data":{"Page":{"media":[
  {"id":154587,
   "title":{"english":"Frieren: Beyond Journey's End",
            "romaji":"Sousou no Frieren"},
   "startDate":{"year":2023},
   "coverImage":{"large":"https://example.com/f.jpg"},
   "description":"An elf.<br>Magic.",
   "genres":["Adventure"],"averageScore":90,
   "format":"TV","countryOfOrigin":"JP"},
  {"id":999,"title":{"english":null,"romaji":"Kimi no Na wa"},
   "startDate":{"year":2016},
   "coverImage":{"large":"https://example.com/k.jpg"},
   "description":null,"genres":[],
   "averageScore":null,"format":"MOVIE","countryOfOrigin":"JP"}
]}}}
"""

@Suite("AniList adapter", .serialized)
struct AniListTests {
    @Test("searches anime with scaled rating and clean text")
    func searchAnime() async throws {
        MockURLProtocol.route("graphql.anilist.co",
                              body: anilistFixture)
        let titles = try await AniListProvider(session: mockSession())
            .searchTitles(query: "frieren", media: .show,
                          region: "US")
        #expect(titles.count == 1)
        #expect(titles[0].name == "Frieren: Beyond Journey's End")
        #expect(titles[0].year == "2023")
        #expect(titles[0].source == .anilist)
        #expect(titles[0].rating == 9.0)
        #expect(titles[0].originalLanguage == "ja")
        #expect(titles[0].overview == "An elf. Magic.")
        #expect(titles[0].posterURL?.absoluteString
            == "https://example.com/f.jpg")
        #expect(TitleFormat.of(titles[0]) == .anime)
    }

    @Test("movies get films, shows exclude them")
    func formatSplit() async throws {
        MockURLProtocol.route("graphql.anilist.co",
                              body: anilistFixture)
        let provider = AniListProvider(session: mockSession())
        let movies = try await provider.searchTitles(
            query: "kimi", media: .movie, region: "US")
        #expect(movies.map(\.name) == ["Kimi no Na wa"])
        #expect(movies[0].rating == 0)
        let shows = try await provider.searchTitles(
            query: "kimi", media: .show, region: "US")
        #expect(shows.allSatisfy { $0.name != "Kimi no Na wa" })
    }
}
