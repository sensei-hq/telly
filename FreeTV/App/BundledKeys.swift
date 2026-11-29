import Foundation

/// Build-time keys baked in from xcconfig at compile time.
/// Never committed to source: local builds read FreeTV/Config/Local.xcconfig
/// (written by scripts/setup-keys.sh), CI writes it from a secret.
enum BundledKeys {
    static var tmdbAPIKey: String? {
        guard let raw = Bundle.main.object(
            forInfoDictionaryKey: "TMDBAPIKey") as? String else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(
            in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
