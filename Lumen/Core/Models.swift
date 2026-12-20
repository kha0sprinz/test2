import Foundation

enum MediaKind: String, Codable, Hashable {
    case movie    // alles, was sich direkt abspielen lässt (Film, Plex-Episode, ...)
    case series   // hat Staffeln und Folgen

    init(stremio type: String) { self = type == "series" ? .series : .movie }
    init(plex type: String) { self = type == "show" ? .series : .movie }
}

enum MediaSource: Codable, Hashable {
    case stremio(addonBase: String, type: String, id: String)
    case plex(ratingKey: String)
}

struct MediaItem: Identifiable, Hashable, Codable {
    var id: String
    var title: String
    var year: String?
    var overview: String?
    var poster: URL?
    var backdrop: URL?
    var kind: MediaKind
    var source: MediaSource
}

struct HomeRow: Identifiable {
    let id: String
    let title: String
    var items: [MediaItem]
}

struct Episode: Identifiable, Hashable {
    let id: String          // Stremio: Video-ID, Plex: ratingKey
    let season: Int
    let number: Int
    let title: String
    let overview: String?
    let thumb: URL?
    let resumeSeconds: Double
}

struct StreamOption: Identifiable, Hashable {
    let id = UUID()
    let addonName: String
    let headline: String
    let detail: String
    let url: URL
    let headers: [String: String]
}

struct PlayerRequest: Identifiable {
    let id = UUID()
    let title: String
    let url: URL
    var headers: [String: String] = [:]
    var startAt: Double = 0
    var onProgress: ((_ position: Double, _ duration: Double) -> Void)?
}
