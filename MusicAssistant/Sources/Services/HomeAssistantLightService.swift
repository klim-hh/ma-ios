import Combine
import Foundation

/// Optional Home Assistant WebSocket client for the user's `ma_dsp_studio` Light-Sync engine.
@MainActor
final class HomeAssistantLightService: ObservableObject {
    @Published var isConnected = false
    @Published var statusText = "Nicht konfiguriert"
    @Published var lightStatus: [String: JSONValue] = [:]
    @Published var enabled = false
    @Published var pattern = "shockwave"
    @Published var colorMode = "neon_club"
    @Published var sensitivity: Double = 1.4
    @Published var smoothing: Double = 0.35

    private var wsTask: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var nextId = 1
    private var pending: [Int: CheckedContinuation<JSONValue, Error>] = [:]

    func connect(url rawURL: String, token: String) async throws {
        disconnect()
        let base = MAWebSocketClient.normalizeBaseURL(rawURL)
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, !cleanToken.isEmpty,
              let wsURL = MAWebSocketClient.webSocketURL(baseURL: base, path: "/api/websocket") else {
            statusText = "Nicht konfiguriert"
            return
        }

        statusText = "Verbinde mit HA..."
        let task = URLSession.shared.webSocketTask(with: wsURL)
        self.wsTask = task
        task.resume()

        // Expect auth_required
        _ = try await task.receive()
        let authData = try JSONSerialization.data(withJSONObject: [
            "type": "auth",
            "access_token": cleanToken,
        ])
        try await task.send(.string(String(decoding: authData, as: UTF8.self)))
        let authMsg = try await task.receive()
        if case .string(let txt) = authMsg,
           let json = try? JSONDecoder().decode(JSONValue.self, from: Data(txt.utf8)),
           json["type"]?.stringValue == "auth_ok" {
            isConnected = true
            statusText = "Verbunden"
            startReceiveLoop(task: task)
            await refreshStatus()
        } else {
            task.cancel()
            self.wsTask = nil
            statusText = "HA Auth fehlgeschlagen"
            throw MAWebSocketError.authFailed("Home Assistant Token ungültig")
        }
    }

    func disconnect() {
        receiveTask?.cancel()
        receiveTask = nil
        wsTask?.cancel(with: .goingAway, reason: nil)
        wsTask = nil
        isConnected = false
        for (_, c) in pending { c.resume(throwing: MAWebSocketError.notConnected) }
        pending.removeAll()
        statusText = "Getrennt"
    }

    private func startReceiveLoop(task: URLSessionWebSocketTask) {
        receiveTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                do {
                    let msg = try await task.receive()
                    if case .string(let txt) = msg,
                       let json = try? JSONDecoder().decode(JSONValue.self, from: Data(txt.utf8)) {
                        if let id = json["id"]?.intValue, let cont = self.pending.removeValue(forKey: id) {
                            if json["success"]?.boolValue == false {
                                let err = json["error"]?["message"]?.stringValue ?? "HA Fehler"
                                cont.resume(throwing: MAWebSocketError.serverError(code: -1, message: err))
                            } else {
                                cont.resume(returning: json["result"] ?? .null)
                            }
                        }
                    }
                } catch {
                    if self.wsTask === task {
                        self.isConnected = false
                        self.statusText = "Getrennt"
                    }
                    return
                }
            }
        }
    }

    @discardableResult
    private func sendWS(type: String, payload: [String: JSONValue] = [:]) async throws -> JSONValue {
        guard let task = wsTask, isConnected else { throw MAWebSocketError.notConnected }
        let id = nextId
        nextId += 1
        var body: [String: Any] = ["id": id, "type": type]
        for (k, v) in payload { body[k] = v.toAny() }
        let data = try JSONSerialization.data(withJSONObject: body)
        return try await withCheckedThrowingContinuation { cont in
            pending[id] = cont
            task.send(.string(String(decoding: data, as: UTF8.self))) { [weak self] err in
                if let err {
                    Task { @MainActor in
                        self?.pending.removeValue(forKey: id)?.resume(throwing: err)
                    }
                }
            }
        }
    }

    func refreshStatus() async {
        guard isConnected else { return }
        if let res = try? await sendWS(type: "ma_dsp_studio/lights_status", payload: ["refresh": .bool(true)]),
           let dict = res.objectValue {
            lightStatus = dict
            if let cfg = dict["config"]?.objectValue {
                enabled = cfg["enabled"]?.boolValue ?? enabled
                pattern = cfg["pattern"]?.stringValue ?? pattern
                colorMode = cfg["color_mode"]?.stringValue ?? colorMode
                sensitivity = cfg["sensitivity"]?.doubleValue ?? sensitivity
                smoothing = cfg["smoothing"]?.doubleValue ?? smoothing
            }
        }
    }

    func applyConfig() async {
        guard isConnected else { return }
        let cfg: JSONValue = .object([
            "enabled": .bool(enabled),
            "pattern": .string(pattern),
            "color_mode": .string(colorMode),
            "sensitivity": .double(sensitivity),
            "smoothing": .double(smoothing),
        ])
        _ = try? await sendWS(type: "ma_dsp_studio/lights_config", payload: ["config": cfg])
        await refreshStatus()
    }

    func applyPreset(_ preset: LightShowPreset) async {
        enabled = true
        pattern = preset.pattern
        colorMode = preset.colorMode
        sensitivity = preset.sensitivity
        smoothing = preset.smoothing
        await applyConfig()
    }
}
