import Foundation

/// One YouTube video. Playback always hands off to the YouTube app
/// (extracting streams would violate YouTube's terms).
public struct YouTubeVideo: Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let channelTitle: String
    public let publishedAt: String
    public let thumbnailURL: URL?
    public var duration: String?

    /// App scheme first, https fallback last.
    public var playCandidates: [URL] {
        [
            URL(string: "youtube://watch?v=\(id)"),
            URL(string: "https://www.youtube.com/watch?v=\(id)"),
        ].compactMap { $0 }
    }
}

/// YouTube Data API v3, quota-cheap endpoints only: channel and
/// playlist reads cost ~1 unit each (search costs 100 and is never
/// used). Needs a free API key.
public final class YouTubeClient: Sendable {
    private let apiKey: String
    private let session: URLSession

    public init(apiKey: String, session: URLSession = .shared) {
        self.apiKey = apiKey
        self.session = session
    }

    public func channelID(forHandle handle: String) async throws
        -> String {
        struct Item: Decodable { let id: String }
        struct Envelope: Decodable { let items: [Item] }
        let envelope: Envelope = try await get(
            "channels",
            query: ["forHandle": handle, "part": "id"])
        guard let id = envelope.items.first?.id else {
            throw MetadataError.badResponse
        }
        return id
    }

    public func uploadsPlaylist(channelID: String) async throws
        -> String {
        struct Playlists: Decodable { let uploads: String? }
        struct Details: Decodable {
            let relatedPlaylists: Playlists?
        }
        struct Item: Decodable { let contentDetails: Details? }
        struct Envelope: Decodable { let items: [Item] }
        let envelope: Envelope = try await get(
            "channels",
            query: ["id": channelID, "part": "contentDetails"])
        guard let uploads = envelope.items.first?.contentDetails?
            .relatedPlaylists?.uploads else {
            throw MetadataError.badResponse
        }
        return uploads
    }

    public func latestVideos(playlistID: String, limit: Int = 12)
        async throws -> [YouTubeVideo] {
        struct Resource: Decodable { let videoId: String? }
        struct Thumb: Decodable { let url: String? }
        struct Thumbs: Decodable {
            let medium: Thumb?
            let high: Thumb?
        }
        struct Snippet: Decodable {
            let title: String?
            let channelTitle: String?
            let publishedAt: String?
            let resourceId: Resource?
            let thumbnails: Thumbs?
        }
        struct Item: Decodable { let snippet: Snippet? }
        struct Envelope: Decodable { let items: [Item] }
        let envelope: Envelope = try await get(
            "playlistItems",
            query: ["playlistId": playlistID, "part": "snippet",
                    "maxResults": String(limit)])
        return envelope.items.compactMap { item in
            guard let snippet = item.snippet,
                  let videoID = snippet.resourceId?.videoId,
                  let title = snippet.title else {
                return nil
            }
            let thumb = snippet.thumbnails?.medium?.url
                ?? snippet.thumbnails?.high?.url
            return YouTubeVideo(
                id: videoID, title: title,
                channelTitle: snippet.channelTitle ?? "",
                publishedAt: snippet.publishedAt ?? "",
                thumbnailURL: thumb.flatMap(URL.init(string:)),
                duration: nil)
        }
    }

    /// Video id → "15:33" durations. Failures yield no durations
    /// rather than failing the shelf.
    public func durations(videoIDs: [String]) async -> [String: String] {
        struct Details: Decodable { let duration: String? }
        struct Item: Decodable {
            let id: String
            let contentDetails: Details?
        }
        struct Envelope: Decodable { let items: [Item] }
        guard !videoIDs.isEmpty,
              let envelope: Envelope = try? await get(
                  "videos",
                  query: ["id": videoIDs.joined(separator: ","),
                          "part": "contentDetails"]) else {
            return [:]
        }
        var out: [String: String] = [:]
        for item in envelope.items {
            if let raw = item.contentDetails?.duration,
               let formatted = Self.formatDuration(raw) {
                out[item.id] = formatted
            }
        }
        return out
    }

    /// "PT1H2M3S" → "1:02:03", "PT15M33S" → "15:33". Nil when unparseable.
    public static func formatDuration(_ iso: String) -> String? {
        let pattern = "^PT(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+)S)?$"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(
                  in: iso, range: NSRange(iso.startIndex..., in: iso)),
              match.numberOfRanges == 4 else {
            return nil
        }
        func group(_ i: Int) -> Int {
            let range = match.range(at: i)
            guard range.location != NSNotFound,
                  let swift = Range(range, in: iso) else {
                return 0
            }
            return Int(iso[swift]) ?? 0
        }
        let hours = group(1), minutes = group(2), seconds = group(3)
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes,
                          seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    private func get<T: Decodable>(_ path: String,
                                   query: [String: String] = [:])
        async throws -> T {
        var components = URLComponents(string:
            "https://youtube.googleapis.com/youtube/v3/\(path)")!
        var items = [URLQueryItem(name: "key", value: apiKey)]
        items += query.map { URLQueryItem(name: $0.key,
                                          value: $0.value) }
        components.queryItems = items
        guard let url = components.url else {
            throw MetadataError.badResponse
        }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let decoded = try? JSONDecoder().decode(
                  T.self, from: data) else {
            throw MetadataError.badResponse
        }
        return decoded
    }
}
