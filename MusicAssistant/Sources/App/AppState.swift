import Foundation
import SwiftUI
import UIKit

enum MainTab: String, CaseIterable, Identifiable {
    case home
    case library
    case search
    case dsp
    case players

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Start"
        case .library: return "Mediathek"
        case .search: return "Suche"
        case .dsp: return "DSP"
        case .players: return "Player"
        }
    }

    var symbolName: String {
        switch self {
        case .home: return "house.fill"
        case .library: return "square.stack.fill"
        case .search: return "magnifyingglass"
        case .dsp: return "slider.vertical.3"
        case .players: return "hifispeaker.2.fill"
        }
    }
}

enum PendingPresentation {
    case lyricsStage
    case lyricsSheet
    case queueSheet
}

@MainActor
final class AppState: ObservableObject {
    // MARK: Connection & Navigation
    @Published var isConfigured = false
    @Published var connectionState: MAConnectionState = .disconnected
    @Published var serverInfo: MAServerInfo?
    @Published var serverURL: String = ""
    @Published var activeTab: MainTab = .home
    @Published var showNowPlaying = false
    @Published var showLyricsSheet = false
    @Published var showLyricsStage = false
    @Published var showSettings = false
    @Published var showQueueSheet = false
    @Published var pendingPresentation: PendingPresentation?
    @Published var toastMessage: String?
    @Published var toastIsError = false
    @Published var diagnosticLog: [String] = []

    // MARK: Preferences
    @Published var themeMode: AppThemeMode {
        didSet { UserDefaults.standard.set(themeMode.rawValue, forKey: "ma_ios_theme") }
    }
    @Published var lyricsOffset: Double {
        didSet { UserDefaults.standard.set(lyricsOffset, forKey: "ma_ios_lyrics_offset") }
    }
    @Published var defaultLyricsStyle: String {
        didSet { UserDefaults.standard.set(defaultLyricsStyle, forKey: "ma_ios_lyrics_style") }
    }
    @Published var dspAutoSync: Bool {
        didSet { UserDefaults.standard.set(dspAutoSync, forKey: "ma_ios_dsp_autosync") }
    }

    // MARK: Players & Queues
    @Published var players: [MAPlayer] = []
    @Published var queues: [String: MAPlayerQueue] = [:]
    @Published var selectedPlayerId: String = "" {
        didSet {
            if !selectedPlayerId.isEmpty {
                UserDefaults.standard.set(selectedPlayerId, forKey: "ma_ios_selected_player")
            }
        }
    }
    @Published var activeQueueItems: [MAQueueItem] = []

    // MARK: Library & Home
    @Published var recommendations: [MARecommendationFolder] = []
    @Published var recentlyPlayed: [MAMediaItem] = []
    @Published var userPlaylists: [MAMediaItem] = []
    @Published var isRefreshingHome = false

    // MARK: DSP Studio
    @Published var dspConfig: DSPConfig?
    @Published var dspPresets: [DSPPreset] = []
    @Published var dspIRs: [DSPIRRecord] = []
    @Published var studioFXStates: [StudioFXType: StudioFXState] = Dictionary(
        uniqueKeysWithValues: StudioFXType.allCases.map { ($0, $0.defaultState) }
    )
    @Published var dspDirty = false
    @Published var dspSyncStatus = "Bereit"
    @Published var dspBypassed = false
    private var dspSaveTask: Task<Void, Never>?
    private var dspBypassBackupEnabled = false

    // MARK: Lyrics
    @Published var currentLyrics: LyricsResult = .empty
    @Published var isLoadingLyrics = false
    @Published var currentLyricsSongKey = ""
    @Published var currentCoverDataURL = ""
    @Published var currentCoverImage: UIImage?

    // MARK: Remote Access & Connection Mode
    @Published var remoteId: String = "" {
        didSet {
            let clean = MARemoteConnectionManager.normalizeRemoteID(remoteId)
            KeychainStore.set(clean, for: .maRemoteId)
        }
    }
    @Published var connectionMode: MAConnectionMode = .local

    // MARK: Home Assistant Light Sync
    @Published var haServerURL: String = ""
    @Published var haTokenConfigured = false

    // MARK: Sub-services
    let client = MAWebSocketClient()
    let lyricsService = LyricsService()
    let rtaService = RTAService()
    let sendspinService = SendspinPlayerService()
    let nowPlayingBridge = NowPlayingBridge()
    let haLights = HomeAssistantLightService()
    let downloadManager = OfflineDownloadManager()
    let remoteManager = MARemoteConnectionManager()

    private var toastTask: Task<Void, Never>?
    private var volumeSendTask: Task<Void, Never>?
    private var volumeLockUntil: [String: Date] = [:]
    private var serverToken: String = ""

    init() {
        let savedTheme = UserDefaults.standard.string(forKey: "ma_ios_theme") ?? AppThemeMode.dark.rawValue
        self.themeMode = AppThemeMode(rawValue: savedTheme) ?? .dark
        self.lyricsOffset = UserDefaults.standard.double(forKey: "ma_ios_lyrics_offset")
        self.defaultLyricsStyle = UserDefaults.standard.string(forKey: "ma_ios_lyrics_style") ?? "wave"
        if UserDefaults.standard.object(forKey: "ma_ios_dsp_autosync") == nil {
            self.dspAutoSync = true
        } else {
            self.dspAutoSync = UserDefaults.standard.bool(forKey: "ma_ios_dsp_autosync")
        }
        self.selectedPlayerId = UserDefaults.standard.string(forKey: "ma_ios_selected_player") ?? ""
        self.serverURL = KeychainStore.get(.maServerURL) ?? "http://192.168.188.25:8095"
        self.remoteId = KeychainStore.get(.maRemoteId) ?? ""
        self.serverToken = KeychainStore.get(.maToken) ?? ""
        self.haServerURL = KeychainStore.get(.haServerURL) ?? ""
        self.haTokenConfigured = !(KeychainStore.get(.haToken) ?? "").isEmpty

        wireCallbacks()
    }

    private func wireCallbacks() {
        client.onConnectionState = { [weak self] state in
            self?.connectionState = state
            self?.log("MA Status: \(String(describing: state))")
            if state == .connected {
                Task { await self?.loadInitialData() }
            }
        }
        client.onServerInfo = { [weak self] info in
            self?.serverInfo = info
            self?.log("Verbunden mit \(info.displayName) (Schema \(info.schemaVersion ?? 0))")
        }
        client.onEvent = { [weak self] event, data, objectId in
            self?.handleMAEvent(name: event, data: data, objectId: objectId)
        }

        sendspinService.onLog = { [weak self] msg in
            self?.log("Sendspin: \(msg)")
        }
        sendspinService.onReady = { [weak self] in
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                guard let self, self.connectionState == .connected else { return }
                if let pList = try? await self.client.getPlayers() {
                    self.players = pList
                }
            }
        }

        nowPlayingBridge.onPlay = { [weak self] in
            guard let pid = self?.selectedPlayerId, !pid.isEmpty else { return }
            Task { try? await self?.client.play(playerId: pid) }
        }
        nowPlayingBridge.onPause = { [weak self] in
            guard let pid = self?.selectedPlayerId, !pid.isEmpty else { return }
            Task { try? await self?.client.pause(playerId: pid) }
        }
        nowPlayingBridge.onTogglePlayPause = { [weak self] in
            self?.togglePlayPause()
        }
        nowPlayingBridge.onNext = { [weak self] in
            self?.nextTrack()
        }
        nowPlayingBridge.onPrevious = { [weak self] in
            self?.previousTrack()
        }
        nowPlayingBridge.onSeek = { [weak self] pos in
            self?.seek(to: pos)
        }
        nowPlayingBridge.configureRemoteCommands()
    }

    func log(_ line: String) {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        diagnosticLog.insert("[\(df.string(from: Date()))] \(line)", at: 0)
        if diagnosticLog.count > 120 { diagnosticLog.removeLast() }
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastTask?.cancel()
        toastMessage = message
        toastIsError = isError
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if !Task.isCancelled { toastMessage = nil }
        }
    }

    func requestPresentation(_ target: PendingPresentation) {
        pendingPresentation = target
    }

    func flushPendingPresentation() {
        guard let target = pendingPresentation else { return }
        pendingPresentation = nil
        switch target {
        case .lyricsStage:
            showLyricsStage = true
        case .lyricsSheet:
            showLyricsSheet = true
        case .queueSheet:
            showQueueSheet = true
        }
    }

    // MARK: - Computed Helpers

    var availablePlayers: [MAPlayer] {
        players.filter(\.available)
    }

    var selectedPlayer: MAPlayer? {
        availablePlayers.first(where: { $0.playerId == selectedPlayerId }) ?? availablePlayers.first
    }

    var activeQueue: MAPlayerQueue? {
        guard let p = selectedPlayer else { return nil }
        if let q = queues[p.playerId] { return q }
        if let grp = p.activeGroup, let q = queues[grp] { return q }
        if let sync = p.syncedTo, let q = queues[sync] { return q }
        return queues.values.first(where: \.active)
    }

    var currentItem: MAQueueItem? {
        activeQueue?.currentItem
    }

    var currentTrackKey: String {
        guard let item = currentItem else { return "" }
        let uri = item.mediaItem?.uri ?? item.queueItemId
        return "\(uri)||\(item.displayTitle)||\(item.displayArtist)"
    }

    var isPlaying: Bool {
        selectedPlayer?.playbackState == .playing || activeQueue?.state == .playing
    }

    func currentElapsedTime(at date: Date = Date()) -> Double {
        activeQueue?.interpolatedElapsedTime(at: date) ?? 0
    }

    // MARK: - Bootstrap & Auth

    func bootstrap() async {
        guard let savedURL = KeychainStore.get(.maServerURL), !savedURL.isEmpty else {
            isConfigured = false
            return
        }
        serverURL = savedURL
        serverToken = KeychainStore.get(.maToken) ?? ""
        remoteId = KeychainStore.get(.maRemoteId) ?? ""
        isConfigured = true

        // Option 2: Automatic Fallback. Test local LAN reachability first; if not reachable and remoteId set, switch mode.
        let localReachable = await MARemoteConnectionManager.probeLocalReachability(url: serverURL, timeout: 2.5)
        if !localReachable && !remoteId.isEmpty {
            log("Lokaler Server nicht direkt erreichbar. Prüfe Remote-ID (\(remoteId))...")
            connectionMode = .remote
            let probeRes = await MARemoteConnectionManager.probeSignalingRemoteID(remoteId: remoteId)
            switch probeRes {
            case .success:
                log("Remote-ID online. Verbinde via Signaling...")
            case .failure(let err):
                log("Remote-ID nicht erreichbar: \(err.localizedDescription)")
            }
        } else {
            connectionMode = .local
        }

        do {
            try await client.connect(baseURL: serverURL, token: serverToken)
            if sendspinService.isEnabled {
                sendspinService.start(baseURL: serverURL, token: serverToken)
            }
            if let haURL = KeychainStore.get(.haServerURL),
               let haTok = KeychainStore.get(.haToken),
               !haURL.isEmpty, !haTok.isEmpty {
                try? await haLights.connect(url: haURL, token: haTok)
            }
        } catch {
            log("Auto-Connect Fehler: \(error.localizedDescription)")
            if !remoteId.isEmpty && connectionMode == .local {
                log("Lokaler Verbindungsfehler. Wechsle automatisch auf Remote-ID...")
                connectionMode = .remote
            }
            showToast(error.localizedDescription, isError: true)
        }
    }

    func connectWithToken(url: String, token: String) async throws {
        let normalized = MAWebSocketClient.normalizeBaseURL(url)
        try await client.connect(baseURL: normalized, token: token)
        serverURL = normalized
        serverToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        KeychainStore.set(serverURL, for: .maServerURL)
        KeychainStore.set(serverToken, for: .maToken)
        isConfigured = true
        if sendspinService.isEnabled {
            sendspinService.start(baseURL: serverURL, token: serverToken)
        }
    }

    func connectWithCredentials(url: String, username: String, password: String) async throws {
        let normalized = MAWebSocketClient.normalizeBaseURL(url)
        let token = try await MAWebSocketClient.login(baseURL: normalized, username: username, password: password)
        try await connectWithToken(url: normalized, token: token)
    }

    func disconnectAndReset() {
        rtaService.stop()
        sendspinService.stop(resetEnabled: false)
        haLights.disconnect()
        client.disconnect(keepReconnectFlag: false)
        nowPlayingBridge.clear()
        KeychainStore.delete(.maToken)
        serverToken = ""
        players = []
        queues = [:]
        activeQueueItems = []
        dspConfig = nil
        currentLyrics = .empty
        isConfigured = false
    }

    func configureHomeAssistant(url: String, token: String) async throws {
        let normalized = MAWebSocketClient.normalizeBaseURL(url)
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized.isEmpty || cleanToken.isEmpty {
            haLights.disconnect()
            KeychainStore.delete(.haServerURL)
            KeychainStore.delete(.haToken)
            haServerURL = ""
            haTokenConfigured = false
            return
        }
        try await haLights.connect(url: normalized, token: cleanToken)
        KeychainStore.set(normalized, for: .haServerURL)
        KeychainStore.set(cleanToken, for: .haToken)
        haServerURL = normalized
        haTokenConfigured = true
    }

    func handleForeground() {
        if isConfigured {
            client.reconnectIfNeeded()
            if sendspinService.isEnabled {
                switch sendspinService.state {
                case .ready, .playing, .connecting:
                    break
                case .idle, .error:
                    sendspinService.start(baseURL: serverURL, token: serverToken)
                }
            }
        }
    }

    // MARK: - Data Loading

    func loadInitialData() async {
        do {
            async let pTask = client.getPlayers()
            async let qTask = client.getQueues()
            async let prTask = client.getDSPPresets()
            async let irTask = client.listDSPIRs()
            let (pList, qList, presets, irs) = try await (pTask, qTask, prTask, irTask)
            players = pList
            queues = Dictionary(uniqueKeysWithValues: qList.map { ($0.queueId, $0) })
            dspPresets = presets
            dspIRs = irs

            if !availablePlayers.contains(where: { $0.playerId == selectedPlayerId }) {
                let playing = availablePlayers.first(where: { $0.playbackState == .playing })
                selectedPlayerId = (playing ?? availablePlayers.first)?.playerId ?? ""
            }
            await refreshSelectedPlayerContext()
            await refreshHome()
            await refreshUserPlaylists()
        } catch {
            log("Initial Load Fehler: \(error.localizedDescription)")
        }
    }

    func refreshHome() async {
        isRefreshingHome = true
        defer { isRefreshingHome = false }
        if let recs = try? await client.getRecommendations() {
            recommendations = recs
        }
        if let recent = try? await client.getRecentlyPlayed(limit: 16) {
            recentlyPlayed = recent
        }
    }

    func refreshUserPlaylists() async {
        if let pls = try? await client.getLibraryItems(mediaType: .playlist, limit: 100, offset: 0) {
            userPlaylists = pls
        }
    }

    func selectPlayer(_ playerId: String) {
        guard playerId != selectedPlayerId else { return }
        selectedPlayerId = playerId
        Task { await refreshSelectedPlayerContext() }
    }

    func refreshSelectedPlayerContext() async {
        await loadQueueItems()
        await loadDSPForSelectedPlayer()
        syncNowPlayingAndMedia()
        if activeTab == .dsp {
            startRTAIfNeeded()
        }
    }

    func loadQueueItems() async {
        guard let qid = activeQueue?.queueId else {
            activeQueueItems = []
            return
        }
        if let items = try? await client.getQueueItems(queueId: qid, limit: 120, offset: 0) {
            activeQueueItems = items
        }
    }

    // MARK: - Event Handling

    private func handleMAEvent(name: String, data: JSONValue, objectId: String?) {
        switch name {
        case "player_updated", "player_added":
            if var player = try? data.decoded(as: MAPlayer.self) {
                if let idx = players.firstIndex(where: { $0.playerId == player.playerId }) {
                    if let until = volumeLockUntil[player.playerId], until > Date() {
                        player.volumeLevel = players[idx].volumeLevel
                    }
                    players[idx] = player
                } else {
                    players.append(player)
                }
                if selectedPlayerId.isEmpty && player.available {
                    selectedPlayerId = player.playerId
                }
                if player.playerId == selectedPlayerId {
                    syncNowPlayingAndMedia()
                }
            }
        case "player_removed":
            if let pid = objectId ?? data.stringValue {
                players.removeAll { $0.playerId == pid }
            }
        case "queue_updated", "queue_added":
            if let q = try? data.decoded(as: MAPlayerQueue.self) {
                let prevKey = activeQueue?.queueId == q.queueId ? currentTrackKey : nil
                queues[q.queueId] = q
                if q.queueId == activeQueue?.queueId {
                    syncNowPlayingAndMedia()
                    if prevKey != nil && prevKey != currentTrackKey {
                        Task { await loadQueueItems() }
                    }
                }
            }
        case "queue_time_updated":
            if let qid = objectId, var q = queues[qid], let elapsed = data.doubleValue {
                q.elapsedTime = elapsed
                q.elapsedTimeLastUpdated = Date().timeIntervalSince1970
                queues[qid] = q
                if qid == activeQueue?.queueId {
                    updateNowPlayingMetadataOnly()
                }
            }
        case "queue_items_updated":
            if objectId == activeQueue?.queueId {
                Task { await loadQueueItems() }
            }
        case "dsp_presets_updated":
            if let arr = data.arrayValue {
                dspPresets = arr.compactMap { try? $0.decoded(as: DSPPreset.self) }
            }
        default:
            break
        }
    }

    // MARK: - Playback & Queue Controls

    func togglePlayPause() {
        guard let pid = selectedPlayer?.playerId else { return }
        Haptics.light()
        Task { try? await client.playPause(playerId: pid) }
    }

    func nextTrack() {
        guard let pid = selectedPlayer?.playerId else { return }
        Haptics.light()
        Task { try? await client.next(playerId: pid) }
    }

    func previousTrack() {
        guard let pid = selectedPlayer?.playerId else { return }
        Haptics.light()
        Task { try? await client.previous(playerId: pid) }
    }

    func seek(to position: Double) {
        guard let qid = activeQueue?.queueId else { return }
        let clamped = max(0, position)
        if var q = queues[qid] {
            q.elapsedTime = clamped
            q.elapsedTimeLastUpdated = Date().timeIntervalSince1970
            queues[qid] = q
        }
        Task { try? await client.seek(queueId: qid, position: clamped) }
    }

    func setVolume(playerId: String, level: Int, immediate: Bool = false) {
        let clamped = max(0, min(100, level))
        if let idx = players.firstIndex(where: { $0.playerId == playerId }) {
            players[idx].volumeLevel = Double(clamped)
        }
        volumeLockUntil[playerId] = Date().addingTimeInterval(0.6)
        volumeSendTask?.cancel()
        if immediate {
            Task { try? await client.setVolume(playerId: playerId, level: clamped) }
            return
        }
        volumeSendTask = Task {
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled else { return }
            try? await client.setVolume(playerId: playerId, level: clamped)
        }
    }

    func toggleMute(playerId: String) {
        guard let idx = players.firstIndex(where: { $0.playerId == playerId }) else { return }
        let next = !(players[idx].volumeMuted ?? false)
        players[idx].volumeMuted = next
        Task { try? await client.setMute(playerId: playerId, muted: next) }
    }

    func toggleShuffle() {
        guard let q = activeQueue else { return }
        Haptics.light()
        Task { try? await client.setShuffle(queueId: q.queueId, enabled: !q.shuffleEnabled) }
    }

    func cycleRepeat() {
        guard let q = activeQueue else { return }
        Haptics.light()
        Task { try? await client.setRepeat(queueId: q.queueId, mode: q.repeatMode.next) }
    }

    func toggleDontStopTheMusic() {
        guard let q = activeQueue else { return }
        Haptics.light()
        Task { try? await client.setDontStopTheMusic(queueId: q.queueId, enabled: !q.dontStopTheMusicEnabled) }
    }

    func playMedia(
        uris: [String],
        option: MAPlayOption = .play,
        radioMode: Bool = false,
        openNowPlaying: Bool = false
    ) {
        guard let qid = activeQueue?.queueId ?? selectedPlayer?.playerId else {
            showToast("Kein aktiver Player ausgewählt", isError: true)
            return
        }
        Haptics.medium()
        Task {
            do {
                try await client.playMedia(queueId: qid, media: uris, option: option, radioMode: radioMode)
                if openNowPlaying { showNowPlaying = true }
                let msg = option == .play ? "Wird abgespielt" : option.label
                showToast(msg)
            } catch {
                showToast("Wiedergabe-Fehler: \(error.localizedDescription)", isError: true)
            }
        }
    }

    func toggleFavorite(item: MAMediaItem) {
        guard let uri = item.uri else { return }
        Haptics.light()
        let nextFav = !item.favorite
        Task {
            do {
                if item.favorite {
                    try await client.removeFavorite(mediaType: item.mediaType, libraryItemId: item.itemId)
                    showToast("Aus Favoriten entfernt")
                } else {
                    try await client.addFavorite(uri: uri)
                    showToast("Zu Favoriten hinzugefügt")
                }
                for qid in Array(queues.keys) {
                    if queues[qid]?.currentItem?.mediaItem?.uri == uri {
                        queues[qid]?.currentItem?.mediaItem?.favorite = nextFav
                    }
                }
                if let idx = recentlyPlayed.firstIndex(where: { $0.uri == uri }) {
                    recentlyPlayed[idx].favorite = nextFav
                }
            } catch {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    // MARK: - Now Playing & Lyrics Sync

    private func syncNowPlayingAndMedia() {
        let key = currentTrackKey
        if key != currentLyricsSongKey {
            currentLyricsSongKey = key
            currentCoverImage = nil
            currentCoverDataURL = ""
            if let item = currentItem {
                Task { await fetchArtworkAndLyrics(for: item, expectedKey: key) }
            } else {
                currentLyrics = .empty
                nowPlayingBridge.clear()
            }
        } else {
            updateNowPlayingMetadataOnly()
        }
    }

    private func updateNowPlayingMetadataOnly() {
        guard let item = currentItem else {
            nowPlayingBridge.clear()
            return
        }
        nowPlayingBridge.update(
            title: item.displayTitle,
            artist: item.displayArtist,
            album: item.displayAlbum,
            duration: item.displayDuration,
            elapsed: currentElapsedTime(),
            isPlaying: isPlaying,
            artworkKey: currentLyricsSongKey,
            artworkImage: currentCoverImage
        )
    }

    private func fetchArtworkAndLyrics(for item: MAQueueItem, expectedKey: String) async {
        // 1. Artwork
        if let url = client.resolveImageURL(item.bestImage, size: 512) {
            if let img = await client.fetchImage(from: url), currentLyricsSongKey == expectedKey {
                currentCoverImage = img
                if let jpeg = img.jpegData(compressionQuality: 0.78) {
                    currentCoverDataURL = "data:image/jpeg;base64,\(jpeg.base64EncodedString())"
                }
            }
        }
        updateNowPlayingMetadataOnly()

        // 2. Lyrics (check queue item metadata + optional full item_by_uri)
        isLoadingLyrics = true
        defer { if currentLyricsSongKey == expectedKey { isLoadingLyrics = false } }
        var maLRC = item.mediaItem?.metadata?.lrcLyrics
        var maPlain = item.mediaItem?.metadata?.lyrics
        let uri = item.mediaItem?.uri ?? ""
        if (maLRC == nil || maLRC?.isEmpty == true) && !uri.isEmpty {
            if let full = try? await client.getItem(uri: uri) {
                maLRC = full.metadata?.lrcLyrics ?? maLRC
                maPlain = full.metadata?.lyrics ?? maPlain
            }
        }
        let result = await lyricsService.fetchLyrics(
            title: item.displayTitle,
            artist: item.displayArtist,
            album: item.displayAlbum,
            duration: item.displayDuration,
            uri: uri,
            maSyncedLRC: maLRC,
            maPlainLyrics: maPlain
        )
        if currentLyricsSongKey == expectedKey {
            currentLyrics = result
        }
    }

    func reloadLyrics(force: Bool = true) async {
        guard let item = currentItem else { return }
        let key = currentTrackKey
        isLoadingLyrics = true
        defer { isLoadingLyrics = false }
        let res = await lyricsService.fetchLyrics(
            title: item.displayTitle,
            artist: item.displayArtist,
            album: item.displayAlbum,
            duration: item.displayDuration,
            uri: item.mediaItem?.uri ?? "",
            maSyncedLRC: item.mediaItem?.metadata?.lrcLyrics,
            maPlainLyrics: item.mediaItem?.metadata?.lyrics,
            force: force
        )
        if currentLyricsSongKey == key {
            currentLyrics = res
        }
    }

    func selectLyricsCandidate(_ candidate: LyricsCandidate) async {
        guard let item = currentItem else { return }
        let res = await lyricsService.setManualSelection(
            candidate,
            uri: item.mediaItem?.uri ?? "",
            title: item.displayTitle,
            artist: item.displayArtist
        )
        currentLyrics = res
        showToast("Lyrics übernommen (\(candidate.source))")
    }

    // MARK: - RTA & Sendspin

    func startRTAIfNeeded() {
        guard let pid = selectedPlayer?.playerId, connectionState == .connected else { return }
        rtaService.start(baseURL: serverURL, token: serverToken, playerId: pid)
    }

    func stopRTA() {
        rtaService.stop()
    }

    func setSendspinEnabled(_ enabled: Bool) {
        sendspinService.isEnabled = enabled
        if enabled {
            sendspinService.start(baseURL: serverURL, token: serverToken)
        } else {
            sendspinService.stop(resetEnabled: true)
        }
    }

    func reconnectSendspin() {
        guard sendspinService.isEnabled else { return }
        sendspinService.start(baseURL: serverURL, token: serverToken)
    }

    // MARK: - DSP Studio

    func loadDSPForSelectedPlayer() async {
        guard let pid = selectedPlayer?.playerId else { return }
        do {
            async let dspTask = client.getPlayerDSP(playerId: pid)
            async let irsTask = client.listDSPIRs()
            let (cfg, irs) = try await (dspTask, irsTask)
            dspConfig = cfg
            dspIRs = irs
            dspBypassed = false
            dspDirty = false
            dspSyncStatus = "OK"
            syncStudioFXFromDSP()
        } catch {
            dspSyncStatus = "Fehler"
            showToast("DSP Ladefehler: \(error.localizedDescription)", isError: true)
        }
    }

    private func syncStudioFXFromDSP() {
        var next = studioFXStates
        let irMap = Dictionary(uniqueKeysWithValues: dspIRs.map { ($0.irId, $0.name) })
        for fx in StudioFXType.allCases {
            var st = next[fx] ?? fx.defaultState
            st.enabled = false
            st.irId = nil
            next[fx] = st
        }
        for filter in dspConfig?.filters ?? [] {
            if filter["type"]?.stringValue == "convolution", let irId = filter["ir_id"]?.stringValue {
                let name = irMap[irId] ?? ""
                for fx in StudioFXType.allCases where name.hasPrefix("__studio_\(fx.rawValue)_") {
                    var st = next[fx] ?? fx.defaultState
                    st.enabled = filter["enabled"]?.boolValue ?? false
                    st.irId = irId
                    next[fx] = st
                }
            }
        }
        studioFXStates = next
    }

    func mutateDSP(immediate: Bool = false, _ transform: (inout DSPConfig) -> Void) {
        guard var cfg = dspConfig else { return }
        transform(&cfg)
        dspConfig = cfg
        dspDirty = true
        scheduleDSPSave(immediate: immediate)
    }

    func scheduleDSPSave(immediate: Bool = false) {
        dspSaveTask?.cancel()
        if immediate {
            Task { await saveDSPNow() }
            return
        }
        guard dspAutoSync else {
            dspSyncStatus = "Bearbeitet"
            return
        }
        dspSyncStatus = "Sync..."
        dspSaveTask = Task {
            try? await Task.sleep(nanoseconds: 650_000_000)
            if !Task.isCancelled {
                await saveDSPNow()
            }
        }
    }

    func saveDSPNow() async {
        dspSaveTask?.cancel()
        guard let pid = selectedPlayer?.playerId, var cfg = dspConfig else { return }
        cfg.presetId = nil
        dspSyncStatus = "Speichere..."
        do {
            let saved = try await client.savePlayerDSP(playerId: pid, config: cfg)
            dspConfig = saved
            dspDirty = false
            dspSyncStatus = "OK"
        } catch {
            dspSyncStatus = "Fehler"
            showToast("DSP Fehler: \(error.localizedDescription)", isError: true)
        }
    }

    func toggleDSPBypass() {
        guard let cfg = dspConfig else { return }
        Haptics.medium()
        if !dspBypassed {
            dspBypassBackupEnabled = cfg.enabled
            dspBypassed = true
            mutateDSP(immediate: true) { $0.enabled = false }
            showToast("A/B Bypass aktiv")
        } else {
            dspBypassed = false
            let restore = dspBypassBackupEnabled
            mutateDSP(immediate: true) { $0.enabled = restore }
            showToast("DSP wieder aktiv")
        }
    }

    func applyDSPPreset(_ preset: DSPPreset) async {
        guard let pid = selectedPlayer?.playerId, let presetId = preset.presetId else { return }
        do {
            let saved = try await client.applyDSPPreset(playerId: pid, presetId: presetId)
            dspConfig = saved
            dspIRs = (try? await client.listDSPIRs()) ?? dspIRs
            syncStudioFXFromDSP()
            dspDirty = false
            dspSyncStatus = "OK"
            showToast("Preset „\(preset.name)“ geladen")
        } catch {
            showToast("Preset-Fehler: \(error.localizedDescription)", isError: true)
        }
    }

    func saveCurrentAsPreset(name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let cfg = dspConfig else { return }
        do {
            try await client.saveDSPPreset(name: trimmed, config: cfg)
            dspPresets = try await client.getDSPPresets()
            showToast("Preset „\(trimmed)“ gespeichert")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func deletePreset(_ preset: DSPPreset) async {
        guard let id = preset.presetId else { return }
        do {
            try await client.removeDSPPreset(presetId: id)
            dspPresets = try await client.getDSPPresets()
            showToast("Preset gelöscht")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func applyStudioFX(_ fxType: StudioFXType) async {
        guard let pid = selectedPlayer?.playerId, var cfg = dspConfig else { return }
        var st = studioFXStates[fxType] ?? fxType.defaultState
        st.busy = true
        studioFXStates[fxType] = st
        dspSyncStatus = "IR..."

        let irName = IRSynthesizer.irRecordName(fxType: fxType, playerId: pid)
        let oldIds = Set(dspIRs.filter { $0.name == irName }.map(\.irId))

        do {
            var filters = cfg.filters.filter { f in
                !(f["type"]?.stringValue == "convolution" && oldIds.contains(f["ir_id"]?.stringValue ?? ""))
            }
            var newIrId: String?

            if st.enabled && st.mix > 0.005 {
                let synthInput = (fxType, st.room, st.decay, st.damp, st.pre, st.mix)
                let synth = await Task.detached(priority: .userInitiated) {
                    IRSynthesizer.synthesize(
                        fxType: synthInput.0,
                        roomSize: synthInput.1,
                        decay: synthInput.2,
                        damping: synthInput.3,
                        preDelayMs: synthInput.4,
                        mix: synthInput.5
                    )
                }.value
                let record = try await client.uploadDSPIR(name: irName, base64WAV: synth.base64WAV)
                newIrId = record.irId
                filters.append(.object([
                    "type": .string("convolution"),
                    "enabled": .bool(true),
                    "ir_id": .string(record.irId),
                    "gain": .double(synth.compensationGainDB),
                ]))
            }

            cfg.filters = filters
            let saved = try await client.savePlayerDSP(playerId: pid, config: cfg)
            dspConfig = saved
            for oldId in oldIds where oldId != newIrId {
                try? await client.removeDSPIR(irId: oldId)
            }
            dspIRs = (try? await client.listDSPIRs()) ?? dspIRs
            syncStudioFXFromDSP()
            dspSyncStatus = "OK"
            showToast("\(fxType.label) angewendet")
        } catch {
            dspSyncStatus = "Fehler"
            showToast("FX Fehler: \(error.localizedDescription)", isError: true)
        }

        if var after = studioFXStates[fxType] {
            after.busy = false
            studioFXStates[fxType] = after
        }
    }
}

enum Haptics {
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }
}
