import Foundation

/// The format chips shown in Browse and Search. TMDB has no format
/// field, so it is derived from genres and original language.
public enum TitleFormat: String, CaseIterable, Sendable {
    case all = "All"
    case liveAction = "Live action"
    case anime = "Anime"
    case cgi = "CGI / 3D"
    case documentary = "Documentary"

    static let animationGenre = 16
    static let documentaryGenre = 99

    /// The single format a title belongs to (never `.all`).
    public static func of(_ title: TMDBTitle) -> TitleFormat {
        if title.genreIDs.contains(documentaryGenre) { return .documentary }
        if title.genreIDs.contains(animationGenre) {
            return title.originalLanguage == "ja" ? .anime : .cgi
        }
        return .liveAction
    }

    public func matches(_ title: TMDBTitle) -> Bool {
        self == .all || TitleFormat.of(title) == self
    }
}
