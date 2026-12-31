import SwiftUI

struct MediaDetailView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme
    let item: MAMediaItem

    @State private var tracks: [MAMediaItem] = []
    @State private var albums: [MAMediaItem] = []
    @State private var isLoading = true
    @State private var isFavorite: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerCard
                actionButtons
                if isLoading {
                    HStack {
                        Spacer()
                        ProgressView().tint(KlimPalette.accent)
                        Spacer()
                    }
                    .padding(.vertical, 24)
                } else {
                    if !albums.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            KlimSectionHeader(title: "Alben", badge: "\(albums.count)")
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 12) {
                                    ForEach(albums) { alb in
                                        NavigationLink {
                                            MediaDetailView(item: alb)
                                        } label: {
                                            VStack(alignment: .leading, spacing: 5) {
                                                ArtworkView(image: alb.bestImage, fallbackSymbol: "square.stack", size: 118, notch: 3)
                                                Text(alb.name)
                                                    .font(.system(size: 12, weight: .bold))
                                                    .foregroundColor(KlimPalette.text(scheme))
                                                    .lineLimit(1)
                                                Text(alb.year.map(String.init) ?? "Album")
                                                    .font(.system(size: 10, design: .monospaced))
                                                    .foregroundColor(KlimPalette.muted(scheme))
                                            }
                                            .frame(width: 118)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    if !tracks.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            KlimSectionHeader(title: "Titel", badge: "\(tracks.count)")
                            ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                                trackRow(index: idx, track: track)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 148)
        }
        .background(PixelWorkshopBackground())
        .navigationTitle(item.mediaType.singularName)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { isFavorite = item.favorite }
        .task { await loadDetails() }
    }

    private var headerCard: some View {
        HStack(spacing: 12) {
            ArtworkView(image: item.bestImage, fallbackSymbol: item.mediaType.symbolName, size: 92, notch: 4)
            VStack(alignment: .leading, spacing: 5) {
                Text(item.mediaType.singularName.uppercased())
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(KlimPalette.accentText(scheme))
                    .lineLimit(1)
                Text(item.name)
                    .font(.system(size: 18, weight: .heavy))
                    .foregroundColor(KlimPalette.text(scheme))
                    .lineLimit(2)
                    .minimumScaleFactor(0.82)
                    .fixedSize(horizontal: false, vertical: true)
                if !item.artistDisplay.isEmpty {
                    Text(item.artistDisplay)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundColor(KlimPalette.soft(scheme))
                        .lineLimit(1)
                }
                if let desc = item.metadata?.description, !desc.isEmpty {
                    Text(desc)
                        .font(.system(size: 11))
                        .foregroundColor(KlimPalette.muted(scheme))
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .klimCard()
    }

    private var actionButtons: some View {
        HStack(spacing: 8) {
            Button {
                if let uri = item.uri {
                    appState.playMedia(uris: [uri], option: .play, openNowPlaying: true)
                }
            } label: {
                Label("Abspielen", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(KlimPrimaryButtonStyle(compact: true))

            Button {
                if let uri = item.uri {
                    appState.playMedia(uris: [uri], option: .play, radioMode: true, openNowPlaying: true)
                }
            } label: {
                Label("Radio", systemImage: "dot.radiowaves.left.and.right")
            }
            .buttonStyle(KlimSecondaryButtonStyle(compact: true))

            Button {
                var copy = item
                copy.favorite = isFavorite
                appState.toggleFavorite(item: copy)
                isFavorite.toggle()
            } label: {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .foregroundColor(isFavorite ? KlimPalette.accent : KlimPalette.soft(scheme))
            }
            .buttonStyle(KlimSecondaryButtonStyle(active: isFavorite, compact: true))

            downloadButton
        }
    }

    @ViewBuilder
    private var downloadButton: some View {
        let status = appState.downloadManager.status(for: item.itemId)
        switch status {
        case .downloaded(let count):
            Button {
                appState.downloadManager.deleteContainer(containerId: item.itemId)
                appState.showToast("Offline-Download entfernt")
            } label: {
                Label("\(count)", systemImage: "arrow.down.circle.fill")
                    .foregroundColor(KlimPalette.ok(scheme))
            }
            .buttonStyle(KlimSecondaryButtonStyle(active: true, compact: true))
        case .downloading(let progress, _):
            HStack(spacing: 4) {
                ProgressView()
                    .tint(KlimPalette.accent)
                Text("\(Int(progress * 100))%")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(KlimPalette.accent)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(KlimPalette.raised(scheme))
            .clipShape(KlimNotchShape(notch: 2))
        case .notDownloaded, .failed:
            Button {
                if !tracks.isEmpty {
                    appState.downloadManager.downloadContainer(container: item, tracks: tracks, client: appState.client) { msg in
                        appState.showToast(msg)
                    }
                }
            } label: {
                Image(systemName: "arrow.down.circle")
                    .foregroundColor(KlimPalette.soft(scheme))
            }
            .buttonStyle(KlimSecondaryButtonStyle(compact: true))
            .disabled(tracks.isEmpty)
        }
    }

    private func trackRow(index: Int, track: MAMediaItem) -> some View {
        Button {
            if let uri = track.uri {
                appState.playMedia(uris: [uri], option: .play)
            }
        } label: {
            HStack(spacing: 10) {
                Text("\(index + 1)")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(KlimPalette.muted(scheme))
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(KlimPalette.text(scheme))
                        .lineLimit(1)
                    if !track.artistDisplay.isEmpty {
                        Text(track.artistDisplay)
                            .font(.system(size: 11))
                            .foregroundColor(KlimPalette.muted(scheme))
                            .lineLimit(1)
                    }
                }
                Spacer()
                if let dur = track.duration, dur > 0 {
                    Text(formatDuration(dur))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(KlimPalette.muted(scheme))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(KlimPalette.surface(scheme))
            .clipShape(KlimNotchShape(notch: 2))
            .overlay(KlimNotchShape(notch: 2).stroke(KlimPalette.line(scheme), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .contextMenu {
            MediaContextMenuItems(item: track)
        }
    }

    private func loadDetails() async {
        isLoading = true
        defer { isLoading = false }
        switch item.mediaType {
        case .album:
            tracks = (try? await appState.client.getAlbumTracks(itemId: item.itemId, provider: item.provider)) ?? []
        case .artist:
            async let albTask = appState.client.getArtistAlbums(itemId: item.itemId, provider: item.provider)
            async let trkTask = appState.client.getArtistTracks(itemId: item.itemId, provider: item.provider)
            albums = (try? await albTask) ?? []
            tracks = (try? await trkTask) ?? []
        case .playlist:
            tracks = (try? await appState.client.getPlaylistTracks(itemId: item.itemId, provider: item.provider)) ?? []
        default:
            tracks = []
        }
    }
}
