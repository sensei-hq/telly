import XCTest
@testable import FreeTVCore

final class TitleFormatTests: XCTestCase {
    private func title(genres: [Int], language: String = "en") -> TMDBTitle {
        TMDBTitle(id: 1, mediaType: .movie, name: "T", year: "2024",
                  posterPath: nil, backdropPath: nil, overview: "",
                  genreIDs: genres, rating: 0, originalLanguage: language)
    }

    func testDocumentaryWinsOverAnimation() {
        XCTAssertEqual(TitleFormat.of(title(genres: [16, 99])), .documentary)
    }

    func testJapaneseAnimationIsAnime() {
        XCTAssertEqual(TitleFormat.of(title(genres: [16], language: "ja")),
                       .anime)
    }

    func testOtherAnimationIsCGI() {
        XCTAssertEqual(TitleFormat.of(title(genres: [16, 35])), .cgi)
    }

    func testEverythingElseIsLiveAction() {
        XCTAssertEqual(TitleFormat.of(title(genres: [28])), .liveAction)
        XCTAssertTrue(TitleFormat.all.matches(title(genres: [28])))
        XCTAssertFalse(TitleFormat.anime.matches(title(genres: [28])))
    }
}
