import Foundation

// MARK: - Modelle

struct Channel: Identifiable, Hashable {
    let id: String
    let number: Int
    let name: String
    let logo: URL?
    let group: String
    let url: URL
    let epgID: String?
}

struct Program: Hashable {
    let title: String
    let desc: String?
    let start: Date
    let stop: Date
}

// MARK: - M3U

enum M3UParser {
    private static let attrRegex = try! NSRegularExpression(pattern: #"([A-Za-z0-9_\-]+)="([^"]*)""#)

    static func parse(_ text: String, prefix: String, startNumber: Int) -> [Channel] {
        var result: [Channel] = []
        var pending: (name: String, attrs: [String: String])?
        var number = startNumber

        text.enumerateLines { raw, _ in
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#EXTINF") {
                pending = parseInfo(line)
            } else if line.hasPrefix("#") || line.isEmpty {
                return
            } else if let info = pending, let url = URL(string: line) {
                number += 1
                let attrs = info.attrs
                let group = (attrs["group-title"]).flatMap { $0.isEmpty ? nil : $0 } ?? "Ohne Gruppe"
                let id = attrs["tvg-id"].flatMap { $0.isEmpty ? nil : $0 }
                result.append(Channel(
                    id: "\(prefix)-\(number)",
                    number: number,
                    name: info.name,
                    logo: attrs["tvg-logo"].flatMap { URL(string: $0) },
                    group: group,
                    url: url,
                    epgID: id
                ))
                pending = nil
            }
        }
        return result
    }

    private static func parseInfo(_ line: String) -> (name: String, attrs: [String: String]) {
        let ns = line as NSString
        let matches = attrRegex.matches(in: line, range: NSRange(location: 0, length: ns.length))
        var attrs: [String: String] = [:]
        for m in matches {
            attrs[ns.substring(with: m.range(at: 1)).lowercased()] = ns.substring(with: m.range(at: 2))
        }
        // Der Name steht nach dem ersten Komma hinter dem letzten Attribut.
        let colon = ns.range(of: ":")
        let afterColon = colon.location == NSNotFound ? 0 : colon.location + 1
        let tailStart = matches.last.map { $0.range.location + $0.range.length } ?? afterColon
        let tail = ns.substring(from: min(max(tailStart, 0), ns.length))
        var name = ""
        if let comma = tail.firstIndex(of: ",") {
            name = String(tail[tail.index(after: comma)...]).trimmingCharacters(in: .whitespaces)
        }
        if name.isEmpty { name = attrs["tvg-name"] ?? "Sender" }
        return (name, attrs)
    }
}

// MARK: - XMLTV

enum Gzip {
    /// Entpackt .gz-Daten (Header überspringen, Rest als rohes Deflate lesen). Nicht-gz-Daten kommen unverändert zurück.
    static func decompress(_ input: Data) -> Data? {
        let data = Data(input)
        guard data.count > 18, data[0] == 0x1f, data[1] == 0x8b else { return data }
        let flags = data[3]
        var idx = 10
        if flags & 0x04 != 0 { idx += 2 + Int(data[idx]) + (Int(data[idx + 1]) << 8) }
        if flags & 0x08 != 0 { while idx < data.count, data[idx] != 0 { idx += 1 }; idx += 1 }
        if flags & 0x10 != 0 { while idx < data.count, data[idx] != 0 { idx += 1 }; idx += 1 }
        if flags & 0x02 != 0 { idx += 2 }
        guard idx < data.count - 8 else { return nil }
        let body = data.subdata(in: idx..<(data.count - 8))
        return try? (body as NSData).decompressed(using: .zlib) as Data
    }
}

final class XMLTVParser: NSObject, XMLParserDelegate {
    private(set) var programs: [String: [Program]] = [:]
    private(set) var names: [String: String] = [:]

    private let windowStart = Date().addingTimeInterval(-2 * 3600)
    private let windowEnd = Date().addingTimeInterval(36 * 3600)
    private let withZone: DateFormatter
    private let withoutZone: DateFormatter

    private var text = ""
    private var channelID: String?
    private var current: (channel: String, start: Date, stop: Date)?
    private var title: String?
    private var desc: String?

    override init() {
        func make(_ format: String) -> DateFormatter {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = TimeZone(secondsFromGMT: 0)
            f.dateFormat = format
            return f
        }
        withZone = make("yyyyMMddHHmmss Z")
        withoutZone = make("yyyyMMddHHmmss")
        super.init()
    }

    static func parse(_ data: Data) -> (programs: [String: [Program]], names: [String: String]) {
        let xmlData = Gzip.decompress(data) ?? data
        let delegate = XMLTVParser()
        let parser = XMLParser(data: xmlData)
        parser.delegate = delegate
        parser.parse()
        let sorted = delegate.programs.mapValues { list in list.sorted { $0.start < $1.start } }
        return (sorted, delegate.names)
    }

    private func parseDate(_ s: String) -> Date? {
        withZone.date(from: s) ?? withoutZone.date(from: s)
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        text = ""
        switch elementName {
        case "channel":
            channelID = attributeDict["id"]
        case "programme":
            if let ch = attributeDict["channel"],
               let s = attributeDict["start"].flatMap(parseDate),
               let e = attributeDict["stop"].flatMap(parseDate) {
                current = (ch, s, e)
            } else {
                current = nil
            }
            title = nil
            desc = nil
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "display-name":
            if let id = channelID, !value.isEmpty { names[value.lowercased()] = id }
        case "channel":
            channelID = nil
        case "title":
            if current != nil, title == nil { title = value }
        case "desc":
            if current != nil, desc == nil { desc = value }
        case "programme":
            if let c = current, let t = title, c.stop > windowStart, c.start < windowEnd {
                programs[c.channel, default: []].append(Program(title: t, desc: desc, start: c.start, stop: c.stop))
            }
            current = nil
        default:
            break
        }
    }
}

// MARK: - Xtream-Codes-Hilfe

extension AppStore.IPTVSource {
    /// Baut aus Xtream-Zugangsdaten die M3U- und EPG-Adresse (HLS-Ausgabe, damit der AVPlayer sie versteht).
    static func xtream(name: String, host: String, user: String, password: String) -> AppStore.IPTVSource {
        var h = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if !h.hasPrefix("http") { h = "http://" + h }
        while h.hasSuffix("/") { h.removeLast() }
        let u = user.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? user
        let p = password.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? password
        return AppStore.IPTVSource(
            name: name,
            m3u: "\(h)/get.php?username=\(u)&password=\(p)&type=m3u_plus&output=m3u8",
            epg: "\(h)/xmltv.php?username=\(u)&password=\(p)"
        )
    }
}

// MARK: - Modell für die Live-TV-Ansicht

@MainActor
final class IPTVModel: ObservableObject {
    @Published private(set) var channels: [Channel] = []
    @Published private(set) var groups: [String] = ["Alle"]
    @Published private(set) var isLoading = false
    @Published private(set) var errorText: String?
    @Published private(set) var epgVersion = 0

    private var epg: [String: [Program]] = [:]
    private var epgNames: [String: String] = [:]

    func load(sources: [AppStore.IPTVSource]) async {
        guard !sources.isEmpty else {
            channels = []; groups = ["Alle"]; epg = [:]; epgNames = [:]
            return
        }
        isLoading = true
        errorText = nil
        defer { isLoading = false }

        var all: [Channel] = []
        for source in sources {
            guard let url = URL(string: source.m3u) else { continue }
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                let text = String(decoding: data, as: UTF8.self)
                let offset = all.count
                let prefix = source.id.uuidString
                let parsed = await Task.detached(priority: .userInitiated) {
                    M3UParser.parse(text, prefix: prefix, startNumber: offset)
                }.value
                all += parsed
            } catch {
                errorText = "„\(source.name)“ konnte nicht geladen werden: \(error.localizedDescription)"
            }
        }
        channels = all
        var seen = Set<String>()
        groups = ["Alle"] + all.map(\.group).filter { seen.insert($0).inserted }

        // Programmführer danach laden, damit die Senderliste sofort erscheint.
        var mergedEPG: [String: [Program]] = [:]
        var mergedNames: [String: String] = [:]
        for source in sources {
            guard let raw = source.epg, let url = URL(string: raw) else { continue }
            guard let (data, _) = try? await URLSession.shared.data(from: url) else { continue }
            let parsed = await Task.detached(priority: .utility) { XMLTVParser.parse(data) }.value
            mergedEPG.merge(parsed.programs) { $0 + $1 }
            mergedNames.merge(parsed.names) { a, _ in a }
        }
        epg = mergedEPG
        epgNames = mergedNames
        epgVersion += 1
    }

    func schedule(for channel: Channel) -> [Program]? {
        if let id = channel.epgID, let list = epg[id] { return list }
        if let id = epgNames[channel.name.lowercased()], let list = epg[id] { return list }
        return nil
    }

    func nowNext(_ channel: Channel, at date: Date = Date()) -> (now: Program?, next: Program?) {
        guard let list = schedule(for: channel) else { return (nil, nil) }
        guard let idx = list.firstIndex(where: { $0.start <= date && date < $0.stop }) else {
            return (nil, list.first { $0.start > date })
        }
        return (list[idx], idx + 1 < list.count ? list[idx + 1] : nil)
    }
}
