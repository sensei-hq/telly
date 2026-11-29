import Testing

@testable import FreeTVCore

private func entry(id: Int?, rating: Int? = nil) -> TraktEntry {
    TraktEntry(title: "T", year: nil, tmdbID: id, imdbID: nil,
               watchedAt: nil, rating: rating)
}

@Suite("Trakt library")
struct TraktLibraryTests {
    @Test("collects watched TMDB ids")
    func watched() {
        let library = TraktLibrary(
            history: [entry(id: 1), entry(id: 2)],
            ratings: [])
        #expect(library.isWatched(id: 1))
        #expect(library.isWatched(id: 2))
        #expect(!library.isWatched(id: 3))
    }

    @Test("maps ratings by TMDB id")
    func ratings() {
        let library = TraktLibrary(
            history: [],
            ratings: [entry(id: 1, rating: 9)])
        #expect(library.rating(id: 1) == 9)
        #expect(library.rating(id: 2) == nil)
    }

    @Test("skips entries without TMDB ids")
    func skipsIDLess() {
        let library = TraktLibrary(
            history: [entry(id: nil)],
            ratings: [entry(id: nil, rating: 8)])
        #expect(!library.isWatched(id: 0))
        #expect(library.ratings.isEmpty)
    }
}
