import Foundation

/// Every metadata source behind the unified catalog. All free;
/// keyed ones stay disabled until a key is configured.
public enum MetadataSource: String, Sendable, CaseIterable {
    case tmdb
    case itunes
    case tvmaze
    case anilist
    case kmdb
    case omdb
    case watchmode
    case fanart

    public var label: String {
        switch self {
        case .tmdb: return "TMDB"
        case .itunes: return "Apple"
        case .tvmaze: return "TVmaze"
        case .anilist: return "AniList"
        case .kmdb: return "KMDB"
        case .omdb: return "OMDb"
        case .watchmode: return "Watchmode"
        case .fanart: return "Fanart"
        }
    }
}

/// Shared adapter failure (per-source errors stay in their client).
public enum MetadataError: Error {
    case badResponse
    case invalidKey
}

/// Guide and catalog summaries arrive as HTML fragments.
func stripHTML(_ text: String) -> String {
    let breaks = text.replacingOccurrences(
        of: "<br\\s*/?>", with: " ",
        options: .regularExpression)
    var out = ""
    var inTag = false
    for ch in breaks {
        if ch == "<" { inTag = true; continue }
        if ch == ">" { inTag = false; continue }
        if !inTag { out.append(ch) }
    }
    return out
        .replacingOccurrences(of: "&amp;", with: "&")
        .replacingOccurrences(of: "&quot;", with: "\"")
        .replacingOccurrences(of: "&#039;", with: "'")
        .replacingOccurrences(of: "&rsquo;", with: "'")
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

/// One catalog adapter. Search returns canonical titles tagged with
/// the adapter's source; availability returns that source's offers.
public protocol MetadataProvider: Sendable {
    var source: MetadataSource { get }
    func searchTitles(query: String, media: TMDBMedia,
                      region: String) async throws -> [TMDBTitle]
    func availability(for title: TMDBTitle,
                      region: String) async -> TMDBProviderGroups?
    func artwork(tmdbID: Int, media: TMDBMedia) async
        -> FanartArtwork?
}

/// Extra artwork (logos, backdrops) keyed by TMDB id.
public struct FanartArtwork: Sendable, Equatable {
    public let logoURL: URL?
    public let backdropURL: URL?

    public init(logoURL: URL?, backdropURL: URL?) {
        self.logoURL = logoURL
        self.backdropURL = backdropURL
    }
}

public extension MetadataProvider {
    /// Sources without offers (artwork-only) skip this.
    func availability(for title: TMDBTitle,
                      region: String) async -> TMDBProviderGroups? {
        nil
    }

    /// Sources without extra artwork skip this.
    func artwork(tmdbID: Int, media: TMDBMedia) async
        -> FanartArtwork? {
        nil
    }
}

/// Routes catalog questions across adapters. Search fans out and
/// dedupes (first provider wins); availability merges offers so one
/// provider gets one card with every known price.
public struct MetadataRouter: Sendable {
    /// Preference order: first source wins search dedupe.
    public let providers: [any MetadataProvider]

    /// Cross-namespace aliases for offers adapters already mapped
    /// to TMDB provider ids (e.g. Watchmode's iTunes entry is TMDB
    /// provider 2), so their offers merge into one card. Negative
    /// ids are unmapped and keep their own cards.

    public init(providers: [any MetadataProvider]) {
        self.providers = providers
    }

    public func search(query: String, media: TMDBMedia,
                       region: String) async -> (
        titles: [TMDBTitle], errors: [MetadataSource: Error]) {
        let ordered = await withTaskGroup(
            of: (Int, Result<[TMDBTitle], Error>).self) { group in
            for (index, provider) in providers.enumerated() {
                group.addTask {
                    do {
                        let titles = try await provider.searchTitles(
                            query: query, media: media, region: region)
                        return (index, .success(titles))
                    } catch {
                        return (index, .failure(error))
                    }
                }
            }
            var collected: [(Int, Result<[TMDBTitle], Error>)] = []
            for await entry in group { collected.append(entry) }
            return collected.sorted { $0.0 < $1.0 }
        }
        var seen: Set<String> = []
        var titles: [TMDBTitle] = []
        var errors: [MetadataSource: Error] = [:]
        for (index, result) in ordered {
            switch result {
            case .success(let found):
                for title in found
                    where seen.insert(dedupeKey(title)).inserted {
                    titles.append(title)
                }
            case .failure(let error):
                errors[providers[index].source] = error
            }
        }
        return (titles, errors)
    }

    public func availability(for title: TMDBTitle,
                             region: String) async -> TMDBProviderGroups? {
        let found = await withTaskGroup(
            of: (Int, TMDBProviderGroups?).self) { group in
            for (index, provider) in providers.enumerated() {
                group.addTask {
                    (index, await provider.availability(
                        for: title, region: region))
                }
            }
            var collected: [(Int, TMDBProviderGroups?)] = []
            for await entry in group { collected.append(entry) }
            return collected.sorted { $0.0 < $1.0 }
                .compactMap(\.1)
        }
        guard !found.isEmpty else { return nil }
        return Self.merge(found)
    }

    /// Extra artwork for TMDB-native titles (foreign ids would
    /// resolve to the wrong artwork).
    public func artwork(for title: TMDBTitle) async -> FanartArtwork? {
        guard title.source == .tmdb else { return nil }
        for provider in providers {
            if let art = await provider.artwork(
                tmdbID: title.id, media: title.mediaType) {
                return art
            }
        }
        return nil
    }

    private static func merge(
        _ all: [TMDBProviderGroups]) -> TMDBProviderGroups {
        func merged(_ lists: [[TMDBProvider]]) -> [TMDBProvider] {
            var order: [String] = []
            var byKey: [String: TMDBProvider] = [:]
            for list in lists {
                for provider in list {
                    let key = canonical(provider)
                    if let kept = byKey[key] {
                        byKey[key] = TMDBProvider(
                            id: kept.id, name: kept.name,
                            logoPath: kept.logoPath ?? provider.logoPath,
                            priority: kept.priority,
                            source: kept.source,
                            rentPrice: kept.rentPrice ?? provider.rentPrice,
                            buyPrice: kept.buyPrice ?? provider.buyPrice,
                            logoFullURL: kept.logoFullURL
                                ?? provider.logoFullURL)
                    } else {
                        byKey[key] = provider
                        order.append(key)
                    }
                }
            }
            return order.compactMap { byKey[$0] }
        }
        return TMDBProviderGroups(
            free: merged(all.map(\.free)),
            ads: merged(all.map(\.ads)),
            flatrate: merged(all.map(\.flatrate)),
            rent: merged(all.map(\.rent)),
            buy: merged(all.map(\.buy)),
            link: all.compactMap(\.link).first)
    }

    private static func canonical(_ provider: TMDBProvider) -> String {
        if provider.source != .tmdb, provider.id > 0 {
            return "tmdb:\(provider.id)"
        }
        return "\(provider.source.rawValue):\(provider.id)"
    }

    private func dedupeKey(_ title: TMDBTitle) -> String {
        let squashed = title.name.lowercased().filter {
            $0.isLetter || $0.isNumber
        }
        return "\(title.mediaType.rawValue):\(squashed):\(title.year)"
    }
}
