import SwiftUI

@MainActor
final class HomeModel: ObservableObject {
    @Published private(set) var rows: [HomeRow] = []
    @Published private(set) var isLoading = false

    private var loadedSignature = ""
    private var loadedAt = Date.distantPast

    func load(store: AppStore) async {
        let signature = store.homeSignature
        // Beim Tab-Wechsel nicht jedes Mal alles neu laden.
        if signature == loadedSignature, !rows.isEmpty, Date().timeIntervalSince(loadedAt) < 600 { return }
        loadedSignature = signature

        let plex = store.plexClient
        var jobs: [() async -> [HomeRow]] = []
        if let plex { jobs.append { await HomeModel.plexRows(plex) } }
        for addon in store.addons {
            for def in (addon.manifest.catalogs ?? []).filter({ !$0.requiresExtra }).prefix(4) {
                jobs.append { await HomeModel.stremioRow(addon, def) }
            }
        }

        if jobs.isEmpty { rows = []; return }
        isLoading = true
        defer { isLoading = false; loadedAt = Date() }

        var slots: [Int: HomeRow] = [:]
        await withTaskGroup(of: (Int, [HomeRow]).self) { group in
            for (i, job) in jobs.enumerated() {
                group.addTask { (i, await job()) }
            }
            for await (i, produced) in group {
                for (j, row) in produced.enumerated() where !row.items.isEmpty {
                    slots[i * 100 + j] = row
                }
                rows = slots.keys.sorted().compactMap { slots[$0] }
            }
        }
    }

    private static func stremioRow(_ addon: AppStore.InstalledAddon,
                                   _ def: StremioManifest.CatalogDef) async -> [HomeRow] {
        guard let items = try? await StremioClient.catalog(addon: addon, def: def) else { return [] }
        let kind = def.type == "movie" ? "Filme" : (def.type == "series" ? "Serien" : def.type.capitalized)
        let name = def.name ?? def.id.capitalized
        return [HomeRow(id: "\(addon.base)|\(def.type)|\(def.id)", title: "\(name) – \(kind)",
                        items: Array(items.prefix(30)))]
    }

    private static func plexRows(_ plex: PlexClient) async -> [HomeRow] {
        var out: [HomeRow] = []
        if let deck = try? await plex.onDeck() {
            out.append(HomeRow(id: "plex-deck", title: "Weiter schauen", items: deck.map(plex.mediaItem)))
        }
        if let libraries = try? await plex.libraries() {
            for lib in libraries.prefix(4) {
                if let recent = try? await plex.recentlyAdded(section: lib.key) {
                    out.append(HomeRow(id: "plex-\(lib.key)", title: "Neu in \(lib.title)",
                                       items: recent.map(plex.mediaItem)))
                }
            }
        }
        return out
    }
}

struct HomeView: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var model = HomeModel()

    private var hero: MediaItem? {
        model.rows.lazy.compactMap { $0.items.first { $0.backdrop != nil } }.first
    }

    var body: some View {
        NavigationStack {
            Group {
                if !store.hasSources {
                    EmptyHint(title: "Noch keine Quellen",
                              text: "Füge unter Einstellungen ein Stremio-Addon oder deinen Plex-Server hinzu. Live-TV richtest du dort ebenfalls ein.")
                } else if model.rows.isEmpty && model.isLoading {
                    ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if model.rows.isEmpty {
                    EmptyHint(title: "Nichts zu zeigen",
                              text: "Die Quellen haben keine Kataloge geliefert. Prüfe die Verbindung unter Einstellungen.")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            if let hero { HeroView(item: hero) }
                            ForEach(model.rows) { ShelfView(row: $0) }
                        }
                        .padding(.vertical, 40)
                    }
                }
            }
            .screenBackground()
            .navigationDestination(for: MediaItem.self) { DetailView(item: $0) }
        }
        .task(id: store.homeSignature) { await model.load(store: store) }
    }
}
