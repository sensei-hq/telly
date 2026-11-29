import Foundation
import Testing

@testable import FreeTVCore

private struct FakeProvider: MetadataProvider {
    let source: MetadataSource
    var titles: [TMDBTitle] = []
    var groups: TMDBProviderGroups?
    var error: Error?

    func searchTitles(query: String, media: TMDBMedia,
                      region: String) async throws -> [TMDBTitle] {
        if let error { throw error }
        return titles
    }

    func availability(for title: TMDBTitle,
                      region: String) async -> TMDBProviderGroups? {
        groups
    }
}

private enum FakeFailure: Error { case down }

private func title(_ name: String, year: String = "2010",
                   source: MetadataSource = .tmdb) -> TMDBTitle {
    TMDBTitle(id: name.hashValue, mediaType: .movie, name: name,
              year: year, posterPath: nil, backdropPath: nil,
              overview: "", genreIDs: [], rating: 0, source: source)
}

private func groups(_ providers: TMDBProvider...) -> TMDBProviderGroups {
    TMDBProviderGroups(free: [], ads: [], flatrate: [],
                       rent: providers, buy: providers, link: nil)
}

@Suite("Metadata router")
struct MetadataRouterTests {
    @Test("fans search out to every provider")
    func fanOut() async {
        let router = MetadataRouter(providers: [
            FakeProvider(source: .tmdb, titles: [title("Alpha")]),
            FakeProvider(source: .itunes, titles: [title("Beta")]),
        ])
        let found = await router.search(query: "a", media: .movie,
                                        region: "US")
        #expect(found.titles.map(\.name).sorted() == ["Alpha", "Beta"])
        #expect(found.errors.isEmpty)
    }

    @Test("dedupe keeps the first provider's entry")
    func dedupePrefersTMDB() async {
        let router = MetadataRouter(providers: [
            FakeProvider(source: .tmdb,
                         titles: [title("Inception", source: .tmdb)]),
            FakeProvider(source: .itunes,
                         titles: [title("inception!", source: .itunes)]),
        ])
        let found = await router.search(query: "inception", media: .movie,
                                        region: "US")
        #expect(found.titles.count == 1)
        #expect(found.titles.first?.source == .tmdb)
    }

    @Test("one provider failing does not fail search")
    func failureIsolated() async {
        let router = MetadataRouter(providers: [
            FakeProvider(source: .tmdb, titles: [title("Alpha")]),
            FakeProvider(source: .itunes, error: FakeFailure.down),
        ])
        let found = await router.search(query: "a", media: .movie,
                                        region: "US")
        #expect(found.titles.map(\.name) == ["Alpha"])
        #expect(found.errors[.itunes] != nil)
        #expect(found.errors[.tmdb] == nil)
    }

    @Test("merges iTunes prices into the Apple TV card")
    func mergesPrices() async {
        let tmdbApple = TMDBProvider(id: 2, name: "Apple TV",
                                     logoPath: "/a.jpg", priority: 7)
        let priced = TMDBProvider(id: 2, name: "Apple TV", logoPath: nil,
                                  priority: 7, source: .itunes,
                                  rentPrice: "$3.99", buyPrice: "$9.99")
        let router = MetadataRouter(providers: [
            FakeProvider(source: .tmdb, groups: groups(tmdbApple)),
            FakeProvider(source: .itunes, groups: groups(priced)),
        ])
        let merged = await router.availability(
            for: title("Inception"), region: "US")
        let apple = merged?.rent.first { $0.id == 2 }
        #expect(apple?.rentPrice == "$3.99")
        #expect(apple?.buyPrice == "$9.99")
        // TMDB's artwork survives the merge.
        #expect(apple?.logoPath == "/a.jpg")
        // One card, not two.
        #expect(merged?.rent.filter { $0.id == 2 }.count == 1)
    }

    @Test("keeps providers that only one source knows")
    func keepsDistinct() async {
        let netflix = TMDBProvider(id: 8, name: "Netflix",
                                   logoPath: "/n.jpg", priority: 0)
        let router = MetadataRouter(providers: [
            FakeProvider(
                source: .tmdb,
                groups: TMDBProviderGroups(
                    free: [], ads: [], flatrate: [netflix],
                    rent: [], buy: [], link: nil)),
            FakeProvider(source: .itunes, groups: groups()),
        ])
        let merged = await router.availability(
            for: title("Inception"), region: "US")
        #expect(merged?.flatrate.map(\.name) == ["Netflix"])
    }
}

@Suite("Multi-source models")
struct MetadataModelTests {
    @Test("poster URL honors a full-URL override")
    func posterOverride() {
        let poster = title("X", source: .itunes)
        #expect(poster.posterURL == nil)
        let overridden = TMDBTitle(
            id: 1, mediaType: .movie, name: "X", year: "2024",
            posterPath: nil, backdropPath: nil, overview: "",
            genreIDs: [], rating: 0,
            posterFullURL: "https://example.com/p.jpg")
        #expect(overridden.posterURL?.absoluteString
            == "https://example.com/p.jpg")
    }

    @Test("logo URL honors a full-URL override")
    func logoOverride() {
        let logo = TMDBProvider(id: 2, name: "Apple TV", logoPath: nil,
                                priority: 0, source: .itunes,
                                logoFullURL: "https://example.com/l.jpg")
        #expect(logo.logoURL?.absoluteString == "https://example.com/l.jpg")
    }
}
