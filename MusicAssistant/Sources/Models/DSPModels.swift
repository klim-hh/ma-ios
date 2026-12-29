import Foundation

// MARK: - EQ Band Types

enum EQBandType: String, Codable, CaseIterable, Identifiable {
    case peak
    case lowShelf = "low_shelf"
    case highShelf = "high_shelf"
    case highPass = "high_pass"
    case lowPass = "low_pass"
    case notch

    var id: String { rawValue }

    var label: String {
        switch self {
        case .peak: return "Peak (Bell)"
        case .lowShelf: return "Low Shelf"
        case .highShelf: return "High Shelf"
        case .highPass: return "High Pass"
        case .lowPass: return "Low Pass"
        case .notch: return "Notch"
        }
    }

    var shortLabel: String {
        switch self {
        case .peak: return "PK"
        case .lowShelf: return "LS"
        case .highShelf: return "HS"
        case .highPass: return "HP"
        case .lowPass: return "LP"
        case .notch: return "NT"
        }
    }

    var hasGain: Bool {
        switch self {
        case .highPass, .lowPass, .notch: return false
        default: return true
        }
    }
}

enum EQChannel: String, Codable, CaseIterable, Identifiable {
    case all = "ALL"
    case fl = "FL"
    case fr = "FR"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "Alle (Stereo)"
        case .fl: return "Links (FL)"
        case .fr: return "Rechts (FR)"
        }
    }
}

struct ParametricEQBand: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var frequency: Double
    var q: Double
    var gain: Double
    var type: EQBandType
    var enabled: Bool
    var channel: EQChannel

    enum CodingKeys: String, CodingKey {
        case frequency, q, gain, type, enabled, channel
    }

    init(
        id: UUID = UUID(),
        frequency: Double,
        q: Double = 1.0,
        gain: Double = 0,
        type: EQBandType = .peak,
        enabled: Bool = true,
        channel: EQChannel = .all
    ) {
        self.id = id
        self.frequency = frequency
        self.q = q
        self.gain = gain
        self.type = type
        self.enabled = enabled
        self.channel = channel
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = UUID()
        frequency = (try? c.decode(Double.self, forKey: .frequency)) ?? 1000
        q = (try? c.decode(Double.self, forKey: .q)) ?? 1.0
        gain = (try? c.decode(Double.self, forKey: .gain)) ?? 0
        type = (try? c.decode(EQBandType.self, forKey: .type)) ?? .peak
        enabled = (try? c.decode(Bool.self, forKey: .enabled)) ?? true
        channel = (try? c.decode(EQChannel.self, forKey: .channel)) ?? .all
    }

    static var defaultBands: [ParametricEQBand] {
        [
            ParametricEQBand(frequency: 60, q: 1.0, gain: 0, type: .lowShelf),
            ParametricEQBand(frequency: 250, q: 1.2, gain: 0, type: .peak),
            ParametricEQBand(frequency: 1000, q: 1.0, gain: 0, type: .peak),
            ParametricEQBand(frequency: 4000, q: 1.2, gain: 0, type: .peak),
            ParametricEQBand(frequency: 12000, q: 0.9, gain: 0, type: .highShelf),
        ]
    }
}

// MARK: - DSP Config & Filters (MA 2.11.3 Round-Trip Safe)

struct DSPConfig: Codable, Equatable {
    var enabled: Bool
    var filters: [JSONValue]
    var inputGain: Double
    var outputGain: Double
    var presetId: String?
    var extra: [String: JSONValue]

    init(
        enabled: Bool = false,
        filters: [JSONValue] = [],
        inputGain: Double = 0,
        outputGain: Double = 0,
        presetId: String? = nil,
        extra: [String: JSONValue] = [:]
    ) {
        self.enabled = enabled
        self.filters = filters
        self.inputGain = inputGain
        self.outputGain = outputGain
        self.presetId = presetId
        self.extra = extra
    }

    init(from decoder: Decoder) throws {
        let raw = try JSONValue(from: decoder)
        let dict = raw.objectValue ?? [:]
        enabled = dict["enabled"]?.boolValue ?? false
        filters = dict["filters"]?.arrayValue ?? []
        inputGain = dict["input_gain"]?.doubleValue ?? 0
        outputGain = dict["output_gain"]?.doubleValue ?? 0
        presetId = dict["preset_id"]?.stringValue
        var rest: [String: JSONValue] = [:]
        for (k, v) in dict where !["enabled", "filters", "input_gain", "output_gain", "preset_id"].contains(k) {
            rest[k] = v
        }
        extra = rest
    }

    func encode(to encoder: Encoder) throws {
        var dict = extra
        dict["enabled"] = .bool(enabled)
        dict["filters"] = .array(filters)
        dict["input_gain"] = .double(inputGain)
        dict["output_gain"] = .double(outputGain)
        dict["preset_id"] = presetId.map { .string($0) } ?? .null
        try JSONValue.object(dict).encode(to: encoder)
    }

    // MARK: Parametric EQ helpers

    func filterIndex(of type: String) -> Int? {
        filters.firstIndex { $0["type"]?.stringValue == type }
    }

    func filterObject(of type: String) -> [String: JSONValue]? {
        guard let idx = filterIndex(of: type) else { return nil }
        return filters[idx].objectValue
    }

    mutating func upsertFilter(type: String, mutate: (inout [String: JSONValue]) -> Void) {
        if let idx = filterIndex(of: type), var obj = filters[idx].objectValue {
            mutate(&obj)
            filters[idx] = .object(obj)
        } else {
            var obj: [String: JSONValue] = ["type": .string(type)]
            mutate(&obj)
            filters.append(.object(obj))
        }
    }

    var eqEnabled: Bool {
        filterObject(of: "parametric_eq")?["enabled"]?.boolValue ?? false
    }

    var eqPreamp: Double {
        filterObject(of: "parametric_eq")?["preamp"]?.doubleValue ?? 0
    }

    var eqBands: [ParametricEQBand] {
        guard let rawBands = filterObject(of: "parametric_eq")?["bands"]?.arrayValue else {
            return ParametricEQBand.defaultBands
        }
        let decoded = rawBands.compactMap { try? $0.decoded(as: ParametricEQBand.self) }
        return decoded.isEmpty ? ParametricEQBand.defaultBands : decoded
    }

    mutating func ensureEQFilter() {
        if filterIndex(of: "parametric_eq") == nil {
            let encodedBands = ParametricEQBand.defaultBands.compactMap { try? JSONValue.encode($0) }
            let eq: JSONValue = .object([
                "type": .string("parametric_eq"),
                "enabled": .bool(true),
                "preamp": .double(0),
                "per_channel_preamp": .object([:]),
                "bands": .array(encodedBands),
            ])
            filters.insert(eq, at: 0)
        }
    }

    mutating func setEQ(enabled: Bool? = nil, preamp: Double? = nil, bands: [ParametricEQBand]? = nil) {
        ensureEQFilter()
        upsertFilter(type: "parametric_eq") { obj in
            if let enabled { obj["enabled"] = .bool(enabled) }
            if let preamp { obj["preamp"] = .double(preamp) }
            if let bands {
                obj["bands"] = .array(bands.compactMap { try? JSONValue.encode($0) })
            }
        }
    }

    // MARK: Active FX slot count (mirrors MA DSP Studio 4-slot awareness)

    var activeMAProFilterKeys: [String] {
        let keys = ["compressor", "tone_control", "high_low_pass", "balance", "crossfeed", "safety_limiter"]
        return keys.filter { filterObject(of: $0)?["enabled"]?.boolValue == true }
    }
}

struct DSPPreset: Codable, Equatable, Identifiable {
    let presetId: String?
    let name: String
    let config: DSPConfig

    var id: String { presetId ?? name }

    enum CodingKeys: String, CodingKey {
        case presetId = "preset_id"
        case name
        case config
    }
}

struct DSPIRRecord: Codable, Equatable, Identifiable {
    let irId: String
    let name: String

    var id: String { irId }

    enum CodingKeys: String, CodingKey {
        case irId = "ir_id"
        case name
    }
}

// MARK: - Pitch Presets

struct PitchPreset: Identifiable, Hashable {
    let id: String
    let label: String
    let semitones: Int
    let cents: Int

    var combinedSemitones: Double {
        Double(semitones) + Double(cents) / 100.0
    }

    static let all: [PitchPreset] = [
        PitchPreset(id: "orig", label: "Original", semitones: 0, cents: 0),
        PitchPreset(id: "432", label: "432 Hz", semitones: 0, cents: -32),
        PitchPreset(id: "444", label: "444 Hz", semitones: 0, cents: 16),
        PitchPreset(id: "m4", label: "Deep -4", semitones: -4, cents: 0),
        PitchPreset(id: "m2", label: "Slow -2", semitones: -2, cents: 0),
        PitchPreset(id: "m1", label: "-1 HT", semitones: -1, cents: 0),
        PitchPreset(id: "p1", label: "+1 HT", semitones: 1, cents: 0),
        PitchPreset(id: "p3", label: "Night +3", semitones: 3, cents: 0),
    ]
}

// MARK: - Studio FX (10 Stackable Convolution Effects)

struct StudioFXPreset: Identifiable, Hashable {
    let id: String
    let label: String
    let room: Double
    let decay: Double
    let damp: Double
    let pre: Double
    let mix: Double
}

struct StudioFXState: Equatable {
    var enabled: Bool
    var room: Double
    var decay: Double
    var damp: Double
    var pre: Double
    var mix: Double
    var irId: String?
    var busy: Bool = false
}

enum StudioFXType: String, CaseIterable, Identifiable, Hashable {
    case hall
    case reverb
    case delay
    case chorus
    case surround
    case tape
    case exciter
    case harmonizer
    case flanger
    case megaphone

    var id: String { rawValue }

    var label: String {
        switch self {
        case .hall: return "Hall"
        case .reverb: return "Reverb"
        case .delay: return "Delay"
        case .chorus: return "Chorus"
        case .surround: return "3D Raum"
        case .tape: return "Tape / Vinyl"
        case .exciter: return "Sub-Punch"
        case .harmonizer: return "Harmonizer"
        case .flanger: return "Flanger"
        case .megaphone: return "Megaphon"
        }
    }

    var symbolName: String {
        switch self {
        case .hall: return "building.columns"
        case .reverb: return "water.waves"
        case .delay: return "arrow.triangle.2.circlepath"
        case .chorus: return "sparkles"
        case .surround: return "headphones"
        case .tape: return "recordingtape"
        case .exciter: return "speaker.wave.3"
        case .harmonizer: return "music.quarternote.3"
        case .flanger: return "tornado"
        case .megaphone: return "megaphone"
        }
    }

    var note: String? {
        if self == .harmonizer {
            return "Harmonic-Chord-Resonator (Halo um das Originalsignal) über Stereo-IR-Faltung."
        }
        return nil
    }

    var paramLabels: (room: String, decay: String, damp: String, pre: String) {
        switch self {
        case .hall, .reverb: return ("Raumgröße", "Ausklang", "Dämpfung", "Pre-Delay")
        case .delay: return ("Delay-Zeit", "Feedback", "Wärme", "Ping-Pong")
        case .chorus: return ("Tiefe", "Stimmen", "Wärme", "Versatz")
        case .surround: return ("Weite", "Tiefe", "Dämpfung", "Fokus")
        case .tape: return ("Resonanz", "Sättigung", "Wärme", "Slap")
        case .exciter: return ("Sub-Ton", "Druck", "Air-Edge", "Phase")
        case .harmonizer: return ("Akkord", "Sustain", "Wärme", "Breite")
        case .flanger: return ("Tiefe", "Resonanz", "Wärme", "Stereo")
        case .megaphone: return ("Horn-Ton", "Körper", "Schärfe", "Echo")
        }
    }

    var defaultState: StudioFXState {
        let p = presets.first!
        return StudioFXState(enabled: false, room: p.room, decay: p.decay, damp: p.damp, pre: p.pre, mix: p.mix, irId: nil)
    }

    var presets: [StudioFXPreset] {
        switch self {
        case .hall:
            return [
                StudioFXPreset(id: "small", label: "Kleiner Saal", room: 0.38, decay: 0.30, damp: 0.45, pre: 12, mix: 0.25),
                StudioFXPreset(id: "concert", label: "Konzertsaal", room: 0.65, decay: 0.48, damp: 0.35, pre: 25, mix: 0.35),
                StudioFXPreset(id: "cath", label: "Kathedrale", room: 0.92, decay: 0.75, damp: 0.25, pre: 48, mix: 0.45),
                StudioFXPreset(id: "arena", label: "Arena Echo", room: 0.85, decay: 0.60, damp: 0.40, pre: 85, mix: 0.40),
                StudioFXPreset(id: "stadium", label: "Stadion", room: 0.98, decay: 0.82, damp: 0.30, pre: 110, mix: 0.50),
            ]
        case .reverb:
            return [
                StudioFXPreset(id: "studio", label: "Studio Room", room: 0.38, decay: 0.35, damp: 0.50, pre: 8, mix: 0.22),
                StudioFXPreset(id: "plate", label: "Warm Plate", room: 0.55, decay: 0.52, damp: 0.40, pre: 15, mix: 0.30),
                StudioFXPreset(id: "vocal", label: "Vocal Booth", room: 0.28, decay: 0.28, damp: 0.60, pre: 18, mix: 0.20),
                StudioFXPreset(id: "ambient", label: "Ambient Wash", room: 0.95, decay: 0.88, damp: 0.28, pre: 35, mix: 0.48),
                StudioFXPreset(id: "shimmer", label: "Shimmer Cave", room: 0.90, decay: 0.92, damp: 0.12, pre: 42, mix: 0.44),
            ]
        case .delay:
            return [
                StudioFXPreset(id: "slap", label: "Slapback", room: 0.10, decay: 0.22, damp: 0.35, pre: 30, mix: 0.28),
                StudioFXPreset(id: "ping", label: "1/8 Ping-Pong", room: 0.32, decay: 0.55, damp: 0.25, pre: 100, mix: 0.34),
                StudioFXPreset(id: "dub", label: "Dub Echo", room: 0.52, decay: 0.78, damp: 0.62, pre: 90, mix: 0.40),
                StudioFXPreset(id: "arena_d", label: "Arena Delay", room: 0.76, decay: 0.64, damp: 0.40, pre: 100, mix: 0.36),
            ]
        case .chorus:
            return [
                StudioFXPreset(id: "double", label: "Vocal Double", room: 0.28, decay: 0.45, damp: 0.35, pre: 10, mix: 0.34),
                StudioFXPreset(id: "thick", label: "Thick Chorus", room: 0.60, decay: 0.80, damp: 0.40, pre: 25, mix: 0.44),
                StudioFXPreset(id: "haas", label: "Haas Wide", room: 0.45, decay: 0.25, damp: 0.20, pre: 45, mix: 0.38),
                StudioFXPreset(id: "lush", label: "Lush Shimmer", room: 0.85, decay: 0.95, damp: 0.15, pre: 30, mix: 0.48),
            ]
        case .surround:
            return [
                StudioFXPreset(id: "s3d", label: "Studio 3D", room: 0.42, decay: 0.45, damp: 0.38, pre: 10, mix: 0.32),
                StudioFXPreset(id: "kino", label: "Kino Surround", room: 0.78, decay: 0.68, damp: 0.32, pre: 28, mix: 0.42),
                StudioFXPreset(id: "out", label: "Out-of-Head", room: 0.92, decay: 0.55, damp: 0.25, pre: 45, mix: 0.46),
                StudioFXPreset(id: "stage", label: "Wide Stage", room: 0.65, decay: 0.35, damp: 0.30, pre: 18, mix: 0.36),
            ]
        case .tape:
            return [
                StudioFXPreset(id: "warm_t", label: "Warm Tape", room: 0.45, decay: 0.50, damp: 0.55, pre: 12, mix: 0.38),
                StudioFXPreset(id: "cass", label: "Cassette", room: 0.62, decay: 0.68, damp: 0.75, pre: 24, mix: 0.46),
                StudioFXPreset(id: "vinyl_b", label: "Vinyl Body", room: 0.30, decay: 0.38, damp: 0.48, pre: 8, mix: 0.34),
                StudioFXPreset(id: "old_r", label: "Vintage Box", room: 0.18, decay: 0.72, damp: 0.88, pre: 35, mix: 0.52),
            ]
        case .exciter:
            return [
                StudioFXPreset(id: "tight", label: "Tight Kick", room: 0.58, decay: 0.45, damp: 0.25, pre: 12, mix: 0.32),
                StudioFXPreset(id: "deep", label: "Deep Sub", room: 0.90, decay: 0.72, damp: 0.45, pre: 20, mix: 0.40),
                StudioFXPreset(id: "air", label: "Crisp Air", room: 0.30, decay: 0.35, damp: 0.05, pre: 45, mix: 0.34),
                StudioFXPreset(id: "club_b", label: "Club Body", room: 0.74, decay: 0.65, damp: 0.18, pre: 15, mix: 0.42),
            ]
        case .harmonizer:
            return [
                StudioFXPreset(id: "oct", label: "Oktav-Halo", room: 0.08, decay: 0.50, damp: 0.35, pre: 35, mix: 0.34),
                StudioFXPreset(id: "fifth", label: "Quinte (5th)", room: 0.25, decay: 0.55, damp: 0.32, pre: 40, mix: 0.36),
                StudioFXPreset(id: "maj", label: "Dur-Dreiklang", room: 0.42, decay: 0.62, damp: 0.40, pre: 55, mix: 0.38),
                StudioFXPreset(id: "min", label: "Moll-Dreiklang", room: 0.58, decay: 0.65, damp: 0.45, pre: 55, mix: 0.38),
                StudioFXPreset(id: "sus", label: "Sus4 Shimmer", room: 0.75, decay: 0.72, damp: 0.28, pre: 65, mix: 0.40),
                StudioFXPreset(id: "maj7", label: "Warm Maj7", room: 0.92, decay: 0.78, damp: 0.35, pre: 75, mix: 0.42),
            ]
        case .flanger:
            return [
                StudioFXPreset(id: "subtle", label: "Soft Sheen", room: 0.22, decay: 0.35, damp: 0.40, pre: 20, mix: 0.30),
                StudioFXPreset(id: "jet", label: "Jet Flange", room: 0.55, decay: 0.78, damp: 0.20, pre: 55, mix: 0.44),
                StudioFXPreset(id: "metal", label: "Metallic Comb", room: 0.82, decay: 0.88, damp: 0.12, pre: 75, mix: 0.48),
            ]
        case .megaphone:
            return [
                StudioFXPreset(id: "tel", label: "Telefon", room: 0.45, decay: 0.30, damp: 0.35, pre: 0, mix: 0.65),
                StudioFXPreset(id: "mega", label: "Megaphon", room: 0.72, decay: 0.68, damp: 0.15, pre: 25, mix: 0.75),
                StudioFXPreset(id: "horn", label: "Stadion-Horn", room: 0.28, decay: 0.82, damp: 0.22, pre: 85, mix: 0.70),
            ]
        }
    }
}

// MARK: - Light Show Presets (Home Assistant ma_dsp_studio)

struct LightShowPreset: Identifiable, Hashable {
    let id: String
    let label: String
    let pattern: String
    let colorMode: String
    let sensitivity: Double
    let smoothing: Double

    static let all: [LightShowPreset] = [
        LightShowPreset(id: "tml", label: "Tomorrowland Drop", pattern: "shockwave", colorMode: "neon_club", sensitivity: 1.45, smoothing: 0.30),
        LightShowPreset(id: "cyber", label: "Cyberpunk City", pattern: "plasma", colorMode: "cyber", sensitivity: 1.35, smoothing: 0.35),
        LightShowPreset(id: "aurora", label: "Nordlichter", pattern: "aurora_beat", colorMode: "aurora", sensitivity: 1.15, smoothing: 0.55),
        LightShowPreset(id: "storm", label: "Gewitter", pattern: "lightning", colorMode: "ice", sensitivity: 1.55, smoothing: 0.25),
        LightShowPreset(id: "fire", label: "Kaminfeuer", pattern: "fire_storm", colorMode: "lava", sensitivity: 1.30, smoothing: 0.42),
        LightShowPreset(id: "strobe", label: "Club Strobe", pattern: "strobe_bpm", colorMode: "mono_white", sensitivity: 1.60, smoothing: 0.15),
        LightShowPreset(id: "vapor", label: "Chill Vaporwave", pattern: "prism_wave", colorMode: "vaporwave", sensitivity: 1.20, smoothing: 0.50),
        LightShowPreset(id: "radar", label: "Radar Scan", pattern: "radar", colorMode: "toxic", sensitivity: 1.40, smoothing: 0.32),
        LightShowPreset(id: "cover", label: "Album Cover", pattern: "bass_flash", colorMode: "cover", sensitivity: 1.40, smoothing: 0.35),
        LightShowPreset(id: "ice", label: "Eis & Schnee", pattern: "meteor", colorMode: "ice", sensitivity: 1.30, smoothing: 0.40),
        LightShowPreset(id: "gold", label: "Gold Lounge", pattern: "breathe", colorMode: "gold_vip", sensitivity: 1.10, smoothing: 0.62),
        LightShowPreset(id: "acid", label: "Acid Techno", pattern: "checker", colorMode: "toxic", sensitivity: 1.60, smoothing: 0.22),
    ]
}

// MARK: - RBJ Biquad Magnitude Math for Live EQ Curve

enum BiquadMath {
    static let sampleRate: Double = 48_000.0
    static let minFreq: Double = 20.0
    static let maxFreq: Double = 20_000.0

    static func bandGainDB(band: ParametricEQBand, at frequency: Double, sampleRate: Double = BiquadMath.sampleRate) -> Double {
        guard band.enabled else { return 0 }
        let f0 = max(10, min(sampleRate * 0.48, band.frequency))
        let f = max(10, min(sampleRate * 0.48, frequency))
        let q = max(0.1, min(18.0, band.q))
        let gainDb = band.gain
        let w0 = 2.0 * Double.pi * f0 / sampleRate
        let cosW0 = cos(w0)
        let sinW0 = sin(w0)
        let alpha = sinW0 / (2.0 * q)
        let aAmp = pow(10.0, gainDb / 40.0)

        var b0 = 1.0, b1 = 0.0, b2 = 0.0
        var a0 = 1.0, a1 = 0.0, a2 = 0.0

        switch band.type {
        case .peak:
            b0 = 1 + alpha * aAmp
            b1 = -2 * cosW0
            b2 = 1 - alpha * aAmp
            a0 = 1 + alpha / aAmp
            a1 = -2 * cosW0
            a2 = 1 - alpha / aAmp
        case .lowShelf:
            let sq = 2 * sqrt(aAmp) * alpha
            b0 = aAmp * ((aAmp + 1) - (aAmp - 1) * cosW0 + sq)
            b1 = 2 * aAmp * ((aAmp - 1) - (aAmp + 1) * cosW0)
            b2 = aAmp * ((aAmp + 1) - (aAmp - 1) * cosW0 - sq)
            a0 = (aAmp + 1) + (aAmp - 1) * cosW0 + sq
            a1 = -2 * ((aAmp - 1) + (aAmp + 1) * cosW0)
            a2 = (aAmp + 1) + (aAmp - 1) * cosW0 - sq
        case .highShelf:
            let sq = 2 * sqrt(aAmp) * alpha
            b0 = aAmp * ((aAmp + 1) + (aAmp - 1) * cosW0 + sq)
            b1 = -2 * aAmp * ((aAmp - 1) + (aAmp + 1) * cosW0)
            b2 = aAmp * ((aAmp + 1) + (aAmp - 1) * cosW0 - sq)
            a0 = (aAmp + 1) - (aAmp - 1) * cosW0 + sq
            a1 = 2 * ((aAmp - 1) - (aAmp + 1) * cosW0)
            a2 = (aAmp + 1) - (aAmp - 1) * cosW0 - sq
        case .highPass:
            b0 = (1 + cosW0) / 2
            b1 = -(1 + cosW0)
            b2 = (1 + cosW0) / 2
            a0 = 1 + alpha
            a1 = -2 * cosW0
            a2 = 1 - alpha
        case .lowPass:
            b0 = (1 - cosW0) / 2
            b1 = 1 - cosW0
            b2 = (1 - cosW0) / 2
            a0 = 1 + alpha
            a1 = -2 * cosW0
            a2 = 1 - alpha
        case .notch:
            b0 = 1
            b1 = -2 * cosW0
            b2 = 1
            a0 = 1 + alpha
            a1 = -2 * cosW0
            a2 = 1 - alpha
        }

        let w = 2.0 * Double.pi * f / sampleRate
        let cosW = cos(w)
        let cos2W = cos(2 * w)
        let sinW = sin(w)
        let sin2W = sin(2 * w)

        let numRe = b0 + b1 * cosW + b2 * cos2W
        let numIm = -(b1 * sinW + b2 * sin2W)
        let denRe = a0 + a1 * cosW + a2 * cos2W
        let denIm = -(a1 * sinW + a2 * sin2W)

        let numMagSq = numRe * numRe + numIm * numIm
        let denMagSq = max(1e-18, denRe * denRe + denIm * denIm)
        let mag = sqrt(numMagSq / denMagSq)
        return max(-36.0, min(24.0, 20.0 * log10(max(1e-6, mag))))
    }

    static func totalGainDB(bands: [ParametricEQBand], preamp: Double = 0, at frequency: Double) -> Double {
        var sum = preamp
        for band in bands where band.enabled && band.channel != .fr {
            sum += bandGainDB(band: band, at: frequency)
        }
        return max(-24, min(24, sum))
    }

    static func freqToNormalized(_ freq: Double) -> Double {
        let clamped = max(minFreq, min(maxFreq, freq))
        return log10(clamped / minFreq) / log10(maxFreq / minFreq)
    }

    static func normalizedToFreq(_ t: Double) -> Double {
        let clamped = max(0, min(1, t))
        return minFreq * pow(maxFreq / minFreq, clamped)
    }
}
