import Foundation
import SwiftUI

/// Hält alle Quellen des Nutzers (Stremio-Addons, IPTV, Plex) und speichert sie lokal.
@MainActor
final class AppStore: ObservableObject {
    struct InstalledAddon: Codable, Identifiable, Hashable {
        let base: String
        let manifest: StremioManifest
        var id: String { base }
    }

    struct IPTVSource: Codable, Identifiable, Hashable {
        var id = UUID()
        var name: String
        var m3u: String
        var epg: String?
    }

    struct PlexAccount: Codable, Hashable {
        var token: String
        var serverName: String
        var serverURL: String
        var serverToken: String
    }

    @Published var addons: [InstalledAddon] { didSet { persist() } }
    @Published var iptv: [IPTVSource] { didSet { persist() } }
    @Published var plex: PlexAccount? { didSet { persist() } }
    @Published private(set) var positions: [String: Double]

    let clientID: String

    private struct Snapshot: Codable {
        var addons: [InstalledAddon]
        var iptv: [IPTVSource]
        var plex: PlexAccount?
    }

    init() {
        let d = UserDefaults.standard
        if let id = d.string(forKey: "lumen.clientID") {
            clientID = id
        } else {
            let id = UUID().uuidString
            d.set(id, forKey: "lumen.clientID")
            clientID = id
        }
        let snap = d.data(forKey: "lumen.state").flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
        addons = snap?.addons ?? []
        iptv = snap?.iptv ?? []
        plex = snap?.plex
        positions = d.data(forKey: "lumen.positions")
            .flatMap { try? JSONDecoder().decode([String: Double].self, from: $0) } ?? [:]
    }

    // MARK: Abgeleitete Werte

    var plexClient: PlexClient? {
        guard let p = plex, let url = URL(string: p.serverURL) else { return nil }
        return PlexClient(serverURL: url, token: p.serverToken, clientID: clientID)
    }

    var hasSources: Bool { !addons.isEmpty || plex != nil }
    var homeSignature: String { addons.map(\.base).joined(separator: ",") + "|" + (plex?.serverURL ?? "") }
    var iptvSignature: String { iptv.map { $0.m3u + ($0.epg ?? "") }.joined(separator: ",") }

    // MARK: Wiedergabeposition

    func setPosition(_ key: String, _ position: Double, _ duration: Double) {
        if duration > 0, position / duration > 0.94 {
            positions.removeValue(forKey: key)
        } else if position > 20 {
            positions[key] = position
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(positions), forKey: "lumen.positions")
    }

    // MARK: Speichern

    private func persist() {
        let snap = Snapshot(addons: addons, iptv: iptv, plex: plex)
        UserDefaults.standard.set(try? JSONEncoder().encode(snap), forKey: "lumen.state")
    }
}
