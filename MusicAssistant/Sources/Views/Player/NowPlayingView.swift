import SwiftUI

struct NowPlayingView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    @State private var isDraggingSeek = false
    @State private var dragSeekValue: Double = 0
    @State private var localVolume: Double = 50
    @State private var isDraggingVolume = false

    var body: some View {
        ZStack {
            KlimPalette.bg(scheme).ignoresSafeArea()
            if let cover = appState.currentCoverImage {
                Image(uiImage: cover)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 56)
                    .opacity(scheme == .dark ? 0.24 : 0.14)
                    .ignoresSafeArea()
            }

            ScrollView {
                VStack(spacing: 18) {
                    topHandleBar
                    artworkBlock
                    titleBlock
                    seekBlock
                    transportBlock
                    volumeBlock
                    actionDock
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 28)
            }
        }
        .onAppear {
            localVolume = appState.selectedPlayer?.volumeLevel ?? 50
        }
        .onChange(of: appState.selectedPlayer?.volumeLevel) { _, newVol in
            if !isDraggingVolume, let v = newVol {
                localVolume = v
            }
        }
    }

    private var topHandleBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(KlimPalette.soft(scheme))
                    .frame(width: 36, height: 36)
            }
            Spacer()
            VStack(spacing: 2) {
                Text((appState.selectedPlayer?.name ?? "PLAYER").uppercased())
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(KlimPalette.text(scheme))
                if let badge = appState.currentItem?.streamDetails?.audioFormat?.badgeText, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(KlimPalette.accentText(scheme))
                }
            }
            Spacer()
            Button {
                dismiss()
                appState.activeTab = .players
            } label: {
                Image(systemName: "hifispeaker.2")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(KlimPalette.soft(scheme))
                    .frame(width: 36, height: 36)
            }
        }
        .padding(.top, 8)
    }

    private var artworkBlock: some View {
        ArtworkView(image: appState.currentItem?.bestImage, size: 286, notch: 8)
            .shadow(color: .black.opacity(0.55), radius: 22, y: 12)
            .padding(.vertical, 6)
    }

    private var titleBlock: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(appState.currentItem?.displayTitle ?? "Nichts aktiv")
                    .font(.system(size: 21, weight: .heavy))
                    .foregroundColor(KlimPalette.text(scheme))
                    .lineLimit(2)
                Text(appState.currentItem?.displayArtist ?? "")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(KlimPalette.soft(scheme))
                    .lineLimit(1)
                if let album = appState.currentItem?.displayAlbum, !album.isEmpty {
                    Text(album)
                        .font(.system(size: 12))
                        .foregroundColor(KlimPalette.muted(scheme))
                        .lineLimit(1)
                }
            }
            Spacer()
            if let media = appState.currentItem?.mediaItem {
                Button {
                    appState.toggleFavorite(item: media)
                } label: {
                    Image(systemName: media.favorite ? "heart.fill" : "heart")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(media.favorite ? KlimPalette.accent : KlimPalette.soft(scheme))
                        .frame(width: 44, height: 44)
                        .background(KlimPalette.raised(scheme))
                        .clipShape(KlimNotchShape(notch: 3))
                        .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.line(scheme), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var seekBlock: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = max(1, appState.currentItem?.displayDuration ?? 1)
            let shownTime = isDraggingSeek ? dragSeekValue : appState.currentElapsedTime(at: context.date)

            VStack(spacing: 6) {
                Slider(
                    value: Binding(
                        get: { min(duration, max(0, shownTime)) },
                        set: { dragSeekValue = $0 }
                    ),
                    in: 0...duration,
                    onEditingChanged: { editing in
                        isDraggingSeek = editing
                        if !editing {
                            appState.seek(to: dragSeekValue)
                        }
                    }
                )
                .tint(KlimPalette.accent)

                HStack {
                    Text(formatDuration(shownTime))
                    Spacer()
                    Text("-\(formatDuration(max(0, duration - shownTime)))")
                }
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(KlimPalette.muted(scheme))
            }
        }
    }

    private var transportBlock: some View {
        let q = appState.activeQueue
        return HStack(spacing: 16) {
            Button {
                appState.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(q?.shuffleEnabled == true ? KlimPalette.accent : KlimPalette.muted(scheme))
                    .frame(width: 42, height: 42)
            }

            Button {
                appState.previousTrack()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(KlimPalette.text(scheme))
                    .frame(width: 50, height: 50)
            }

            Button {
                appState.togglePlayPause()
            } label: {
                Image(systemName: appState.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 28, weight: .bold))
                    .frame(width: 72, height: 64)
            }
            .buttonStyle(KlimPrimaryButtonStyle())

            Button {
                appState.nextTrack()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(KlimPalette.text(scheme))
                    .frame(width: 50, height: 50)
            }

            Button {
                appState.cycleRepeat()
            } label: {
                Image(systemName: q?.repeatMode.symbolName ?? "repeat")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor((q?.repeatMode ?? .off) != .off ? KlimPalette.accent : KlimPalette.muted(scheme))
                    .frame(width: 42, height: 42)
            }
        }
    }

    private var volumeBlock: some View {
        guard let player = appState.selectedPlayer else { return AnyView(EmptyView()) }
        let muted = player.volumeMuted ?? false
        return AnyView(
            HStack(spacing: 10) {
                Button {
                    appState.toggleMute(playerId: player.playerId)
                } label: {
                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(muted ? KlimPalette.bad(scheme) : KlimPalette.soft(scheme))
                        .frame(width: 32, height: 32)
                }
                Slider(
                    value: $localVolume,
                    in: 0...100,
                    step: 1,
                    onEditingChanged: { editing in
                        isDraggingVolume = editing
                        if !editing {
                            appState.setVolume(playerId: player.playerId, level: Int(round(localVolume)))
                        }
                    }
                )
                .tint(KlimPalette.accent)
                .onChange(of: localVolume) { _, val in
                    if isDraggingVolume {
                        appState.setVolume(playerId: player.playerId, level: Int(round(val)))
                    }
                }
                Text("\(Int(round(localVolume)))%")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(KlimPalette.muted(scheme))
                    .frame(width: 38, alignment: .trailing)
            }
            .klimCard(raised: true, padding: 10)
        )
    }

    private var actionDock: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                dockButton(icon: "sparkles.tv.fill", label: "59 Effekte", highlight: true) {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        appState.showLyricsStage = true
                    }
                }
                dockButton(icon: "text.quote", label: "Lyrics") {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        appState.showLyricsSheet = true
                    }
                }
                dockButton(icon: "slider.vertical.3", label: "DSP") {
                    dismiss()
                    appState.activeTab = .dsp
                }
                dockButton(icon: "list.bullet", label: "Queue") {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        appState.showQueueSheet = true
                    }
                }
            }

            HStack(spacing: 8) {
                Button {
                    appState.toggleDontStopTheMusic()
                } label: {
                    let active = appState.activeQueue?.dontStopTheMusicEnabled == true
                    Label(active ? "Endlos-Radio: AN" : "Endlos-Radio: AUS", systemImage: "infinity")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(KlimSecondaryButtonStyle(active: appState.activeQueue?.dontStopTheMusicEnabled == true, compact: true))

                AirPlayButton()
                    .frame(width: 42, height: 36)
                    .background(KlimPalette.raised(scheme))
                    .clipShape(KlimNotchShape(notch: 3))
                    .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))
            }
        }
    }

    private func dockButton(icon: String, label: String, highlight: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .bold))
                Text(label)
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundColor(highlight ? KlimPalette.accentText(scheme) : KlimPalette.soft(scheme))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(highlight ? KlimPalette.tint(scheme) : KlimPalette.raised(scheme))
            .clipShape(KlimNotchShape(notch: 3))
            .overlay(KlimNotchShape(notch: 3).stroke(highlight ? KlimPalette.accent : KlimPalette.line(scheme), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
