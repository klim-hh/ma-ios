import Accelerate
import Combine
import Foundation

/// Native Accelerate vDSP 2048-point FFT analyzer mirroring MA DSP Studio's `/milkdrop_visualizer` stream.
final class RTAAnalyzer {
    static let fftSize = 2048
    static let halfSize = 1024
    static let numBins = 64
    static let minFreq: Double = 20.0
    static let maxFreq: Double = 20_000.0
    static let sampleRate: Double = 44_100.0

    private let log2n = vDSP_Length(11) // 2^11 = 2048
    private let fftSetup: FFTSetup?
    private var window: [Float]
    private let windowNorm: Float
    private var lo: [Int]
    private var hi: [Int]
    private var centers: [Float]
    private var prevSamples = [Float](repeating: 0, count: 1024)

    init() {
        self.fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
        var win = [Float](repeating: 0, count: Self.fftSize)
        vDSP_hann_window(&win, vDSP_Length(Self.fftSize), Int32(vDSP_HANN_NORM))
        self.window = win
        var sum: Float = 0
        vDSP_sve(win, 1, &sum, vDSP_Length(Self.fftSize))
        self.windowNorm = 2.0 / max(1.0, sum)

        let fMax = min(Self.maxFreq, Self.sampleRate * 0.49)
        let ratio = pow(fMax / Self.minFreq, 1.0 / Double(Self.numBins))
        let binHz = Self.sampleRate / Double(Self.fftSize)

        var loArr = [Int](repeating: 1, count: Self.numBins)
        var hiArr = [Int](repeating: 1, count: Self.numBins)
        var ctrArr = [Float](repeating: 1, count: Self.numBins)
        for i in 0..<Self.numBins {
            let e0 = Self.minFreq * pow(ratio, Double(i))
            let e1 = Self.minFreq * pow(ratio, Double(i + 1))
            let c = sqrt(e0 * e1) / binHz
            let k0 = max(1, min(Self.halfSize, Int(floor(e0 / binHz))))
            let k1 = max(k0, min(Self.halfSize, Int(ceil(e1 / binHz))))
            loArr[i] = k0
            hiArr[i] = k1
            ctrArr[i] = Float(c)
        }
        self.lo = loArr
        self.hi = hiArr
        self.centers = ctrArr
    }

    deinit {
        if let setup = fftSetup {
            vDSP_destroy_fftsetup(setup)
        }
    }

    func reset() {
        prevSamples = [Float](repeating: 0, count: 1024)
    }

    func analyze(pcmUInt8: Data) -> (bins: [Float], rms: Float, peak: Float)? {
        guard pcmUInt8.count >= 1024, let setup = fftSetup else { return nil }
        var cur = [Float](repeating: 0, count: 1024)
        pcmUInt8.withUnsafeBytes { raw in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            for i in 0..<1024 {
                cur[i] = (Float(ptr[i]) - 128.0) / 127.0
            }
        }

        // RMS & Peak of current block
        var rmsVal: Float = 0
        vDSP_rmsqv(cur, 1, &rmsVal, 1024)
        var peakVal: Float = 0
        vDSP_maxmgv(cur, 1, &peakVal, 1024)
        let rmsDB = 20.0 * log10(max(1e-5, rmsVal))
        let peakDB = 20.0 * log10(max(1e-5, peakVal))

        // Build 2048-sample windowed block
        var block = [Float](repeating: 0, count: Self.fftSize)
        for i in 0..<1024 { block[i] = prevSamples[i] }
        for i in 0..<1024 { block[1024 + i] = cur[i] }
        prevSamples = cur
        vDSP_vmul(block, 1, window, 1, &block, 1, vDSP_Length(Self.fftSize))

        // Real FFT using vDSP split complex
        var real = [Float](repeating: 0, count: Self.halfSize)
        var imag = [Float](repeating: 0, count: Self.halfSize)
        var mags = [Float](repeating: 0, count: Self.halfSize)

        real.withUnsafeMutableBufferPointer { rBuf in
            imag.withUnsafeMutableBufferPointer { iBuf in
                var split = DSPSplitComplex(realp: rBuf.baseAddress!, imagp: iBuf.baseAddress!)
                block.withUnsafeBytes { rawBlock in
                    let complexPtr = rawBlock.bindMemory(to: DSPComplex.self)
                    vDSP_ctoz(complexPtr.baseAddress!, 2, &split, 1, vDSP_Length(Self.halfSize))
                }
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvabs(&split, 1, &mags, 1, vDSP_Length(Self.halfSize))
            }
        }

        var scale = windowNorm * 0.5
        vDSP_vsmul(mags, 1, &scale, &mags, 1, vDSP_Length(Self.halfSize))

        // Map to 64 log-spaced bins
        var out = [Float](repeating: -84, count: Self.numBins)
        let maxIdx = Self.halfSize - 1
        for i in 0..<Self.numBins {
            let k0 = min(maxIdx, lo[i])
            let k1 = min(maxIdx, hi[i])
            let val: Float
            if k1 - k0 <= 1 {
                let c = min(Float(maxIdx), max(1, centers[i]))
                let idx0 = Int(c)
                let frac = c - Float(idx0)
                let idx1 = min(maxIdx, idx0 + 1)
                val = mags[idx0] * (1 - frac) + mags[idx1] * frac
            } else {
                var mx: Float = 0
                var sqSum: Float = 0
                let count = k1 - k0 + 1
                for k in k0...k1 {
                    let v = mags[k]
                    if v > mx { mx = v }
                    sqSum += v * v
                }
                let rmsSeg = sqrt(sqSum / Float(max(1, count)))
                val = 0.65 * mx + 0.35 * rmsSeg
            }
            let db = 20.0 * log10(max(1e-5, val))
            out[i] = max(-84.0, min(0.0, db))
        }
        return (out, max(-84.0, min(0.0, rmsDB)), max(-84.0, min(0.0, peakDB)))
    }
}

@MainActor
final class RTAService: ObservableObject {
    @Published var bins: [Float] = Array(repeating: -84, count: RTAAnalyzer.numBins)
    @Published var peakBins: [Float] = Array(repeating: -84, count: RTAAnalyzer.numBins)
    @Published var rmsDB: Float = -84
    @Published var peakDB: Float = -84
    @Published var isBeatFlash = false
    @Published var isConnected = false
    @Published var statusText = "Warte auf Audio"

    private let analyzer = RTAAnalyzer()
    private var task: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var syncTask: Task<Void, Never>?
    private var emitTask: Task<Void, Never>?
    private var pendingFrames: [(tsUs: Int64, bins: [Float], rms: Float, peak: Float)] = []
    private var pendingBeats: [(tsUs: Int64, downbeat: Bool)] = []
    private var targetBins: [Float] = Array(repeating: -84, count: RTAAnalyzer.numBins)
    private var peakTimestamps: [Double] = Array(repeating: 0, count: RTAAnalyzer.numBins)
    private var targetRms: Float = -84
    private var targetPeak: Float = -84
    private var clockOffsets: [Int64] = []
    private var clockOffsetUs: Int64 = 0
    private var beatUntil: Double = 0
    private var activeURLKey = ""

    func start(baseURL: String, token: String, playerId: String) {
        let key = "\(baseURL)||\(playerId)"
        if key == activeURLKey && task != nil { return }
        stop()
        activeURLKey = key
        guard !playerId.isEmpty,
              let baseWs = MAWebSocketClient.webSocketURL(baseURL: baseURL, path: "/milkdrop_visualizer"),
              var comps = URLComponents(url: baseWs, resolvingAgainstBaseURL: false) else {
            return
        }
        comps.queryItems = [URLQueryItem(name: "player", value: playerId)]
        guard let url = comps.url else { return }

        let wsTask = URLSession.shared.webSocketTask(with: url)
        self.task = wsTask
        wsTask.resume()
        statusText = "Verbinde RTA..."

        let authObj: [String: Any] = ["type": "auth", "token": token]
        if let authData = try? JSONSerialization.data(withJSONObject: authObj) {
            wsTask.send(.string(String(decoding: authData, as: UTF8.self))) { _ in }
        }

        startLoops(for: wsTask)
    }

    func stop() {
        activeURLKey = ""
        receiveTask?.cancel()
        syncTask?.cancel()
        emitTask?.cancel()
        receiveTask = nil
        syncTask = nil
        emitTask = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        pendingFrames.removeAll()
        pendingBeats.removeAll()
        clockOffsets.removeAll()
        clockOffsetUs = 0
        analyzer.reset()
        isConnected = false
        statusText = "Gestoppt"
    }

    private func monotonicUs() -> Int64 {
        Int64(ProcessInfo.processInfo.systemUptime * 1_000_000.0)
    }

    private func startLoops(for wsTask: URLSessionWebSocketTask) {
        receiveTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                do {
                    let msg = try await wsTask.receive()
                    switch msg {
                    case .string(let text):
                        self.handleText(text)
                    case .data(let raw):
                        self.handleBinary(raw)
                    @unknown default:
                        continue
                    }
                } catch {
                    if self.task === wsTask {
                        self.isConnected = false
                        self.statusText = "RTA getrennt"
                    }
                    return
                }
            }
        }

        syncTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.task === wsTask else { return }
                let t1 = self.monotonicUs()
                let msg: [String: Any] = [
                    "type": "client/time",
                    "payload": ["client_transmitted": t1],
                ]
                if let d = try? JSONSerialization.data(withJSONObject: msg) {
                    wsTask.send(.string(String(decoding: d, as: UTF8.self))) { _ in }
                }
                let waitNs: UInt64 = self.clockOffsets.isEmpty ? 250_000_000 : 3_000_000_000
                try? await Task.sleep(nanoseconds: waitNs)
            }
        }

        emitTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.emitTick()
                try? await Task.sleep(nanoseconds: 33_000_000) // ~30 fps
            }
        }
    }

    private func handleText(_ text: String) {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let mtype = obj["type"] as? String else {
            return
        }
        switch mtype {
        case "auth_ok":
            isConnected = true
            statusText = "Live RTA"
        case "server/time":
            if let p = obj["payload"] as? [String: Any],
               let t1 = (p["client_transmitted"] as? NSNumber)?.int64Value,
               let t2 = (p["server_received"] as? NSNumber)?.int64Value,
               let t3 = (p["server_transmitted"] as? NSNumber)?.int64Value {
                let t4 = monotonicUs()
                let off = ((t2 - t1) + (t3 - t4)) / 2
                clockOffsets.append(off)
                if clockOffsets.count > 9 { clockOffsets.removeFirst() }
                let sorted = clockOffsets.sorted()
                clockOffsetUs = sorted[sorted.count / 2]
            }
        case "stream/clear", "stream/end":
            pendingFrames.removeAll()
            pendingBeats.removeAll()
            analyzer.reset()
            targetBins = Array(repeating: -84, count: RTAAnalyzer.numBins)
            targetRms = -84
            targetPeak = -84
            statusText = mtype == "stream/end" ? "Warte auf Audio" : "Live RTA"
        default:
            break
        }
    }

    private func handleBinary(_ data: Data) {
        guard data.count >= 9 else { return }
        let tag = data[0]
        var tsBigEndian: Int64 = 0
        _ = withUnsafeMutableBytes(of: &tsBigEndian) { dst in
            data.copyBytes(to: dst, from: 1..<9)
        }
        let tsUs = Int64(bigEndian: tsBigEndian)
        if tag == 17 && data.count >= 10 {
            let isDownbeat = (data[9] & 1) != 0
            pendingBeats.append((tsUs, isDownbeat))
        } else if tag == 22 && data.count >= 1033 {
            let pcm = data.subdata(in: 9..<1033)
            if let res = analyzer.analyze(pcmUInt8: pcm) {
                pendingFrames.append((tsUs, res.bins, res.rms, res.peak))
                if pendingFrames.count > 120 {
                    pendingFrames.removeFirst(pendingFrames.count - 120)
                }
            }
        }
    }

    private func emitTick() {
        let nowMa = monotonicUs() + clockOffsetUs
        let nowSec = ProcessInfo.processInfo.systemUptime

        while let first = pendingBeats.first, first.tsUs <= nowMa {
            pendingBeats.removeFirst()
            beatUntil = nowSec + (first.downbeat ? 0.16 : 0.10)
        }
        isBeatFlash = nowSec < beatUntil

        var picked: (tsUs: Int64, bins: [Float], rms: Float, peak: Float)?
        while let first = pendingFrames.first, first.tsUs <= nowMa {
            picked = pendingFrames.removeFirst()
        }
        if let picked {
            targetBins = picked.bins
            targetRms = picked.rms
            targetPeak = picked.peak
        }

        // Smooth decay + peak hold
        var nextBins = bins
        var nextPeaks = peakBins
        for i in 0..<RTAAnalyzer.numBins {
            let t = targetBins[i]
            let cur = nextBins[i]
            nextBins[i] = t > cur ? (cur + (t - cur) * 0.65) : (cur + (t - cur) * 0.18)
            if nextBins[i] >= nextPeaks[i] {
                nextPeaks[i] = nextBins[i]
                peakTimestamps[i] = nowSec
            } else if nowSec - peakTimestamps[i] > 0.75 {
                nextPeaks[i] = max(nextBins[i], nextPeaks[i] - 0.9)
            }
        }
        bins = nextBins
        peakBins = nextPeaks
        rmsDB = targetRms > rmsDB ? (rmsDB + (targetRms - rmsDB) * 0.6) : (rmsDB + (targetRms - rmsDB) * 0.15)
        peakDB = targetPeak > peakDB ? targetPeak : max(rmsDB, peakDB - 1.2)
    }
}
