import Foundation

// MARK: - JSON-Modelle

struct PlexResponse: Decodable {
    struct Container: Decodable {
        let Metadata: [PlexMeta]?
        let Directory: [PlexDirectory]?
        let Hub: [PlexHub]?
    }
    let MediaContainer: Container
}

struct PlexMeta: Decodable {
    let ratingKey: String
    let type: String
    let title: String
    let summary: String?
    let year: Int?
    let thumb: String?
    let art: String?
    let duration: Int?
    let viewOffset: Int?
    let index: Int?
    let parentIndex: Int?
    let grandparentTitle: String?
    let grandparentThumb: String?
    let Media: [PlexMedia]?
}

struct PlexMedia: Decodable {
    let container: String?
    let videoCodec: String?
    let Part: [PlexPart]?
}

struct PlexPart: Decodable {
    let key: String
    let container: String?
}

struct PlexDirectory: Decodable {
    let key: String
    let title: String
    let type: String?
}

struct PlexHub: Decodable {
    let title: String?
    let Metadata: [PlexMeta]?
}

struct PlexConnection: Hashable {
    let uri: URL
    let local: Bool
    let relay: Bool
}

struct PlexServer: Identifiable, Hashable {
    let id: String
    let name: String
    let token: String
    let connections: [PlexConnection]
}

extension URLRequest {
    mutating func apply(_ headers: [String: String]) {
        for (key, value) in headers { setValue(value, forHTTPHeaderField: key) }
    }
}

// MARK: - Anmeldung über plex.tv/link

enum PlexAuth {
    static func headers(clientID: String, token: String? = nil) -> [String: String] {
        var h = [
            "Accept": "application/json",
            "X-Plex-Client-Identifier": clientID,
            "X-Plex-Product": "Lumen",
            "X-Plex-Version": "1.0",
            "X-Plex-Platform": "tvOS",
            "X-Plex-Device": "Apple TV",
            "X-Plex-Device-Name": "Lumen"
        ]
        if let token { h["X-Plex-Token"] = token }
        return h
    }

    struct Pin: Decodable {
        let id: Int
        let code: String
        let authToken: String?
    }

    static func createPin(clientID: String) async throws -> Pin {
        var req = URLRequest(url: URL(string: "https://plex.tv/api/v2/pins?strong=false")!)
        req.httpMethod = "POST"
        req.apply(headers(clientID: clientID))
        let (data, _) = try await URLSession.shared.data(for: req)
        return try JSONDecoder().decode(Pin.self, from: data)
    }

    /// Gibt den Konto-Token zurück, sobald der Code auf plex.tv/link bestätigt wurde.
    static func checkPin(id: Int, clientID: String) async throws -> String? {
        var req = URLRequest(url: URL(string: "https://plex.tv/api/v2/pins/\(id)")!)
        req.apply(headers(clientID: clientID))
        let (data, _) = try await URLSession.shared.data(for: req)
        return try JSONDecoder().decode(Pin.self, from: data).authToken
    }

    private struct Device: Decodable {
        struct Conn: Decodable { let uri: String; let local: Bool?; let relay: Bool? }
        let name: String
        let provides: String?
        let accessToken: String?
        let clientIdentifier: String
        let connections: [Conn]?
    }

    static func servers(token: String, clientID: String) async throws -> [PlexServer] {
        var comps = URLComponents(string: "https://plex.tv/api/v2/resources")!
        comps.queryItems = [URLQueryItem(name: "includeHttps", value: "1"),
                            URLQueryItem(name: "includeRelay", value: "1")]
        var req = URLRequest(url: comps.url!)
        req.apply(headers(clientID: clientID, token: token))
        let (data, _) = try await URLSession.shared.data(for: req)
        let devices = try JSONDecoder().decode([Device].self, from: data)
        return devices
            .filter { ($0.provides ?? "").contains("server") }
            .map { d in
                PlexServer(
                    id: d.clientIdentifier,
                    name: d.name,
                    token: d.accessToken ?? token,
                    connections: (d.connections ?? []).compactMap { c in
                        URL(string: c.uri).map { PlexConnection(uri: $0, local: c.local ?? false, relay: c.relay ?? false) }
                    }
                )
            }
    }

    /// Probiert die Verbindungen der Reihe nach (lokal, dann extern, dann Relay) und nimmt die erste erreichbare.
    static func bestConnection(for server: PlexServer, clientID: String) async -> URL? {
        func rank(_ c: PlexConnection) -> Int { c.relay ? 2 : (c.local ? 0 : 1) }
        for c in server.connections.sorted(by: { rank($0) < rank($1) }) {
            var req = URLRequest(url: c.uri.appendingPathComponent("identity"))
            req.timeoutInterval = 4
            req.apply(headers(clientID: clientID, token: server.token))
            if let (_, resp) = try? await URLSession.shared.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200 {
                return c.uri
            }
        }
        return nil
    }
}

// MARK: - Server-Client

struct PlexClient {
    let serverURL: URL
    let token: String
    let clientID: String
    private let sessionID = UUID().uuidString

    struct Playback {
        let url: URL
        let playerStart: Double   // Sekunden, ab denen der Player selbst springen soll
        let timeBase: Double      // Sekunden, die zur Player-Zeit addiert werden (bei Transcode-Offset)
    }

    // MARK: URLs

    private func url(_ path: String, _ query: [URLQueryItem] = [], withToken: Bool = false) -> URL {
        var c = URLComponents(url: serverURL, resolvingAgainstBaseURL: false)!
        c.path = path
        var items = query
        if withToken { items.append(URLQueryItem(name: "X-Plex-Token", value: token)) }
        c.queryItems = items.isEmpty ? nil : items
        return c.url!
    }

    /// Verkleinertes Bild über den Plex-Transcoder (spart Speicher und lädt schneller).
    func image(_ path: String?, width: Int, height: Int) -> URL? {
        guard let path else { return nil }
        return url("/photo/:/transcode", [
            URLQueryItem(name: "width", value: String(width)),
            URLQueryItem(name: "height", value: String(height)),
            URLQueryItem(name: "minSize", value: "1"),
            URLQueryItem(name: "upscale", value: "1"),
            URLQueryItem(name: "url", value: path)
        ], withToken: true)
    }

    private func get(_ path: String, _ query: [URLQueryItem] = []) async throws -> PlexResponse.Container {
        var req = URLRequest(url: url(path, query))
        req.timeoutInterval = 20
        req.apply(PlexAuth.headers(clientID: clientID, token: token))
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(PlexResponse.self, from: data).MediaContainer
    }

    // MARK: Inhalte

    func libraries() async throws -> [PlexDirectory] {
        let dirs = try await get("/library/sections").Directory ?? []
        return dirs.filter { $0.type == "movie" || $0.type == "show" }
    }

    func onDeck() async throws -> [PlexMeta] {
        try await get("/library/onDeck").Metadata ?? []
    }

    func recentlyAdded(section: String) async throws -> [PlexMeta] {
        try await get("/library/sections/\(section)/all", [
            URLQueryItem(name: "sort", value: "addedAt:desc"),
            URLQueryItem(name: "X-Plex-Container-Start", value: "0"),
            URLQueryItem(name: "X-Plex-Container-Size", value: "30")
        ]).Metadata ?? []
    }

    func metadata(_ ratingKey: String) async throws -> PlexMeta? {
        try await get("/library/metadata/\(ratingKey)").Metadata?.first
    }

    func episodes(show ratingKey: String) async throws -> [PlexMeta] {
        try await get("/library/metadata/\(ratingKey)/allLeaves").Metadata ?? []
    }

    func search(_ query: String) async throws -> [PlexMeta] {
        let c = try await get("/hubs/search", [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "limit", value: "20")
        ])
        return (c.Hub ?? []).flatMap { $0.Metadata ?? [] }.filter { $0.type == "movie" || $0.type == "show" }
    }

    func mediaItem(_ m: PlexMeta) -> MediaItem {
        let isEpisode = m.type == "episode"
        let title = isEpisode ? [m.grandparentTitle, m.title].compactMap { $0 }.joined(separator: " – ") : m.title
        let posterPath = isEpisode ? (m.grandparentThumb ?? m.thumb) : m.thumb
        return MediaItem(
            id: "plex:\(m.ratingKey)",
            title: title,
            year: m.year.map(String.init),
            overview: m.summary,
            poster: image(posterPath, width: 400, height: 600),
            backdrop: image(m.art, width: 1920, height: 1080),
            kind: MediaKind(plex: m.type),
            source: .plex(ratingKey: m.ratingKey)
        )
    }

    // MARK: Wiedergabe

    /// MP4/MOV mit H.264 wird direkt abgespielt, alles andere als HLS-Transcode (AVPlayer kann kein MKV).
    func playback(for m: PlexMeta, startAt: Double) -> Playback? {
        let media = m.Media?.first
        if let part = media?.Part?.first {
            let container = (part.container ?? media?.container ?? "").lowercased()
            if ["mp4", "m4v", "mov"].contains(container), media?.videoCodec == "h264" {
                return Playback(url: url(part.key, [], withToken: true), playerStart: startAt, timeBase: 0)
            }
        }
        let query: [URLQueryItem] = [
            .init(name: "path", value: "/library/metadata/\(m.ratingKey)"),
            .init(name: "mediaIndex", value: "0"),
            .init(name: "partIndex", value: "0"),
            .init(name: "protocol", value: "hls"),
            .init(name: "fastSeek", value: "1"),
            .init(name: "directPlay", value: "0"),
            .init(name: "directStream", value: "1"),
            .init(name: "videoQuality", value: "100"),
            .init(name: "maxVideoBitrate", value: "40000"),
            .init(name: "offset", value: String(Int(startAt))),
            .init(name: "session", value: sessionID),
            .init(name: "X-Plex-Client-Identifier", value: clientID),
            .init(name: "X-Plex-Product", value: "Lumen"),
            .init(name: "X-Plex-Platform", value: "tvOS")
        ]
        return Playback(url: url("/video/:/transcode/universal/start.m3u8", query, withToken: true),
                        playerStart: 0, timeBase: startAt)
    }

    func reportTimeline(ratingKey: String, seconds: Double, duration: Double) async {
        let query: [URLQueryItem] = [
            .init(name: "ratingKey", value: ratingKey),
            .init(name: "key", value: "/library/metadata/\(ratingKey)"),
            .init(name: "state", value: "playing"),
            .init(name: "time", value: String(Int(seconds * 1000))),
            .init(name: "duration", value: String(Int(duration * 1000)))
        ]
        var req = URLRequest(url: url("/:/timeline", query))
        req.apply(PlexAuth.headers(clientID: clientID, token: token))
        _ = try? await URLSession.shared.data(for: req)
    }

    func markWatched(ratingKey: String) async {
        let query: [URLQueryItem] = [
            .init(name: "key", value: ratingKey),
            .init(name: "identifier", value: "com.plexapp.plugins.library")
        ]
        var req = URLRequest(url: url("/:/scrobble", query))
        req.apply(PlexAuth.headers(clientID: clientID, token: token))
        _ = try? await URLSession.shared.data(for: req)
    }
}
