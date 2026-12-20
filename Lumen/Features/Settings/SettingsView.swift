import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var removal: Removal?

    enum Removal: Identifiable {
        case addon(String)
        case iptv(UUID)
        case plex

        var id: String {
            switch self {
            case .addon(let base): return "addon-\(base)"
            case .iptv(let id): return "iptv-\(id)"
            case .plex: return "plex"
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Stremio-Addons") {
                    ForEach(store.addons) { addon in
                        Button { removal = .addon(addon.base) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(addon.manifest.name)
                                    Text(addon.base).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                                }
                                Spacer()
                                Text(addon.manifest.version ?? "").foregroundStyle(Theme.muted)
                            }
                        }
                    }
                    NavigationLink("Addon hinzufügen") { AddAddonView() }
                }

                Section("Plex") {
                    if let plex = store.plex {
                        Button { removal = .plex } label: {
                            HStack {
                                Text(plex.serverName)
                                Spacer()
                                Text("Verbunden").foregroundStyle(Theme.accent)
                            }
                        }
                    } else {
                        NavigationLink("Mit Plex anmelden") { PlexLinkView() }
                    }
                }

                Section("Live-TV") {
                    ForEach(store.iptv) { source in
                        Button { removal = .iptv(source.id) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(source.name)
                                Text(source.epg == nil ? "Ohne Programmführer" : "Mit Programmführer")
                                    .font(.caption).foregroundStyle(Theme.muted)
                            }
                        }
                    }
                    NavigationLink("Playlist hinzufügen") { AddIPTVView() }
                }

                Section("Info") {
                    Text("Lumen ist ein privater Player. Die App liefert keine Inhalte mit; sie spielt nur Quellen ab, die du selbst einträgst und nutzen darfst.")
                        .font(.callout).foregroundStyle(Theme.muted)
                }
            }
            .screenBackground()
            #if !os(tvOS)
        .scrollContentBackground(.hidden)
#endif
            .confirmationDialog(
                "Quelle entfernen?",
                isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
                titleVisibility: .visible,
                presenting: removal
            ) { target in
                Button("Entfernen", role: .destructive) { apply(target) }
                Button("Abbrechen", role: .cancel) {}
            }
        }
    }

    private func apply(_ target: Removal) {
        switch target {
        case .addon(let base): store.addons.removeAll { $0.base == base }
        case .iptv(let id): store.iptv.removeAll { $0.id == id }
        case .plex: store.plex = nil
        }
    }
}

// MARK: - Stremio-Addon hinzufügen

struct AddAddonView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var status: String?
    @State private var busy = false

    var body: some View {
        List {
            Section("Adresse des Addons") {
                TextField("https://…/manifest.json", text: $input)
                    .autocorrectionDisabled()
                Button(busy ? "Lade …" : "Hinzufügen") { Task { await add() } }
                    .disabled(busy || input.isEmpty)
            }
            if let status {
                Section { Text(status).foregroundStyle(Theme.muted) }
            }
        }
        .screenBackground()
      #if !os(tvOS)
        .scrollContentBackground(.hidden)
#endif
    }

    private func add() async {
        busy = true
        status = nil
        defer { busy = false }
        do {
            let addon = try await StremioClient.loadManifest(input)
            if !store.addons.contains(where: { $0.base == addon.base }) { store.addons.append(addon) }
            dismiss()
        } catch {
            status = "Das Addon konnte nicht geladen werden. Prüfe die Adresse (manifest.json)."
        }
    }
}

// MARK: - IPTV hinzufügen

struct AddIPTVView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    enum Mode: String, CaseIterable, Identifiable {
        case m3u = "M3U-Link"
        case xtream = "Xtream"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .m3u
    @State private var name = ""
    @State private var m3u = ""
    @State private var epg = ""
    @State private var host = ""
    @State private var user = ""
    @State private var password = ""

    private var canSave: Bool {
        switch mode {
        case .m3u: return !m3u.isEmpty
        case .xtream: return !host.isEmpty && !user.isEmpty && !password.isEmpty
        }
    }

    var body: some View {
        List {
            Section {
                Picker("Art", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                TextField("Name (optional)", text: $name).autocorrectionDisabled()
            }

            switch mode {
            case .m3u:
                Section("Playlist") {
                    TextField("M3U-Adresse", text: $m3u).autocorrectionDisabled()
                    TextField("XMLTV-Programmführer (optional)", text: $epg).autocorrectionDisabled()
                }
            case .xtream:
                Section("Zugang") {
                    TextField("Server, z. B. http://host:8080", text: $host).autocorrectionDisabled()
                    TextField("Benutzername", text: $user).autocorrectionDisabled()
                    SecureField("Passwort", text: $password)
                }
            }

            Section {
                Button("Speichern") { save() }.disabled(!canSave)
            }
        }
        .screenBackground()
        #if !os(tvOS)
        .scrollContentBackground(.hidden)
#endif
    }

    private func save() {
        let label = name.isEmpty ? "Playlist \(store.iptv.count + 1)" : name
        switch mode {
        case .m3u:
            store.iptv.append(.init(name: label, m3u: m3u.trimmingCharacters(in: .whitespacesAndNewlines),
                                    epg: epg.isEmpty ? nil : epg.trimmingCharacters(in: .whitespacesAndNewlines)))
        case .xtream:
            store.iptv.append(.xtream(name: label, host: host, user: user, password: password))
        }
        dismiss()
    }
}

// MARK: - Plex-Anmeldung

@MainActor
final class PlexLinkModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case waiting(code: String)
        case choosing
        case connecting
        case failed(String)
    }

    @Published var phase: Phase = .idle
    @Published var servers: [PlexServer] = []
    private var accountToken: String?
    private var task: Task<Void, Never>?

    func start(store: AppStore) {
        task?.cancel()
        task = Task {
            do {
                let pin = try await PlexAuth.createPin(clientID: store.clientID)
                phase = .waiting(code: pin.code)
                let deadline = Date().addingTimeInterval(300)
                while Date() < deadline {
                    try await Task.sleep(nanoseconds: 2_000_000_000)
                    guard let token = try await PlexAuth.checkPin(id: pin.id, clientID: store.clientID) else { continue }
                    accountToken = token
                    let found = try await PlexAuth.servers(token: token, clientID: store.clientID)
                    servers = found
                    switch found.count {
                    case 0: phase = .failed("Auf deinem Plex-Konto wurde kein Server gefunden.")
                    case 1: await choose(found[0], store: store)
                    default: phase = .choosing
                    }
                    return
                }
                phase = .failed("Die Anmeldung ist abgelaufen. Bitte starte sie neu.")
            } catch is CancellationError {
                // Ansicht wurde verlassen.
            } catch {
                phase = .failed("Anmeldung fehlgeschlagen: \(error.localizedDescription)")
            }
        }
    }

    func choose(_ server: PlexServer, store: AppStore) async {
        phase = .connecting
        guard let url = await PlexAuth.bestConnection(for: server, clientID: store.clientID) else {
            phase = .failed("„\(server.name)“ ist nicht erreichbar.")
            return
        }
        store.plex = AppStore.PlexAccount(token: accountToken ?? server.token,
                                          serverName: server.name,
                                          serverURL: url.absoluteString,
                                          serverToken: server.token)
        phase = .idle
    }

    func cancel() { task?.cancel() }
}

struct PlexLinkView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = PlexLinkModel()

    var body: some View {
        VStack(spacing: 28) {
            switch model.phase {
            case .idle:
                if store.plex != nil {
                    Text("Verbunden").font(Theme.title(48))
                    Button("Fertig") { dismiss() }.buttonStyle(PillButtonStyle())
                } else {
                    Text("Mit Plex anmelden").font(Theme.title(48))
                    Text("Du bekommst einen Code, den du am Handy oder Computer eingibst.")
                        .foregroundStyle(Theme.muted)
                    Button("Code anfordern") { model.start(store: store) }.buttonStyle(PillButtonStyle())
                }
            case .waiting(let code):
                Text("Öffne plex.tv/link und gib diesen Code ein").foregroundStyle(Theme.muted)
                Text(code)
                    .font(.system(size: 110, weight: .semibold, design: .serif))
                    .tracking(14)
                    .foregroundStyle(Theme.accent)
                ProgressView()
            case .choosing:
                Text("Server wählen").font(Theme.title(48))
                ForEach(model.servers) { server in
                    Button(server.name) { Task { await model.choose(server, store: store) } }
                        .buttonStyle(PillButtonStyle())
                }
            case .connecting:
                ProgressView("Verbinde …")
            case .failed(let message):
                Text(message).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                Button("Erneut versuchen") { model.start(store: store) }.buttonStyle(PillButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .screenBackground()
        .onChange(of: store.plex) { _, newValue in
            if newValue != nil { dismiss() }
        }
        .onDisappear { model.cancel() }
    }
}
