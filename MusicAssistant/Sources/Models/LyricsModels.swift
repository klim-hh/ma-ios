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
        instrumental: false
    )

    var plainText: String {
        plainLines.joined(separator: "\n")
    }

    func toStagePayload(songId: String) -> [String: Any] {
        let wordLinesArr: [[String: Any]] = wordSynced
            ? lines.map { line in
                [
                    "t": line.startTime,
                    "end": line.endTime,
                    "text": line.text,
                    "words": line.words.map { ["text": $0.text, "t": $0.startTime, "dur": max(0.08, $0.duration)] },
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

// MARK: - LRC & LyricsPlus Parsers

enum LyricsParser {
    private static let lrcTagRegex = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]"#)
    private static let wordTagRegex = try! NSRegularExpression(pattern: #"<(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?>([^<]*)"#)
    private static let creditRegex = try! NSRegularExpression(
        pattern: #"^(?:作词|作曲|编曲|制作人|混音|母带|录音|监制|出品|lyricist|composer|arranger|producer|mixed by|mastered by)\s*[:：]"#,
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

    static func isCreditLine(_ text: String, timeMs: Double, durationMs: Double) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        if timeMs < 1500 && durationMs > 0 && durationMs <= 50 {
            return true
        }
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        return creditRegex.firstMatch(in: trimmed, range: range) != nil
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
                    let txt = nsBody.substring(with: wm.range(at: 4))
                    if !txt.trimmingCharacters(in: .whitespaces).isEmpty {
                        parsedWords.append((timestampToSeconds(minutes: m, seconds: s, fraction: f), txt.trimmingCharacters(in: .whitespaces)))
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
                let t = timestampToSeconds(minutes: m, seconds: s, fraction: f)
                if !cleanText.isEmpty {
                    entries.append((t, cleanText, words))
                }
            }
        }

        entries.sort { $0.time < $1.time }
        var lines: [LyricsLine] = []
        for i in entries.indices {
            let cur = entries[i]
            let nextStart = i + 1 < entries.count ? entries[i + 1].time : max(cur.time + 5, fallbackDuration > cur.time ? min(fallbackDuration, cur.time + 8) : cur.time + 6)
            lines.append(LyricsLine(startTime: cur.time, endTime: max(cur.time + 0.4, nextStart), text: cur.text, words: cur.words))
        }
        return lines
    }

    static func parseLyricsPlus(json: JSONValue, fallbackTitle: String, fallbackArtist: String) -> LyricsResult? {
        guard let rawLines = json["lyrics"]?.arrayValue, !rawLines.isEmpty else { return nil }
        var lines: [LyricsLine] = []
        var anyWordSynced = false
        var lrcRows: [String] = []

        for item in rawLines {
            let timeMs = item["time"]?.doubleValue ?? 0
            let durMs = item["duration"]?.doubleValue ?? 0
            let text = (item["text"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if isCreditLine(text, timeMs: timeMs, durationMs: durMs) {
                continue
            }

            var words: [LyricsWord] = []
            if let syllabus = item["syllabus"]?.arrayValue, !syllabus.isEmpty {
                var currentWord = ""
                var wordStart = 0.0
                var wordEnd = 0.0
                var hasOpenWord = false

                for syl in syllabus {
                    let sText = syl["text"]?.stringValue ?? ""
                    let sTime = (syl["time"]?.doubleValue ?? timeMs) / 1000.0
                    let sDur = max(0.05, (syl["duration"]?.doubleValue ?? 120) / 1000.0)
                    let trimmed = sText.trimmingCharacters(in: .whitespaces)
                    if trimmed.isEmpty { continue }

                    let startsWithSpace = sText.first?.isWhitespace == true
                    let endsWithSpace = sText.last?.isWhitespace == true

                    if !hasOpenWord {
                        currentWord = trimmed
                        wordStart = sTime
                        wordEnd = sTime + sDur
                        hasOpenWord = true
                    } else if startsWithSpace {
                        words.append(LyricsWord(text: currentWord, startTime: wordStart, duration: max(0.08, wordEnd - wordStart)))
                        currentWord = trimmed
                        wordStart = sTime
                        wordEnd = sTime + sDur
                    } else {
                        currentWord += trimmed
                        wordEnd = max(wordEnd, sTime + sDur)
                    }

                    if endsWithSpace && hasOpenWord {
                        words.append(LyricsWord(text: currentWord, startTime: wordStart, duration: max(0.08, wordEnd - wordStart)))
                        currentWord = ""
                        hasOpenWord = false
                    }
                }
                if hasOpenWord && !currentWord.isEmpty {
                    words.append(LyricsWord(text: currentWord, startTime: wordStart, duration: max(0.08, wordEnd - wordStart)))
                }
                if words.count > 1 || (!words.isEmpty && durMs > 0) {
                    anyWordSynced = true
                }
            }

            let startSec = max(0, timeMs / 1000.0)
            let endSec = durMs > 0 ? startSec + durMs / 1000.0 : startSec + 3.5
            let finalText = text.isEmpty ? words.map(\.text).joined(separator: " ") : text
            if !finalText.isEmpty {
                lines.append(LyricsLine(startTime: startSec, endTime: max(startSec + 0.3, endSec), text: finalText, words: words))
                let mins = Int(startSec) / 60
                let secs = Int(startSec) % 60
                let cs = Int((startSec - floor(startSec)) * 100)
                lrcRows.append(String(format: "[%02d:%02d.%02d]%@", mins, secs, cs, finalText))
            }
        }

        guard !lines.isEmpty else { return nil }
        lines.sort { $0.startTime < $1.startTime }

        var parts: [SongPart] = []
        if let rawParts = json["metadata"]?["songParts"]?.arrayValue {
            for p in rawParts {
                let name = p["name"]?.stringValue ?? ""
                let t = (p["time"]?.doubleValue ?? 0) / 1000.0
                let d = (p["duration"]?.doubleValue ?? 0) / 1000.0
                if !name.isEmpty {
                    parts.append(SongPart(name: name, startTime: t, endTime: t + max(0, d)))
                }
            }
        }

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
            instrumental: false
        )
    }
}
