import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var store: AppStore
    @State private var query = ""
    @State private var rows: [HomeRow] = []
    @State private var searching = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if rows.isEmpty {
                        EmptyHint(title: searching ? "Suche läuft …" : "Suchen",
                                  text: searching ? "" : "Durchsucht alle Stremio-Addons mit Suche und deine Plex-Bibliotheken.")
                            .frame(height: 500)
                    } else {
                        ForEach(rows) { ShelfView(row: $0) }
                    }
                }
                .padding(.vertical, 40)
            }
            .screenBackground()
            .searchable(text: $query, prompt: "Filme und Serien")
            .navigationDestination(for: MediaItem.self) { DetailView(item: $0) }
            .task(id: query) { await run() }
        }
    }

    private func run() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { rows = []; return }
        try? await Task.sleep(nanoseconds: 450_000_000)
        if Task.isCancelled { return }

        searching = true
        defer { searching = false }
        let addons = store.addons
        let plex = store.plexClient

        var found: [Int: HomeRow] = [:]
        await withTaskGroup(of: (Int, HomeRow?).self) { group in
            var slot = 0
            if let plex {
                let n = slot
                slot += 1
                group.addTask {
                    guard let r = try? await plex.search(q) else { return (n, nil) }
                    return (n, HomeRow(id: "s-plex", title: "Plex", items: r.map(plex.mediaItem)))
                }
            }
            for addon in addons {
                for def in (addon.manifest.catalogs ?? []).filter(\.supportsSearch).prefix(4) {
                    let n = slot
                    slot += 1
                    group.addTask {
                        guard let items = try? await StremioClient.catalog(addon: addon, def: def, search: q) else { return (n, nil) }
                        let kind = def.type == "movie" ? "Filme" : (def.type == "series" ? "Serien" : def.type.capitalized)
                        return (n, HomeRow(id: "s-\(addon.base)-\(def.type)-\(def.id)",
                                           title: "\(addon.manifest.name) – \(kind)",
                                           items: Array(items.prefix(30))))
                    }
                }
            }
            for await (n, row) in group {
                if let row, !row.items.isEmpty { found[n] = row }
            }
        }
        if Task.isCancelled { return }
        rows = found.keys.sorted().compactMap { found[$0] }
    }
}
