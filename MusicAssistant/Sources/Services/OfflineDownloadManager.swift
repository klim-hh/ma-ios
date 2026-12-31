import AVFoundation
import Combine
import Foundation
import UIKit

/// Represents an offline downloaded track stored in the local app container.
struct OfflineTrack: Identifiable, Codable, Equatable {
    let id: String
    let uri: String
    let name: String
    let artist: String
    let album: String
    let duration: Double?
    let relativeFilePath: String
    let relativeArtworkPath: String?
    let downloadedAt: Date
    let containerType: String // "album" or "playlist"
    let containerName: String
    let containerId: String
}

/// Download state for a container (album or playlist).
enum DownloadStatus: Equatable {
    case notDownloaded
    case downloading(progress: Double, currentTrack: String)
    case downloaded(trackCount: Int)
    case failed(String)
}

/// Manages downloading albums and playlists for offline playback on iOS.
@MainActor
final class OfflineDownloadManager: ObservableObject {
    @Published var downloadedTracks: [OfflineTrack] = []
    @Published var containerStatuses: [String: DownloadStatus] = [:]
    @Published var totalDiskUsageBytes: Int64 = 0

    private let fileManager = FileManager.default
    private let indexFileName = "offline_tracks_index.json"
    private var downloadTasks: [String: Task<Void, Never>] = [:]

    var offlineDirectory: URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("OfflineMedia", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    var tracksDirectory: URL {
        let dir = offlineDirectory.appendingPathComponent("Tracks", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    var artworkDirectory: URL {
        let dir = offlineDirectory.appendingPathComponent("Artwork", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    init() {
        loadIndex()
        updateDiskUsage()
    }

    // MARK: - Index Management

    private func loadIndex() {
        let indexFile = offlineDirectory.appendingPathComponent(indexFileName)
        guard fileManager.fileExists(atPath: indexFile.path),
              let data = try? Data(contentsOf: indexFile),
              let tracks = try? JSONDecoder().decode([OfflineTrack].self, from: data) else {
            downloadedTracks = []
            return
        }
        downloadedTracks = tracks
        updateContainerStatuses()
    }

    private func saveIndex() {
        let indexFile = offlineDirectory.appendingPathComponent(indexFileName)
        guard let data = try? JSONEncoder().encode(downloadedTracks) else { return }
        try? data.write(to: indexFile, options: .atomic)
        updateContainerStatuses()
        updateDiskUsage()
    }

    private func updateContainerStatuses() {
        var counts: [String: Int] = [:]
        for track in downloadedTracks {
            counts[track.containerId, default: 0] += 1
        }
        var newStatuses: [String: DownloadStatus] = [:]
        for (cid, count) in counts {
            newStatuses[cid] = .downloaded(trackCount: count)
        }
        // Preserve any active downloading status
        for (cid, st) in containerStatuses {
            if case .downloading = st {
                newStatuses[cid] = st
            }
        }
        containerStatuses = newStatuses
    }

    func updateDiskUsage() {
        var size: Int64 = 0
        if let enumerator = fileManager.enumerator(at: offlineDirectory, includingPropertiesForKeys: [.fileSizeKey], options: []) {
            for case let fileURL as URL in enumerator {
                if let resourceValues = try? fileURL.resourceValues(forKeys: [.fileSizeKey]),
                   let fileSize = resourceValues.fileSize {
                    size += Int64(fileSize)
                }
            }
        }
        totalDiskUsageBytes = size
    }

    func formattedDiskUsage() -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: totalDiskUsageBytes)
    }

    // MARK: - Status Queries

    func status(for containerId: String) -> DownloadStatus {
        containerStatuses[containerId] ?? .notDownloaded
    }

    func isTrackDownloaded(uri: String) -> Bool {
        downloadedTracks.contains { $0.uri == uri }
    }

    func localFileURL(for track: OfflineTrack) -> URL {
        tracksDirectory.appendingPathComponent(track.relativeFilePath)
    }

    func localArtworkURL(for track: OfflineTrack) -> URL? {
        guard let rel = track.relativeArtworkPath else { return nil }
        return artworkDirectory.appendingPathComponent(rel)
    }

    func localArtworkImage(for track: OfflineTrack) -> UIImage? {
        guard let url = localArtworkURL(for: track),
              let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    // MARK: - Download Execution

    func downloadContainer(
        container: MAMediaItem,
        tracks: [MAMediaItem],
        client: MAWebSocketClient,
        onProgress: ((String) -> Void)? = nil
    ) {
        let containerId = container.itemId
        guard !tracks.isEmpty else { return }

        containerStatuses[containerId] = .downloading(progress: 0.0, currentTrack: "Initialisiere...")

        let cleanContainerId = containerId.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        let task = Task { [weak self] in
            guard let self else { return }
            var downloadedInBatch: [OfflineTrack] = []
            let total = Double(tracks.count)

            // Cache cover art once for the container
            var savedArtworkRelPath: String?
            if let img = container.bestImage,
               let artURL = client.resolveImageURL(img, size: 512) {
                if let imgData = await client.fetchImage(from: artURL)?.jpegData(compressionQuality: 0.85) {
                    let artFileName = "\(cleanContainerId).jpg"
                    let artDest = self.artworkDirectory.appendingPathComponent(artFileName)
                    try? imgData.write(to: artDest)
                    savedArtworkRelPath = artFileName
                }
            }

            for (index, track) in tracks.enumerated() {
                if Task.isCancelled { break }
                guard let uri = track.uri else { continue }

                let currentName = track.name
                let progressFraction = Double(index) / max(1.0, total)
                self.containerStatuses[containerId] = .downloading(
                    progress: progressFraction,
                    currentTrack: "\(index + 1)/\(tracks.count): \(currentName)"
                )
                onProgress?("\(index + 1)/\(tracks.count): \(currentName)")

                // Skip if track is already downloaded
                if let existing = self.downloadedTracks.first(where: { $0.uri == uri }) {
                    downloadedInBatch.append(existing)
                    continue
                }

                // Download stream / preview track
                if let localRel = await self.fetchAndSaveTrackAudio(track: track, client: client) {
                    let offTrack = OfflineTrack(
                        id: track.itemId,
                        uri: uri,
                        name: track.name,
                        artist: track.subtitleDisplay,
                        album: container.name,
                        duration: track.duration,
                        relativeFilePath: localRel,
                        relativeArtworkPath: savedArtworkRelPath,
                        downloadedAt: Date(),
                        containerType: container.mediaType.rawValue,
                        containerName: container.name,
                        containerId: containerId
                    )
                    downloadedInBatch.append(offTrack)
                    self.downloadedTracks.removeAll { $0.uri == uri }
                    self.downloadedTracks.append(offTrack)
                    self.saveIndex()
                }
            }

            if Task.isCancelled {
                self.containerStatuses[containerId] = .notDownloaded
            } else {
                self.containerStatuses[containerId] = .downloaded(trackCount: downloadedInBatch.count)
                onProgress?("Download fertig (\(downloadedInBatch.count) Titel)")
            }
            self.downloadTasks.removeValue(forKey: containerId)
        }
        downloadTasks[containerId] = task
    }

    private func fetchAndSaveTrackAudio(track: MAMediaItem, client: MAWebSocketClient) async -> String? {
        guard let uri = track.uri else { return nil }
        let cleanId = track.itemId.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        let fileName = "\(cleanId).m4a"
        let destURL = tracksDirectory.appendingPathComponent(fileName)

        // Try getting preview sample or stream via MA preview endpoint
        do {
            if let previewURLStr = try? await client.getTrackPreview(uri: uri),
               let previewURL = URL(string: previewURLStr) {
                var req = URLRequest(url: previewURL, timeoutInterval: 30)
                if !client.token.isEmpty && previewURLStr.hasPrefix(client.baseURLString) {
                    req.setValue("Bearer \(client.token)", forHTTPHeaderField: "Authorization")
                }
                let (data, resp) = try await URLSession.shared.data(for: req)
                if let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode), data.count > 1024 {
                    try data.write(to: destURL)
                    return fileName
                }
            }
        } catch {
            // fallback
        }

        // If preview endpoint fails or gives small stub, fetch directly via preview controller route
        let directPreview = "\(client.baseURLString)/preview?uri=\(uri.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? uri)"
        if let pURL = URL(string: directPreview) {
            var req = URLRequest(url: pURL, timeoutInterval: 30)
            if !client.token.isEmpty {
                req.setValue("Bearer \(client.token)", forHTTPHeaderField: "Authorization")
            }
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode), data.count > 1024 {
                try? data.write(to: destURL)
                return fileName
            }
        }

        return nil
    }

    // MARK: - Deletion

    func deleteContainer(containerId: String) {
        let toRemove = downloadedTracks.filter { $0.containerId == containerId }
        for track in toRemove {
            let fURL = localFileURL(for: track)
            try? fileManager.removeItem(at: fURL)
        }
        // Remove container artwork if unused by other containers
        let artPath = artworkDirectory.appendingPathComponent("\(containerId).jpg")
        try? fileManager.removeItem(at: artPath)

        downloadedTracks.removeAll { $0.containerId == containerId }
        saveIndex()
    }

    func deleteAllOfflineMedia() {
        for (_, t) in downloadTasks {
            t.cancel()
        }
        downloadTasks.removeAll()
        try? fileManager.removeItem(at: offlineDirectory)
        _ = offlineDirectory
        _ = tracksDirectory
        _ = artworkDirectory
        downloadedTracks = []
        containerStatuses = [:]
        saveIndex()
    }
}
