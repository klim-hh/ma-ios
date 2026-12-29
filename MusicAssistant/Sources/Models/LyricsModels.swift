import Foundation

struct LyricsWord: Codable, Equatable, Hashable {
    let text: String
    let startTime: Double
    let duration: Double

    /// Format expected by the bundled 59-effect Web stage (`wordLines[].words[]`).
    func toStageObject() -> [String: JSONValue] {
        [
            "text": .string(text),
            "t": .double(startTime),
            "dur": .double(max(0.08, duration)),
        ]
    }
}

struct LyricsLine: Codable, Equatable, Identifiable, Hashable {
    let id: UUID
    let startTime: Double
    let endTime: Double
    let text: String
    let words: [LyricsWord]

    init(
        id: UUID = UUID(),
        startTime: Double,
        endTime: Double,
        text: String,
        words: [LyricsWord] = []
    ) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
        self.words = words
    }

    func toStageObject() -> [String: JSONValue] {
        [
            "t": .double(startTime),
            "end": .double(endTime),
            "text": .string(text),
            "words": .array(words.map { .object($0.toStageObject()) }),
        ]
    }
}

struct SongPart: Codable, Equatable, Hashable {
    let name: String
    let startTime: Double
    let endTime: Double

    func toStageObject() -> [String: JSONValue] {
        [
            "name": .string(name),
            "time": .double(startTime),
            "duration": .double(max(0, endTime - startTime)),
        ]
    }
}

struct LyricsResult: Equatable {
    let found: Bool
    let synced: Bool
    let wordSynced: Bool
    let lines: [LyricsLine]
    let plainLines: [String]
    let rawLRC: String
    let songParts: [SongPart]
    let source: String
    let title: String
    let artist: String
    let album: String
    let instrumental: Bool
    var duration: Double = 0

    static let empty = LyricsResult(
        found: false,
        synced: false,
        wordSynced: false,
        lines: [],
        plainLines: [],
        rawLRC: "",
        songParts: [],
        source: "",
        title: "",
        artist: "",
        album: "",
        instrumental: false,
        duration: 0
    )

    var plainText: String {
        plainLines.joined(separator: "\n")
    }

    func isDurationPlausible(for songDuration: Double) -> Bool {
        guard found && synced && !lines.isEmpty else { return false }
        guard songDuration > 30 else { return true }
        if duration > 30 && abs(duration - songDuration) > 6 { return false }
        if let last = lines.last {
            return last.endTime <= songDuration + 8
        }
        return true
    }

    func toStagePayload(songId: String) -> [String: Any] {
        let wordLinesArr: [[String: Any]] = wordSynced
            ? lines.map { line in
                [
                    "t": line.startTime,
                    "end": line.endTime,
                    "text": line.text,
                    "words": line.words.map {
                        [
                            "text": $0.text,
                            "t": $0.startTime,
                            "end": $0.startTime + max(0.08, $0.duration),
                            "dur": max(0.08, $0.duration),
                        ]
                    },
                ]
            }
            : []
        let partsArr: [[String: Any]] = songParts.map { part in
            ["name": part.name, "time": part.startTime, "duration": max(0, part.endTime - part.startTime)]
        }
        return [
            "songId": songId,
            "lrc": rawLRC,
            "wordLines": wordLinesArr,
            "songParts": partsArr,
            "plain": plainText,
            "source": source,
        ]
    }
}

struct LyricsCandidate: Identifiable, Equatable, Hashable {
    let id: String
    let source: String
    let title: String
    let artist: String
    let album: String
    let duration: Double
    let synced: Bool
    let wordSynced: Bool
    let syncedLRC: String
    let plainLyrics: String
    let wordLines: [LyricsLine]
    let songParts: [SongPart]
    let preview: String
}

// MARK: - LRC & LyricsPlus Parsers (with Sync-Alignment & Credit Filtering)

enum LyricsParser {
    private static let lrcTagRegex = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]"#)
    private static let wordTagRegex = try! NSRegularExpression(pattern: #"<(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?>([^<]*)"#)
    private static let creditRegex = try! NSRegularExpression(
        pattern: #"^(?:edition|published by|performed by|lyrics by|composed by|written by|producer|mixing|mastering|arranged by|vocals by|guitar|bass|drums|keyboards)\b|^(?:作词|作曲|编曲|制作人|混音|母带|录音|监制|出品|词\s*[:：]|曲\s*[:：]|lyricist|composer|arranger|mixed by|mastered by)|musikverlag|gema|copyright"#,
        options: [.caseInsensitive]
    )
    private static let lyricPronounRegex = try! NSRegularExpression(
        pattern: #"\b(ich|du|we|you|and|und|the|is|are|was|will|can|dont|don't|im|i'm)\b"#,
        options: [.caseInsensitive]
    )

    static func timestampToSeconds(minutes: String, seconds: String, fraction: String?) -> Double {
        let m = Double(minutes) ?? 0
        let s = Double(seconds) ?? 0
        let rawFrac = fraction ?? "0"
        let padded = rawFrac.padding(toLength: 3, withPad: "0", startingAt: 0)
        let ms = Double(padded.prefix(3)) ?? 0
        return m * 60.0 + s + ms / 1000.0
    }

    static func formatLRCTag(_ seconds: Double) -> String {
        let clamped = max(0, seconds)
        let mins = Int(clamped) / 60
        let secs = Int(clamped) % 60
        let cs = Int(((clamped - floor(clamped)) * 100.0).rounded()) % 100
        return String(format: "[%02d:%02d.%02d]", mins, secs, cs)
    }

    static func normalizeText(_ raw: String) -> String {
        let folded = raw.lowercased().folding(options: .diacriticInsensitive, locale: .current)
        let noParens = folded
            .replacingOccurrences(of: #"\([^)]*\)|\[[^\]]*\]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"[’'`]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[^\p{L}\p{N}\s]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return noParens
    }

    static func isCreditLine(_ text: String, timeMs: Double, durationMs: Double, songTitle: String = "") -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        if timeMs < 1500 && durationMs >= 0 && durationMs <= 50 { return true }
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        if creditRegex.firstMatch(in: trimmed, range: range) != nil { return true }
        if timeMs < 20_000 {
            let slashes = trimmed.filter { $0 == "/" }.count
            if slashes >= 2 && lyricPronounRegex.firstMatch(in: trimmed, range: range) == nil {
                return true
            }
            if timeMs < 3000 && !songTitle.isEmpty {
                let nt = normalizeText(trimmed)
                let st = normalizeText(songTitle)
                if st.count >= 3 && (nt == st || nt.hasPrefix("\(st) ") || nt.contains(st)) {
                    return true
                }
            }
        }
        return false
    }

    static func parseLRC(_ lrcText: String, fallbackDuration: Double = 0) -> [LyricsLine] {
        var entries: [(time: Double, text: String, words: [LyricsWord])] = []

        for rawLine in lrcText.split(whereSeparator: \.isNewline).map(String.init) {
            let nsLine = rawLine as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)
            let tagMatches = lrcTagRegex.matches(in: rawLine, range: fullRange)
            guard !tagMatches.isEmpty else { continue }

            let body = lrcTagRegex.stringByReplacingMatches(in: rawLine, range: fullRange, withTemplate: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let nsBody = body as NSString
            let bodyRange = NSRange(location: 0, length: nsBody.length)
            let wordMatches = wordTagRegex.matches(in: body, range: bodyRange)

            var words: [LyricsWord] = []
            let cleanText: String
            if !wordMatches.isEmpty {
                var parsedWords: [(t: Double, text: String)] = []
                for wm in wordMatches {
                    let m = nsBody.substring(with: wm.range(at: 1))
                    let s = nsBody.substring(with: wm.range(at: 2))
                    let f = wm.range(at: 3).location != NSNotFound ? nsBody.substring(with: wm.range(at: 3)) : nil
                    let txt = nsBody.substring(with: wm.range(at: 4)).trimmingCharacters(in: .whitespaces)
                    if !txt.isEmpty {
                        let prevT = parsedWords.last?.t ?? 0
                        let wt = max(prevT, timestampToSeconds(minutes: m, seconds: s, fraction: f))
                        parsedWords.append((wt, txt))
                    }
                }
                for i in parsedWords.indices {
                    let dur = i + 1 < parsedWords.count ? max(0.08, parsedWords[i + 1].t - parsedWords[i].t) : 0.45
                    words.append(LyricsWord(text: parsedWords[i].text, startTime: parsedWords[i].t, duration: dur))
                }
                cleanText = words.map(\.text).joined(separator: " ")
            } else {
                cleanText = wordTagRegex.stringByReplacingMatches(in: body, range: bodyRange, withTemplate: "")
                    .replacingOccurrences(of: "♪", with: "")
                    .replacingOccurrences(of: "♫", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }

            for tm in tagMatches {
                let m = nsLine.substring(with: tm.range(at: 1))
                let s = nsLine.substring(with: tm.range(at: 2))
                let f = tm.range(at: 3).location != NSNotFound ? nsLine.substring(with: tm.range(at: 3)) : nil
                let t = max(0, timestampToSeconds(minutes: m, seconds: s, fraction: f))
                if !cleanText.isEmpty {
                    entries.append((t, cleanText, words))
                }
            }
        }

        entries.sort { $0.time < $1.time }
        var lines: [LyricsLine] = []
        for i in entries.indices {
            let cur = entries[i]
            let nextStart = i + 1 < entries.count
                ? entries[i + 1].time
                : max(cur.time + 5, fallbackDuration > cur.time ? min(fallbackDuration, cur.time + 8) : cur.time + 6)
            lines.append(LyricsLine(startTime: cur.time, endTime: max(cur.time + 0.4, nextStart), text: cur.text, words: cur.words))
        }
        return lines
    }

    static func parseLyricsPlus(json: JSONValue, fallbackTitle: String, fallbackArtist: String) -> LyricsResult? {
        guard let rawLines = json["lyrics"]?.arrayValue, !rawLines.isEmpty else { return nil }
        var lines: [LyricsLine] = []
        var anyWordSynced = false

        for item in rawLines {
            let timeMs = item["time"]?.doubleValue ?? 0
            let durMs = item["duration"]?.doubleValue ?? 0
            let text = (item["text"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if isCreditLine(text, timeMs: timeMs, durationMs: durMs, songTitle: fallbackTitle) {
                continue
            }

            let startSec = max(0, timeMs / 1000.0)
            let lineEndSec = max(startSec + 0.4, (timeMs + max(400, durMs)) / 1000.0)
            var words: [LyricsWord] = []

            if let syllabus = item["syllabus"]?.arrayValue, !syllabus.isEmpty {
                var currentWord = ""
                var wordStart = startSec
                var wordEnd = startSec
                var hasOpenWord = false
                var prevEnd = startSec

                for syl in syllabus {
                    let sText = syl["text"]?.stringValue ?? ""
                    let trimmed = sText.trimmingCharacters(in: .whitespaces)
                    let rawSylTime = syl["time"]?.doubleValue
                    var sTime: Double
                    if let rawSylTime, !(rawSylTime == 0 && timeMs > 1000) {
                        sTime = rawSylTime / 1000.0
                    } else {
                        sTime = prevEnd
                    }
                    if sTime < startSec - 0.5 || sTime > lineEndSec + 1.5 {
                        sTime = prevEnd
                    }
                    sTime = max(startSec, sTime)
                    let sDur = max(0.08, (syl["duration"]?.doubleValue ?? 120) / 1000.0)
                    let sEnd = max(sTime + 0.06, sTime + sDur)

                    let startsWithSpace = sText.first?.isWhitespace == true
                    let endsWithSpace = sText.last?.isWhitespace == true

                    if startsWithSpace && hasOpenWord {
                        words.append(LyricsWord(text: currentWord, startTime: wordStart, duration: max(0.08, wordEnd - wordStart)))
                        currentWord = ""
                        hasOpenWord = false
                    }
                    if trimmed.isEmpty {
                        if hasOpenWord {
                            words.append(LyricsWord(text: currentWord, startTime: wordStart, duration: max(0.08, wordEnd - wordStart)))
                            currentWord = ""
                            hasOpenWord = false
                        }
                        continue
                    }

                    if !hasOpenWord {
                        currentWord = trimmed
                        wordStart = sTime
                        wordEnd = sEnd
                        hasOpenWord = true
                    } else {
                        currentWord += trimmed
                        wordEnd = max(wordEnd, sEnd)
                    }
                    prevEnd = max(prevEnd, sEnd)

                    if endsWithSpace && hasOpenWord {
                        words.append(LyricsWord(text: currentWord, startTime: wordStart, duration: max(0.08, wordEnd - wordStart)))
                        currentWord = ""
                        hasOpenWord = false
                    }
                }
                if hasOpenWord && !currentWord.isEmpty {
                    words.append(LyricsWord(text: currentWord, startTime: wordStart, duration: max(0.08, wordEnd - wordStart)))
                }
                // Enforce monotonic word start times inside each line.
                var lastT = startSec
                words = words.map { w in
                    let wt = max(lastT, w.startTime)
                    lastT = wt
                    return LyricsWord(text: w.text, startTime: wt, duration: max(0.08, w.duration))
                }
                if words.count > 1 || (!words.isEmpty && durMs > 0) {
                    anyWordSynced = true
                }
            }

            let finalText = text.isEmpty ? words.map(\.text).joined(separator: " ") : text
            if !finalText.isEmpty {
                let lastWordEnd = words.last.map { $0.startTime + $0.duration } ?? lineEndSec
                lines.append(LyricsLine(startTime: startSec, endTime: max(lineEndSec, lastWordEnd), text: finalText, words: words))
            }
        }

        lines.sort { $0.startTime < $1.startTime }
        guard lines.count >= 4 else { return nil }

        let lrcRows = lines.map { "\(formatLRCTag($0.startTime))\($0.text)" }
        var parts: [SongPart] = []
        if let rawParts = json["metadata"]?["songParts"]?.arrayValue {
            for p in rawParts {
                let name = p["name"]?.stringValue ?? ""
                let t = max(0, (p["time"]?.doubleValue ?? 0) / 1000.0)
                let d = max(0, (p["duration"]?.doubleValue ?? 0) / 1000.0)
                if !name.isEmpty {
                    parts.append(SongPart(name: name, startTime: t, endTime: t + d))
                }
            }
        }
        let rawMetaDur = json["metadata"]?["duration"]?.doubleValue ?? 0
        let metaDurSec = rawMetaDur > 1000 ? rawMetaDur / 1000.0 : rawMetaDur

        return LyricsResult(
            found: true,
            synced: true,
            wordSynced: anyWordSynced,
            lines: lines,
            plainLines: lines.map(\.text),
            rawLRC: lrcRows.joined(separator: "\n"),
            songParts: parts,
            source: anyWordSynced ? "LyricsPlus (Wort-Sync)" : "LyricsPlus",
            title: json["metadata"]?["title"]?.stringValue ?? fallbackTitle,
            artist: json["metadata"]?["artist"]?.stringValue ?? fallbackArtist,
            album: json["metadata"]?["album"]?.stringValue ?? "",
            instrumental: false,
            duration: metaDurSec
        )
    }

    // MARK: - Timestamp Alignment against Reference LRC (Median + MAD)

    private static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let s = values.sorted()
        let mid = s.count / 2
        return s.count % 2 == 1 ? s[mid] : (s[mid - 1] + s[mid]) / 2.0
    }

    static func align(lyricsPlus: LyricsResult, toReferenceLRC refLRC: String, songDuration: Double = 0) -> LyricsResult? {
        let refLines = parseLRC(refLRC, fallbackDuration: songDuration)
        guard refLines.count >= 4, lyricsPlus.lines.count >= 4 else { return nil }

        let refTokens = refLines.map { Set(normalizeText($0.text).split(separator: " ").map(String.init)) }
        var diffs: [Double] = []

        for lp in lyricsPlus.lines {
            let lpTokens = Set(normalizeText(lp.text).split(separator: " ").map(String.init))
            guard !lpTokens.isEmpty else { continue }
            var bestDiff: Double?
            var bestScore = 0.0
            for (idx, ref) in refLines.enumerated() {
                let dt = ref.startTime - lp.startTime
                if abs(dt) > 12.0 { continue }
                let rt = refTokens[idx]
                guard !rt.isEmpty else { continue }
                let overlap = Double(lpTokens.intersection(rt).count) / Double(min(lpTokens.count, rt.count))
                if overlap >= 0.55 {
                    let score = overlap - abs(dt) * 0.01
                    if score > bestScore {
                        bestScore = score
                        bestDiff = dt
                    }
                }
            }
            if let d = bestDiff { diffs.append(d) }
        }

        let minMatches = max(4, Int(Double(min(refLines.count, lyricsPlus.lines.count)) * 0.35))
        guard diffs.count >= minMatches else { return nil }

        let delta = median(diffs)
        let mad = median(diffs.map { abs($0 - delta) })
        guard mad <= 0.45 && abs(delta) <= 8.0 else { return nil }

        if songDuration > 30, let last = lyricsPlus.lines.last, (last.endTime + delta) > songDuration + 10.0 {
            return nil
        }

        let shift = abs(delta) > 0.08 ? delta : 0.0
        let shiftedLines: [LyricsLine] = lyricsPlus.lines.map { row in
            let t = max(0, row.startTime + shift)
            let end = max(t + 0.25, row.endTime + shift)
            var prevT = t
            let words = row.words.map { w -> LyricsWord in
                let wt = max(prevT, w.startTime + shift)
                prevT = wt
                return LyricsWord(text: w.text, startTime: wt, duration: max(0.08, w.duration))
            }
            return LyricsLine(startTime: t, endTime: end, text: row.text, words: words)
        }
        let shiftedParts = lyricsPlus.songParts.map {
            SongPart(name: $0.name, startTime: max(0, $0.startTime + shift), endTime: max(0, $0.endTime + shift))
        }
        let shiftedLRC = shiftedLines.map { "\(formatLRCTag($0.startTime))\($0.text)" }.joined(separator: "\n")
        let syncNote = shift != 0 ? String(format: " (sync %+.2fs)", shift) : ""

        return LyricsResult(
            found: true,
            synced: true,
            wordSynced: lyricsPlus.wordSynced,
            lines: shiftedLines,
            plainLines: lyricsPlus.plainLines,
            rawLRC: shiftedLRC,
            songParts: shiftedParts,
            source: lyricsPlus.source + syncNote,
            title: lyricsPlus.title,
            artist: lyricsPlus.artist,
            album: lyricsPlus.album,
            instrumental: false,
            duration: lyricsPlus.duration
        )
    }
}
