import CryptoKit
import Foundation

/// Deterministic xorshift64 PRNG with Box-Muller Gaussian sampling for reproducible reverb tails.
private struct SeededRNG {
    var state: UInt64

    init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    mutating func nextUInt64() -> UInt64 {
        var x = state
        x ^= x << 13
        x ^= x >> 7
        x ^= x << 17
        state = x
        return x
    }

    mutating func nextUniform() -> Float {
        Float(Double(nextUInt64() >> 11) / Double(1 << 53))
    }

    mutating func nextRange(_ low: Float, _ high: Float) -> Float {
        low + (high - low) * nextUniform()
    }

    mutating func nextGaussian() -> Float {
        let u1 = max(1e-7, nextUniform())
        let u2 = nextUniform()
        return sqrtf(-2.0 * logf(u1)) * cosf(2.0 * Float.pi * u2)
    }
}

/// Native Swift port of `/root/redesign/studio/ir_synth.py` generating stereo IEEE Float32 WAV
/// impulse responses compatible with Music Assistant's Convolution DSP filter (`afir=irnorm=1`).
enum IRSynthesizer {
    struct SynthesisResult {
        let base64WAV: String
        let compensationGainDB: Double
    }

    /// Generates the exact IR record name used by Home Assistant's `ma_dsp_studio`.
    static func irRecordName(fxType: StudioFXType, playerId: String) -> String {
        let digest = Insecure.SHA1.hash(data: Data(playerId.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "__studio_\(fxType.rawValue)_\(hex.prefix(10))"
    }

    static func synthesize(
        fxType: StudioFXType,
        roomSize: Double,
        decay: Double,
        damping: Double,
        preDelayMs: Double,
        mix: Double,
        sampleRate: Int = 48_000
    ) -> SynthesisResult {
        let room = Float(max(0.1, min(1.0, roomSize)))
        let dec = Float(max(0.05, min(1.0, decay)))
        let damp = Float(max(0.0, min(1.0, damping)))
        let preMs = Float(max(0.0, min(150.0, preDelayMs)))
        let wetMix = Float(max(0.0, min(1.0, mix)))
        let sr = Float(sampleRate)

        var left: [Float]
        var right: [Float]

        switch fxType {
        case .hall:
            let rt60 = 0.45 + room * 2.1 + dec * 1.9
            let irSec = min(3.8, max(0.55, rt60 * 0.88))
            let n = Int(irSec * sr)
            left = [Float](repeating: 0, count: n)
            right = [Float](repeating: 0, count: n)
            var rng = SeededRNG(seed: 7712)
            let preIdx = min(n - 1, Int(preMs * sr / 1000.0))
            let scale = 0.45 + 1.15 * room
            let taps: [(Float, Float, Float)] = [
                (19.0, 0.58, 0.24),
                (41.0, 0.22, 0.54),
                (73.0, 0.44, 0.28),
                (113.0, 0.26, 0.40),
                (167.0, 0.32, 0.20),
                (229.0, 0.16, 0.28),
            ]
            for (idx, tap) in taps.enumerated() {
                let pos = preIdx + Int(tap.0 * scale * sr / 1000.0)
                if pos < n {
                    let amp = powf(dec, 0.45 + Float(idx) * 0.28)
                    left[pos] += tap.1 * amp
                    right[pos] += tap.2 * amp
                }
            }
            var nL = [Float](repeating: 0, count: n)
            var nR = [Float](repeating: 0, count: n)
            for i in 0..<n {
                nL[i] = rng.nextGaussian()
                nR[i] = rng.nextGaussian()
            }
            lowpass1Pole(&nL, &nR, damping: damp)
            let fade = min(Int(0.025 * sr), n - preIdx)
            if preIdx < n {
                for i in preIdx..<n {
                    let k = Float(i - preIdx)
                    var env = expf(-6.9078 * k / (rt60 * sr))
                    if fade > 1 && (i - preIdx) < fade {
                        env *= Float(i - preIdx) / Float(fade - 1)
                    }
                    left[i] += nL[i] * env * 0.16
                    right[i] += nR[i] * env * 0.16
                }
            }

        case .delay:
            let delayMs = 65.0 + room * 560.0
            let fb = 0.18 + dec * 0.66
            let spread = min(1.0, preMs / 100.0)
            let irSec = min(3.8, max(0.8, (delayMs * 7.0) / 1000.0))
            let n = Int(irSec * sr)
            left = [Float](repeating: 0, count: n)
            right = [Float](repeating: 0, count: n)
            for tap in 1..<10 {
                let pos = Int(Float(tap) * delayMs * sr / 1000.0)
                if pos >= n { break }
                let amp = powf(fb, Float(tap - 1))
                if tap % 2 == 1 {
                    left[pos] += amp * (0.5 + 0.5 * spread)
                    right[pos] += amp * (0.5 - 0.42 * spread)
                } else {
                    left[pos] += amp * (0.5 - 0.42 * spread)
                    right[pos] += amp * (0.5 + 0.5 * spread)
                }
            }
            if damp > 0.02 {
                lowpass1Pole(&left, &right, damping: damp * 0.85)
            }

        case .chorus:
            let n = Int(0.18 * sr)
            left = [Float](repeating: 0, count: n)
            right = [Float](repeating: 0, count: n)
            var rng = SeededRNG(seed: 9090)
            let numVoices = 4 + Int(dec * 8)
            let baseMs = 6.0 + room * 22.0
            for v in 0..<numVoices {
                let dL = (baseMs + Float(v) * 3.7 + rng.nextRange(-1.2, 1.2)) * sr / 1000.0
                let dR = (baseMs + Float(v) * 4.3 + 2.8 + rng.nextRange(-1.2, 1.2)) * sr / 1000.0
                let amp = powf(0.75, Float(v) * 0.25) * (v % 2 == 0 ? 1.0 : -0.82)
                let iL = max(1, min(n - 1, Int(dL)))
                let iR = max(1, min(n - 1, Int(dR)))
                left[iL] += amp
                right[iR] += -amp
            }
            if preMs > 1 {
                let shift = min(n / 3, Int(preMs * 0.25 * sr / 1000.0))
                if shift > 0 {
                    for i in stride(from: n - 1, through: shift, by: -1) {
                        left[i] = left[i - shift]
                        right[i] = right[i - shift]
                    }
                    for i in 0..<shift {
                        left[i] = 0
                        right[i] = 0
                    }
                }
            }
            lowpass1Pole(&left, &right, damping: 0.2 + damp * 0.55)

        case .surround:
            let irSec = min(1.4, 0.35 + room * 0.85)
            let n = Int(irSec * sr)
            left = [Float](repeating: 0, count: n)
            right = [Float](repeating: 0, count: n)
            var rng = SeededRNG(seed: 31337)
            let taps3d: [(Float, Float, Float)] = [
                (0.65, 0.72, -0.35),
                (1.9, -0.38, 0.68),
                (4.3, 0.45, -0.52),
                (9.5, -0.50, 0.42),
                (17.0 + room * 16.0, 0.36, 0.24),
                (29.0 + room * 24.0, -0.22, 0.38),
                (47.0 + room * 35.0, 0.28, -0.18),
            ]
            for tap in taps3d {
                let pos = min(n - 1, max(1, Int((tap.0 + preMs * 0.25) * sr / 1000.0)))
                left[pos] += tap.1 * (0.65 + 0.35 * dec)
                right[pos] += tap.2 * (0.65 + 0.35 * dec)
            }
            var tL = [Float](repeating: 0, count: n)
            var tR = [Float](repeating: 0, count: n)
            for i in 0..<n {
                tL[i] = rng.nextGaussian()
                tR[i] = rng.nextGaussian()
            }
            lowpass1Pole(&tL, &tR, damping: 0.35 + damp * 0.5)
            let denom = max(0.2, 0.25 + dec * 0.85) * sr
            for i in 0..<n {
                let env = expf(-6.9078 * Float(i) / denom)
                left[i] += tL[i] * env * 0.08
                right[i] += tR[i] * env * 0.08
            }

        case .tape:
            let n = Int(0.22 * sr)
            left = [Float](repeating: 0, count: n)
            right = [Float](repeating: 0, count: n)
            let resHz = 110.0 + (1.0 - room) * 160.0
            let rate = 28.0 - dec * 14.0
            for i in 0..<n {
                let t = Float(i) / sr
                let body = sinf(2.0 * Float.pi * resHz * t) * expf(-t * rate)
                left[i] = body * 0.55
                right[i] = body * 0.52
            }
            let slap = Int(min(Float(n - 1), (14.0 + preMs * 0.35) * sr / 1000.0))
            left[0] += 0.35
            right[0] += 0.35
            left[slap] += 0.24 * dec
            right[min(n - 1, slap + 18)] += 0.22 * dec
            lowpass1Pole(&left, &right, damping: max(0.35, min(0.92, 0.45 + damp * 0.48)))

        case .exciter:
            let n = Int(0.14 * sr)
            left = [Float](repeating: 0, count: n)
            right = [Float](repeating: 0, count: n)
            let subHz = 48.0 + (1.0 - room) * 34.0
            let rate = 32.0 - dec * 16.0
            for i in 0..<n {
                let t = Float(i) / sr
                let punch = sinf(2.0 * Float.pi * subHz * t) * expf(-t * rate)
                left[i] = punch * 0.85
                right[i] = punch * 0.85
            }
            let airIdx = max(1, min(n - 1, Int((0.18 + preMs * 0.01) * sr / 1000.0)))
            left[0] += 0.55
            right[0] += 0.55
            left[airIdx] -= 0.28 * (1.0 - damp * 0.7)
            right[airIdx] -= 0.28 * (1.0 - damp * 0.7)

        case .harmonizer:
            let irSec = min(1.8, 0.45 + dec * 1.15)
            let n = Int(irSec * sr)
            left = [Float](repeating: 0, count: n)
            right = [Float](repeating: 0, count: n)
            let chordTable: [[Float]] = [
                [110.0, 220.0, 440.0],
                [110.0, 164.81, 220.0],
                [130.81, 164.81, 196.00],
                [130.81, 155.56, 196.00],
                [130.81, 174.61, 196.00],
                [146.83, 220.0, 293.66, 369.99],
            ]
            let idxCh = min(chordTable.count - 1, Int(room * Float(chordTable.count)))
            let freqs = chordTable[idxCh]
            let detune = 0.002 + (preMs / 150.0) * 0.012
            let tau = max(0.08, 0.14 + dec * 0.48)
            let amp = 0.45 / sqrtf(Float(freqs.count))
            let fade = min(n, Int(0.015 * sr))
            for i in 0..<n {
                let t = Float(i) / sr
                var env = expf(-t / tau)
                if fade > 1 && i < fade {
                    env *= Float(i) / Float(fade - 1)
                }
                var sumL: Float = 0
                var sumR: Float = 0
                for (j, f0) in freqs.enumerated() {
                    let sign: Float = Float((j % 2) * 2 - 1)
                    let fL = f0 * (1.0 - detune * sign)
                    let fR = f0 * (1.0 + detune * sign)
                    sumL += (sinf(2.0 * Float.pi * fL * t) + 0.35 * sinf(4.0 * Float.pi * fL * t)) * env * amp
                    sumR += (sinf(2.0 * Float.pi * fR * t) + 0.35 * sinf(4.0 * Float.pi * fR * t)) * env * amp
                }
                left[i] = sumL
                right[i] = sumR
            }
            if damp > 0.05 {
                lowpass1Pole(&left, &right, damping: min(0.88, 0.18 + damp * 0.7))
            }

        case .flanger:
            let n = Int(0.09 * sr)
            left = [Float](repeating: 0, count: n)
            right = [Float](repeating: 0, count: n)
            let baseMs = 0.7 + room * 7.2
            let fb = 0.28 + dec * 0.56
            for k in 1..<8 {
                let dL = min(n - 1, max(1, Int((baseMs * Float(k)) * sr / 1000.0)))
                let dR = min(n - 1, max(1, Int(((baseMs + 0.45 + preMs * 0.015) * Float(k)) * sr / 1000.0)))
                let sign: Float = (k % 2 == 1) ? -1.0 : 1.0
                let amp = powf(fb, Float(k - 1)) * sign
                left[dL] += amp
                right[dR] += amp * 0.92
            }
            lowpass1Pole(&left, &right, damping: 0.12 + damp * 0.65)

        case .megaphone:
            let n = Int(0.11 * sr)
            left = [Float](repeating: 0, count: n)
            right = [Float](repeating: 0, count: n)
            let hornHz = 780.0 + room * 1150.0
            let tau = max(0.008, 0.012 + dec * 0.032)
            var ring = [Float](repeating: 0, count: n)
            for i in 0..<n {
                let t = Float(i) / sr
                let r1 = sinf(2.0 * Float.pi * hornHz * t) * expf(-t / tau)
                let r2 = 0.45 * sinf(2.0 * Float.pi * hornHz * 1.92 * t) * expf(-t / (tau * 0.6))
                ring[i] = r1 + r2
                left[i] = ring[i]
                right[i] = ring[i] * 0.96
            }
            if preMs > 2 {
                let d = min(n - 1, Int(preMs * 0.35 * sr / 1000.0))
                for i in d..<n {
                    left[i] += ring[i - d] * 0.35
                    right[i] += ring[i - d] * 0.30
                }
            }
            lowpass1Pole(&left, &right, damping: min(0.85, 0.25 + damp * 0.55))

        case .reverb:
            let rt60 = 0.30 + room * 1.7 + dec * 1.8
            let irSec = min(3.4, max(0.45, rt60 * 0.90))
            let n = Int(irSec * sr)
            left = [Float](repeating: 0, count: n)
            right = [Float](repeating: 0, count: n)
            var rng = SeededRNG(seed: 4242)
            let preIdx = min(n - 1, Int(preMs * sr / 1000.0))
            let early: [(Float, Float, Float)] = [
                (5.0, 0.52, 0.28),
                (11.0, 0.25, 0.52),
                (19.0, 0.42, 0.30),
                (29.0, 0.28, 0.42),
                (43.0, 0.30, 0.22),
            ]
            for e in early {
                let pos = preIdx + Int(e.0 * (0.45 + room) * sr / 1000.0)
                if pos < n {
                    left[pos] += e.1
                    right[pos] += e.2
                }
            }
            var nL = [Float](repeating: 0, count: n)
            var nR = [Float](repeating: 0, count: n)
            for i in 0..<n {
                nL[i] = rng.nextGaussian()
                nR[i] = rng.nextGaussian()
            }
            lowpass1Pole(&nL, &nR, damping: damp)
            let fade = min(Int(0.012 * sr), n - preIdx)
            if preIdx < n {
                for i in preIdx..<n {
                    let k = Float(i - preIdx)
                    var env = expf(-6.9078 * k / (rt60 * sr))
                    if fade > 1 && (i - preIdx) < fade {
                        env *= Float(i - preIdx) / Float(fade - 1)
                    }
                    left[i] += nL[i] * env * 0.24
                    right[i] += nR[i] * env * 0.24
                }
            }
        }

        // L2-normalize wet energy
        var sumSqL: Float = 0
        var sumSqR: Float = 0
        for i in 0..<left.count {
            sumSqL += left[i] * left[i]
            sumSqR += right[i] * right[i]
        }
        let l2 = sqrtf(max(sumSqL, sumSqR))
        if l2 > 1e-9 {
            let inv = 1.0 / l2
            for i in 0..<left.count {
                left[i] *= inv
                right[i] *= inv
            }
        }

        // Mix dry + wet
        let dryW = cosf(0.42 * Float.pi * 0.5 * wetMix)
        let wetW = 0.72 * wetMix
        for i in 0..<left.count {
            left[i] *= wetW
            right[i] *= wetW
        }
        if !left.isEmpty {
            left[0] += dryW
            right[0] += dryW
        }

        // L1 compensation gain for FFmpeg afir=irnorm=1
        var l1L: Float = 0
        var l1R: Float = 0
        var peak: Float = 0
        for i in 0..<left.count {
            let al = abs(left[i])
            let ar = abs(right[i])
            l1L += al
            l1R += ar
            if al > peak { peak = al }
            if ar > peak { peak = ar }
        }
        let l1 = max(1.0, max(l1L, l1R))
        let compDB = Double(min(55.0, max(0.0, 20.0 * log10f(l1))))
        let roundedComp = (compDB * 100.0).rounded() / 100.0

        // Peak safety scale below 0.95
        if peak > 0.95 {
            let s = 0.95 / peak
            for i in 0..<left.count {
                left[i] *= s
                right[i] *= s
            }
        }

        let b64 = encodeFloat32StereoWAVBase64(left: left, right: right, sampleRate: sampleRate)
        return SynthesisResult(base64WAV: b64, compensationGainDB: roundedComp)
    }

    private static func lowpass1Pole(_ left: inout [Float], _ right: inout [Float], damping: Float) {
        let alpha = max(0.06, min(0.96, 1.0 - 0.88 * damping))
        var pL: Float = 0
        var pR: Float = 0
        for i in 0..<left.count {
            pL += alpha * (left[i] - pL)
            pR += alpha * (right[i] - pR)
            left[i] = pL
            right[i] = pR
        }
    }

    private static func encodeFloat32StereoWAVBase64(left: [Float], right: [Float], sampleRate: Int) -> String {
        let frames = min(left.count, right.count)
        let channels = 2
        let blockAlign = channels * 4
        let dataSize = UInt32(frames * blockAlign)
        let byteRate = UInt32(sampleRate * blockAlign)

        var data = Data(capacity: 44 + Int(dataSize))
        func appendU32(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        func appendU16(_ v: UInt16) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }

        data.append(contentsOf: "RIFF".utf8)
        appendU32(36 + dataSize)
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        appendU32(16)            // PCM/float chunk size
        appendU16(3)             // IEEE float
        appendU16(UInt16(channels))
        appendU32(UInt32(sampleRate))
        appendU32(byteRate)
        appendU16(UInt16(blockAlign))
        appendU16(32)            // bits per sample
        data.append(contentsOf: "data".utf8)
        appendU32(dataSize)

        for i in 0..<frames {
            var sl = max(-1.0, min(1.0, left[i])).bitPattern.littleEndian
            var sr = max(-1.0, min(1.0, right[i])).bitPattern.littleEndian
            withUnsafeBytes(of: &sl) { data.append(contentsOf: $0) }
            withUnsafeBytes(of: &sr) { data.append(contentsOf: $0) }
        }

        return data.base64EncodedString()
    }
}
