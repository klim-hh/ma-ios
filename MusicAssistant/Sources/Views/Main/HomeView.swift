import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                connectionBannerIfNeeded
                activePlayerHero
                quickActionsRow
                if !appState.recentlyPlayed.isEmpty {
                    recentlyPlayedSection
                }
                ForEach(appState.recommendations) { folder in
                    if !folder.items.isEmpty {
                        recommendationSection(folder)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 120)
        }
        .background(KlimPalette.bg(scheme).ignoresSafeArea())
        .navigationTitle("Music Assistant")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    appState.showSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .foregroundColor(KlimPalette.soft(scheme))
                }
            }
        }
        .refreshable {
            await appState.loadInitialData()
        }
    }

    @ViewBuilder
    private var connectionBannerIfNeeded: some View {
        if appState.connectionState != .connected {
            HStack(spacing: 10) {
                KlimStatusLamp(state: appState.connectionState == .connecting ? .warn : .bad)
                Text(connectionLabel)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(KlimPalette.text(scheme))
                Spacer()
                Button("Neu") {
                    Task { await appState.bootstrap() }
                }
                .buttonStyle(KlimSecondaryButtonStyle(compact: true))
            }
            .klimCard(raised: true, padding: 10)
        }
    }

    private var connectionLabel: String {
        switch appState.connectionState {
        case .connected: return "Verbunden"
        case .connecting: return "Verbinde mit Server..."
        case .disconnected: return "Getrennt"
        case .error(let msg): return msg
        }
    }

    private var activePlayerHero: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                KlimStatusLamp(state: appState.isPlaying ? .ok : (appState.selectedPlayer != nil ? .warn : .idle))
                Text((appState.selectedPlayer?.name ?? "KEIN PLAYER").uppercased())
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(KlimPalette.soft(scheme))
                Spacer()
                if let badge = appState.currentItem?.streamDetails?.audioFormat?.badgeText, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(KlimPalette.accentText(scheme))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(KlimPalette.tint(scheme))
                        .clipShape(KlimNotchShape(notch: 2))
                }
            }

            if let item = appState.currentItem {
                HStack(spacing: 12) {
                    ArtworkView(image: item.bestImage, size: 68, notch: 3)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.displayTitle)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(KlimPalette.text(scheme))
                            .lineLimit(1)
                        Text(item.displayArtist)
                            .font(.system(size: 13))
                            .foregroundColor(KlimPalette.muted(scheme))
                            .lineLimit(1)
                        if appState.currentLyrics.found {
                            Text(appState.currentLyrics.wordSynced ? "● Wort-Sync Lyrics bereit" : "● Lyrics bereit")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundColor(KlimPalette.ok(scheme))
                        }
                    }
                    Spacer()
                    Button {
                        appState.togglePlayPause()
                    } label: {
                        Image(systemName: appState.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 18, weight: .bold))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(KlimPrimaryButtonStyle(compact: true))
                }
                .contentShape(Rectangle())
                .onTapGesture { appState.showNowPlaying = true }
            } else {
                Text("Gerade läuft nichts. Wähle einen Song aus deiner Mediathek oder Suche.")
                    .font(.system(size: 13))
                    .foregroundColor(KlimPalette.muted(scheme))
            }
        }
        .klimCard()
    }

    private var quickActionsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                quickTile(icon: "sparkles.tv.fill", title: "59 Effekte", subtitle: "Lyrics Stage") {
                    appState.showLyricsStage = true
                }
                quickTile(icon: "slider.vertical.3", title: "DSP Studio", subtitle: "EQ & FX") {
                    appState.activeTab = .dsp
                }
                quickTile(icon: "text.quote", title: "Lyrics", subtitle: "Wort-Sync") {
                    appState.showLyricsSheet = true
                }
                quickTile(icon: "list.bullet", title: "Queue", subtitle: "\(appState.activeQueue?.items ?? 0) Titel") {
                    appState.showQueueSheet = true
                }
                quickTile(icon: "hifispeaker.2.fill", title: "Player", subtitle: "\(appState.availablePlayers.count) online") {
                    appState.activeTab = .players
                }
            }
        }
    }

    private func quickTile(icon: String, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(KlimPalette.accent)
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(KlimPalette.text(scheme))
                Text(subtitle)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(KlimPalette.muted(scheme))
            }
            .frame(width: 108, alignment: .leading)
            .klimCard(raised: true, padding: 12)
        }
        .buttonStyle(.plain)
    }

    private var recentlyPlayedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            KlimSectionHeader(title: "Zuletzt gehört")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(appState.recentlyPlayed) { item in
                        mediaCard(item)
                    }
                }
            }
        }
    }

    private func recommendationSection(_ folder: MARecommendationFolder) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            KlimSectionHeader(title: folder.name)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(folder.items) { item in
                        mediaCard(item)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func mediaCard(_ item: MAMediaItem) -> some View {
        let cardContent = VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                ArtworkView(image: item.bestImage, fallbackSymbol: item.mediaType.symbolName, size: 126, notch: 3)
                if let uri = item.uri {
                    Button {
                        appState.playMedia(uris: [uri], option: .play, openNowPlaying: true)
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(KlimPalette.ink)
                            .frame(width: 30, height: 30)
                            .background(KlimPalette.accent)
                            .clipShape(KlimNotchShape(notch: 2))
                    }
                    .padding(6)
                }
            }
            Text(item.name)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(KlimPalette.text(scheme))
                .lineLimit(1)
            Text(item.subtitleDisplay)
                .font(.system(size: 10))
                .foregroundColor(KlimPalette.muted(scheme))
                .lineLimit(1)
        }
        .frame(width: 126)

        if item.mediaType == .album || item.mediaType == .artist || item.mediaType == .playlist {
            NavigationLink {
                MediaDetailView(item: item)
            } label: {
                cardContent
            }
            .buttonStyle(.plain)
        } else {
            Button {
                if let uri = item.uri {
                    appState.playMedia(uris: [uri], option: .play, openNowPlaying: true)
                }
            } label: {
                cardContent
            }
            .buttonStyle(.plain)
        }
    }
}
