import Foundation
import Testing

@testable import FreeTVCore

private let fanartFixture = """
{"name":"Inception","tmdb_id":"27205",
 "hdmovielogo":[{"id":"1","url":"https://example.com/logo.png",
   "lang":"en","likes":"5"}],
 "moviebackground":[{"id":"2","url":"https://example.com/bg.jpg",
   "lang":"","likes":"3"}]}
"""

private struct ArtworkFake: MetadataProvider {
    let source = MetadataSource.fanart
    let art: FanartArtwork?
    func searchTitles(query: String, media: TMDBMedia,
                      region: String) async throws -> [TMDBTitle] {
        []
    }
    func artwork(tmdbID: Int, media: TMDBMedia) async
        -> FanartArtwork? {
        art
    }
}

@Suite("Fanart artwork", .serialized)
struct FanartTests {
    private func provider() -> FanartProvider {
        FanartProvider(apiKey: "k", session: mockSession())
    }

    private func title() -> TMDBTitle {
        TMDBTitle(id: 27205, mediaType: .movie, name: "Inception",
                  year: "2010", posterPath: nil, backdropPath: nil,
                  overview: "", genreIDs: [], rating: 0)
    }

    @Test("fetches logo and backdrop for movies")
    func movies() async {
        MockURLProtocol.route("webservice.fanart.tv/v3/movies",
                              body: fanartFixture)
        let art = await provider().artwork(tmdbID: 27205,
                                           media: .movie)
        #expect(art?.logoURL?.absoluteString
            == "https://example.com/logo.png")
        #expect(art?.backdropURL?.absoluteString
            == "https://example.com/bg.jpg")
    }

    @Test("skips shows: the TV endpoint needs TVDB ids")
    func showsNil() async {
        let art = await provider().artwork(tmdbID: 1396,
                                           media: .show)
        #expect(art == nil)
    }

    @Test("empty key disables the adapter without network")
    func emptyKeyDisabled() async {
        let keyless = FanartProvider(apiKey: "",
                                     session: mockSession())
        #expect(await keyless.artwork(tmdbID: 1, media: .movie)
            == nil)
    }

    @Test("router returns the first artwork found")
    func routerPassthrough() async {
        let art = FanartArtwork(
            logoURL: URL(string: "https://example.com/l.png"),
            backdropURL: nil)
        let router = MetadataRouter(providers: [
            ArtworkFake(art: nil), ArtworkFake(art: art),
        ])
        #expect(await router.artwork(for: title()) == art)
    }

    @Test("router skips artwork for foreign ids")
    func routerForeignSkips() async {
        let art = FanartArtwork(logoURL: nil, backdropURL: nil)
        let router = MetadataRouter(providers: [
            ArtworkFake(art: art),
        ])
        var foreign = title()
        foreign.source = .tvmaze
        #expect(await router.artwork(for: foreign) == nil)
    }
}
