import Foundation

actor LyricsService {
    private var cache: [String: LyricsResult] = [:]
    private var cacheOrder: [String] = []
    private let maxCacheEntries = 80
    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 7
        self.session = URLSession(configuration: cfg)
    }

    private func cacheKey(uri: String, title: String, artist: String) -> String {
        "\(uri)||\(artist.lowercased())||\(title.lowercased())"
    }

    func clearCache() {
        cache.removeAll()
        cacheOrder.removeAll()
    }

    private func store(_ result: LyricsResult, for key: String) {
        guard result.found else { return }
        cache[key] = result
        cacheOrder.removeAll { $0 == key }
        cacheOrder.append(key)
        while cacheOrder.count > maxCacheEntries {
            let oldest = cacheOrder.removeFirst()
            cache.removeValue(forKey: oldest)
        }
    }

    func setManualSelection(_ candidate: LyricsCandidate, uri: String, title: String, artist: String) -> LyricsResult {
        let key = cacheKey(uri: uri, title: title, artist: artist)
        let lines = candidate.wordLines.isEmpty
            ? LyricsParser.parseLRC(candidate.syncedLRC, fallbackDuration: candidate.duration)
            : candidate.wordLines
        let plain = candidate.plainLyrics.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let res = LyricsResult(
            found: !lines.isEmpty || !plain.isEmpty,
            synced: !lines.isEmpty,
            wordSynced: candidate.wordSynced,
            lines: lines,
            plainLines: plain.isEmpty ? lines.map(\.text) : plain,
            rawLRC: candidate.syncedLRC,
            songParts: candidate.songParts,
            source: candidate.source,
            title: candidate.title.isEmpty ? title : candidate.title,
            artist: candidate.artist.isEmpty ? artist : candidate.artist,
            album: candidate.album,
            instrumental: false
        )
        store(res, for: key)
        return res
    }

    // MARK: - Multi-Source Cascade

    func fetchLyrics(
        title: String,
        artist: String,
        album: String,
        duration: Double,
        uri: String,
        maSyncedLRC: String?,
        maPlainLyrics: String?,
        force: Bool = false
    ) async -> LyricsResult {
        let key = cacheKey(uri: uri, title: title, artist: artist)
        if !force, let cached = cache[key] {
            return cached
        }

        let (cleanTitle, cleanArtist) = Self.cleanQuery(title: title, artist: artist)
        async let lpTask = fetchLyricsPlus(title: cleanTitle, artist: cleanArtist, album: album, duration: duration)

        // 1. Music Assistant synced LRC (keep exact timing unless LyricsPlus aligns cleanly!)
        if let maLRC = maSyncedLRC, !maLRC.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsed = LyricsParser.parseLRC(maLRC, fallbackDuration: duration)
            if !parsed.isEmpty {
                if let lp = await lpTask, lp.wordSynced,
                   let aligned = LyricsParser.align(lyricsPlus: lp, toReferenceLRC: maLRC, songDuration: duration) {
                    store(aligned, for: key)
                    return aligned
                }
                let res = LyricsResult(
                    found: true,
                    synced: true,
                    wordSynced: parsed.contains { !$0.words.isEmpty },
                    lines: parsed,
                    plainLines: parsed.map(\.text),
                    rawLRC: maLRC,
                    songParts: [],
                    source: "Music Assistant",
                    title: cleanTitle,
                    artist: artist,
                    album: album,
                    instrumental: false,
                    duration: duration
                )
                store(res, for: key)
                return res
            }
        }

        // 2. Fetch LRCLIB & search in parallel with LyricsPlus so we can verify/align timestamps
        async let lrcExactTask = fetchLRCLIBGet(title: cleanTitle, artist: cleanArtist, duration: duration)
        let query = "\(cleanArtist) \(cleanTitle)".trimmingCharacters(in: .whitespaces)
        async let candsTask = searchCandidates(query: query, duration: duration)

        let lp = await lpTask
        let lrcExact = await lrcExactTask
        let cands = await candsTask

        let refLRC: String? = {
            if let lrcExact, lrcExact.synced, !lrcExact.rawLRC.isEmpty { return lrcExact.rawLRC }
            if let topSynced = cands.first(where: { $0.synced && !$0.syncedLRC.isEmpty }) { return topSynced.syncedLRC }
            return nil
        }()

        if let lp, let refLRC {
            if let aligned = LyricsParser.align(lyricsPlus: lp, toReferenceLRC: refLRC, songDuration: duration) {
                store(aligned, for: key)
                return aligned
            }
            // Reject drifted/mismatched LyricsPlus and use exact duration-matched LRC instead!
        }

        if let lrcExact, lrcExact.synced {
            store(lrcExact, for: key)
            return lrcExact
        }
        if let topSynced = cands.first(where: { $0.synced && !$0.syncedLRC.isEmpty }) {
            let res = setManualSelection(topSynced, uri: uri, title: title, artist: artist)
            if res.found { return res }
        }
        if let lp, lp.isDurationPlausible(for: duration) {
            store(lp, for: key)
            return lp
        }

        // 5. Plain fallbacks: MA plain -> LRCLIB plain -> Karalyr plain -> Lyrics.ovh
        if let maPlain = maPlainLyrics, !maPlain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let lines = maPlain.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            let res = LyricsResult(
                found: true, synced: false, wordSynced: false,
                lines: [], plainLines: lines, rawLRC: "", songParts: [],
                source: "Music Assistant", title: cleanTitle, artist: artist, album: album, instrumental: false
            )
            store(res, for: key)
            return res
        }

        if let lrcExact, lrcExact.found {
            store(lrcExact, for: key)
            return lrcExact
        }

        if let topPlain = cands.first(where: { !$0.plainLyrics.isEmpty }) {
            let res = setManualSelection(topPlain, uri: uri, title: title, artist: artist)
            if res.found { return res }
        }

        if !cleanArtist.isEmpty && !cleanTitle.isEmpty,
           let ovh = await fetchLyricsOVH(title: cleanTitle, artist: cleanArtist) {
            store(ovh, for: key)
            return ovh
        }

        return .empty
    }

    // MARK: - Search Candidates

    func searchCandidates(query: String, duration: Double = 0) async -> [LyricsCandidate] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }

        async let lrcTask = searchLRCLIB(query: q)
        async let karaTask = searchKaralyr(query: q)
        var all = await (lrcTask + karaTask)

        all.sort { lhs, rhs in
            if lhs.synced != rhs.synced { return lhs.synced && !rhs.synced }
            if duration > 10 {
                let dl = lhs.duration > 10 ? abs(lhs.duration - duration) : 90
                let dr = rhs.duration > 10 ? abs(rhs.duration - duration) : 90
                return dl < dr
            }
            return false
        }
        return Array(all.prefix(16))
    }

    // MARK: - Providers

    private func fetchLyricsPlus(title: String, artist: String, album: String, duration: Double) async -> LyricsResult? {
        guard !title.isEmpty else { return nil }
        var comps = URLComponents(string: "https://lyricsplus.binimum.org/v2/lyrics/get")
        var items = [
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "artist", value: artist),
        ]
        if !album.isEmpty { items.append(URLQueryItem(name: "album", value: album)) }
        if duration > 10 { items.append(URLQueryItem(name: "duration", value: String(Int(round(duration))))) }
        comps?.queryItems = items
        guard let url = comps?.url else { return nil }
        guard let (data, resp) = try? await session.data(from: url),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return nil
        }
        return LyricsParser.parseLyricsPlus(json: json, fallbackTitle: title, fallbackArtist: artist)
    }

    private func fetchLRCLIBGet(title: String, artist: String, duration: Double) async -> LyricsResult? {
        var comps = URLComponents(string: "https://lrclib.net/api/get")
        var items = [URLQueryItem(name: "track_name", value: title)]
        if !artist.isEmpty { items.append(URLQueryItem(name: "artist_name", value: artist)) }
        if duration > 10 { items.append(URLQueryItem(name: "duration", value: String(Int(round(duration))))) }
        comps?.queryItems = items
        guard let url = comps?.url else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 6)
        req.setValue("MusicAssistant-iOS/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return nil
        }
        let synced = json["syncedLyrics"]?.stringValue ?? ""
        let plain = json["plainLyrics"]?.stringValue ?? ""
        if !synced.isEmpty {
            let lines = LyricsParser.parseLRC(synced, fallbackDuration: duration)
            if !lines.isEmpty {
                return LyricsResult(
                    found: true, synced: true, wordSynced: lines.contains { !$0.words.isEmpty },
                    lines: lines, plainLines: lines.map(\.text), rawLRC: synced, songParts: [],
                    source: "LRCLIB",
                    title: json["trackName"]?.stringValue ?? title,
                    artist: json["artistName"]?.stringValue ?? artist,
                    album: json["albumName"]?.stringValue ?? "",
                    instrumental: json["instrumental"]?.boolValue ?? false
                )
            }
        }
        if !plain.isEmpty {
            let pl = plain.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            return LyricsResult(
                found: true, synced: false, wordSynced: false,
                lines: [], plainLines: pl, rawLRC: "", songParts: [],
                source: "LRCLIB",
                title: json["trackName"]?.stringValue ?? title,
                artist: json["artistName"]?.stringValue ?? artist,
                album: json["albumName"]?.stringValue ?? "",
                instrumental: false
            )
        }
        return nil
    }

    private func searchLRCLIB(query: String) async -> [LyricsCandidate] {
        var comps = URLComponents(string: "https://lrclib.net/api/search")
        comps?.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url, timeoutInterval: 6)
        req.setValue("MusicAssistant-iOS/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONDecoder().decode(JSONValue.self, from: data),
              let arr = json.arrayValue else {
            return []
        }
        return arr.prefix(10).compactMap { item in
            let sLrc = item["syncedLyrics"]?.stringValue ?? ""
            let pLrc = item["plainLyrics"]?.stringValue ?? ""
            guard !sLrc.isEmpty || !pLrc.isEmpty else { return nil }
            let preview = Self.makePreview(from: sLrc.isEmpty ? pLrc : sLrc)
            return LyricsCandidate(
                id: "lrc_\(item["id"]?.intValue.map(String.init) ?? UUID().uuidString)",
                source: "LRCLIB",
                title: item["trackName"]?.stringValue ?? "",
                artist: item["artistName"]?.stringValue ?? "",
                album: item["albumName"]?.stringValue ?? "",
                duration: item["duration"]?.doubleValue ?? 0,
                synced: !sLrc.isEmpty,
                wordSynced: sLrc.contains("<") && sLrc.contains(">"),
                syncedLRC: sLrc,
                plainLyrics: pLrc,
                wordLines: [],
                songParts: [],
                preview: preview
            )
        }
    }

    private func searchKaralyr(query: String) async -> [LyricsCandidate] {
        // Use www.karalyr.com directly to avoid the 308 redirect from apex domain.
        var comps = URLComponents(string: "https://www.karalyr.com/api/search")
        comps?.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let url = comps?.url else { return [] }
        guard let (data, resp) = try? await session.data(from: url),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return []
        }
        let arr = json.arrayValue ?? json["results"]?.arrayValue ?? json["data"]?.arrayValue ?? []
        return arr.prefix(8).compactMap { item in
            let sLrc = item["syncedLyrics"]?.stringValue ?? item["lrc"]?.stringValue ?? ""
            let pLrc = item["plainLyrics"]?.stringValue ?? item["lyrics"]?.stringValue ?? ""
            guard !sLrc.isEmpty || !pLrc.isEmpty else { return nil }
            return LyricsCandidate(
                id: "kara_\(item["id"]?.stringValue ?? item["id"]?.intValue.map(String.init) ?? UUID().uuidString)",
                source: "Karalyr",
                title: item["trackName"]?.stringValue ?? item["title"]?.stringValue ?? "",
                artist: item["artistName"]?.stringValue ?? item["artist"]?.stringValue ?? "",
                album: item["albumName"]?.stringValue ?? item["album"]?.stringValue ?? "",
                duration: item["duration"]?.doubleValue ?? 0,
                synced: !sLrc.isEmpty,
                wordSynced: false,
                syncedLRC: sLrc,
                plainLyrics: pLrc,
                wordLines: [],
                songParts: [],
                preview: Self.makePreview(from: sLrc.isEmpty ? pLrc : sLrc)
            )
        }
    }

    private func fetchLyricsOVH(title: String, artist: String) async -> LyricsResult? {
        guard let encA = artist.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let encT = title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://api.lyrics.ovh/v1/\(encA)/\(encT)") else {
            return nil
        }
        guard let (data, resp) = try? await session.data(from: url),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONDecoder().decode(JSONValue.self, from: data),
              let raw = json["lyrics"]?.stringValue, !raw.isEmpty else {
            return nil
        }
        let lines = raw.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        return LyricsResult(
            found: true, synced: false, wordSynced: false,
            lines: [], plainLines: lines, rawLRC: "", songParts: [],
            source: "Lyrics.ovh", title: title, artist: artist, album: "", instrumental: false
        )
    }

    // MARK: - Helpers

    private static func makePreview(from raw: String) -> String {
        let stripped = raw.replacingOccurrences(of: #"\[[^\]]+\]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "\n", with: " • ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(stripped.prefix(96))
    }

    static func cleanQuery(title: String, artist: String) -> (title: String, artist: String) {
        var t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var a = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = t.range(of: " - ") {
            let left = String(t[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let right = String(t[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if a.isEmpty || a.lowercased().contains(left.lowercased().split(separator: "/").first ?? "") {
                t = right
                if a.isEmpty { a = left }
            }
        }
        let cleanTitle = t.replacingOccurrences(
            of: #"\s*[\(\[](?:feat\.?|ft\.?|remaster|reissue|deluxe|live|radio|single|edit|version|mono|stereo|explicit).*?[\)\]]"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        ).replacingOccurrences(
            of: #"\s+-\s+(?:radio|single|remaster|reissue|live|acoustic|club|extended).*?$"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        ).trimmingCharacters(in: .whitespacesAndNewlines)

        let primaryArtist = a.components(separatedBy: CharacterSet(charactersIn: ",&/")).first?
            .replacingOccurrences(of: #"\s+(?:feat\.?|ft\.?).*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? a

        return (cleanTitle.isEmpty ? t : cleanTitle, primaryArtist.isEmpty ? a : primaryArtist)
    }
}
