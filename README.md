# Lumen – privater tvOS-Player

Schlichter Apple-TV-Client für **Stremio-Addons**, **Plex** und **IPTV** (M3U, XMLTV, Xtream).
Nur für den Eigengebrauch gedacht. Die App enthält keine Inhalte und keine vorinstallierten Quellen.

## Bauen (Mac mit Xcode 15 oder neuer)

**Variante A – mit XcodeGen (am schnellsten)**

1. `brew install xcodegen`
2. In `project.yml` die Bundle-ID `de.meinname.lumen` auf etwas Eigenes ändern.
3. Im Projektordner: `xcodegen generate`, dann `open Lumen.xcodeproj`.

**Variante B – ohne Zusatzwerkzeug**

1. Xcode → *File → New → Project → tvOS → App*, Name `Lumen`, Interface SwiftUI.
2. Die vorhandene `LumenApp.swift` und `ContentView.swift` löschen.
3. Den Ordner `Lumen/` (alle Unterordner) ins Projekt ziehen, „Create groups“ wählen.
4. Im Target unter *Info* ergänzen:
   `App Transport Security Settings → Allow Arbitrary Loads = YES`
   und `Privacy – Local Network Usage Description` (beliebiger Text).
5. Deployment Target auf tvOS 17.0 stellen.

**Auf den Apple TV bringen**

1. Target *Signing & Capabilities*: dein Apple-Konto als Team wählen.
2. Apple TV und Mac im selben Netz: Xcode → *Window → Devices and Simulators* → Apple TV koppeln.
3. Apple TV als Ziel wählen, Run drücken.

Mit einem kostenlosen Apple-Konto läuft die App 7 Tage und muss dann neu installiert werden.
Mit dem bezahlten Entwicklerkonto (99 $/Jahr) hält sie ein Jahr. Ein App-Icon fehlt noch (Asset-Katalog „App Icon & Top Shelf“ nachrüsten, wenn du eins willst).

## Einrichten

Alles unter **Einstellungen**:

- **Stremio-Addons:** Adresse der `manifest.json` einfügen. Kataloge erscheinen auf der Startseite, die Suche nutzt Addons mit Suchfunktion.
- **Plex:** „Mit Plex anmelden“ zeigt einen Code für plex.tv/link. Danach erscheinen „Weiter schauen“ und „Neu in …“ auf der Startseite.
- **Live-TV:** M3U-Link (optional mit XMLTV-Programmführer, auch `.xml.gz`) oder Xtream-Zugang.

## Was funktioniert und was nicht

- **Stremio-Streams:** abgespielt werden nur direkte HTTP/HLS-Links (z. B. von Debrid- oder Medienserver-Addons). Torrent-Einträge werden ausgeblendet; Torrent-Streaming ist nicht eingebaut.
- **Format-Grenze:** Der System-Player (AVPlayer) kann kein MKV und kein DTS. Plex umgeht das durch Transcoding (HLS). Bei Stremio-Links hängt es vom Format ab. Wenn du MKV direkt abspielen willst, binde MPVKit oder VLCKit anstelle von `PlayerView` ein.
- **IPTV:** HLS (`.m3u8`) läuft gut. Rohe `.ts`-Streams spielt der AVPlayer oft nicht; bei Xtream wird deshalb `output=m3u8` verwendet.
- **Plex-Transcoding** nutzt Standardparameter. Falls ein Server ein Profil verlangt, in `PlexClient.playback(for:startAt:)` anpassen.
- Nicht enthalten: YouTube, Untertitel-Addons, Trakt, Aufnahmen. Der Code ist so gegliedert, dass sich das nachrüsten lässt.

## Aufbau

```
Lumen/
  App/        Einstieg, Tab-Leiste
  Core/       Theme, Datenmodelle, AppStore (Quellen, Positionen)
  Services/   Stremio.swift, Plex.swift, IPTV.swift
  Features/   Home, Detail, Search, LiveTV, Settings, Player
  Components/ Poster, Reihen, Hero, Button-Stile
```

Design: nachtblauer Grund, warmes Weiß, ein bernsteinfarbener Akzent; Überschriften in Serifenschrift, Rest in der Systemschrift.

## Hinweis

Der Code wurde ohne Xcode geschrieben und noch nicht kompiliert. Beim ersten Build sind kleine Korrekturen möglich. Schick mir die Fehlermeldungen, dann beheben wir sie.
