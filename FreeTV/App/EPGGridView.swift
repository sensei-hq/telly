import SwiftUI
import FreeTVCore

/// Which guide element has focus; drives the preview panel.
enum GuideFocus: Hashable {
    case header(String)
    case show(String, Date)

    var channelID: String {
        switch self {
        case .header(let id), .show(let id, _): return id
        }
    }
}

/// Channels tab (mock: Channels): a preview of the focused channel
/// above a guide grid of channel rows against a 3-hour timeline.
struct EPGGridView: View {
    @EnvironmentObject private var store: CatalogStore
    @EnvironmentObject private var epg: EPGStore
    @EnvironmentObject private var playback: PlaybackStore
    @State private var shelfTitle: String?
    @State private var playing: Channel?
    @State private var now = Date()
    @State private var selectedID: String?
    @FocusState private var focus: GuideFocus?

    private let pxPerMinute: Double = 8
    private let rowHeaderWidth: Double = 300
    private let windowHours = 3

    private var windowStart: Date {
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.year, .month, .day, .hour,
                                             .minute], from: now)
        let floored = (parts.minute ?? 0) / 30 * 30
        return calendar.date(from: DateComponents(
            year: parts.year, month: parts.month, day: parts.day,
            hour: parts.hour, minute: floored)) ?? now
    }

    private var windowEnd: Date {
        windowStart.addingTimeInterval(Double(windowHours * 3600))
    }

    private var channels: [Channel] {
        let shelf = store.shelves.first {
            $0.title == (shelfTitle ?? defaultShelfTitle)
        }
        return Array((shelf?.channels ?? []).prefix(20))
    }

    /// First shelf with guided channels, so the grid opens with data.
    private var defaultShelfTitle: String? {
        store.shelves.first {
            $0.channels.contains { $0.hasGuide == true }
        }?.title ?? store.shelves.first?.title
    }

    private var titles: [String] {
        store.shelves.map(\.title)
    }

    /// The focused channel, else the last one focused, else the first.
    private var selected: Channel? {
        let id = focus?.channelID ?? selectedID
        return channels.first { $0.id == id } ?? channels.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let channel = selected {
                ChannelPreview(channel: channel,
                               now: nowProgramme(channel),
                               next: nextProgramme(channel)) {
                    play(channel)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(titles, id: \.self) { title in
                        Button(title) {
                            shelfTitle = title
                            selectedID = nil
                        }
                        .buttonStyle(PillStyle(selected: shelfTitle == title
                            || (shelfTitle == nil
                                && title == defaultShelfTitle)))
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 12)
            }
            Text(epgStatus)
                .font(.system(size: 18))
                .foregroundStyle(Theme.secondaryText)
                .padding(.horizontal, 60)
            ScrollView([.horizontal, .vertical], showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    timeHeader
                    ForEach(channels) { channel in
                        channelRow(channel)
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 12)
                .overlay(alignment: .leading) { nowLine }
            }
        }
        .onChange(of: focus) { _, next in
            if let next { selectedID = next.channelID }
        }
        .task {
            await epg.load()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                now = Date()
            }
        }
        .fullScreenCover(item: $playing) { channel in
            PlayerView(channel: channel)
        }
    }

    private func nowProgramme(_ channel: Channel) -> EPGProgramme? {
        epg.programmes(for: channel).first {
            $0.start <= now && now < $0.stop
        }
    }

    private func nextProgramme(_ channel: Channel) -> EPGProgramme? {
        epg.programmes(for: channel).first { $0.start >= now }
    }

    private var epgStatus: String {
        if epg.isLoading { return "Loading guide…" }
        return "\(epg.programmeCount) programmes"
    }

    private var timeHeader: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: rowHeaderWidth)
            ForEach(0 ..< windowHours * 2, id: \.self) { slot in
                Text(headerLabel(slot: slot))
                    .font(.system(size: 19))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 30 * pxPerMinute, alignment: .leading)
            }
        }
    }

    private func headerLabel(slot: Int) -> String {
        let date = windowStart.addingTimeInterval(Double(slot * 1800))
        let format = DateFormatter()
        format.timeStyle = .short
        return format.string(from: date)
    }

    private var nowLine: some View {
        let elapsed = max(0, now.timeIntervalSince(windowStart) / 60)
        return Rectangle()
            .fill(Theme.live)
            .frame(width: 3)
            .padding(.leading, 60 + rowHeaderWidth + elapsed * pxPerMinute)
    }

    private func channelRow(_ channel: Channel) -> some View {
        HStack(spacing: 12) {
            Button {
                play(channel)
            } label: {
                HStack(spacing: 16) {
                    ChannelLogo(channel: channel, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(channel.name)
                            .font(.system(size: 21, weight: .semibold))
                            .lineLimit(1)
                        Text(nowTitle(channel))
                            .font(.system(size: 16))
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .frame(width: rowHeaderWidth - 12, height: 76)
            }
            .buttonStyle(TileStyle(cornerRadius: 12, focusScale: 1.02))
            .focused($focus, equals: .header(channel.id))
            programmesStrip(channel)
        }
    }

    private func nowTitle(_ channel: Channel) -> String {
        nowPlaying(channels: epg.guide?.programmes ?? [:],
                   id: normalizeEPGID(channel.tvgID ?? ""),
                   at: now)?.displayTitle() ?? "No guide data"
    }

    private func programmesStrip(_ channel: Channel) -> some View {
        let shows = epg.programmes(for: channel).filter {
            $0.stop > windowStart && $0.start < windowEnd
        }
        return HStack(spacing: 6) {
            if shows.isEmpty {
                Button { play(channel) } label: {
                    Text("No guide data — play")
                        .font(.system(size: 18))
                        .foregroundStyle(Theme.secondaryText)
                        .padding(.horizontal, 18)
                        .frame(width: 300, height: 76, alignment: .leading)
                }
                .buttonStyle(TileStyle(dimmed: true, cornerRadius: 10,
                                       focusScale: 1.02))
            } else {
                ForEach(shows, id: \.self) { show in
                    programmeCell(show, channel: channel)
                }
            }
        }
    }

    private func programmeCell(_ show: EPGProgramme,
                               channel: Channel) -> some View {
        let start = max(show.start, windowStart)
        let stop = min(show.stop, windowEnd)
        let width = max(110, stop.timeIntervalSince(start) / 60 * pxPerMinute)
        let airing = show.start <= now && now < show.stop
        return Button { play(channel) } label: {
            Text(show.displayTitle())
                .font(.system(size: 19))
                .lineLimit(2)
                .padding(.horizontal, 18)
                .frame(width: width - 6, height: 76, alignment: .leading)
        }
        .buttonStyle(TileStyle(dimmed: !airing, cornerRadius: 10,
                               focusScale: 1.02))
        .focused($focus, equals: .show(channel.id, show.start))
    }

    private func play(_ channel: Channel) {
        playback.record(WatchProgress(
            id: channel.url, title: channel.name, kind: .live,
            url: channel.streamURL, tmdbID: nil, artwork: channel.logoURL,
            position: 0, duration: 0, updatedAt: Date()))
        playing = channel
    }
}

/// Top of the Channels tab: live preview tile, channel facts, the
/// programme now and next, and the two primary actions.
struct ChannelPreview: View {
    let channel: Channel
    let now: EPGProgramme?
    let next: EPGProgramme?
    var onWatch: () -> Void
    @EnvironmentObject private var favorites: FavoritesStore

    var body: some View {
        HStack(alignment: .center, spacing: 48) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 18).fill(Theme.surface)
                ChannelLogo(channel: channel, size: 140)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Text("LIVE")
                    .font(.system(size: 16, weight: .bold))
                    .tracking(1)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Theme.live)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .padding(20)
            }
            .frame(width: 440, height: 248)
            VStack(alignment: .leading, spacing: 12) {
                Text(factsLine)
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.secondaryText)
                Text(channel.name)
                    .font(.system(size: 52, weight: .bold))
                    .lineLimit(1)
                Text("Now: " + (now?.displayTitle() ?? "No guide data"))
                    .font(.system(size: 25))
                    .foregroundStyle(Theme.bodyText)
                    .lineLimit(1)
                if let next {
                    Text("Next at \(startTime(next)): \(next.displayTitle())")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
                HStack(spacing: 16) {
                    Button("Watch full screen", action: onWatch)
                        .buttonStyle(ActionStyle())
                    Button(favorites.isFavorite(channel)
                        ? "Remove favorite" : "Add to favorites") {
                        favorites.toggle(channel)
                    }
                    .buttonStyle(ActionStyle())
                }
                .padding(.top, 6)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 60)
        .padding(.top, 8)
    }

    private func startTime(_ show: EPGProgramme) -> String {
        show.start.formatted(date: .omitted, time: .shortened)
    }

    private var factsLine: String {
        var parts = [channel.category]
        if let country = channel.country, !country.isEmpty {
            parts.append(country)
        }
        return parts.joined(separator: " · ")
    }
}
