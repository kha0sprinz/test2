import SwiftUI

@MainActor
final class DetailModel: ObservableObject {
    @Published var item: MediaItem
    @Published var tagline = ""
    @Published var episodes: [Episode] = []
    @Published var isLoading = true
    @Published var busy = false

    init(item: MediaItem) { self.item = item }

    func load(store: AppStore) async {
        defer { isLoading = false }
        switch item.source {
        case .stremio(let base, let type, let id):
            guard let meta = await StremioClient.meta(base: base, type: type, id: id, addons: store.addons) else { return }
            item.overview = meta.description ?? item.overview
            if let bg = StremioClient.url(meta.background) { item.backdrop = bg }
            let genres = meta.genres?.prefix(3).joined(separator: ", ")
            tagline = [meta.releaseInfo, meta.runtime, genres]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "     ")
            if type == "series" {
                episodes = (meta.videos ?? []).compactMap(\.value).compactMap { v -> Episode? in
                    guard let s = v.season, let e = v.episode else { return nil }
                    return Episode(id: v.id, season: s, number: e,
                                   title: v.title ?? v.name ?? "Folge \(e)",
                                   overview: v.overview,
                                   thumb: StremioClient.url(v.thumbnail),
                                   resumeSeconds: store.positions[v.id] ?? 0)
                }
                .sorted { ($0.season, $0.number) < ($1.season, $1.number) }
            }

        case .plex(let key):
            guard let client = store.plexClient else { return }
            if let meta = try? await client.metadata(key) {
                item.overview = meta.summary ?? item.overview
                if let art = client.image(meta.art, width: 1920, height: 1080) { item.backdrop = art }
                var bits: [String] = []
                if let y = meta.year { bits.append(String(y)) }
                if let d = meta.duration, d > 0 { bits.append("\(d / 60000) Min.") }
                tagline = bits.joined(separator: "     ")
            }
            if item.kind == .series, let eps = try? await client.episodes(show: key) {
                episodes = eps.map { m in
                    Episode(id: m.ratingKey, season: m.parentIndex ?? 0, number: m.index ?? 0,
                            title: m.title, overview: m.summary,
                            thumb: client.image(m.thumb, width: 640, height: 360),
                            resumeSeconds: Double(m.viewOffset ?? 0) / 1000)
                }
            }
        }
    }

    /// Stremio: sammelt abspielbare Streams aller Addons für diese Folge bzw. diesen Film.
    func streams(videoID: String?, store: AppStore) async -> [StreamOption] {
        guard case .stremio(_, let type, let itemID) = item.source else { return [] }
        busy = true
        defer { busy = false }
        return await StremioClient.streams(type: type, id: videoID ?? itemID, addons: store.addons)
    }

    /// Plex: baut die Wiedergabe-Anfrage inklusive Fortschrittsmeldung an den Server.
    func plexRequest(ratingKey: String, store: AppStore) async -> PlayerRequest? {
        guard let client = store.plexClient else { return nil }
        busy = true
        defer { busy = false }
        guard let meta = try? await client.metadata(ratingKey) else { return nil }
        var start = Double(meta.viewOffset ?? 0) / 1000
        if start < 30 { start = 0 }
        guard let playback = client.playback(for: meta, startAt: start) else { return nil }
        let total = Double(meta.duration ?? 0) / 1000
        let title = meta.type == "episode"
            ? [meta.grandparentTitle, meta.title].compactMap { $0 }.joined(separator: " – ")
            : meta.title
        return PlayerRequest(
            title: title,
            url: playback.url,
            startAt: playback.playerStart,
            onProgress: { position, _ in
                let absolute = playback.timeBase + position
                Task {
                    await client.reportTimeline(ratingKey: ratingKey, seconds: absolute, duration: total)
                    if total > 0, absolute / total > 0.92 { await client.markWatched(ratingKey: ratingKey) }
                }
            }
        )
    }
}

struct DetailView: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var model: DetailModel
    @State private var season = 1
    @State private var player: PlayerRequest?
    @State private var choices: [StreamOption] = []
    @State private var showChoices = false
    @State private var pending: PendingPlayback?
    @State private var alertText: String?

    struct PendingPlayback {
        let title: String
        let resumeKey: String
    }

    init(item: MediaItem) {
        _model = StateObject(wrappedValue: DetailModel(item: item))
    }

    private var seasons: [Int] { Array(Set(model.episodes.map(\.season))).sorted() }
    private var visibleEpisodes: [Episode] { model.episodes.filter { $0.season == season } }

    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                BackdropImage(url: model.item.backdrop ?? model.item.poster)
                    .frame(height: 760)
                    .overlay(
                        LinearGradient(colors: [Theme.background.opacity(0.25), Theme.background],
                                       startPoint: .top, endPoint: .bottom)
                    )
                    .overlay(
                        LinearGradient(colors: [Theme.background.opacity(0.85), .clear],
                                       startPoint: .leading, endPoint: .center)
                    )
                Spacer(minLength: 0)
            }
            .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    if model.item.kind == .series { episodeSection }
                }
                .padding(.horizontal, 80)
                .padding(.top, 220)
                .padding(.bottom, 80)
            }
        }
        .screenBackground()
        .task {
            await model.load(store: store)
            if let first = seasons.first(where: { $0 > 0 }) ?? seasons.first { season = first }
        }
        .sheet(isPresented: $showChoices) {
            StreamPickerView(options: choices) { option in
                showChoices = false
                Task {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    start(option)
                }
            }
        }
        .fullScreenCover(item: $player) { PlayerView(request: $0).ignoresSafeArea() }
        .alert("Hinweis", isPresented: Binding(get: { alertText != nil }, set: { if !$0 { alertText = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertText ?? "")
        }
    }

    // MARK: Teile

    private var header: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(model.item.title)
                .font(Theme.title(68))
                .lineLimit(2)
                .frame(maxWidth: 1100, alignment: .leading)

            if !model.tagline.isEmpty {
                Text(model.tagline).font(.callout).foregroundStyle(Theme.muted)
            }

            if let overview = model.item.overview, !overview.isEmpty {
                Text(overview)
                    .font(.callout)
                    .foregroundStyle(Theme.text.opacity(0.85))
                    .lineLimit(5)
                    .frame(maxWidth: 1000, alignment: .leading)
            }

            if model.item.kind == .movie {
                Button {
                    Task { await playMain() }
                } label: {
                    Label(model.busy ? "Suche Streams …" : "Abspielen", systemImage: "play.fill")
                }
                .buttonStyle(PillButtonStyle())
                .disabled(model.busy)
                .padding(.top, 8)
            }
        }
    }

    private var episodeSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            if model.isLoading {
                ProgressView()
            } else if model.episodes.isEmpty {
                Text("Keine Folgen gefunden.").foregroundStyle(Theme.muted)
            } else {
                if seasons.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(seasons, id: \.self) { s in
                                Button(s == 0 ? "Specials" : "Staffel \(s)") { season = s }
                                    .buttonStyle(ChipButtonStyle(selected: s == season))
                            }
                        }
                        .padding(.vertical, 12)
                    }
                    .scrollClipDisabled()
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 32) {
                        ForEach(visibleEpisodes) { ep in
                            Button {
                                Task { await play(ep) }
                            } label: {
                                VStack(alignment: .leading, spacing: 12) {
                                    BackdropImage(url: ep.thumb)
                                        .frame(width: 360, height: 203)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    Text("\(ep.number). \(ep.title)")
                                        .font(.callout)
                                        .foregroundStyle(Theme.text)
                                        .lineLimit(1)
                                        .frame(width: 360, alignment: .leading)
                                }
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    .padding(.vertical, 24)
                }
                .scrollClipDisabled()
            }
        }
    }

    // MARK: Wiedergabe

    private func playMain() async {
        switch model.item.source {
        case .stremio:
            await chooseStream(videoID: nil, title: model.item.title)
        case .plex(let key):
            await startPlex(key: key)
        }
    }

    private func play(_ ep: Episode) async {
        switch model.item.source {
        case .stremio:
            await chooseStream(videoID: ep.id, title: "\(model.item.title)  S\(ep.season)E\(ep.number)")
        case .plex:
            await startPlex(key: ep.id)
        }
    }

    private func chooseStream(videoID: String?, title: String) async {
        let list = await model.streams(videoID: videoID, store: store)
        guard !list.isEmpty else {
            alertText = "Keine direkt abspielbaren Streams gefunden. Lumen spielt HTTP- und HLS-Links ab. Torrent-Streams werden nicht unterstützt."
            return
        }
        pending = PendingPlayback(title: title, resumeKey: videoID ?? model.item.id)
        if list.count == 1 {
            start(list[0])
        } else {
            choices = list
            showChoices = true
        }
    }

    private func start(_ option: StreamOption) {
        guard let p = pending else { return }
        let key = p.resumeKey
        let store = self.store
        player = PlayerRequest(
            title: p.title,
            url: option.url,
            headers: option.headers,
            startAt: store.positions[key] ?? 0,
            onProgress: { position, duration in
                Task { @MainActor in store.setPosition(key, position, duration) }
            }
        )
    }

    private func startPlex(key: String) async {
        if let request = await model.plexRequest(ratingKey: key, store: store) {
            player = request
        } else {
            alertText = "Der Plex-Server konnte dieses Video nicht bereitstellen."
        }
    }
}

struct StreamPickerView: View {
    let options: [StreamOption]
    let onPick: (StreamOption) -> Void

    var body: some View {
        NavigationStack {
            List(options) { option in
                Button { onPick(option) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(option.headline).font(.headline)
                        if !option.detail.isEmpty {
                            Text(option.detail).font(.caption).foregroundStyle(Theme.muted).lineLimit(2)
                        }
                        Text(option.addonName).font(.caption2).foregroundStyle(Theme.accent)
                    }
                    .padding(.vertical, 6)
                }
            }
            .navigationTitle("Quelle wählen")
        }
    }
}
