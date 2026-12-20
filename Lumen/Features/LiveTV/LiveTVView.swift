import SwiftUI

struct LiveTVView: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var iptv = IPTVModel()
    @State private var group = "Alle"
    @State private var query = ""
    @State private var player: PlayerRequest?

    private var visible: [Channel] {
        iptv.channels.filter { ch in
            (group == "Alle" || ch.group == group)
                && (query.isEmpty || ch.name.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.iptv.isEmpty {
                    EmptyHint(title: "Kein Live-TV eingerichtet",
                              text: "Füge unter Einstellungen eine M3U-Playlist oder einen Xtream-Zugang hinzu.")
                } else if iptv.channels.isEmpty && iptv.isLoading {
                    VStack(spacing: 20) {
                        ProgressView().controlSize(.large)
                        Text("Sender werden geladen …").foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if iptv.channels.isEmpty {
                    EmptyHint(title: "Keine Sender gefunden",
                              text: iptv.errorText ?? "Die Playlist enthält keine Einträge.")
                } else {
                    channelList
                }
            }
            .screenBackground()
            .searchable(text: $query, prompt: "Sender suchen")
        }
        .task(id: store.iptvSignature) { await iptv.load(sources: store.iptv) }
        .fullScreenCover(item: $player) { PlayerView(request: $0).ignoresSafeArea() }
    }

    private var channelList: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(iptv.groups, id: \.self) { g in
                        Button(g) { group = g }
                            .buttonStyle(ChipButtonStyle(selected: g == group))
                    }
                }
                .padding(.horizontal, 80)
                .padding(.vertical, 12)
            }
            .scrollClipDisabled()

            ScrollView {
                LazyVStack(spacing: 14) {
                    ForEach(visible) { channel in
                        let info = iptv.nowNext(channel)
                        ChannelRow(channel: channel, now: info.now, next: info.next) {
                            player = PlayerRequest(title: channel.name, url: channel.url)
                        }
                    }
                }
                .padding(.horizontal, 80)
                .padding(.vertical, 20)
            }
        }
        .padding(.top, 20)
        .id(iptv.epgVersion)
    }
}

struct ChannelRow: View {
    let channel: Channel
    let now: Program?
    let next: Program?
    let action: () -> Void

    private var progress: Double {
        guard let now else { return 0 }
        let total = now.stop.timeIntervalSince(now.start)
        return total > 0 ? min(max(Date().timeIntervalSince(now.start) / total, 0), 1) : 0
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 28) {
                AsyncImage(url: channel.logo) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit()
                    } else {
                        Image(systemName: "tv").font(.title2).foregroundStyle(Theme.muted)
                    }
                }
                .frame(width: 110, height: 64)

                VStack(alignment: .leading, spacing: 8) {
                    Text(channel.name).font(.headline).lineLimit(1)
                    if let now {
                        Text(now.title).font(.callout).foregroundStyle(Theme.muted).lineLimit(1)
                        ProgressView(value: progress).tint(Theme.accent).frame(maxWidth: 420)
                    }
                }

                Spacer()

                if let next {
                    VStack(alignment: .trailing, spacing: 6) {
                        Text(next.title).font(.callout).foregroundStyle(Theme.muted).lineLimit(1)
                        Text(next.start.formatted(date: .omitted, time: .shortened))
                            .font(.caption).foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: 420, alignment: .trailing)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
        }
        #if os(tvOS)
        .buttonStyle(.card)
#else
        .buttonStyle(.plain)
#endif
    }
}
