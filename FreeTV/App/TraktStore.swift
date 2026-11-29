import Foundation
import FreeTVCore

/// Trakt sync: device-flow sign-in (no browser on tvOS), tokens in
/// keychain. The client id is bundled at build time; PKCE apps need
/// no secret.
@MainActor
final class TraktStore: ObservableObject {
    @Published private(set) var clientConfigured = false
    @Published private(set) var isSignedIn = false
    @Published private(set) var isLinking = false
    @Published private(set) var linkCode: String?
    @Published private(set) var verificationURL = ""
    @Published private(set) var linkError: String?
    @Published private(set) var library = TraktLibrary()

    private let keychain = KeychainStore()
    private var pollTask: Task<Void, Never>?

    private var client: TraktClient? {
        BundledKeys.traktClientID.map { TraktClient(clientID: $0) }
    }

    init() {
        if LaunchTestHooks.resetData {
            try? keychain.delete(account: "trakt-access-token")
            try? keychain.delete(account: "trakt-refresh-token")
        }
        clientConfigured = BundledKeys.traktClientID != nil
        isSignedIn = keychain.load(account: "trakt-access-token")
            != nil
    }

    func beginLink() {
        guard client != nil, !isLinking else { return }
        linkError = nil
        pollTask = Task { [weak self] in
            guard let self, let client = self.client else { return }
            await self.link(client: client)
        }
    }

    func cancelLink() {
        pollTask?.cancel()
        pollTask = nil
        isLinking = false
        linkCode = nil
    }

    func signOut() {
        pollTask?.cancel()
        pollTask = nil
        if let token = keychain.load(account: "trakt-access-token"),
           let client {
            Task { try? await client.revoke(token: token) }
        }
        try? keychain.delete(account: "trakt-access-token")
        try? keychain.delete(account: "trakt-refresh-token")
        isSignedIn = false
        isLinking = false
        linkCode = nil
        linkError = nil
        library = TraktLibrary()
    }

    private func link(client: TraktClient) async {
        let code: TraktDeviceCode
        do {
            code = try await client.deviceCode()
        } catch {
            linkError = "Could not reach Trakt — try again"
            return
        }
        isLinking = true
        linkCode = code.userCode
        verificationURL = code.verificationURL
        let deadline = Date().addingTimeInterval(
            TimeInterval(code.expiresIn))
        while !Task.isCancelled, Date() < deadline {
            try? await Task.sleep(
                for: .seconds(code.pollInterval))
            if Task.isCancelled { break }
            do {
                if let tokens = try await client.pollDeviceToken(
                    deviceCode: code.deviceCode) {
                    save(tokens: tokens)
                    return
                }
            } catch {
                linkError = "Code expired — start again"
                break
            }
        }
        if !Task.isCancelled, linkError == nil {
            linkError = "Code expired — start again"
        }
        isLinking = false
        linkCode = nil
    }

    private func save(tokens: TraktTokens) {
        try? keychain.save(tokens.accessToken,
                           account: "trakt-access-token")
        try? keychain.save(tokens.refreshToken,
                           account: "trakt-refresh-token")
        isSignedIn = true
        isLinking = false
        linkCode = nil
        linkError = nil
        Task { await loadLibrary() }
    }

    /// Watched ids and ratings for badging. Retries once through a
    /// token refresh (access tokens live 7 days).
    func loadLibrary() async {
        guard let client else { return }
        if let library = await fetch(client: client) {
            self.library = library
            return
        }
        guard let refresh = keychain.load(
            account: "trakt-refresh-token"),
            let tokens = try? await client.refreshTokens(
                refreshToken: refresh) else {
            return
        }
        try? keychain.save(tokens.accessToken,
                           account: "trakt-access-token")
        try? keychain.save(tokens.refreshToken,
                           account: "trakt-refresh-token")
        if let library = await fetch(client: client) {
            self.library = library
        }
    }

    private func fetch(client: TraktClient) async -> TraktLibrary? {
        guard let token = keychain.load(
            account: "trakt-access-token") else {
            return nil
        }
        async let movies = try? client.history(
            media: .movie, token: token)
        async let shows = try? client.history(
            media: .show, token: token)
        async let movieRatings = try? client.ratings(
            media: .movie, token: token)
        async let showRatings = try? client.ratings(
            media: .show, token: token)
        let (historyMovies, historyShows, ratingsMovies,
             ratingsShows) = await (movies, shows, movieRatings,
                                    showRatings)
        guard historyMovies != nil || historyShows != nil
            || ratingsMovies != nil || ratingsShows != nil else {
            return nil
        }
        return TraktLibrary(
            history: (historyMovies ?? []) + (historyShows ?? []),
            ratings: (ratingsMovies ?? []) + (ratingsShows ?? []))
    }
}
