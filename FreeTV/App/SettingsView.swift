import SwiftUI
import FreeTVCore

/// Settings (mock: Settings · Sources): a section list on the left,
/// grouped cards on the right. Everything here is user-managed.
struct SettingsView: View {
    enum Pane: String, CaseIterable {
        case sources = "Sources"
        case data = "Guide and movie data"
        case about = "About"
    }

    @State private var section: Pane = .sources
    @State private var addingSource = false
    @EnvironmentObject private var sources: SourceStore
    @EnvironmentObject private var catalog: CatalogStore

    var body: some View {
        HStack(alignment: .top, spacing: 64) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Pane.allCases, id: \.self) { item in
                    Button(item.rawValue) { section = item }
                        .buttonStyle(SectionRowStyle(
                            selected: section == item))
                }
            }
            .frame(width: 400)
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    Text(section.rawValue)
                        .font(.system(size: 44, weight: .bold))
                    switch section {
                    case .sources:
                        SourcesPane(addingSource: $addingSource,
                                    refresh: refresh)
                    case .data:
                        DataPane()
                    case .about:
                        AboutPane()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 60)
            }
        }
        .padding(.horizontal, 60)
        .padding(.top, 20)
        .sheet(isPresented: $addingSource) {
            AddSourceView(onSave: refresh)
        }
    }

    private func refresh() {
        let list = sources.sources
        Task { try? await catalog.refresh(sources: list) }
    }
}

/// Channel sources (catalogs and M3U playlists) and Plex.
private struct SourcesPane: View {
    @Binding var addingSource: Bool
    var refresh: () -> Void
    @EnvironmentObject private var sources: SourceStore
    @EnvironmentObject private var plex: PlexStore
    @EnvironmentObject private var youtube: YouTubeStore
    @State private var handleText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Everything here feeds one catalog. Search and browse "
                + "look across all of it.")
                .font(.system(size: 21))
                .foregroundStyle(Theme.secondaryText)
        }
        SettingsGroup("Media servers") {
            if plex.isSignedIn {
                SettingsInfoRow(symbol: "PX",
                                title: "Plex · \(plex.serverName ?? "Server")",
                                detail: plex.serverURL?.absoluteString ?? "",
                                status: "Connected", good: true)
                NavigationLink {
                    PlexView()
                } label: {
                    SettingsRowLabel(title: "Plex libraries", chevron: true)
                }
                .buttonStyle(TileStyle(cornerRadius: 12, focusScale: 1.02))
                SettingsButton("Sign out of Plex") { plex.signOut() }
            } else if plex.isLinking, let code = plex.linkCode {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Enter this code at plex.tv/link")
                        .font(.system(size: 22))
                    Text(code).font(.system(size: 56, weight: .bold))
                }
                .padding(24)
                SettingsButton("Cancel") { plex.cancelLink() }
            } else {
                SettingsButton("Sign in to Plex") { plex.beginLink() }
            }
            if let error = plex.linkError {
                Text(error).foregroundStyle(Theme.caution).padding(24)
            }
            SettingsButton(plex.isScanning ? "Scanning…"
                : "Find local servers",
                symbol: "dot.radiowaves.left.and.right") {
                plex.scan()
            }
            .disabled(plex.isScanning)
            ForEach(plex.discovered, id: \.identifier) { server in
                Button {
                    plex.useDiscovered(server)
                } label: {
                    SettingsRowLabel(title: server.name,
                                     detail: server.baseURL.absoluteString,
                                     value: "Use")
                }
                .buttonStyle(TileStyle(cornerRadius: 12, focusScale: 1.02))
            }
        }
        SettingsGroup("Channel sources (catalogs and M3U playlists)") {
            ForEach(sources.sources) { source in
                SourceRow(source: source, refresh: refresh)
            }
            SettingsButton("Add source", symbol: "plus") {
                addingSource = true
            }
        }
        SettingsGroup("YouTube") {
            if !youtube.keyConfigured {
                SettingsInfoRow(symbol: "YT", title: "YouTube shelves",
                                detail: "Add YOUTUBE_API_KEY to .env "
                                    + "and rebuild",
                                status: "Missing", good: false)
            }
            ForEach(youtube.handles, id: \.self) { handle in
                HStack(spacing: 16) {
                    Text(handle)
                        .font(.system(size: 22, weight: .semibold))
                    Spacer()
                    Button("Remove") {
                        youtube.removeChannel(handle)
                    }
                    .buttonStyle(PillStyle(selected: false))
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
            }
            TextField("Channel handle (e.g. @FitnessBlender)",
                      text: $handleText)
                .padding(.horizontal, 24).padding(.top, 16)
            SettingsButton("Add channel") {
                youtube.addChannel(handleText)
                handleText = ""
            }
        }
    }
}

/// One channel source: name, URL, kind, on/off and delete.
private struct SourceRow: View {
    let source: Source
    var refresh: () -> Void
    @EnvironmentObject private var sources: SourceStore

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(source.name)
                    .font(.system(size: 22, weight: .semibold))
                Text(source.url.absoluteString)
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            Spacer()
            Text(source.kind == .catalog ? "Catalog" : "Playlist")
                .font(.system(size: 18))
                .foregroundStyle(Theme.secondaryText)
            Button(source.isEnabled ? "On" : "Off") {
                sources.toggle(source)
                refresh()
            }
            .buttonStyle(PillStyle(selected: source.isEnabled))
            .accessibilityLabel("\(source.name) enabled")
            .accessibilityValue(source.isEnabled ? "On" : "Off")
            Button("Delete") {
                sources.remove(source)
                refresh()
            }
            .buttonStyle(PillStyle(selected: false))
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }
}

/// Program guide URL plus TMDB key and region.
private struct DataPane: View {
    @EnvironmentObject private var tmdb: TMDBStore
    @EnvironmentObject private var epg: EPGStore
    @EnvironmentObject private var trakt: TraktStore
    @State private var keyText = ""
    @State private var regionText = ""
    @State private var guideText = ""

    var body: some View {
        SettingsGroup("Program guide (XMLTV)") {
            TextField("Guide XML URL", text: $guideText)
                .padding(.horizontal, 24).padding(.top, 16)
            SettingsButton("Save guide URL") {
                epg.saveGuideURL(guideText)
                guideText = ""
            }
        }
        SettingsGroup("Movies and shows (TMDB)") {
            if tmdb.hasUserKey {
                SettingsInfoRow(symbol: "DB", title: "TMDB API key",
                                detail: "Region \(tmdb.region)",
                                status: "Saved", good: true)
                SettingsButton("Remove key") { tmdb.clearKey() }
            } else {
                if tmdb.hasBundledKey {
                    SettingsInfoRow(symbol: "DB", title: "Built-in key",
                                    detail: "Region \(tmdb.region)",
                                    status: "Active", good: true)
                }
                SecureField("Your own TMDB key (optional)",
                            text: $keyText)
                    .padding(.horizontal, 24).padding(.top, 16)
                SettingsButton("Save key") {
                    tmdb.saveKey(keyText)
                    keyText = ""
                }
            }
            TextField("Region code (e.g. US)", text: $regionText)
                .padding(.horizontal, 24).padding(.top, 16)
            SettingsButton("Save region") {
                tmdb.saveRegion(regionText)
                regionText = ""
            }
        }
        SettingsGroup("Trakt sync") {
            if !trakt.clientConfigured {
                SettingsInfoRow(symbol: "TR", title: "Trakt",
                                detail: "Add TRAKT_CLIENT_ID to .env "
                                    + "and rebuild",
                                status: "Missing", good: false)
            } else if trakt.isSignedIn {
                SettingsInfoRow(symbol: "TR", title: "Trakt",
                                detail: "Watch history and ratings sync",
                                status: "Connected", good: true)
                SettingsButton("Sign out of Trakt") {
                    trakt.signOut()
                }
            } else if trakt.isLinking, let code = trakt.linkCode {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Enter this code at "
                        + trakt.verificationURL)
                        .font(.system(size: 22))
                    Text(code).font(.system(size: 56, weight: .bold))
                }
                .padding(.horizontal, 24).padding(.top, 16)
                SettingsButton("Cancel") { trakt.cancelLink() }
            } else {
                SettingsButton("Connect Trakt") { trakt.beginLink() }
            }
            if let error = trakt.linkError {
                Text(error).foregroundStyle(Theme.caution).padding(24)
            }
        }
    }
}

private struct AboutPane: View {
    @EnvironmentObject private var catalog: CatalogStore

    var body: some View {
        SettingsGroup("Telly") {
            HStack(spacing: 16) {
                Image("TellyLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 72, height: 72)
                SettingsRowLabel(title: "Channels in catalog",
                                 value: "\(catalog.channels.count)")
            }
            SettingsRowLabel(title: "Playback",
                             value: "Direct play")
            SettingsRowLabel(
                title: "Movie data",
                value: "TMDB: this product uses the TMDB API but is " +
                    "not endorsed or certified by TMDB")
        }
    }
}

// MARK: - Settings building blocks

/// A titled card of rows, as in the mock.
struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color(red: 142 / 255, green: 142 / 255,
                                       blue: 147 / 255))
            VStack(alignment: .leading, spacing: 4) {
                content()
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(red: 22 / 255, green: 22 / 255,
                              blue: 24 / 255))
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }
}

/// Text row: title, optional detail, value and chevron.
struct SettingsRowLabel: View {
    let title: String
    var detail: String?
    var value: String?
    var chevron = false

    var body: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 22))
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer()
            if let value {
                Text(value)
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.secondaryText)
            }
            if chevron {
                Image(systemName: "chevron.right")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Status row with a monogram tile, e.g. "Plex · Home NAS — Connected".
struct SettingsInfoRow: View {
    let symbol: String
    let title: String
    let detail: String
    let status: String
    let good: Bool

    var body: some View {
        HStack(spacing: 18) {
            Text(symbol)
                .font(.system(size: 16, weight: .bold))
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 22, weight: .semibold))
                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer()
            Text(status)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(good ? Theme.positive : Theme.caution)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }
}

/// Action row inside a group ("Add source", "Sign in to Plex").
struct SettingsButton: View {
    let title: String
    var symbol: String?
    var action: () -> Void

    init(_ title: String, symbol: String? = nil,
         action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if let symbol { Image(systemName: symbol) }
                Text(title).font(.system(size: 21))
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(TileStyle(cornerRadius: 12, focusScale: 1.02))
        .accessibilityLabel(title)
    }
}

/// Left-column section row: white when focused, light when selected.
struct SectionRowStyle: ButtonStyle {
    var selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        StyledLabel(configuration: configuration, selected: selected)
    }

    private struct StyledLabel: View {
        let configuration: ButtonStyleConfiguration
        let selected: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            configuration.label
                .font(.system(size: 24, weight: selected ? .semibold
                    : .regular))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
                .foregroundStyle(focused || selected ? Theme.background
                    : Theme.bodyText)
                .background(focused ? Color.white
                    : (selected ? Theme.bodyText : Color.clear))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .scaleEffect(focused ? 1.03 : 1)
                .animation(.easeOut(duration: 0.15), value: focused)
        }
    }
}

struct AddSourceView: View {
    var onSave: () -> Void
    @EnvironmentObject private var sources: SourceStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var urlText = ""
    @State private var error: String?
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(spacing: 24) {
            Text("Add source").font(.title2).bold()
            TextField("Name (e.g. Sports)", text: $name)
                .focused($nameFocused)
                .frame(maxWidth: 600)
            TextField("URL (catalog .json or playlist .m3u)", text: $urlText)
                .frame(maxWidth: 600)
            if let error {
                Text(error).foregroundStyle(.red)
            }
            HStack(spacing: 20) {
                Button("Cancel") { dismiss() }
                Button("Save") { save() }
            }
        }
        .padding(60)
        .onAppear { nameFocused = true }
    }

    private func save() {
        guard let url = URL(string: urlText.trimmingCharacters(
            in: .whitespaces)),
            ["http", "https"].contains(url.scheme?.lowercased()) else {
            error = "Enter a valid http(s) URL"
            return
        }
        let title = name.trimmingCharacters(in: .whitespaces)
        sources.add(name: title.isEmpty ? url.host ?? "Source" : title,
                    url: url)
        onSave()
        dismiss()
    }
}
