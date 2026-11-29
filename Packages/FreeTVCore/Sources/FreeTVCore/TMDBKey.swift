/// Where the active TMDB API key came from.
public enum TMDBKeySource: Sendable, Equatable {
    /// `-tmdbKey` launch argument (UI tests).
    case launchArg
    /// User's own key from Settings (BYOK).
    case user
    /// Key baked in at build time from the CI secret.
    case bundled
}

/// Picks the active TMDB key: launch argument, then the user's own
/// key, then the build-time bundled key. Blank strings never win.
public enum TMDBKeyResolver {
    public static func resolve(launchOverride: String?,
                               userKey: String?,
                               bundledKey: String?)
        -> (key: String, source: TMDBKeySource)? {
        let candidates: [(String?, TMDBKeySource)] = [
            (launchOverride, .launchArg),
            (userKey, .user),
            (bundledKey, .bundled),
        ]
        for (raw, source) in candidates {
            if let key = raw?.trimmingCharacters(
                in: .whitespacesAndNewlines), !key.isEmpty {
                return (key, source)
            }
        }
        return nil
    }
}
