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
/// with `AVAudioEngine` + `AVAudioPlayerNode` PCM playback.
@MainActor
final class SendspinPlayerService: ObservableObject {
    @Published var state: SendspinState = .idle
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

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private var currentSampleRate: Double = 48_000
    private var currentBitDepth: Int = 16
    private var currentChannels: Int = 2
    private var streamFormat: AVAudioFormat?
    private var wsTask: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var clockTask: Task<Void, Never>?
    private var clockOffsetUs: Int64 = 0
    private var clockOffsets: [Int64] = []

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
    }

    func start(baseURL: String) {
        stop(resetEnabled: false)
        guard let url = MAWebSocketClient.webSocketURL(baseURL: baseURL, path: "/sendspin") else {
            state = .error("Ungültige URL")
            return
        }
        do {
            try configureAudioSession()
            configureEngine(sampleRate: 48_000, channels: 2)
        } catch {
            state = .error("AudioSession: \(error.localizedDescription)")
            return
        }

        state = .connecting
        let task = URLSession.shared.webSocketTask(with: url)
        task.maximumMessageSize = 16 * 1024 * 1024
        self.wsTask = task
        task.resume()
        sendClientHello(on: task)
        startLoops(on: task)
    }

    func stop(resetEnabled: Bool = false) {
        if resetEnabled { isEnabled = false }
        receiveTask?.cancel()
        clockTask?.cancel()
        receiveTask = nil
        clockTask = nil
        wsTask?.cancel(with: .goingAway, reason: nil)
        wsTask = nil
        playerNode.stop()
        if engine.isRunning { engine.stop() }
        state = .idle
    }

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [.allowAirPlay, .allowBluetoothA2DP])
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
        playerNode.volume = isMuted ? 0 : localVolume
        do {
            try engine.start()
        } catch {
            state = .error("Engine: \(error.localizedDescription)")
        }
    }

    private func monotonicUs() -> Int64 {
        Int64(ProcessInfo.processInfo.systemUptime * 1_000_000.0)
    }

    private func sendJSON(_ obj: [String: Any], on task: URLSessionWebSocketTask) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        task.send(.string(String(decoding: data, as: UTF8.self))) { _ in }
    }

    private func sendClientHello(on task: URLSessionWebSocketTask) {
        let hello: [String: Any] = [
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
                    ],
                    "buffer_capacity": 4_194_304,
                    "supported_commands": ["volume", "mute"],
                ],
            ],
        ]
        sendJSON(hello, on: task)
    }

    private func sendPlayerState(on task: URLSessionWebSocketTask) {
        let msg: [String: Any] = [
            "type": "client/state",
            "payload": [
                "player": [
                    "state": "synchronized",
                    "volume": Int(round(localVolume * 100)),
                    "muted": isMuted,
                ],
            ],
        ]
        sendJSON(msg, on: task)
    }

    private func startLoops(on task: URLSessionWebSocketTask) {
        receiveTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                do {
                    let msg = try await task.receive()
                    switch msg {
                    case .string(let text):
                        self.handleText(text, on: task)
                    case .data(let raw):
                        self.handleBinary(raw)
                    @unknown default:
                        continue
                    }
                } catch {
                    if self.wsTask === task {
                        self.state = .error("Getrennt")
                    }
                    return
                }
            }
        }

        clockTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.wsTask === task else { return }
                let msg: [String: Any] = [
                    "type": "client/time",
                    "payload": ["client_transmitted": self.monotonicUs()],
                ]
                self.sendJSON(msg, on: task)
                let delay: UInt64 = self.clockOffsets.isEmpty ? 300_000_000 : 4_000_000_000
                try? await Task.sleep(nanoseconds: delay)
            }
        }
    }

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
            if let playerDict = payload["player"] as? [String: Any] {
                let sr = (playerDict["sample_rate"] as? NSNumber)?.doubleValue ?? 48_000
                let ch = (playerDict["channels"] as? NSNumber)?.intValue ?? 2
                let bd = (playerDict["bit_depth"] as? NSNumber)?.intValue ?? 16
                currentBitDepth = bd
                if sr != currentSampleRate || ch != currentChannels || streamFormat == nil {
                    configureEngine(sampleRate: sr, channels: ch)
                }
            }
            if !engine.isRunning {
                try? engine.start()
            }
            if !playerNode.isPlaying {
                playerNode.play()
            }
            state = .playing
        case "stream/clear":
            playerNode.stop()
            if engine.isRunning { playerNode.play() }
        case "stream/end":
            playerNode.stop()
            state = .ready
        case "server/command":
            if let playerCmd = payload["player"] as? [String: Any],
               let cmd = playerCmd["command"] as? String {
                if cmd == "volume", let vol = (playerCmd["volume"] as? NSNumber)?.floatValue {
                    localVolume = max(0, min(1, vol / 100.0))
                } else if cmd == "mute", let muted = playerCmd["mute"] as? Bool {
                    isMuted = muted
                }
                sendPlayerState(on: task)
            }
        default:
            break
        }
    }

    private func handleBinary(_ data: Data) {
        // Sendspin player audio frame: byte 0 = 4, bytes 1..8 = big-endian int64 timestamp_us, rest = PCM
        guard data.count > 9, data[0] == 4, let fmt = streamFormat else { return }
        let pcm = data.subdata(in: 9..<data.count)
        let bytesPerSample = currentBitDepth == 24 ? 3 : 2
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
            if currentBitDepth == 24 {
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

        if !engine.isRunning {
            try? engine.start()
        }
        if !playerNode.isPlaying {
            playerNode.play()
        }
        playerNode.scheduleBuffer(buffer)
        if state != .playing {
            state = .playing
        }
    }
}
