import Foundation

// MARK: - Hilfstypen

/// Dekodiert ein Element, ohne das ganze Array scheitern zu lassen, wenn ein Addon Unsinn liefert.
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

// MARK: - Manifest

struct StremioManifest: Codable, Hashable {
    struct Extra: Codable, Hashable {
        let name: String
        let isRequired: Bool?
    }

    struct CatalogDef: Codable, Hashable, Identifiable {
        let type: String
        let id: String
        let name: String?
        let extra: [Extra]?
        let extraRequired: [String]?

        var requiresExtra: Bool {
            (extra?.contains { $0.isRequired == true } ?? false) || !(extraRequired ?? []).isEmpty
        }
        var supportsSearch: Bool { extra?.contains { $0.name == "search" } ?? false }
    }

    /// Ein Resource-Eintrag ist entweder ein String ("stream") oder ein Objekt mit Typen.
    struct Resource: Codable, Hashable {
        let name: String
        let types: [String]?

        private struct Obj: Codable { let name: String; let types: [String]? }

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let s = try? c.decode(String.self) {
                name = s
                types = nil
            } else {
                let o = try c.decode(Obj.self)
                name = o.name
                types = o.types
            }
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            try c.encode(Obj(name: name, types: types))
        }
    }

    let id: String
    let name: String
    let version: String?
    let description: String?
    let types: [String]?
    let catalogs: [CatalogDef]?
    let resources: [Resource]?

    func provides(_ resource: String, type: String? = nil) -> Bool {
        guard let r = resources?.first(where: { $0.name == resource }) else { return false }
        guard let type, let allowed = r.types ?? types else { return true }
        return allowed.contains(type)
    }
}

// MARK: - Antworten

struct StremioMeta: Decodable {
    struct Video: Decodable, Identifiable {
        let id: String
        let title: String?
        let name: String?
        let season: Int?
        let episode: Int?
        let thumbnail: String?
        let overview: String?
    }

    let id: String
    let type: String
    let name: String
    let poster: String?
    let background: String?
    let description: String?
    let releaseInfo: String?
    let runtime: String?
    let genres: [String]?
    let videos: [Lossy<Video>]?
}

struct StremioStream: Decodable {
    struct Hints: Decodable {
        struct ProxyHeaders: Decodable { let request: [String: String]? }
        let proxyHeaders: ProxyHeaders?
    }
    let name: String?
    let title: String?
    let description: String?
    let url: String?
    let behaviorHints: Hints?
}

private struct CatalogResponse: Decodable { let metas: [Lossy<StremioMeta>] }
private struct MetaResponse: Decodable { let meta: StremioMeta }
private struct StreamResponse: Decodable { let streams: [Lossy<StremioStream>] }

// MARK: - Client

enum StremioClient {
    /// Akzeptiert https://…/manifest.json, stremio://… oder die reine Basis-URL.
    static func baseURL(from input: String) -> String? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("stremio://") { s = "https://" + String(s.dropFirst("stremio://".count)) }
        if s.hasSuffix("/manifest.json") { s.removeLast("/manifest.json".count) }
        while s.hasSuffix("/") { s.removeLast() }
        guard let url = URL(string: s), url.scheme?.hasPrefix("http") == true else { return nil }
        return s
    }

    static func fetch<T: Decodable>(_ type: T.Type, from url: URL) async throws -> T {
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func loadManifest(_ input: String) async throws -> AppStore.InstalledAddon {
        guard let base = baseURL(from: input), let url = URL(string: base + "/manifest.json") else {
            throw URLError(.badURL)
        }
        let manifest = try await fetch(StremioManifest.self, from: url)
        return AppStore.InstalledAddon(base: base, manifest: manifest)
    }

    // MARK: Katalog

    static func catalog(addon: AppStore.InstalledAddon,
                        def: StremioManifest.CatalogDef,
                        search: String? = nil) async throws -> [MediaItem] {
        var path = "\(addon.base)/catalog/\(def.type)/\(pathEncode(def.id))"
        if let search { path += "/search=\(queryEncode(search))" }
        guard let url = URL(string: path + ".json") else { throw URLError(.badURL) }
        let res = try await fetch(CatalogResponse.self, from: url)
        return res.metas.compactMap(\.value).map { mediaItem($0, base: addon.base) }
    }

    static func mediaItem(_ m: StremioMeta, base: String) -> MediaItem {
        MediaItem(
            id: "stremio:\(m.type):\(m.id)",
            title: m.name,
            year: m.releaseInfo,
            overview: m.description,
            poster: url(m.poster),
            backdrop: url(m.background),
            kind: MediaKind(stremio: m.type),
            source: .stremio(addonBase: base, type: m.type, id: m.id)
        )
    }

    // MARK: Meta

    static func meta(base: String, type: String, id: String,
                     addons: [AppStore.InstalledAddon]) async -> StremioMeta? {
        let others = addons.filter { $0.base != base && $0.manifest.provides("meta", type: type) }.map(\.base)
        for b in [base] + others {
            guard let url = URL(string: "\(b)/meta/\(type)/\(pathEncode(id)).json") else { continue }
            if let res = try? await fetch(MetaResponse.self, from: url) { return res.meta }
        }
        return nil
    }

    // MARK: Streams

    /// Fragt alle Addons mit "stream"-Resource parallel ab. Nur direkt abspielbare Links (HTTP/HLS)
    /// werden zurückgegeben; Torrent-Einträge (infoHash) werden bewusst ignoriert.
    static func streams(type: String, id: String,
                        addons: [AppStore.InstalledAddon]) async -> [StreamOption] {
        await withTaskGroup(of: (Int, [StreamOption]).self) { group in
            for (index, addon) in addons.enumerated() where addon.manifest.provides("stream", type: type) {
                group.addTask {
                    guard let url = URL(string: "\(addon.base)/stream/\(type)/\(StremioClient.pathEncode(id)).json"),
                          let res = try? await StremioClient.fetch(StreamResponse.self, from: url)
                    else { return (index, []) }
                    let options = res.streams.compactMap(\.value)
                        .compactMap { StremioClient.option(from: $0, addon: addon.manifest.name) }
                    return (index, options)
                }
            }
            var parts: [(Int, [StreamOption])] = []
            for await part in group { parts.append(part) }
            return parts.sorted { $0.0 < $1.0 }.flatMap { $0.1 }
        }
    }

    private static func option(from s: StremioStream, addon: String) -> StreamOption? {
        guard let raw = s.url, let url = URL(string: raw),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        let headline = (s.name ?? addon).replacingOccurrences(of: "\n", with: " ")
        let detail = (s.title ?? s.description ?? "").replacingOccurrences(of: "\n", with: " – ")
        return StreamOption(addonName: addon, headline: headline, detail: detail,
                            url: url, headers: s.behaviorHints?.proxyHeaders?.request ?? [:])
    }

    // MARK: Helfer

    static func url(_ s: String?) -> URL? { s.flatMap { URL(string: $0) } }

    static func pathEncode(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? s
    }

    static func queryEncode(_ s: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
}
