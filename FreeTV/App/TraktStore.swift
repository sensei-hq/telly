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
    }
}
