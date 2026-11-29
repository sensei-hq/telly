import Foundation
import Testing

@testable import FreeTVCore

private let ytHandleFixture = """
{"items":[{"id":"UC123","kind":"youtube#channel"}]}
"""

private let ytUploadsFixture = """
{"items":[{"id":"UC123","contentDetails":
  {"relatedPlaylists":{"uploads":"UU123"}}}]}
"""

private let ytPlaylistFixture = """
{"items":[
  {"snippet":{"title":"Morning Workout","channelTitle":"Fit",
   "publishedAt":"2026-01-01T00:00:00Z",
   "resourceId":{"videoId":"vid1"},
   "thumbnails":{"medium":{"url":"https://example.com/t.jpg"}}}}]}
"""

private let ytVideosFixture = """
{"items":[{"id":"vid1","contentDetails":{"duration":"PT15M33S"}},
          {"id":"vid2","contentDetails":{"duration":"PT1H2M3S"}}]}
"""

@Suite("YouTube client", .serialized)
struct YouTubeTests {
    private func client() -> YouTubeClient {
        YouTubeClient(apiKey: "k", session: mockSession())
    }

    @Test("resolves handles to channel ids")
    func resolveHandle() async throws {
        MockURLProtocol.route("youtube.googleapis.com/youtube/v3/channels",
                              body: ytHandleFixture)
        let id = try await client().channelID(forHandle: "@Fit")
        #expect(id == "UC123")
        let seen = MockURLProtocol.requests(
            matching: "v3/channels").last
        #expect(seen?.url?.absoluteString.contains("forHandle=")
            == true)
    }

    @Test("finds the uploads playlist")
    func uploads() async throws {
        MockURLProtocol.route("v3/channels", body: ytUploadsFixture)
        let playlist = try await client().uploadsPlaylist(
            channelID: "UC123")
        #expect(playlist == "UU123")
    }

    @Test("lists latest videos with thumbnails")
    func latest() async throws {
        MockURLProtocol.route("v3/playlistItems",
                              body: ytPlaylistFixture)
        let videos = try await client().latestVideos(
            playlistID: "UU123")
        #expect(videos.count == 1)
        #expect(videos[0].title == "Morning Workout")
        #expect(videos[0].thumbnailURL?.absoluteString
            == "https://example.com/t.jpg")
        #expect(videos[0].playCandidates.first?.scheme == "youtube")
    }

    @Test("fetches formatted durations")
    func durations() async {
        MockURLProtocol.route("v3/videos", body: ytVideosFixture)
        let got = await client().durations(videoIDs: ["vid1", "vid2"])
        #expect(got["vid1"] == "15:33")
        #expect(got["vid2"] == "1:02:03")
    }

    @Test("formats ISO durations")
    func formatDurations() {
        #expect(YouTubeClient.formatDuration("PT45S") == "0:45")
        #expect(YouTubeClient.formatDuration("PT15M33S") == "15:33")
        #expect(YouTubeClient.formatDuration("PT1H2M3S") == "1:02:03")
        #expect(YouTubeClient.formatDuration("bogus") == nil)
    }
}
