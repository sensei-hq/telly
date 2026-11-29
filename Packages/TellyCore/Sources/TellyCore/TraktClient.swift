import Foundation

/// Trakt v2: user watch history, ratings, and scrobbling behind
/// OAuth device flow (no browser on tvOS: the user approves at
/// trakt.tv/activate). Search doubles as a TMDB↔IMDb id bridge.
public struct TraktIDs: Decodable, Sendable, Equatable {
    public let trakt: Int?
    public let imdb: String?
    public let tmdb: Int?
}

public struct TraktTokens: Decodable, Sendable {
    public let accessToken: String
    public let refreshToken: String
    public let expiresIn: Int?
}

public struct TraktDeviceCode: Decodable, Sendable {
    public let deviceCode: String
    public let userCode: String
    public let verificationURL: String
    public let pollInterval: Int
    public let expiresIn: Int

    // Keys are post-snake-conversion names (see send's decoder).
    private enum CodingKeys: String, CodingKey {
        case deviceCode
        case userCode
        case verificationURL = "verificationUrl"
        case pollInterval = "interval"
        case expiresIn
    }
}

/// One history, rating, or search hit.
public struct TraktEntry: Sendable {
    public let title: String
    public let year: Int?
    public let tmdbID: Int?
    public let imdbID: String?
    public let watchedAt: String?
    public let rating: Int?
}

public enum TraktScrobblePhase: String, Sendable {
    case start
    case pause
    case stop
}

/// The signed-in user's library: watched ids plus their ratings,
/// keyed by TMDB id so browse and detail views can badge titles.
public struct TraktLibrary: Sendable {
    public let watchedIDs: Set<Int>
    public let ratings: [Int: Int]

    public init(history: [TraktEntry] = [],
                ratings: [TraktEntry] = []) {
        watchedIDs = Set(history.compactMap(\.tmdbID))
        var map: [Int: Int] = [:]
        for entry in ratings {
            if let id = entry.tmdbID, let rating = entry.rating {
                map[id] = rating
            }
        }
        self.ratings = map
    }

    public func isWatched(id: Int) -> Bool {
        watchedIDs.contains(id)
    }

    public func rating(id: Int) -> Int? {
        ratings[id]
    }
}

public enum TraktError: Error {
    case badResponse
    case denied
}

public final class TraktClient: Sendable {
    private let clientID: String
    private let clientSecret: String?
    private let session: URLSession

    /// PKCE apps pass no secret; confidential apps pass theirs.
    public init(clientID: String, clientSecret: String? = nil,
                session: URLSession = .shared) {
        self.clientID = clientID
        self.clientSecret = clientSecret
        self.session = session
    }

    // MARK: - Device auth

    public func deviceCode() async throws -> TraktDeviceCode {
        let body = try JSONSerialization.data(
            withJSONObject: ["client_id": clientID])
        return try await authPost("/oauth/device/code", body: body,
                                  as: TraktDeviceCode.self)
    }

    /// Tokens when the user approved, nil while still pending.
    /// Throws `.denied` when the code expired or was rejected.
    public func pollDeviceToken(deviceCode: String) async throws
        -> TraktTokens? {
        var payload = ["code": deviceCode, "client_id": clientID]
        if let clientSecret { payload["client_secret"] = clientSecret }
        guard var request = request(host: "https://auth.trakt.tv",
                                     path: "/oauth/device/token",
                                     token: nil) else {
            throw TraktError.badResponse
        }
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(
            withJSONObject: payload)
        let (data, response) = try await session.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200:
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            guard let tokens = try? decoder.decode(
                TraktTokens.self, from: data) else {
                throw TraktError.badResponse
            }
            return tokens
        case 400, 429:
            return nil
        default:
            throw TraktError.denied
        }
    }

    public func refreshTokens(refreshToken: String) async throws
        -> TraktTokens {
        var payload = ["refresh_token": refreshToken,
                       "client_id": clientID,
                       "redirect_uri": "urn:ietf:wg:oauth:2.0:oob",
                       "grant_type": "refresh_token"]
        if let clientSecret { payload["client_secret"] = clientSecret }
        let body = try JSONSerialization.data(
            withJSONObject: payload)
        return try await authPost("/oauth/token", body: body,
                                  as: TraktTokens.self)
    }

    public func revoke(token: String) async throws {
        var payload = ["token": token, "client_id": clientID]
        if let clientSecret { payload["client_secret"] = clientSecret }
        let body = try JSONSerialization.data(
            withJSONObject: payload)
        let _: EmptyResponse = try await authPost(
            "/oauth/revoke", body: body)
    }

    // MARK: - History and ratings

    public func history(media: TMDBMedia, token: String) async throws
        -> [TraktEntry] {
        let items: [HistoryItem] = try await get(
            "/sync/history/\(syncKind(media))", token: token)
        return items.map {
            TraktEntry(title: $0.title, year: $0.year,
                       tmdbID: $0.ids.tmdb, imdbID: $0.ids.imdb,
                       watchedAt: $0.watchedAt, rating: nil)
        }
    }

    /// Returns how many titles Trakt accepted.
    public func addHistory(tmdbIDs: [Int], media: TMDBMedia,
                           token: String) async throws -> Int {
        let items = tmdbIDs.map { ["ids": ["tmdb": $0]] }
        let body = try JSONSerialization.data(
            withJSONObject: [syncKind(media): items])
        let response: SyncResponse = try await post(
            "/sync/history", body: body, token: token)
        return response.addedCounts[syncKind(media)] ?? 0
    }

    public func ratings(media: TMDBMedia, token: String) async throws
        -> [TraktEntry] {
        let items: [RatingItem] = try await get(
            "/sync/ratings/\(syncKind(media))", token: token)
        return items.map {
            TraktEntry(title: $0.title, year: $0.year,
                       tmdbID: $0.ids.tmdb, imdbID: $0.ids.imdb,
                       watchedAt: nil, rating: $0.rating)
        }
    }

    // MARK: - Scrobble and search

    public func scrobbleMovie(tmdbID: Int, progress: Int,
                              phase: TraktScrobblePhase,
                              token: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: [
            "movie": ["ids": ["tmdb": tmdbID]],
            "progress": progress,
        ])
        let _: EmptyResponse = try await post(
            "/scrobble/\(phase.rawValue)", body: body, token: token)
    }

    /// Title search returning cross-provider ids for bridging.
    public func resolve(query: String, token: String) async throws
        -> [TraktEntry] {
        var components = URLComponents(
            string: "https://api.trakt.tv/search/movie,show")!
        components.queryItems = [URLQueryItem(name: "query",
                                              value: query)]
        guard let url = components.url else {
            throw TraktError.badResponse
        }
        let items: [SearchItem] = try await get(url: url,
                                                token: token)
        return items.map {
            TraktEntry(title: $0.title, year: $0.year,
                       tmdbID: $0.ids.tmdb, imdbID: $0.ids.imdb,
                       watchedAt: nil, rating: nil)
        }
    }

    // MARK: - Transport

    private func syncKind(_ media: TMDBMedia) -> String {
        media == .movie ? "movies" : "shows"
    }

    private func request(host: String = "https://api.trakt.tv",
                         path: String, token: String?) -> URLRequest? {
        guard let url = URL(string: "\(host)\(path)") else {
            return nil
        }
        var request = URLRequest(url: url)
        request.setValue("application/json",
                         forHTTPHeaderField: "Content-Type")
        request.setValue("2", forHTTPHeaderField: "trakt-api-version")
        request.setValue(clientID, forHTTPHeaderField: "trakt-api-key")
        if let token {
            request.setValue("Bearer \(token)",
                             forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func get<T: Decodable>(url: URL, token: String?) async throws
        -> T {
        var request = URLRequest(url: url)
        request.setValue("application/json",
                         forHTTPHeaderField: "Content-Type")
        request.setValue("2", forHTTPHeaderField: "trakt-api-version")
        request.setValue(clientID, forHTTPHeaderField: "trakt-api-key")
        if let token {
            request.setValue("Bearer \(token)",
                             forHTTPHeaderField: "Authorization")
        }
        return try await send(request)
    }

    private func get<T: Decodable>(_ path: String, token: String?)
        async throws -> T {
        guard let request = request(path: path, token: token) else {
            throw TraktError.badResponse
        }
        return try await send(request)
    }

    private func post<T: Decodable>(_ path: String, body: Data,
                                    token: String?) async throws -> T {
        guard var request = request(path: path, token: token) else {
            throw TraktError.badResponse
        }
        request.httpMethod = "POST"
        request.httpBody = body
        return try await send(request)
    }

    private func post<T: Decodable>(_ path: String, body: Data,
                                    token: String?, as _: T.Type)
        async throws -> T {
        try await post(path, body: body, token: token)
    }

    /// OAuth routes live on auth.trakt.tv, not the API host.
    private func authPost<T: Decodable>(_ path: String, body: Data)
        async throws -> T {
        guard var request = request(host: "https://auth.trakt.tv",
                                     path: path, token: nil) else {
            throw TraktError.badResponse
        }
        request.httpMethod = "POST"
        request.httpBody = body
        return try await send(request)
    }

    private func authPost<T: Decodable>(_ path: String, body: Data,
                                        as _: T.Type) async throws -> T {
        try await authPost(path, body: body)
    }

    private func send<T: Decodable>(_ request: URLRequest) async throws
        -> T {
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw TraktError.badResponse
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let decoded = try? decoder.decode(T.self, from: data)
        else {
            throw TraktError.badResponse
        }
        return decoded
    }

    // MARK: - Shapes

    private struct Titled: Decodable {
        let title: String
        let year: Int?
        let ids: TraktIDs
    }

    private struct HistoryItem: Decodable {
        let watchedAt: String?
        let movie: Titled?
        let show: Titled?
        var title: String { movie?.title ?? show?.title ?? "" }
        var year: Int? { movie?.year ?? show?.year }
        var ids: TraktIDs {
            movie?.ids ?? show?.ids
                ?? TraktIDs(trakt: nil, imdb: nil, tmdb: nil)
        }
    }

    private struct RatingItem: Decodable {
        let rating: Int?
        let movie: Titled?
        let show: Titled?
        var title: String { movie?.title ?? show?.title ?? "" }
        var year: Int? { movie?.year ?? show?.year }
        var ids: TraktIDs {
            movie?.ids ?? show?.ids
                ?? TraktIDs(trakt: nil, imdb: nil, tmdb: nil)
        }
    }

    private struct SearchItem: Decodable {
        let movie: Titled?
        let show: Titled?
        var title: String { movie?.title ?? show?.title ?? "" }
        var year: Int? { movie?.year ?? show?.year }
        var ids: TraktIDs {
            movie?.ids ?? show?.ids
                ?? TraktIDs(trakt: nil, imdb: nil, tmdb: nil)
        }
    }

    private struct SyncResponse: Decodable {
        struct Added: Decodable {
            let movies: Int?
            let shows: Int?
        }
        let added: Added?
        var addedCounts: [String: Int] {
            ["movies": added?.movies ?? 0,
             "shows": added?.shows ?? 0]
        }
    }

    private struct EmptyResponse: Decodable {}
}
