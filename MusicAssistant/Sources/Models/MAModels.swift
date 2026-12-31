import Foundation

// MARK: - Server Info

struct MAServerInfo: Codable, Equatable {
    let serverId: String
    let serverVersion: String
    let schemaVersion: Int?
    let baseUrl: String?
    let name: String?

    enum CodingKeys: String, CodingKey {
        case serverId = "server_id"
        case serverVersion = "server_version"
        case schemaVersion = "schema_version"
        case baseUrl = "base_url"
        case name
    }

    var displayName: String {
        if let name, !name.isEmpty { return name }
        return "Music Assistant \(serverVersion)"
    }
}

// MARK: - Image

struct MAImage: Codable, Equatable, Hashable {
    let type: String?
    let path: String?
    let provider: String?
    let remotelyAccessible: Bool?
    let proxyId: String?

    enum CodingKeys: String, CodingKey {
        case type
        case path
        case provider
        case remotelyAccessible = "remotely_accessible"
        case proxyId = "proxy_id"
    }

    /// Maps any requested size to the strict set of sizes allowed by Music Assistant's imageproxy (0, 80, 160, 256, 512, 1024).
    static func quantizeImageSize(_ requested: Int) -> Int {
        if requested <= 0 { return 0 }
        if requested <= 80 { return 80 }
        if requested <= 160 { return 160 }
        if requested <= 256 { return 256 }
        if requested <= 512 { return 512 }
        return 1024
    }

    func resolvedURL(baseURL: String, size: Int = 512) -> URL? {
        let validSize = Self.quantizeImageSize(size)
        let cleanBase = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if let proxyId, !proxyId.isEmpty {
            return URL(string: "\(cleanBase)/imageproxy/\(proxyId)?size=\(validSize)&fmt=jpg")
        }
        if let path, !path.isEmpty {
            if path.hasPrefix("http://") || path.hasPrefix("https://") {
                if remotelyAccessible == true {
                    return URL(string: path)
                }
                if let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                   let prov = provider {
                    return URL(string: "\(cleanBase)/imageproxy?path=\(encoded)&provider=\(prov)&size=\(validSize)&fmt=jpg")
                }
                return URL(string: path)
            }
            if let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let prov = provider {
                return URL(string: "\(cleanBase)/imageproxy?path=\(encoded)&provider=\(prov)&size=\(validSize)&fmt=jpg")
            }
        }
        return nil
    }
}

// MARK: - Player

enum MAPlaybackState: String, Codable, Equatable {
    case idle
    case paused
    case playing
    case unknown

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self))?.lowercased() ?? ""
        self = MAPlaybackState(rawValue: raw) ?? .unknown
    }
}

struct MAPlayerSource: Codable, Equatable, Hashable, Identifiable {
    let id: String
    let name: String
    let passive: Bool?
    let canPlayPause: Bool?
    let canSeek: Bool?
    let canNextPrevious: Bool?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case passive
        case canPlayPause = "can_play_pause"
        case canSeek = "can_seek"
        case canNextPrevious = "can_next_previous"
    }
}

struct MAPlayerMedia: Codable, Equatable, Hashable {
    let uri: String?
    let mediaType: String?
    let title: String?
    let artist: String?
    let album: String?
    let imageUrl: String?
    let duration: Double?
    let elapsedTime: Double?
    let elapsedTimeLastUpdated: Double?

    enum CodingKeys: String, CodingKey {
        case uri
        case mediaType = "media_type"
        case title
        case artist
        case album
        case imageUrl = "image_url"
        case duration
        case elapsedTime = "elapsed_time"
        case elapsedTimeLastUpdated = "elapsed_time_last_updated"
    }
}

struct MAPlayer: Codable, Equatable, Identifiable {
    let playerId: String
    let provider: String?
    let type: String?
    var name: String
    var available: Bool
    var powered: Bool?
    var playbackState: MAPlaybackState
    var volumeLevel: Double?
    var volumeMuted: Bool?
    var groupMembers: [String]
    var syncedTo: String?
    var activeGroup: String?
    var activeSource: String?
    var sourceList: [MAPlayerSource]
    var currentMedia: MAPlayerMedia?
    var supportedFeatures: [String]
    var elapsedTime: Double?
    var elapsedTimeLastUpdated: Double?
    var canGroupWith: [String]
    var groupVolume: Double?
    var extraAttributes: [String: JSONValue]

    var id: String { playerId }

    enum CodingKeys: String, CodingKey {
        case playerId = "player_id"
        case provider
        case type
        case name
        case available
        case powered
        case playbackState = "playback_state"
        case state
        case volumeLevel = "volume_level"
        case volumeMuted = "volume_muted"
        case groupMembers = "group_members"
        case groupChilds = "group_childs"
        case syncedTo = "synced_to"
        case activeGroup = "active_group"
        case activeSource = "active_source"
        case sourceList = "source_list"
        case currentMedia = "current_media"
        case supportedFeatures = "supported_features"
        case elapsedTime = "elapsed_time"
        case elapsedTimeLastUpdated = "elapsed_time_last_updated"
        case canGroupWith = "can_group_with"
        case groupVolume = "group_volume"
        case extraAttributes = "extra_attributes"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        playerId = try c.decode(String.self, forKey: .playerId)
        provider = try c.decodeIfPresent(String.self, forKey: .provider)
        type = try c.decodeIfPresent(String.self, forKey: .type)
        name = (try? c.decode(String.self, forKey: .name)) ?? playerId
        available = (try? c.decode(Bool.self, forKey: .available)) ?? false
        powered = try? c.decodeIfPresent(Bool.self, forKey: .powered)
        if let ps = try? c.decode(MAPlaybackState.self, forKey: .playbackState) {
            playbackState = ps
        } else if let s = try? c.decode(MAPlaybackState.self, forKey: .state) {
            playbackState = s
        } else {
            playbackState = .idle
        }
        volumeLevel = Self.decodeLossyDouble(c, forKey: .volumeLevel)
        volumeMuted = try? c.decodeIfPresent(Bool.self, forKey: .volumeMuted)
        if let members = try? c.decode([String].self, forKey: .groupMembers) {
            groupMembers = members
        } else if let childs = try? c.decode([String].self, forKey: .groupChilds) {
            groupMembers = childs
        } else {
            groupMembers = []
        }
        syncedTo = try? c.decodeIfPresent(String.self, forKey: .syncedTo)
        activeGroup = try? c.decodeIfPresent(String.self, forKey: .activeGroup)
        activeSource = try? c.decodeIfPresent(String.self, forKey: .activeSource)
        sourceList = (try? c.decode([MAPlayerSource].self, forKey: .sourceList)) ?? []
        currentMedia = try? c.decodeIfPresent(MAPlayerMedia.self, forKey: .currentMedia)
        supportedFeatures = (try? c.decode([String].self, forKey: .supportedFeatures)) ?? []
        elapsedTime = Self.decodeLossyDouble(c, forKey: .elapsedTime)
        elapsedTimeLastUpdated = Self.decodeLossyDouble(c, forKey: .elapsedTimeLastUpdated)
        canGroupWith = (try? c.decode([String].self, forKey: .canGroupWith)) ?? []
        groupVolume = Self.decodeLossyDouble(c, forKey: .groupVolume)
        extraAttributes = (try? c.decode([String: JSONValue].self, forKey: .extraAttributes)) ?? [:]
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(playerId, forKey: .playerId)
        try c.encodeIfPresent(provider, forKey: .provider)
        try c.encodeIfPresent(type, forKey: .type)
        try c.encode(name, forKey: .name)
        try c.encode(available, forKey: .available)
        try c.encodeIfPresent(powered, forKey: .powered)
        try c.encode(playbackState, forKey: .playbackState)
        try c.encodeIfPresent(volumeLevel, forKey: .volumeLevel)
        try c.encodeIfPresent(volumeMuted, forKey: .volumeMuted)
        try c.encode(groupMembers, forKey: .groupMembers)
        try c.encodeIfPresent(syncedTo, forKey: .syncedTo)
        try c.encodeIfPresent(activeGroup, forKey: .activeGroup)
        try c.encodeIfPresent(activeSource, forKey: .activeSource)
        try c.encode(sourceList, forKey: .sourceList)
        try c.encodeIfPresent(currentMedia, forKey: .currentMedia)
        try c.encode(supportedFeatures, forKey: .supportedFeatures)
        try c.encodeIfPresent(elapsedTime, forKey: .elapsedTime)
        try c.encodeIfPresent(elapsedTimeLastUpdated, forKey: .elapsedTimeLastUpdated)
        try c.encode(canGroupWith, forKey: .canGroupWith)
        try c.encodeIfPresent(groupVolume, forKey: .groupVolume)
        try c.encode(extraAttributes, forKey: .extraAttributes)
    }

    var isGrouped: Bool {
        groupMembers.count > 1 || syncedTo != nil || activeGroup != nil
    }

    var isGroupLeader: Bool {
        groupMembers.count > 1 && syncedTo == nil
    }

    var supportsVolume: Bool {
        supportedFeatures.isEmpty || supportedFeatures.contains("volume_set")
    }

    var supportsGrouping: Bool {
        !canGroupWith.isEmpty || supportedFeatures.contains("set_members") || supportedFeatures.contains("sync")
    }

    private static func decodeLossyDouble(
        _ container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) -> Double? {
        if let d = try? container.decode(Double.self, forKey: key) { return d }
        if let i = try? container.decode(Int.self, forKey: key) { return Double(i) }
        return nil
    }
}

// MARK: - Player Queue & Stream Details

enum MARepeatMode: String, Codable, CaseIterable, Equatable {
    case off
    case one
    case all

    var next: MARepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    var symbolName: String {
        switch self {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    var label: String {
        switch self {
        case .off: return "Aus"
        case .all: return "Alle"
        case .one: return "Titel"
        }
    }
}

struct MAAudioFormat: Codable, Equatable, Hashable {
    let contentType: String?
    let sampleRate: Int?
    let bitDepth: Int?
    let channels: Int?

    enum CodingKeys: String, CodingKey {
        case contentType = "content_type"
        case sampleRate = "sample_rate"
        case bitDepth = "bit_depth"
        case channels
    }

    var badgeText: String {
        var parts: [String] = []
        if let contentType, !contentType.isEmpty, contentType != "unknown" {
            parts.append(contentType.uppercased())
        }
        if let sampleRate, sampleRate > 0 {
            let khz = Double(sampleRate) / 1000.0
            let formatted = khz == floor(khz) ? String(format: "%.0f kHz", khz) : String(format: "%.1f kHz", khz)
            parts.append(formatted)
        }
        if let bitDepth, bitDepth > 0 {
            parts.append("\(bitDepth)-bit")
        }
        return parts.joined(separator: " · ")
    }
}

struct MAStreamDetails: Codable, Equatable, Hashable {
    let provider: String?
    let audioFormat: MAAudioFormat?
    let dsp: [String: JSONValue]?

    enum CodingKeys: String, CodingKey {
        case provider
        case audioFormat = "audio_format"
        case dsp
    }
}

struct MAQueueItem: Codable, Equatable, Identifiable, Hashable {
    let queueItemId: String
    let name: String
    let duration: Double?
    var mediaItem: MAMediaItem?
    let image: MAImage?
    let index: Int?
    let streamDetails: MAStreamDetails?

    var id: String { queueItemId }

    enum CodingKeys: String, CodingKey {
        case queueItemId = "queue_item_id"
        case name
        case duration
        case mediaItem = "media_item"
        case image
        case index
        case streamDetails = "stream_details"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        queueItemId = (try? c.decode(String.self, forKey: .queueItemId)) ?? UUID().uuidString
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        if let d = try? c.decode(Double.self, forKey: .duration) {
            duration = d
        } else if let i = try? c.decode(Int.self, forKey: .duration) {
            duration = Double(i)
        } else {
            duration = nil
        }
        mediaItem = try? c.decodeIfPresent(MAMediaItem.self, forKey: .mediaItem)
        image = try? c.decodeIfPresent(MAImage.self, forKey: .image)
        index = try? c.decodeIfPresent(Int.self, forKey: .index)
        streamDetails = try? c.decodeIfPresent(MAStreamDetails.self, forKey: .streamDetails)
    }

    var displayTitle: String {
        if let n = mediaItem?.name, !n.isEmpty { return n }
        return name
    }

    var displayArtist: String {
        let joined = mediaItem?.artistDisplay ?? ""
        return joined.isEmpty ? "Unbekannter Interpret" : joined
    }

    var displayAlbum: String {
        mediaItem?.album?.name ?? ""
    }

    var displayDuration: Double {
        duration ?? mediaItem?.duration ?? 0
    }

    var bestImage: MAImage? {
        image ?? mediaItem?.bestImage
    }
}

struct MAPlayerQueue: Codable, Equatable, Identifiable {
    let queueId: String
    var active: Bool
    var displayName: String
    var available: Bool
    var items: Int
    var shuffleEnabled: Bool
    var repeatMode: MARepeatMode
    var dontStopTheMusicEnabled: Bool
    var currentIndex: Int?
    var indexInBuffer: Int?
    var elapsedTime: Double
    var elapsedTimeLastUpdated: Double
    var state: MAPlaybackState
    var currentItem: MAQueueItem?
    var nextItem: MAQueueItem?
    var flowMode: Bool?
    var radioSource: [MAMediaItem]?

    var id: String { queueId }

    enum CodingKeys: String, CodingKey {
        case queueId = "queue_id"
        case active
        case displayName = "display_name"
        case available
        case items
        case shuffleEnabled = "shuffle_enabled"
        case repeatMode = "repeat_mode"
        case dontStopTheMusicEnabled = "dont_stop_the_music_enabled"
        case currentIndex = "current_index"
        case indexInBuffer = "index_in_buffer"
        case elapsedTime = "elapsed_time"
        case elapsedTimeLastUpdated = "elapsed_time_last_updated"
        case state
        case currentItem = "current_item"
        case nextItem = "next_item"
        case flowMode = "flow_mode"
        case radioSource = "radio_source"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        queueId = try c.decode(String.self, forKey: .queueId)
        active = (try? c.decode(Bool.self, forKey: .active)) ?? false
        displayName = (try? c.decode(String.self, forKey: .displayName)) ?? queueId
        available = (try? c.decode(Bool.self, forKey: .available)) ?? false
        items = (try? c.decode(Int.self, forKey: .items)) ?? 0
        shuffleEnabled = (try? c.decode(Bool.self, forKey: .shuffleEnabled)) ?? false
        repeatMode = (try? c.decode(MARepeatMode.self, forKey: .repeatMode)) ?? .off
        dontStopTheMusicEnabled = (try? c.decode(Bool.self, forKey: .dontStopTheMusicEnabled)) ?? false
        currentIndex = try? c.decodeIfPresent(Int.self, forKey: .currentIndex)
        indexInBuffer = try? c.decodeIfPresent(Int.self, forKey: .indexInBuffer)
        elapsedTime = (try? c.decode(Double.self, forKey: .elapsedTime)) ?? Double((try? c.decode(Int.self, forKey: .elapsedTime)) ?? 0)
        elapsedTimeLastUpdated = (try? c.decode(Double.self, forKey: .elapsedTimeLastUpdated)) ?? Date().timeIntervalSince1970
        state = (try? c.decode(MAPlaybackState.self, forKey: .state)) ?? .idle
        currentItem = try? c.decodeIfPresent(MAQueueItem.self, forKey: .currentItem)
        nextItem = try? c.decodeIfPresent(MAQueueItem.self, forKey: .nextItem)
        flowMode = try? c.decodeIfPresent(Bool.self, forKey: .flowMode)
        radioSource = try? c.decodeIfPresent([MAMediaItem].self, forKey: .radioSource)
    }

    func interpolatedElapsedTime(at now: Date = Date(), serverClockOffset: TimeInterval = 0) -> Double {
        let base = max(0, elapsedTime)
        guard state == .playing else { return base }
        let nowServer = now.timeIntervalSince1970 + serverClockOffset
        // If server sent a monotonic-like or stale timestamp far from wall clock, fall back gently.
        let delta = nowServer - elapsedTimeLastUpdated
        let clampedDelta = (delta >= 0 && delta < 3600) ? delta : 0
        let total = currentItem?.displayDuration ?? 0
        if total > 0 {
            return min(total, base + clampedDelta)
        }
        return base + clampedDelta
    }
}

// MARK: - Media Library Models

enum MAMediaType: String, Codable, CaseIterable, Identifiable, Hashable {
    case track
    case album
    case artist
    case playlist
    case radio
    case podcast
    case audiobook
    case folder
    case unknown

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self))?.lowercased() ?? ""
        self = MAMediaType(rawValue: raw) ?? .unknown
    }

    var displayName: String {
        switch self {
        case .track: return "Titel"
        case .album: return "Alben"
        case .artist: return "Interpreten"
        case .playlist: return "Playlists"
        case .radio: return "Radios"
        case .podcast: return "Podcasts"
        case .audiobook: return "Hörbücher"
        case .folder: return "Ordner"
        case .unknown: return "Sonstige"
        }
    }

    var singularName: String {
        switch self {
        case .track: return "Titel"
        case .album: return "Album"
        case .artist: return "Interpret"
        case .playlist: return "Playlist"
        case .radio: return "Radio"
        case .podcast: return "Podcast"
        case .audiobook: return "Hörbuch"
        case .folder: return "Ordner"
        case .unknown: return "Eintrag"
        }
    }

    var symbolName: String {
        switch self {
        case .track: return "music.note"
        case .album: return "square.stack"
        case .artist: return "person.2"
        case .playlist: return "music.note.list"
        case .radio: return "antenna.radiowaves.left.and.right"
        case .podcast: return "mic"
        case .audiobook: return "book"
        case .folder: return "folder"
        case .unknown: return "questionmark.square"
        }
    }

    static var libraryTabs: [MAMediaType] {
        [.track, .album, .artist, .playlist, .radio, .podcast, .audiobook]
    }
}

enum MAPlayOption: String, CaseIterable, Identifiable {
    case play
    case replace
    case next
    case replaceNext = "replace_next"
    case add

    var id: String { rawValue }

    var label: String {
        switch self {
        case .play: return "Jetzt spielen"
        case .replace: return "Warteschlange ersetzen"
        case .next: return "Als Nächstes"
        case .replaceNext: return "Nächsten ersetzen"
        case .add: return "Hinten anfügen"
        }
    }
}

struct MAItemMapping: Codable, Equatable, Hashable {
    let itemId: String?
    let providerInstance: String?
    let providerDomain: String?
    let name: String?
    let uri: String?

    enum CodingKeys: String, CodingKey {
        case itemId = "item_id"
        case providerInstance = "provider_instance"
        case providerDomain = "provider_domain"
        case name
        case uri
    }
}

struct MAMediaMetadata: Codable, Equatable, Hashable {
    let description: String?
    let review: String?
    let explicit: Bool?
    let images: [MAImage]?
    let genres: [String]?
    let mood: String?
    let lyrics: String?
    let lrcLyrics: String?
    let label: String?
    let copyright: String?

    enum CodingKeys: String, CodingKey {
        case description
        case review
        case explicit
        case images
        case genres
        case mood
        case lyrics
        case lrcLyrics = "lrc_lyrics"
        case label
        case copyright
    }
}

final class MAMediaBox: Codable, Equatable, Hashable {
    let itemId: String?
    let provider: String?
    let name: String
    let uri: String?
    let mediaType: MAMediaType?
    let image: MAImage?

    enum CodingKeys: String, CodingKey {
        case itemId = "item_id"
        case provider
        case name
        case uri
        case mediaType = "media_type"
        case image
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        itemId = try? c.decodeIfPresent(String.self, forKey: .itemId)
        provider = try? c.decodeIfPresent(String.self, forKey: .provider)
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        uri = try? c.decodeIfPresent(String.self, forKey: .uri)
        mediaType = try? c.decodeIfPresent(MAMediaType.self, forKey: .mediaType)
        image = try? c.decodeIfPresent(MAImage.self, forKey: .image)
    }

    static func == (lhs: MAMediaBox, rhs: MAMediaBox) -> Bool {
        lhs.uri == rhs.uri && lhs.itemId == rhs.itemId && lhs.name == rhs.name
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(uri)
        hasher.combine(itemId)
        hasher.combine(name)
    }
}

struct MAMediaItem: Codable, Equatable, Identifiable, Hashable {
    let itemId: String
    let provider: String
    let name: String
    let version: String?
    let uri: String?
    let mediaType: MAMediaType
    var favorite: Bool
    let duration: Double?
    let artists: [MAMediaBox]
    let album: MAMediaBox?
    let image: MAImage?
    let metadata: MAMediaMetadata?
    let isEditable: Bool?
    let year: Int?
    let trackNumber: Int?
    let providerMappings: [MAItemMapping]

    var id: String { uri ?? "\(provider)::\(mediaType.rawValue)::\(itemId)" }

    enum CodingKeys: String, CodingKey {
        case itemId = "item_id"
        case provider
        case name
        case version
        case uri
        case mediaType = "media_type"
        case favorite
        case duration
        case artists
        case album
        case image
        case metadata
        case isEditable = "is_editable"
        case year
        case trackNumber = "track_number"
        case providerMappings = "provider_mappings"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        itemId = (try? c.decode(String.self, forKey: .itemId)) ?? UUID().uuidString
        provider = (try? c.decode(String.self, forKey: .provider)) ?? "library"
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        version = try? c.decodeIfPresent(String.self, forKey: .version)
        uri = try? c.decodeIfPresent(String.self, forKey: .uri)
        mediaType = (try? c.decode(MAMediaType.self, forKey: .mediaType)) ?? .unknown
        favorite = (try? c.decode(Bool.self, forKey: .favorite)) ?? false
        if let d = try? c.decode(Double.self, forKey: .duration) {
            duration = d
        } else if let i = try? c.decode(Int.self, forKey: .duration) {
            duration = Double(i)
        } else {
            duration = nil
        }
        artists = (try? c.decode([MAMediaBox].self, forKey: .artists)) ?? []
        album = try? c.decodeIfPresent(MAMediaBox.self, forKey: .album)
        image = try? c.decodeIfPresent(MAImage.self, forKey: .image)
        metadata = try? c.decodeIfPresent(MAMediaMetadata.self, forKey: .metadata)
        isEditable = try? c.decodeIfPresent(Bool.self, forKey: .isEditable)
        year = try? c.decodeIfPresent(Int.self, forKey: .year)
        trackNumber = try? c.decodeIfPresent(Int.self, forKey: .trackNumber)
        providerMappings = (try? c.decode([MAItemMapping].self, forKey: .providerMappings)) ?? []
    }

    var artistDisplay: String {
        artists.map(\.name).filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var subtitleDisplay: String {
        switch mediaType {
        case .track:
            return artistDisplay.isEmpty ? (album?.name ?? "Titel") : artistDisplay
        case .album:
            let parts = [artistDisplay, year.map(String.init) ?? ""].filter { !$0.isEmpty }
            return parts.isEmpty ? "Album" : parts.joined(separator: " · ")
        case .artist:
            return "Interpret"
        case .playlist:
            return provider == "library" ? "Playlist" : "Playlist · \(provider)"
        case .radio:
            return "Live-Radio"
        default:
            return mediaType.singularName
        }
    }

    var bestImage: MAImage? {
        image ?? metadata?.images?.first ?? album?.image
    }
}

struct MASearchResults: Codable, Equatable {
    var artists: [MAMediaItem]
    var albums: [MAMediaItem]
    var tracks: [MAMediaItem]
    var playlists: [MAMediaItem]
    var radio: [MAMediaItem]
    var podcasts: [MAMediaItem]
    var audiobooks: [MAMediaItem]

    enum CodingKeys: String, CodingKey {
        case artists, albums, tracks, playlists, radio, podcasts, audiobooks
    }

    init(
        artists: [MAMediaItem] = [],
        albums: [MAMediaItem] = [],
        tracks: [MAMediaItem] = [],
        playlists: [MAMediaItem] = [],
        radio: [MAMediaItem] = [],
        podcasts: [MAMediaItem] = [],
        audiobooks: [MAMediaItem] = []
    ) {
        self.artists = artists
        self.albums = albums
        self.tracks = tracks
        self.playlists = playlists
        self.radio = radio
        self.podcasts = podcasts
        self.audiobooks = audiobooks
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        artists = (try? c.decode([MAMediaItem].self, forKey: .artists)) ?? []
        albums = (try? c.decode([MAMediaItem].self, forKey: .albums)) ?? []
        tracks = (try? c.decode([MAMediaItem].self, forKey: .tracks)) ?? []
        playlists = (try? c.decode([MAMediaItem].self, forKey: .playlists)) ?? []
        radio = (try? c.decode([MAMediaItem].self, forKey: .radio)) ?? []
        podcasts = (try? c.decode([MAMediaItem].self, forKey: .podcasts)) ?? []
        audiobooks = (try? c.decode([MAMediaItem].self, forKey: .audiobooks)) ?? []
    }

    var isEmpty: Bool {
        artists.isEmpty && albums.isEmpty && tracks.isEmpty && playlists.isEmpty
            && radio.isEmpty && podcasts.isEmpty && audiobooks.isEmpty
    }
}

struct MARecommendationFolder: Codable, Equatable, Identifiable {
    let itemId: String
    let name: String
    let items: [MAMediaItem]

    var id: String { itemId.isEmpty ? name : itemId }

    enum CodingKeys: String, CodingKey {
        case itemId = "item_id"
        case name
        case items
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        itemId = (try? c.decode(String.self, forKey: .itemId)) ?? UUID().uuidString
        name = (try? c.decode(String.self, forKey: .name)) ?? "Empfehlungen"
        items = (try? c.decode([MAMediaItem].self, forKey: .items)) ?? []
    }
}

// MARK: - Formatting Helpers

func formatDuration(_ seconds: Double) -> String {
    guard seconds.isFinite && seconds > 0 else { return "0:00" }
    let total = Int(floor(seconds))
    let hours = total / 3600
    let mins = (total % 3600) / 60
    let secs = total % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, mins, secs)
    }
    return String(format: "%d:%02d", mins, secs)
}

func formatFrequency(_ hz: Double) -> String {
    if hz >= 1000 {
        let khz = hz / 1000.0
        return khz >= 10 ? String(format: "%.1f kHz", khz) : String(format: "%.2f kHz", khz)
    }
    return "\(Int(round(hz))) Hz"
}
