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
