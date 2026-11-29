import Foundation
import FreeTVCore

/// One channel's latest videos for a Home shelf.
struct YouTubeShelf: Identifiable {
    let id: String
    let channelTitle: String
    let videos: [YouTubeVideo]
}

/// YouTube shelves: curated channels plus user-added handles.
/// Resolved channel ids are cached so refresh costs ~3 quota units
/// per channel. Playback always hands off to the YouTube app.
@MainActor
final class YouTubeStore: ObservableObject {
    static let defaultHandles = ["@FitnessBlender"]

    @Published private(set) var keyConfigured = false
    @Published private(set) var shelves: [YouTubeShelf] = []
    @Published private(set) var isLoading = false
    @Published private(set) var handles: [String] = defaultHandles

    private let defaults = UserDefaults.standard
    private let channelsKey = "free-tv-youtube-channels"
    private let idsKey = "free-tv-youtube-ids"

    init() {
        if LaunchTestHooks.resetData {
            defaults.removeObject(forKey: channelsKey)
            defaults.removeObject(forKey: idsKey)
        }
        keyConfigured = BundledKeys.youtubeAPIKey != nil
        handles = defaults.stringArray(forKey: channelsKey)
            ?? Self.defaultHandles
    }

    func addChannel(_ handle: String) {
        var trimmed = handle.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !trimmed.hasPrefix("@") { trimmed = "@" + trimmed }
        guard !handles.contains(trimmed) else { return }
        handles.append(trimmed)
        defaults.set(handles, forKey: channelsKey)
        Task { await refresh() }
    }

    func removeChannel(_ handle: String) {
        handles.removeAll { $0 == handle }
        defaults.set(handles, forKey: channelsKey)
        var ids = cachedIDs
        ids.removeValue(forKey: handle)
        defaults.set(ids, forKey: idsKey)
        Task { await refresh() }
    }

    func refresh() async {
        guard let key = BundledKeys.youtubeAPIKey else { return }
        isLoading = true
        defer { isLoading = false }
        let client = YouTubeClient(apiKey: key)
        var ids = cachedIDs
        var fresh: [YouTubeShelf] = []
        for handle in handles {
            do {
                let id: String
                if let cached = ids[handle] {
                    id = cached
                } else {
                    id = try await client.channelID(
                        forHandle: apiHandle(handle))
                    ids[handle] = id
                }
                let playlist = try await client.uploadsPlaylist(
                    channelID: id)
                var videos = try await client.latestVideos(
                    playlistID: playlist)
                let durations = await client.durations(
                    videoIDs: videos.map(\.id))
                videos = videos.map { video in
                    var copy = video
                    copy.duration = durations[video.id]
                    return copy
                }
                if let channel = videos.first?.channelTitle {
                    fresh.append(YouTubeShelf(
                        id: id, channelTitle: channel,
                        videos: videos))
                }
            } catch {
                continue
            }
        }
        defaults.set(ids, forKey: idsKey)
        shelves = fresh
    }

    private var cachedIDs: [String: String] {
        defaults.dictionary(forKey: idsKey) as? [String: String]
            ?? [:]
    }

    /// The API wants handles without the @ prefix.
    private func apiHandle(_ handle: String) -> String {
        handle.hasPrefix("@") ? String(handle.dropFirst()) : handle
    }
}
