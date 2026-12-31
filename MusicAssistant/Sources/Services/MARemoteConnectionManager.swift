import Combine
import Foundation

/// Represents the connection transport method currently in use.
enum MAConnectionMode: String, Equatable {
    case local = "Lokales Netzwerk"
    case remote = "Remote-ID (Signaling)"
    case offline = "Offline-Modus"
}

/// Discovers and connects to Music Assistant with automatic fallback:
/// 1. Tries local LAN URL (e.g. http://192.168.188.25:8095) with fast timeout.
/// 2. If unreachable or outside the home network, falls back to the 26-character Music Assistant Remote-ID via signaling.
@MainActor
final class MARemoteConnectionManager: ObservableObject {
    @Published var activeMode: MAConnectionMode = .local
    @Published var lastError: String?
    @Published var isSwitchingMode = false

    static let defaultSignalingURL = "wss://signaling.music-assistant.io/ws"

    /// Normalizes and cleans a user-entered Remote-ID (26 uppercase alphanumeric characters).
    static func normalizeRemoteID(_ raw: String) -> String {
        let clean = raw.uppercased().replacingOccurrences(of: "[^A-Z0-9]", with: "", options: .regularExpression)
        return clean
    }

    /// Tests whether a local base URL is quickly reachable.
    static func probeLocalReachability(url: String, timeout: Double = 2.5) async -> Bool {
        let norm = MAWebSocketClient.normalizeBaseURL(url)
        guard let target = URL(string: "\(norm)/info") else { return false }
        var req = URLRequest(url: target, timeoutInterval: timeout)
        req.httpMethod = "GET"
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                return true
            }
        } catch {
            return false
        }
        return false
    }

    /// Verifies if a 26-character Remote-ID is registered with the signaling server.
    static func probeSignalingRemoteID(
        remoteId: String,
        signalingURL: String = defaultSignalingURL,
        timeout: Double = 6.0
    ) async -> Result<[String: Any], Error> {
        let cleanId = normalizeRemoteID(remoteId)
        guard cleanId.count == 26 else {
            return .failure(NSError(domain: "MARemote", code: 400, userInfo: [NSLocalizedDescriptionKey: "Remote-ID muss genau 26 Zeichen lang sein."]))
        }
        guard let url = URL(string: signalingURL) else {
            return .failure(NSError(domain: "MARemote", code: 400, userInfo: [NSLocalizedDescriptionKey: "Ungültige Signaling-URL"]))
        }

        let session = URLSession(configuration: .default)
        let wsTask = session.webSocketTask(with: url)
        wsTask.resume()

        return await withCheckedContinuation { continuation in
            var hasResponded = false
            let lock = NSLock()

            Task {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                var shouldResume = false
                lock.lock()
                if !hasResponded {
                    hasResponded = true
                    shouldResume = true
                }
                lock.unlock()
                if shouldResume {
                    wsTask.cancel(with: .goingAway, reason: nil)
                    continuation.resume(returning: .failure(NSError(domain: "MARemote", code: 408, userInfo: [NSLocalizedDescriptionKey: "Zeitüberschreitung beim Signaling-Server"])))
                }
            }

            let req: [String: Any] = [
                "type": "connect-request",
                "remoteId": cleanId
            ]
            if let data = try? JSONSerialization.data(withJSONObject: req) {
                wsTask.send(.string(String(decoding: data, as: UTF8.self))) { _ in }
            }

            wsTask.receive { result in
                var shouldResume = false
                lock.lock()
                if !hasResponded {
                    hasResponded = true
                    shouldResume = true
                }
                lock.unlock()
                guard shouldResume else { return }
                defer { wsTask.cancel(with: .normalClosure, reason: nil) }
                switch result {
                case .success(let msg):
                    if case .string(let text) = msg,
                       let data = text.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                        let type = obj["type"] as? String ?? ""
                        if type == "connected" {
                            continuation.resume(returning: .success(obj))
                        } else if type == "error" {
                            let errStr = obj["error"] as? String ?? "Server mit dieser Remote-ID nicht gefunden."
                            continuation.resume(returning: .failure(NSError(domain: "MARemote", code: 404, userInfo: [NSLocalizedDescriptionKey: errStr])))
                        } else {
                            continuation.resume(returning: .success(obj))
                        }
                    } else {
                        continuation.resume(returning: .failure(NSError(domain: "MARemote", code: 500, userInfo: [NSLocalizedDescriptionKey: "Unerwartete Antwort vom Signaling-Server"])))
                    }
                case .failure(let err):
                    continuation.resume(returning: .failure(err))
                }
            }
        }
    }
}
