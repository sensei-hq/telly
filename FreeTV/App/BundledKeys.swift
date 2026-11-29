import Foundation

/// Build-time keys baked in from xcconfig at compile time.
/// Never committed to source: local builds read FreeTV/Config/Local.xcconfig
/// (written by scripts/setup-keys.sh), CI writes it from a secret.
enum BundledKeys {
    static var tmdbAPIKey: String? {
        key("TMDBAPIKey")
    }

    static var watchmodeAPIKey: String? {
        key("WatchmodeAPIKey")
    }

    static var traktClientID: String? {
        key("TraktClientID")
    }

    static var youtubeAPIKey: String? {
        key("YouTubeAPIKey")
    }

    static var kmdbAPIKey: String? {
        key("KMDBAPIKey")
    }

    static var omdbAPIKey: String? {
        key("OMDbAPIKey")
    }

    static var fanartAPIKey: String? {
        key("FanartAPIKey")
    }

    private static func key(_ name: String) -> String? {
        guard let raw = Bundle.main.object(
            forInfoDictionaryKey: name) as? String else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(
            in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
