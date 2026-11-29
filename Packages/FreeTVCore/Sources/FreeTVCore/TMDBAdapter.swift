import Foundation

/// TMDB behind the adapter protocol. Search filters to one media
/// type; availability uses the TMDB id directly, resolving foreign
/// titles (from other adapters) by name first.
public final class TMDBAdapter: MetadataProvider, Sendable {
    public let source = MetadataSource.tmdb
    private let client: TMDBClient

    public init(client: TMDBClient) {
        self.client = client
    }

    public func searchTitles(query: String, media: TMDBMedia,
                             region: String) async throws -> [TMDBTitle] {
        try await client.search(query: query, region: region)
            .filter { $0.mediaType == media }
    }

    /// Backfills posters for titles that arrived without artwork
    /// (Watchmode sends none): TMDB name search, same media, exact
    /// normalized-name match only. Sources stay untouched.
    public func fillMissingPosters(_ titles: [TMDBTitle],
                                   region: String) async -> [TMDBTitle] {
        await withTaskGroup(of: (Int, TMDBTitle).self) { group in
            for (index, title) in titles.enumerated() {
                group.addTask {
                    (index, await self.filled(title, region: region))
                }
            }
            var filled = titles
            for await (index, title) in group {
                filled[index] = title
            }
            return filled
        }
    }

    private func filled(_ title: TMDBTitle, region: String)
        async -> TMDBTitle {
        guard title.posterURL == nil,
              let match = try? await client.search(
                  query: title.name, region: region),
              let hit = match.first(where: {
                  $0.mediaType == title.mediaType
                      && Self.squash($0.name)
                          == Self.squash(title.name)
              }),
              hit.posterURL != nil else {
            return title
        }
        var copy = title
        copy.posterFullURL = hit.posterURL?.absoluteString
        return copy
    }

    private static func squash(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    public func availability(for title: TMDBTitle,
                             region: String) async -> TMDBProviderGroups? {
        if title.source == .tmdb {
            return try? await client.providers(
                media: title.mediaType, id: title.id, region: region)
        }
        guard let match = try? await client.search(
            query: title.name, region: region),
              let first = match.first(where: {
                  $0.mediaType == title.mediaType
              }) ?? match.first else {
            return nil
        }
        return try? await client.providers(
            media: first.mediaType, id: first.id, region: region)
    }
}
