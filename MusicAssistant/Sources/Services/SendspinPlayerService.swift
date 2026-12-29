import AVFoundation
import Combine
import Foundation
import UIKit

enum SendspinState: Equatable {
    case idle
    case connecting
    case ready
    case playing
    case error(String)

    var label: String {
        switch self {
        case .idle: return "Aus"
        case .connecting: return "Verbinde..."
        case .ready: return "Bereit"
        case .playing: return "Spielt auf iPhone"
        case .error(let msg): return "Fehler: \(msg)"
        }
    }
}

/// Optional local iPhone audio receiver using Music Assistant's `/sendspin` WebSocket endpoint
/// (with proxy auth and LAN `:8927` fallback) and `AVAudioEngine` + `AVAudioPlayerNode` PCM playback.
@MainActor
final class SendspinPlayerService: ObservableObject {
    @Published var state: SendspinState = .idle
    @Published var endpointLabel: String = ""
    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "ma_ios_sendspin_enabled")
        }
    }
    @Published var playerName: String {
        didSet {
            UserDefaults.standard.set(playerName, forKey: "ma_ios_sendspin_name")
        }
    }
    @Published var localVolume: Float = 1.0 {
        didSet {
            playerNode.volume = isMuted ? 0 : localVolume
        }
    }
    @Published var isMuted: Bool = false {
        didSet {
            playerNode.volume = isMuted ? 0 : localVolume
        }
    }

    let clientId: String
    var onLog: ((String) -> Void)?
    var onReady: (() -> Void)?

    private struct ConnectionCandidate {
        let url: URL
        let useProxyAuth: Bool
        let label: String
    }

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private var currentSampleRate: Double = 48_000
    private var currentBitDepth: Int = 16
    private var currentChannels: Int = 2
    private var streamFormat: AVAudioFormat?
    private var wsTask: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var clockTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var lastBaseURL: String = ""
    private var lastToken: String = ""
    private var outputDelayMs: Int = 0
    private var reconnectAttempt: Int = 0
    private var pendingBuffers: Int = 0
    private var clockOffsetUs: Int64 = 0
    private var clockOffsets: [Int64] = []
    private var observers: [NSObjectProtocol] = []

    init() {
        let savedId = UserDefaults.standard.string(forKey: "ma_ios_sendspin_client_id")
        if let savedId, !savedId.isEmpty {
            self.clientId = savedId
        } else {
            let newId = "ma-ios-\(UUID().uuidString.prefix(12).lowercased())"
            UserDefaults.standard.set(newId, forKey: "ma_ios_sendspin_client_id")
            self.clientId = newId
        }
        self.isEnabled = UserDefaults.standard.bool(forKey: "ma_ios_sendspin_enabled")
        self.playerName = UserDefaults.standard.string(forKey: "ma_ios_sendspin_name") ?? UIDevice.current.name
        engine.attach(playerNode)
        registerAudioObservers()
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - Public Control

    func start(baseURL: String, token: String) {
        lastBaseURL = baseURL
        lastToken = token
        stop(resetEnabled: false, sendGoodbye: false)

        let candidates = buildCandidates(baseURL: baseURL, token: token)
        guard !candidates.isEmpty else {
            let msg = "Ungültige URL"
            state = .error(msg)
            onLog?(msg)
            return
        }

        do {
            try configureAudioSession()
            configureEngine(sampleRate: 48_000, channels: 2)
        } catch {
            let msg = "AudioSession: \(error.localizedDescription)"
            state = .error(msg)
            onLog?(msg)
            return
        }

        state = .connecting
        endpointLabel = ""
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)

        receiveTask = Task { [weak self] in
            guard let self else { return }
            await self.connectAndRun(candidates: candidates, token: cleanToken)
        }
    }

    func reconnect() {
        guard isEnabled, !lastBaseURL.isEmpty else { return }
        reconnectAttempt = 0
        start(baseURL: lastBaseURL, token: lastToken)
    }

    func stop(resetEnabled: Bool = false, sendGoodbye: Bool = true) {
        if resetEnabled {
            isEnabled = false
            reconnectAttempt = 0
        }
        reconnectTask?.cancel()
        reconnectTask = nil
        clockTask?.cancel()
        clockTask = nil
        receiveTask?.cancel()
        receiveTask = nil

        if let task = wsTask {
            wsTask = nil
            if sendGoodbye {
                let goodbye: [String: Any] = [
                    "type": "client/goodbye",
                    "payload": ["reason": "shutdown"],
                ]
                if let data = try? JSONSerialization.data(withJSONObject: goodbye) {
                    let text = String(decoding: data, as: UTF8.self)
                    task.send(.string(text)) { _ in
                        task.cancel(with: .goingAway, reason: nil)
                    }
                } else {
                    task.cancel(with: .goingAway, reason: nil)
                }
            } else {
                task.cancel(with: .goingAway, reason: nil)
            }
        }

        pendingBuffers = 0
        endpointLabel = ""
        playerNode.stop()
        if engine.isRunning { engine.stop() }
        state = .idle
    }

    // MARK: - Connection Candidates & Handshake

    private func buildCandidates(baseURL: String, token: String) -> [ConnectionCandidate] {
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        var result: [ConnectionCandidate] = []
        var seen = Set<String>()

        func appendUnique(url: URL?, useProxyAuth: Bool, label: String) {
            guard let url, !seen.contains(url.absoluteString) else { return }
            seen.insert(url.absoluteString)
            result.append(ConnectionCandidate(url: url, useProxyAuth: useProxyAuth, label: label))
        }

        let proxyURL = MAWebSocketClient.webSocketURL(baseURL: baseURL, path: "/sendspin")
        var directURL: URL?
        if var comps = URLComponents(string: MAWebSocketClient.normalizeBaseURL(baseURL)),
           comps.host != nil {
            comps.scheme = "ws"
            comps.port = 8927
            comps.path = "/sendspin"
            comps.query = nil
            comps.fragment = nil
            directURL = comps.url
        }

        if !cleanToken.isEmpty {
            appendUnique(url: proxyURL, useProxyAuth: true, label: "Proxy (/sendspin)")
            appendUnique(url: directURL, useProxyAuth: false, label: "Direkt (:8927)")
        } else {
            appendUnique(url: directURL, useProxyAuth: false, label: "Direkt (:8927)")
            appendUnique(url: proxyURL, useProxyAuth: false, label: "Proxy (/sendspin)")
        }

        return result
    }

    private func connectAndRun(candidates: [ConnectionCandidate], token: String) async {
        var lastError = "Verbindung fehlgeschlagen"

        for candidate in candidates {
            if Task.isCancelled || !isEnabled { return }

            onLog?("Verbinde über \(candidate.label) (\(candidate.url.absoluteString))")
            let task = URLSession.shared.webSocketTask(with: candidate.url)
            task.maximumMessageSize = 16 * 1024 * 1024
            self.wsTask = task
            task.resume()

            var didHandshake = false
            do {
                if candidate.useProxyAuth {
                    let auth: [String: Any] = [
                        "type": "auth",
                        "token": token,
                        "client_id": clientId,
                    ]
                    try await sendJSONAsync(auth, on: task)
                    let authMsg = try await receiveWithTimeout(on: task, seconds: 10)
                    guard case .string(let authText) = authMsg,
                          let authData = authText.data(using: .utf8),
                          let authObj = try? JSONSerialization.jsonObject(with: authData) as? [String: Any],
                          (authObj["type"] as? String) == "auth_ok" else {
                        let desc = closeDescription(for: task, fallbackText: "Auth abgelehnt")
                        lastError = "\(candidate.label): \(desc)"
                        onLog?(lastError)
                        if self.wsTask === task { self.wsTask = nil }
                        task.cancel(with: .goingAway, reason: nil)
                        continue
                    }
                    onLog?("\(candidate.label): auth_ok")
                }

                try await sendJSONAsync(clientHelloPayload(), on: task)

                // Wait strictly for server/hello before starting client/time loop (prevents aiosendspin race).
                let deadline = Date().addingTimeInterval(10)
                while !didHandshake {
                    if Task.isCancelled || !isEnabled {
                        if self.wsTask === task { self.wsTask = nil }
                        task.cancel(with: .goingAway, reason: nil)
                        return
                    }
                    let remaining = max(0.5, deadline.timeIntervalSinceNow)
                    let msg = try await receiveWithTimeout(on: task, seconds: remaining)
                    if case .string(let text) = msg, let mtype = messageType(in: text), mtype == "server/hello" {
                        didHandshake = true
                        reconnectAttempt = 0
                        endpointLabel = candidate.label
                        clockOffsets.removeAll()
                        state = .ready
                        sendPlayerState(on: task)
                        startClockLoop(on: task)
                        onLog?("Verbunden über \(candidate.label)")
                        onReady?()
                    } else if case .string(let text) = msg {
                        handleText(text, on: task)
                    }
                    if !didHandshake && Date() >= deadline {
                        throw URLError(.timedOut)
                    }
                }

                while !Task.isCancelled && isEnabled && self.wsTask === task {
                    let msg = try await task.receive()
                    switch msg {
                    case .string(let text):
                        handleText(text, on: task)
                    case .data(let raw):
                        handleBinary(raw)
                    @unknown default:
                        continue
                    }
                }
                return
            } catch {
                if Task.isCancelled || !isEnabled {
                    if self.wsTask === task { self.wsTask = nil }
                    task.cancel(with: .goingAway, reason: nil)
                    return
                }
                let reason = closeDescription(for: task, fallbackError: error)
                lastError = "\(candidate.label): \(reason)"
                onLog?(lastError)

                if self.wsTask === task {
                    clockTask?.cancel()
                    clockTask = nil
                    self.wsTask = nil
                    pendingBuffers = 0
                    playerNode.stop()
                }
                task.cancel(with: .goingAway, reason: nil)

                if didHandshake {
                    state = .error(reason)
                    scheduleReconnect()
                    return
                }
            }
        }

        if isEnabled && !Task.isCancelled {
            endpointLabel = ""
            state = .error(lastError)
            scheduleReconnect()
        }
    }

    private func scheduleReconnect() {
        reconnectTask?.cancel()
        guard isEnabled, !lastBaseURL.isEmpty else { return }
        let delays: [UInt64] = [2, 4, 8, 15]
        let delaySec = delays[min(reconnectAttempt, delays.count - 1)]
        reconnectAttempt += 1
        onLog?("Reconnect in \(delaySec)s (Versuch \(reconnectAttempt))")
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delaySec * 1_000_000_000)
            guard !Task.isCancelled, let self, self.isEnabled, !self.lastBaseURL.isEmpty else { return }
            self.start(baseURL: self.lastBaseURL, token: self.lastToken)
        }
    }

    // MARK: - Audio Session & Engine

    private func registerAudioObservers() {
        let nc = NotificationCenter.default
        let interruptObs = nc.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: nil
        ) { [weak self] note in
            let typeRaw = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue
            let optionsRaw = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? NSNumber)?.uintValue ?? 0
            Task { @MainActor [weak self] in
                self?.handleInterruption(typeRaw: typeRaw, optionsRaw: optionsRaw)
            }
        }
        let routeObs = nc.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: nil
        ) { [weak self] note in
            let reasonRaw = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber)?.uintValue
            Task { @MainActor [weak self] in
                self?.handleRouteChange(reasonRaw: reasonRaw)
            }
        }
        observers = [interruptObs, routeObs]
    }

    private func handleInterruption(typeRaw: UInt?, optionsRaw: UInt) {
        guard let typeRaw, let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
        switch type {
        case .began:
            if playerNode.isPlaying { playerNode.pause() }
            onLog?("Audio-Unterbrechung begonnen")
        case .ended:
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
            onLog?("Audio-Unterbrechung beendet (resume=\(options.contains(.shouldResume)))")
            resumeAudioIfActive()
        @unknown default:
            break
        }
    }

    private func handleRouteChange(reasonRaw: UInt?) {
        guard let reasonRaw, let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else { return }
        switch reason {
        case .newDeviceAvailable, .oldDeviceUnavailable, .override, .categoryChange:
            onLog?("Audio-Route geändert (\(reason.rawValue))")
            resumeAudioIfActive()
        default:
            break
        }
    }

    private func resumeAudioIfActive() {
        guard isEnabled, state == .playing || state == .ready else { return }
        do {
            try configureAudioSession()
            if !engine.isRunning {
                try engine.start()
            }
            if state == .playing && !playerNode.isPlaying {
                playerNode.play()
            }
        } catch {
            let msg = "Audio-Resume: \(error.localizedDescription)"
            onLog?(msg)
        }
    }

    private func configureAudioSession() throws {
        // Never pass .allowAirPlay with .playback on iOS: it throws OSStatus -50 (paramErr).
        // .playback already enables AirPlay and Bluetooth A2DP routing implicitly.
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [])
        try session.setActive(true)
    }

    private func configureEngine(sampleRate: Double, channels: Int) {
        let ch = AVAudioChannelCount(max(1, min(2, channels)))
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: ch) else { return }
        if engine.isRunning {
            playerNode.stop()
            engine.stop()
        }
        engine.disconnectNodeOutput(playerNode)
        engine.connect(playerNode, to: engine.mainMixerNode, format: fmt)
        self.streamFormat = fmt
        self.currentSampleRate = sampleRate
        self.currentChannels = Int(ch)
        self.pendingBuffers = 0
        playerNode.volume = isMuted ? 0 : localVolume
        do {
            try engine.start()
        } catch {
            let msg = "Engine: \(error.localizedDescription)"
            state = .error(msg)
            onLog?(msg)
        }
    }

    // MARK: - Protocol Helpers

    private func monotonicUs() -> Int64 {
        Int64(ProcessInfo.processInfo.systemUptime * 1_000_000.0)
    }

    private func messageType(in text: String) -> String? {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return obj["type"] as? String
    }

    private func closeDescription(
        for task: URLSessionWebSocketTask,
        fallbackError: Error? = nil,
        fallbackText: String? = nil
    ) -> String {
        let code = task.closeCode.rawValue
        let reasonText: String
        if let reasonData = task.closeReason, let decoded = String(data: reasonData, encoding: .utf8), !decoded.isEmpty {
            reasonText = decoded
        } else {
            reasonText = ""
        }
        if code != 0 {
            return reasonText.isEmpty ? "WS Close \(code)" : "WS \(code): \(reasonText)"
        }
        if let fallbackText, !fallbackText.isEmpty {
            return fallbackText
        }
        if let fallbackError {
            return fallbackError.localizedDescription
        }
        return "Getrennt"
    }

    private func sendJSON(_ obj: [String: Any], on task: URLSessionWebSocketTask) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        task.send(.string(String(decoding: data, as: UTF8.self))) { _ in }
    }

    private func sendJSONAsync(_ obj: [String: Any], on task: URLSessionWebSocketTask) async throws {
        let data = try JSONSerialization.data(withJSONObject: obj)
        try await task.send(.string(String(decoding: data, as: UTF8.self)))
    }

    private func receiveWithTimeout(
        on task: URLSessionWebSocketTask,
        seconds: Double
    ) async throws -> URLSessionWebSocketTask.Message {
        try await withThrowingTaskGroup(of: URLSessionWebSocketTask.Message.self) { group in
            group.addTask {
                try await task.receive()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(max(0.2, seconds) * 1_000_000_000))
                task.cancel(with: .goingAway, reason: "Handshake timeout".data(using: .utf8))
                throw URLError(.timedOut)
            }
            guard let first = try await group.next() else {
                throw URLError(.timedOut)
            }
            group.cancelAll()
            return first
        }
    }

    private func clientHelloPayload() -> [String: Any] {
        [
            "type": "client/hello",
            "payload": [
                "client_id": clientId,
                "name": playerName,
                "version": 1,
                "supported_roles": ["player@v1"],
                "device_info": [
                    "product_name": UIDevice.current.model,
                    "manufacturer": "Apple",
                    "software_version": UIDevice.current.systemVersion,
                ],
                "player@v1_support": [
                    "supported_formats": [
                        ["codec": "pcm", "channels": 2, "sample_rate": 48000, "bit_depth": 16],
                        ["codec": "pcm", "channels": 2, "sample_rate": 44100, "bit_depth": 16],
                        ["codec": "pcm", "channels": 2, "sample_rate": 48000, "bit_depth": 24],
                        ["codec": "pcm", "channels": 2, "sample_rate": 44100, "bit_depth": 24],
                    ],
                    "buffer_capacity": 4_194_304,
                    "supported_commands": ["volume", "mute"],
                ],
            ],
        ]
    }

    private func sendPlayerState(on task: URLSessionWebSocketTask) {
        let msg: [String: Any] = [
            "type": "client/state",
            "payload": [
                "available": true,
                "player": [
                    "state": "synchronized",
                    "volume": Int(round(localVolume * 100)),
                    "muted": isMuted,
                    "output_delay_ms": outputDelayMs,
                    "required_lead_time_ms": 250,
                    "min_buffer_ms": 150,
                    "supported_commands": ["volume", "mute"],
                ],
            ],
        ]
        sendJSON(msg, on: task)
    }

    private func startClockLoop(on task: URLSessionWebSocketTask) {
        clockTask?.cancel()
        clockTask = Task { [weak self] in
            var sent = 0
            while !Task.isCancelled {
                guard let self, self.wsTask === task else { return }
                let msg: [String: Any] = [
                    "type": "client/time",
                    "payload": ["client_transmitted": self.monotonicUs()],
                ]
                self.sendJSON(msg, on: task)
                sent += 1
                let delay: UInt64 = sent < 5 ? 300_000_000 : 4_000_000_000
                try? await Task.sleep(nanoseconds: delay)
            }
        }
    }

    // MARK: - Message Handling

    private func handleText(_ text: String, on task: URLSessionWebSocketTask) {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let mtype = obj["type"] as? String else {
            return
        }
        let payload = obj["payload"] as? [String: Any] ?? [:]

        switch mtype {
        case "server/hello":
            state = .ready
            sendPlayerState(on: task)
        case "server/activate":
            sendPlayerState(on: task)
        case "server/time":
            if let t1 = (payload["client_transmitted"] as? NSNumber)?.int64Value,
               let t2 = (payload["server_received"] as? NSNumber)?.int64Value,
               let t3 = (payload["server_transmitted"] as? NSNumber)?.int64Value {
                let t4 = monotonicUs()
                let off = ((t2 - t1) + (t3 - t4)) / 2
                clockOffsets.append(off)
                if clockOffsets.count > 9 { clockOffsets.removeFirst() }
                let sorted = clockOffsets.sorted()
                clockOffsetUs = sorted[sorted.count / 2]
            }
        case "stream/start":
            pendingBuffers = 0
            if let playerDict = payload["player"] as? [String: Any] {
                let sr = (playerDict["sample_rate"] as? NSNumber)?.doubleValue ?? 48_000
                let ch = (playerDict["channels"] as? NSNumber)?.intValue ?? 2
                let bd = (playerDict["bit_depth"] as? NSNumber)?.intValue ?? 16
                currentBitDepth = bd
                if sr != currentSampleRate || ch != currentChannels || streamFormat == nil {
                    configureEngine(sampleRate: sr, channels: ch)
                }
            }
            try? configureAudioSession()
            if !engine.isRunning {
                try? engine.start()
            }
            if !playerNode.isPlaying {
                playerNode.play()
            }
            state = .playing
        case "stream/clear":
            pendingBuffers = 0
            playerNode.stop()
            if engine.isRunning { playerNode.play() }
        case "stream/end":
            pendingBuffers = 0
            playerNode.stop()
            state = .ready
        case "server/command":
            if let playerCmd = payload["player"] as? [String: Any],
               let cmd = playerCmd["command"] as? String {
                if cmd == "volume", let vol = (playerCmd["volume"] as? NSNumber)?.floatValue {
                    localVolume = max(0, min(1, vol / 100.0))
                } else if cmd == "mute", let muted = playerCmd["mute"] as? Bool {
                    isMuted = muted
                } else if cmd == "set_output_delay" || cmd == "set_static_delay" {
                    let rawDelay = (playerCmd["output_delay_ms"] as? NSNumber)?.intValue
                        ?? (playerCmd["static_delay_ms"] as? NSNumber)?.intValue
                    if let rawDelay {
                        outputDelayMs = max(0, min(5000, rawDelay))
                    }
                }
                sendPlayerState(on: task)
            }
        default:
            break
        }
    }

    private func handleBinary(_ data: Data) {
        // Plaintext (legacy/unencrypted) client/hello connections on aiosendspin==14.0.0 ALWAYS receive
        // a 9-byte player audio header (>Bq): byte 0 = 4, bytes 1..8 = big-endian int64 timestamp_us, rest = PCM.
        guard data.count > 9, data[0] == 4, let fmt = streamFormat else { return }
        let pcm = data.subdata(in: 9..<data.count)
        let bytesPerSample: Int
        switch currentBitDepth {
        case 32: bytesPerSample = 4
        case 24: bytesPerSample = 3
        default: bytesPerSample = 2
        }
        let frameSize = bytesPerSample * currentChannels
        guard frameSize > 0 else { return }
        let frameCount = pcm.count / frameSize
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(frameCount)),
              let chData = buffer.floatChannelData else {
            return
        }
        buffer.frameLength = AVAudioFrameCount(frameCount)

        pcm.withUnsafeBytes { raw in
            guard let ptr = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            if currentBitDepth == 32 {
                for f in 0..<frameCount {
                    for c in 0..<currentChannels {
                        let o = f * frameSize + c * 4
                        let b0 = UInt32(ptr[o])
                        let b1 = UInt32(ptr[o + 1]) << 8
                        let b2 = UInt32(ptr[o + 2]) << 16
                        let b3 = UInt32(ptr[o + 3]) << 24
                        let s32 = Int32(bitPattern: b0 | b1 | b2 | b3)
                        chData[c][f] = Float(s32) / 2_147_483_648.0
                    }
                }
            } else if currentBitDepth == 24 {
                for f in 0..<frameCount {
                    for c in 0..<currentChannels {
                        let o = f * frameSize + c * 3
                        let b0 = Int32(ptr[o])
                        let b1 = Int32(ptr[o + 1]) << 8
                        let b2 = Int32(Int8(bitPattern: ptr[o + 2])) << 16
                        let s24 = b0 | b1 | b2
                        chData[c][f] = Float(s24) / 8_388_608.0
                    }
                }
            } else {
                for f in 0..<frameCount {
                    for c in 0..<currentChannels {
                        let o = f * frameSize + c * 2
                        let lo = UInt16(ptr[o])
                        let hi = UInt16(ptr[o + 1]) << 8
                        let s16 = Int16(bitPattern: lo | hi)
                        chData[c][f] = Float(s16) / 32_768.0
                    }
                }
            }
        }

        if pendingBuffers > 250 {
            playerNode.stop()
            pendingBuffers = 0
            onLog?("Audio-Puffer zurückgesetzt (>250 Chunks)")
        }

        if !engine.isRunning {
            try? engine.start()
        }
        if !playerNode.isPlaying {
            playerNode.play()
        }
        pendingBuffers += 1
        playerNode.scheduleBuffer(buffer) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.pendingBuffers > 0 {
                    self.pendingBuffers -= 1
                }
            }
        }
        if state != .playing {
            state = .playing
        }
    }
}
