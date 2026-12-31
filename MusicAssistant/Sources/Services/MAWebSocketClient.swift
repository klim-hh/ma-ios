import Foundation
import UIKit

enum MAWebSocketError: LocalizedError {
    case invalidURL
    case notConnected
    case authFailed(String)
    case serverError(code: Int, message: String)
    case timeout
    case badResponse

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Ungültige Server-Adresse."
        case .notConnected: return "Nicht mit Music Assistant verbunden."
        case .authFailed(let msg): return "Anmeldung fehlgeschlagen: \(msg)"
        case .serverError(_, let msg): return msg
        case .timeout: return "Zeitüberschreitung bei der Antwort vom Server."
        case .badResponse: return "Unerwartete Antwort von Music Assistant."
        }
    }
}

enum MAConnectionState: Equatable {
    case disconnected
    case connecting
    case connected
    case error(String)
}

@MainActor
final class MAWebSocketClient {
    var onConnectionState: ((MAConnectionState) -> Void)?
    var onServerInfo: ((MAServerInfo) -> Void)?
    var onEvent: ((String, JSONValue, String?) -> Void)?

    private(set) var baseURLString: String = ""
    private(set) var token: String = ""
    private var session: URLSession
    private var task: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var shouldStayConnected = false
    private var reconnectAttempt = 0
    private var pending: [String: CheckedContinuation<JSONValue, Error>] = [:]
    private let imageCache = NSCache<NSString, UIImage>()
    private let coverDataURLCache = NSCache<NSString, NSString>()
    private var connectionState: MAConnectionState = .disconnected {
        didSet {
            if connectionState != oldValue {
                onConnectionState?(connectionState)
            }
        }
    }

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.waitsForConnectivity = false
        self.session = URLSession(configuration: cfg)
        imageCache.countLimit = 180
        coverDataURLCache.countLimit = 24
    }

    // MARK: - URL Normalization

    static func normalizeBaseURL(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        if s.isEmpty { return "" }
        if !s.hasPrefix("http://") && !s.hasPrefix("https://") {
            s = "http://\(s)"
        }
        return s
    }

    static func webSocketURL(baseURL: String, path: String) -> URL? {
        guard var comps = URLComponents(string: normalizeBaseURL(baseURL)) else { return nil }
        comps.scheme = (comps.scheme?.lowercased() == "https") ? "wss" : "ws"
        comps.path = path.hasPrefix("/") ? path : "/\(path)"
        return comps.url
    }

    // MARK: - REST Login & Probe

    static func probeServer(baseURL rawURL: String) async throws -> MAServerInfo {
        let base = normalizeBaseURL(rawURL)
        guard let url = URL(string: "\(base)/info") else { throw MAWebSocketError.invalidURL }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.httpMethod = "GET"
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw MAWebSocketError.badResponse
        }
        return try JSONDecoder().decode(MAServerInfo.self, from: data)
    }

    static func login(baseURL rawURL: String, username: String, password: String) async throws -> String {
        let base = normalizeBaseURL(rawURL)
        guard let url = URL(string: "\(base)/auth/login") else { throw MAWebSocketError.invalidURL }

        let payloads: [[String: Any]] = [
            [
                "provider_id": "builtin",
                "credentials": [
                    "username": username,
                    "password": password,
                ],
                "device_name": "\(UIDevice.current.name) (MA iOS)",
            ],
            [
                "username": username,
                "password": password,
                "device_name": "\(UIDevice.current.name) (MA iOS)",
            ],
        ]

        var lastErr = "Login nicht akzeptiert"
        for body in payloads {
            var req = URLRequest(url: url, timeoutInterval: 10)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, resp) = try await URLSession.shared.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let tok = (obj["token"] as? String) ?? (obj["access_token"] as? String), !tok.isEmpty {
                    return tok
                }
                if let err = obj["error"] as? String, !err.isEmpty {
                    lastErr = err
                }
                if status == 401 || status == 403 {
                    // Only abort early if server rejected credentials on second attempt
                    continue
                }
            }
        }
        throw MAWebSocketError.authFailed(lastErr)
    }

    // MARK: - Connection Lifecycle

    func connect(baseURL rawURL: String, token: String) async throws {
        disconnect(keepReconnectFlag: false)
        let normalized = Self.normalizeBaseURL(rawURL)
        guard let wsURL = Self.webSocketURL(baseURL: normalized, path: "/ws") else {
            throw MAWebSocketError.invalidURL
        }
        self.baseURLString = normalized
        self.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        self.shouldStayConnected = true
        self.reconnectAttempt = 0
        try await openSocketAndAuthenticate(wsURL: wsURL)
    }

    func disconnect(keepReconnectFlag: Bool = false) {
        shouldStayConnected = keepReconnectFlag
        reconnectTask?.cancel()
        reconnectTask = nil
        heartbeatTask?.cancel()
        heartbeatTask = nil
        receiveTask?.cancel()
        receiveTask = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        failAllPending(with: MAWebSocketError.notConnected)
        if !keepReconnectFlag {
            connectionState = .disconnected
        }
    }

    func reconnectIfNeeded() {
        guard shouldStayConnected, connectionState != .connected, connectionState != .connecting else { return }
        scheduleReconnect(immediate: true)
    }

    private func openSocketAndAuthenticate(wsURL: URL) async throws {
        connectionState = .connecting
        let wsTask = session.webSocketTask(with: wsURL)
        wsTask.maximumMessageSize = 64 * 1024 * 1024
        self.task = wsTask
        wsTask.resume()

        // 1. Wait for initial server_info message
        let firstMsg = try await receiveSingleJSON(from: wsTask)
        if let info = try? firstMsg.decoded(as: MAServerInfo.self) {
            onServerInfo?(info)
        }

        // 2. Authenticate if token is configured (schema 28+ auth command)
        if !token.isEmpty {
            let authPayload: [String: Any] = [
                "message_id": "__auth__",
                "command": "auth",
                "args": ["token": token],
            ]
            let data = try JSONSerialization.data(withJSONObject: authPayload)
            try await wsTask.send(.string(String(decoding: data, as: UTF8.self)))
            let authRes = try await receiveSingleJSON(from: wsTask)
            if let errCode = authRes["error_code"]?.intValue {
                let details = authRes["details"]?.stringValue ?? "Fehler \(errCode)"
                wsTask.cancel(with: .policyViolation, reason: nil)
                self.task = nil
                connectionState = .error(details)
                throw MAWebSocketError.authFailed(details)
            }
            if let ok = authRes["result"]?["authenticated"]?.boolValue, !ok {
                wsTask.cancel(with: .policyViolation, reason: nil)
                self.task = nil
                let msg = "Token abgelehnt"
                connectionState = .error(msg)
                throw MAWebSocketError.authFailed(msg)
            }
        }

        reconnectAttempt = 0
        connectionState = .connected
        startReceiveLoop(for: wsTask)
        startHeartbeatLoop(for: wsTask)
    }

    private func receiveSingleJSON(from wsTask: URLSessionWebSocketTask) async throws -> JSONValue {
        let message = try await wsTask.receive()
        let data: Data
        switch message {
        case .string(let text):
            data = Data(text.utf8)
        case .data(let raw):
            data = raw
        @unknown default:
            throw MAWebSocketError.badResponse
        }
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }

    private func startReceiveLoop(for wsTask: URLSessionWebSocketTask) {
        receiveTask?.cancel()
        receiveTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                do {
                    let message = try await wsTask.receive()
                    let data: Data
                    switch message {
                    case .string(let text):
                        data = Data(text.utf8)
                    case .data(let raw):
                        data = raw
                    @unknown default:
                        continue
                    }
                    if let json = try? JSONDecoder().decode(JSONValue.self, from: data) {
                        self.handleIncoming(json)
                    }
                } catch {
                    if self.task === wsTask {
                        self.handleSocketClosed(error: error)
                    }
                    return
                }
            }
        }
    }

    private func startHeartbeatLoop(for wsTask: URLSessionWebSocketTask) {
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard let self, self.task === wsTask, !Task.isCancelled else { return }
                wsTask.sendPing { [weak self] err in
                    if let err {
                        Task { @MainActor in
                            if self?.task === wsTask {
                                self?.handleSocketClosed(error: err)
                            }
                        }
                    }
                }
            }
        }
    }

    private func handleIncoming(_ json: JSONValue) {
        if let mid = json["message_id"]?.stringValue, let cont = pending.removeValue(forKey: mid) {
            if let errCode = json["error_code"]?.intValue {
                let msg = json["details"]?.stringValue ?? "Server-Fehler (\(errCode))"
                cont.resume(throwing: MAWebSocketError.serverError(code: errCode, message: msg))
            } else {
                cont.resume(returning: json["result"] ?? .null)
            }
            return
        }
        if let eventName = json["event"]?.stringValue {
            let payload = json["data"] ?? .null
            let objId = json["object_id"]?.stringValue
            onEvent?(eventName, payload, objId)
        }
    }

    private func handleSocketClosed(error: Error) {
        heartbeatTask?.cancel()
        heartbeatTask = nil
        receiveTask?.cancel()
        receiveTask = nil
        task?.cancel()
        task = nil
        failAllPending(with: error)
        connectionState = .error("Verbindung unterbrochen")
        if shouldStayConnected {
            scheduleReconnect(immediate: false)
        }
    }

    private func scheduleReconnect(immediate: Bool) {
        reconnectTask?.cancel()
        let delays: [Double] = [1.0, 2.0, 4.0, 8.0, 10.0]
        let delay = immediate ? 0.1 : delays[min(reconnectAttempt, delays.count - 1)]
        reconnectAttempt += 1
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, self.shouldStayConnected, !Task.isCancelled else { return }
            guard let wsURL = Self.webSocketURL(baseURL: self.baseURLString, path: "/ws") else { return }
            do {
                try await self.openSocketAndAuthenticate(wsURL: wsURL)
            } catch {
                if self.shouldStayConnected {
                    self.scheduleReconnect(immediate: false)
                }
            }
        }
    }

    private func failAllPending(with error: Error) {
        let copy = pending
        pending.removeAll()
        for (_, cont) in copy {
            cont.resume(throwing: error)
        }
    }

    // MARK: - Generic RPC

    @discardableResult
    func sendCommand(
        _ command: String,
        args: [String: JSONValue] = [:],
        timeout: Double = 15.0
    ) async throws -> JSONValue {
        guard let wsTask = task, connectionState == .connected else {
            throw MAWebSocketError.notConnected
        }
        let msgId = UUID().uuidString
        let payload: [String: Any] = [
            "message_id": msgId,
            "command": command,
            "args": args.mapValues { $0.toAny() },
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let text = String(decoding: data, as: UTF8.self)

        return try await withCheckedThrowingContinuation { continuation in
            pending[msgId] = continuation
            wsTask.send(.string(text)) { [weak self] err in
                if let err {
                    Task { @MainActor in
                        if let cont = self?.pending.removeValue(forKey: msgId) {
                            cont.resume(throwing: err)
                        }
                    }
                }
            }
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                if let cont = self?.pending.removeValue(forKey: msgId) {
                    cont.resume(throwing: MAWebSocketError.timeout)
                }
            }
        }
    }

    // MARK: - Images

    func resolveImageURL(_ image: MAImage?, size: Int = 512) -> URL? {
        image?.resolvedURL(baseURL: baseURLString, size: size)
    }

    func fetchImage(from url: URL) async -> UIImage? {
        let key = url.absoluteString as NSString
        if let cached = imageCache.object(forKey: key) { return cached }
        var req = URLRequest(url: url, timeoutInterval: 10)
        if !token.isEmpty && url.absoluteString.hasPrefix(baseURLString) {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let img = UIImage(data: data) else {
            return nil
        }
        imageCache.setObject(img, forKey: key)
        return img
    }

    func fetchCoverDataURL(for image: MAImage?) async -> String {
        guard let url = resolveImageURL(image, size: 512) else { return "" }
        let key = url.absoluteString as NSString
        if let cached = coverDataURLCache.object(forKey: key) { return cached as String }
        guard let img = await fetchImage(from: url),
              let jpeg = img.jpegData(compressionQuality: 0.8) else { return "" }
        let dataURL = "data:image/jpeg;base64,\(jpeg.base64EncodedString())"
        coverDataURLCache.setObject(dataURL as NSString, forKey: key)
        return dataURL
    }

    func clearImageCache() {
        imageCache.removeAllObjects()
        coverDataURLCache.removeAllObjects()
    }

    // MARK: - Players API

    func getPlayers() async throws -> [MAPlayer] {
        let res = try await sendCommand("players/all")
        return (res.arrayValue ?? []).compactMap { try? $0.decoded(as: MAPlayer.self) }
    }

    func playPause(playerId: String) async throws {
        try await sendCommand("players/cmd/play_pause", args: ["player_id": .string(playerId)])
    }

    func play(playerId: String) async throws {
        try await sendCommand("players/cmd/play", args: ["player_id": .string(playerId)])
    }

    func pause(playerId: String) async throws {
        try await sendCommand("players/cmd/pause", args: ["player_id": .string(playerId)])
    }

    func stop(playerId: String) async throws {
        try await sendCommand("players/cmd/stop", args: ["player_id": .string(playerId)])
    }

    func next(playerId: String) async throws {
        try await sendCommand("players/cmd/next", args: ["player_id": .string(playerId)])
    }

    func previous(playerId: String) async throws {
        try await sendCommand("players/cmd/previous", args: ["player_id": .string(playerId)])
    }

    func setVolume(playerId: String, level: Int) async throws {
        let clamped = max(0, min(100, level))
        try await sendCommand("players/cmd/volume_set", args: [
            "player_id": .string(playerId),
            "volume_level": .int(clamped),
        ])
    }

    func setMute(playerId: String, muted: Bool) async throws {
        try await sendCommand("players/cmd/volume_mute", args: [
            "player_id": .string(playerId),
            "muted": .bool(muted),
        ])
    }

    func setPower(playerId: String, powered: Bool) async throws {
        try await sendCommand("players/cmd/power", args: [
            "player_id": .string(playerId),
            "powered": .bool(powered),
        ])
    }

    func setGroupMembers(leaderId: String, memberIds: [String]) async throws {
        do {
            try await sendCommand("players/cmd/set_members", args: [
                "target_player": .string(leaderId),
                "player_ids_to_add": .array(memberIds.map { .string($0) }),
            ])
        } catch {
            // Fallback for older group command schema
            try await sendCommand("players/cmd/group_many", args: [
                "target_player": .string(leaderId),
                "child_player_ids": .array(memberIds.map { .string($0) }),
            ])
        }
    }

    func groupPlayer(playerId: String, into targetPlayerId: String) async throws {
        try await sendCommand("players/cmd/group", args: [
            "player_id": .string(playerId),
            "target_player": .string(targetPlayerId),
        ])
    }

    func ungroupPlayer(playerId: String) async throws {
        try await sendCommand("players/cmd/ungroup", args: [
            "player_id": .string(playerId),
        ])
    }

    func setGroupVolume(playerId: String, level: Int) async throws {
        try await sendCommand("players/cmd/group_volume", args: [
            "player_id": .string(playerId),
            "volume_level": .int(max(0, min(100, level))),
        ])
    }

    func selectSource(playerId: String, source: String) async throws {
        try await sendCommand("players/cmd/select_source", args: [
            "player_id": .string(playerId),
            "source": .string(source),
        ])
    }

    // MARK: - Queues API

    func getQueues() async throws -> [MAPlayerQueue] {
        let res = try await sendCommand("player_queues/all")
        return (res.arrayValue ?? []).compactMap { try? $0.decoded(as: MAPlayerQueue.self) }
    }

    func getQueueItems(queueId: String, limit: Int = 100, offset: Int = 0) async throws -> [MAQueueItem] {
        let res = try await sendCommand("player_queues/items", args: [
            "queue_id": .string(queueId),
            "limit": .int(limit),
            "offset": .int(offset),
        ])
        return (res.arrayValue ?? []).compactMap { try? $0.decoded(as: MAQueueItem.self) }
    }

    func playMedia(
        queueId: String,
        media: [String],
        option: MAPlayOption = .play,
        radioMode: Bool = false
    ) async throws {
        try await sendCommand("player_queues/play_media", args: [
            "queue_id": .string(queueId),
            "media": .array(media.map { .string($0) }),
            "option": .string(option.rawValue),
            "radio_mode": .bool(radioMode),
        ])
    }

    func playIndex(queueId: String, indexOrId: String) async throws {
        let arg: JSONValue = Int(indexOrId).map { .int($0) } ?? .string(indexOrId)
        try await sendCommand("player_queues/play_index", args: [
            "queue_id": .string(queueId),
            "index": arg,
        ])
    }

    func moveQueueItem(queueId: String, queueItemId: String, posShift: Int) async throws {
        try await sendCommand("player_queues/move_item", args: [
            "queue_id": .string(queueId),
            "queue_item_id": .string(queueItemId),
            "pos_shift": .int(posShift),
        ])
    }

    func deleteQueueItem(queueId: String, itemIdOrIndex: String) async throws {
        try await sendCommand("player_queues/delete_item", args: [
            "queue_id": .string(queueId),
            "item_id_or_index": .string(itemIdOrIndex),
        ])
    }

    func clearQueue(queueId: String) async throws {
        try await sendCommand("player_queues/clear", args: ["queue_id": .string(queueId)])
    }

    func seek(queueId: String, position: Double) async throws {
        try await sendCommand("player_queues/seek", args: [
            "queue_id": .string(queueId),
            "position": .int(max(0, Int(round(position)))),
        ])
    }

    func setShuffle(queueId: String, enabled: Bool) async throws {
        try await sendCommand("player_queues/shuffle", args: [
            "queue_id": .string(queueId),
            "shuffle_enabled": .bool(enabled),
        ])
    }

    func setRepeat(queueId: String, mode: MARepeatMode) async throws {
        try await sendCommand("player_queues/repeat", args: [
            "queue_id": .string(queueId),
            "repeat_mode": .string(mode.rawValue),
        ])
    }

    func setDontStopTheMusic(queueId: String, enabled: Bool) async throws {
        try await sendCommand("player_queues/dont_stop_the_music", args: [
            "queue_id": .string(queueId),
            "dont_stop_the_music_enabled": .bool(enabled),
        ])
    }

    func transferQueue(sourceQueueId: String, targetQueueId: String, autoPlay: Bool = true) async throws {
        try await sendCommand("player_queues/transfer", args: [
            "source_queue_id": .string(sourceQueueId),
            "target_queue_id": .string(targetQueueId),
            "auto_play": .bool(autoPlay),
        ])
    }

    func saveQueueAsPlaylist(queueId: String, name: String) async throws {
        try await sendCommand("player_queues/save_as_playlist", args: [
            "queue_id": .string(queueId),
            "name": .string(name),
        ])
    }

    // MARK: - Music Library & Search API

    func search(query: String, mediaTypes: [MAMediaType]? = nil, limit: Int = 20) async throws -> MASearchResults {
        var args: [String: JSONValue] = [
            "search_query": .string(query),
            "limit": .int(limit),
            "library_only": .bool(false),
        ]
        if let mediaTypes, !mediaTypes.isEmpty {
            args["media_types"] = .array(mediaTypes.map { .string($0.rawValue) })
        }
        let res = try await sendCommand("music/search", args: args)
        return (try? res.decoded(as: MASearchResults.self)) ?? MASearchResults()
    }

    func getRecommendations() async throws -> [MARecommendationFolder] {
        let res = try await sendCommand("music/recommendations")
        return (res.arrayValue ?? []).compactMap { try? $0.decoded(as: MARecommendationFolder.self) }
    }

    func getRecentlyPlayed(limit: Int = 15) async throws -> [MAMediaItem] {
        let res = try await sendCommand("music/recently_played_items", args: ["limit": .int(limit)])
        return (res.arrayValue ?? []).compactMap { try? $0.decoded(as: MAMediaItem.self) }
    }

    func getLibraryItems(
        mediaType: MAMediaType,
        limit: Int = 50,
        offset: Int = 0,
        favoriteOnly: Bool = false,
        search: String? = nil,
        orderBy: String = "name"
    ) async throws -> [MAMediaItem] {
        let cmd: String
        switch mediaType {
        case .track: cmd = "music/tracks/library_items"
        case .album: cmd = "music/albums/library_items"
        case .artist: cmd = "music/artists/library_items"
        case .playlist: cmd = "music/playlists/library_items"
        case .radio: cmd = "music/radios/library_items"
        case .podcast: cmd = "music/podcasts/library_items"
        case .audiobook: cmd = "music/audiobooks/library_items"
        default: cmd = "music/tracks/library_items"
        }
        var args: [String: JSONValue] = [
            "limit": .int(limit),
            "offset": .int(offset),
            "order_by": .string(orderBy),
        ]
        if favoriteOnly {
            args["favorite"] = .bool(true)
        }
        if let search, !search.trimmingCharacters(in: .whitespaces).isEmpty {
            args["search"] = .string(search)
        }
        let res = try await sendCommand(cmd, args: args)
        return (res.arrayValue ?? []).compactMap { try? $0.decoded(as: MAMediaItem.self) }
    }

    func getItem(uri: String) async throws -> MAMediaItem? {
        let res = try await sendCommand("music/item_by_uri", args: ["uri": .string(uri)])
        return try? res.decoded(as: MAMediaItem.self)
    }

    func getTrackPreview(uri: String) async throws -> String? {
        let res = try await sendCommand("music/tracks/preview", args: ["uri": .string(uri)])
        return res.stringValue
    }

    func getAlbumTracks(itemId: String, provider: String) async throws -> [MAMediaItem] {
        let res = try await sendCommand("music/albums/album_tracks", args: [
            "item_id": .string(itemId),
            "provider_instance_id_or_domain": .string(provider),
        ])
        return (res.arrayValue ?? []).compactMap { try? $0.decoded(as: MAMediaItem.self) }
    }

    func getArtistAlbums(itemId: String, provider: String) async throws -> [MAMediaItem] {
        let res = try await sendCommand("music/artists/artist_albums", args: [
            "item_id": .string(itemId),
            "provider_instance_id_or_domain": .string(provider),
        ])
        return (res.arrayValue ?? []).compactMap { try? $0.decoded(as: MAMediaItem.self) }
    }

    func getArtistTracks(itemId: String, provider: String) async throws -> [MAMediaItem] {
        let res = try await sendCommand("music/artists/artist_tracks", args: [
            "item_id": .string(itemId),
            "provider_instance_id_or_domain": .string(provider),
        ])
        return (res.arrayValue ?? []).compactMap { try? $0.decoded(as: MAMediaItem.self) }
    }

    func getPlaylistTracks(itemId: String, provider: String) async throws -> [MAMediaItem] {
        let res = try await sendCommand("music/playlists/playlist_tracks", args: [
            "item_id": .string(itemId),
            "provider_instance_id_or_domain": .string(provider),
            "page": .int(0),
        ])
        return (res.arrayValue ?? []).compactMap { try? $0.decoded(as: MAMediaItem.self) }
    }

    func createPlaylist(name: String) async throws -> MAMediaItem? {
        let res = try await sendCommand("music/playlists/create_playlist", args: ["name": .string(name)])
        return try? res.decoded(as: MAMediaItem.self)
    }

    func addPlaylistTracks(playlistId: String, uris: [String]) async throws {
        try await sendCommand("music/playlists/add_playlist_tracks", args: [
            "db_playlist_id": .string(playlistId),
            "uris": .array(uris.map { .string($0) }),
        ])
    }

    func removePlaylistTracks(playlistId: String, positions: [Int]) async throws {
        try await sendCommand("music/playlists/remove_playlist_tracks", args: [
            "db_playlist_id": .string(playlistId),
            "positions_to_remove": .array(positions.map { .int($0) }),
        ])
    }

    func addFavorite(uri: String) async throws {
        try await sendCommand("music/favorites/add_item", args: ["item": .string(uri)])
    }

    func removeFavorite(mediaType: MAMediaType, libraryItemId: String) async throws {
        try await sendCommand("music/favorites/remove_item", args: [
            "media_type": .string(mediaType.rawValue),
            "library_item_id": .string(libraryItemId),
        ])
    }

    func addToLibrary(uri: String) async throws {
        try await sendCommand("music/library/add_item", args: ["item": .string(uri)])
    }

    func removeFromLibrary(mediaType: MAMediaType, libraryItemId: String) async throws {
        try await sendCommand("music/library/remove_item", args: [
            "media_type": .string(mediaType.rawValue),
            "library_item_id": .string(libraryItemId),
        ])
    }

    // MARK: - DSP API

    func getPlayerDSP(playerId: String) async throws -> DSPConfig {
        let res = try await sendCommand("config/players/dsp/get", args: ["player_id": .string(playerId)])
        return (try? res.decoded(as: DSPConfig.self)) ?? DSPConfig()
    }

    @discardableResult
    func savePlayerDSP(playerId: String, config: DSPConfig) async throws -> DSPConfig {
        let encoded = try JSONValue.encode(config)
        let res = try await sendCommand("config/players/dsp/save", args: [
            "player_id": .string(playerId),
            "config": encoded,
        ])
        return (try? res.decoded(as: DSPConfig.self)) ?? config
    }

    @discardableResult
    func applyDSPPreset(playerId: String, presetId: String) async throws -> DSPConfig {
        let res = try await sendCommand("config/players/dsp/apply_preset", args: [
            "player_id": .string(playerId),
            "preset_id": .string(presetId),
        ])
        return (try? res.decoded(as: DSPConfig.self)) ?? DSPConfig()
    }

    func getDSPPresets() async throws -> [DSPPreset] {
        let res = try await sendCommand("config/dsp_presets/get")
        return (res.arrayValue ?? []).compactMap { try? $0.decoded(as: DSPPreset.self) }
    }

    func saveDSPPreset(name: String, config: DSPConfig) async throws {
        var cleanCfg = config
        cleanCfg.presetId = nil
        let encodedCfg = try JSONValue.encode(cleanCfg)
        try await sendCommand("config/dsp_presets/save", args: [
            "preset": .object([
                "name": .string(name),
                "config": encodedCfg,
            ]),
        ])
    }

    func removeDSPPreset(presetId: String) async throws {
        try await sendCommand("config/dsp_presets/remove", args: ["preset_id": .string(presetId)])
    }

    func listDSPIRs() async throws -> [DSPIRRecord] {
        let res = try await sendCommand("config/dsp_irs/list")
        return (res.arrayValue ?? []).compactMap { try? $0.decoded(as: DSPIRRecord.self) }
    }

    func uploadDSPIR(name: String, base64WAV: String) async throws -> DSPIRRecord {
        let res = try await sendCommand("config/dsp_irs/upload", args: [
            "name": .string(name),
            "data": .string(base64WAV),
        ], timeout: 25.0)
        return try res.decoded(as: DSPIRRecord.self)
    }

    func removeDSPIR(irId: String) async throws {
        try await sendCommand("config/dsp_irs/remove", args: ["ir_id": .string(irId)])
    }
}
