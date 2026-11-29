import Foundation
import Testing

@testable import FreeTVCore

private let traktDeviceFixture = """
{"device_code":"dev1","user_code":"ABCD1234",
 "verification_url":"https://trakt.tv/activate",
 "expires_in":600,"interval":5}
"""

private let traktTokenFixture = """
{"access_token":"tok1","token_type":"Bearer","expires_in":7200,
 "refresh_token":"ref1","scope":"public","created_at":1}
"""

private let traktHistoryFixture = """
[{"id":7,"watched_at":"2026-01-01T00:00:00.000Z","action":"watch",
  "type":"movie",
  "movie":{"title":"Inception","year":2010,
   "ids":{"trakt":1,"slug":"inception-2010",
           "imdb":"tt1375666","tmdb":27205}}}]
"""

private let traktRatingsFixture = """
[{"rated_at":"2026-01-02T00:00:00.000Z","rating":9,"type":"movie",
  "movie":{"title":"Inception","year":2010,
   "ids":{"trakt":1,"imdb":"tt1375666","tmdb":27205}}}]
"""

private let traktSearchFixture = """
[{"type":"movie","score":100,
  "movie":{"title":"Inception","year":2010,
   "ids":{"trakt":1,"imdb":"tt1375666","tmdb":27205}}}]
"""

@Suite("Trakt client", .serialized)
struct TraktTests {
    private func client() -> TraktClient {
        TraktClient(clientID: "cid", clientSecret: "sec",
                    session: mockSession())
    }

    /// POST bodies arrive as data or a stream depending on the loader.
    private func bodyString(_ request: URLRequest?) -> String {
        if let data = request?.httpBody {
            return String(decoding: data, as: UTF8.self)
        }
        guard let stream = request?.httpBodyStream else { return "" }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: 4096)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return String(decoding: data, as: UTF8.self)
    }

    @Test("device flow starts with a user code")
    func deviceCode() async throws {
        MockURLProtocol.route("oauth/device/code",
                              body: traktDeviceFixture)
        let code = try await client().deviceCode()
        #expect(code.userCode == "ABCD1234")
        #expect(code.verificationURL.contains("trakt.tv/activate"))
        #expect(code.pollInterval == 5)
        #expect(code.expiresIn == 600)
        let seen = MockURLProtocol.requests(
            matching: "oauth/device/code").last
        #expect(seen?.url?.host == "auth.trakt.tv")
    }

    @Test("PKCE apps omit the secret from auth calls")
    func noSecretOmitted() async throws {
        MockURLProtocol.route("oauth/device/code",
                              body: traktDeviceFixture)
        let pkce = TraktClient(clientID: "cid", clientSecret: nil,
                               session: mockSession())
        _ = try await pkce.deviceCode()
        MockURLProtocol.route("oauth/device/token", status: 400,
                              body: "{}")
        _ = try await pkce.pollDeviceToken(deviceCode: "devPKCE")
        let mine = MockURLProtocol.requests(
            matching: "oauth/device/token").map(bodyString)
            .filter { $0.contains("devPKCE") }
        #expect(!mine.isEmpty)
        #expect(!mine.joined().contains("client_secret"))
    }

    @Test("sign-out revokes the token")
    func revoke() async throws {
        MockURLProtocol.route("oauth/revoke", body: "{}")
        try await client().revoke(token: "tok1")
        let seen = MockURLProtocol.requests(
            matching: "oauth/revoke").last
        #expect(seen?.url?.host == "auth.trakt.tv")
        #expect(bodyString(seen).contains("tok1"))
    }

    @Test("token poll returns nil while pending")
    func pollPending() async throws {
        MockURLProtocol.route("oauth/device/token", status: 400,
                              body: "{}")
        #expect(try await client().pollDeviceToken(
            deviceCode: "dev1") == nil)
    }

    @Test("token poll throws when the code expires")
    func pollExpired() async {
        // Last matching route wins, so this 410 governs this test.
        MockURLProtocol.route("oauth/device/token", status: 410,
                              body: "{}")
        await #expect(throws: TraktError.self) {
            _ = try await self.client().pollDeviceToken(
                deviceCode: "dev1")
        }
    }

    @Test("token poll returns tokens when approved")
    func pollApproved() async throws {
        MockURLProtocol.route("oauth/device/token",
                              body: traktTokenFixture)
        let tokens = try await client().pollDeviceToken(
            deviceCode: "dev1")
        #expect(tokens?.accessToken == "tok1")
        #expect(tokens?.refreshToken == "ref1")
    }

    @Test("refresh trades a refresh token")
    func refresh() async throws {
        MockURLProtocol.route("oauth/token", body: traktTokenFixture)
        let tokens = try await client().refreshTokens(
            refreshToken: "ref0")
        #expect(tokens.accessToken == "tok1")
    }

    @Test("fetches watched movies with TMDB ids")
    func history() async throws {
        MockURLProtocol.route("sync/history/movies",
                              body: traktHistoryFixture)
        let entries = try await client().history(
            media: .movie, token: "tok1")
        #expect(entries.count == 1)
        #expect(entries[0].title == "Inception")
        #expect(entries[0].tmdbID == 27205)
        #expect(entries[0].watchedAt != nil)
        let seen = MockURLProtocol.requests(
            matching: "sync/history/movies").last
        #expect(seen?.value(forHTTPHeaderField: "Authorization")
            == "Bearer tok1")
    }

    @Test("adds TMDB ids to history")
    func addHistory() async throws {
        MockURLProtocol.route("sync/history",
                              body: "{\"added\":{\"movies\":1}}")
        let added = try await client().addHistory(
            tmdbIDs: [27205], media: .movie, token: "tok1")
        #expect(added == 1)
        let body = bodyString(MockURLProtocol.requests(
            matching: "sync/history").last)
        #expect(body.contains("27205"))
    }

    @Test("fetches ratings")
    func ratings() async throws {
        MockURLProtocol.route("sync/ratings/movies",
                              body: traktRatingsFixture)
        let entries = try await client().ratings(
            media: .movie, token: "tok1")
        #expect(entries.count == 1)
        #expect(entries[0].rating == 9)
        #expect(entries[0].tmdbID == 27205)
    }

    @Test("scrobbles movie progress")
    func scrobble() async throws {
        MockURLProtocol.route("scrobble/start", body: "{}")
        try await client().scrobbleMovie(
            tmdbID: 27205, progress: 42, phase: .start,
            token: "tok1")
        let body = bodyString(MockURLProtocol.requests(
            matching: "scrobble/start").last)
        #expect(body.contains("27205"))
        #expect(body.contains("42"))
    }

    @Test("search bridges titles to TMDB ids")
    func searchBridge() async throws {
        MockURLProtocol.route("search/movie,show",
                              body: traktSearchFixture)
        let hits = try await client().resolve(
            query: "inception", token: "tok1")
        #expect(hits.count == 1)
        #expect(hits[0].tmdbID == 27205)
        #expect(hits[0].imdbID == "tt1375666")
    }
}
