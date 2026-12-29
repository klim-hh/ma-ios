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
            PixelWorkshopBackground()
            if let cover = appState.currentCoverImage {
                Image(uiImage: cover)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 60)
                    .opacity(scheme == .dark ? 0.16 : 0.10)
                    .ignoresSafeArea()
            }

            ScrollView {
                VStack(spacing: 16) {
                    topHandleBar
                    artworkDeckBlock
                    titleBlock
                    seekBlock
                    transportBlock
                    volumeBlock
                    actionDock
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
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
                Text("▼")
                    .font(.system(size: 13, weight: .heavy, design: .monospaced))
                    .foregroundColor(KlimPalette.text(scheme))
                    .frame(width: 34, height: 34)
                    .background(KlimPalette.raised(scheme))
                    .overlay(Rectangle().stroke(KlimPalette.lineStrong(scheme), lineWidth: 1.5))
            }
            Spacer()
            VStack(spacing: 2) {
                HStack(spacing: 6) {
                    KlimStatusLamp(state: appState.isPlaying ? .ok : .warn, size: 7)
                    Text((appState.selectedPlayer?.name ?? "PLAYER").uppercased())
                        .font(.system(size: 11, weight: .heavy, design: .monospaced))
                        .foregroundColor(KlimPalette.text(scheme))
                }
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
                PixelSpriteView(glyph: .players, size: 18, primary: KlimPalette.soft(scheme), highlight: KlimPalette.text(scheme), accent: KlimPalette.accent)
                    .frame(width: 34, height: 34)
                    .background(KlimPalette.raised(scheme))
                    .overlay(Rectangle().stroke(KlimPalette.lineStrong(scheme), lineWidth: 1.5))
            }
        }
        .padding(.top, 10)
    }

    private var artworkDeckBlock: some View {
        ZStack(alignment: .trailing) {
            PixelVinylDisc(isPlaying: appState.isPlaying, size: 196)
                .offset(x: 24)
                .opacity(0.95)
            HStack {
                ArtworkView(image: appState.currentItem?.bestImage, size: 204, notch: 5)
                Spacer(minLength: 48)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 12)
        .pixelPanel(raised: false, accentBorder: appState.isPlaying, rivets: true, padding: 12, notch: 5)
    }

    private var titleBlock: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(appState.currentItem?.displayTitle ?? "NICHTS AKTIV")
                    .font(.system(size: 19, weight: .heavy, design: .monospaced))
                    .foregroundColor(KlimPalette.text(scheme))
                    .lineLimit(2)
                Text(appState.currentItem?.displayArtist ?? "")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundColor(KlimPalette.accentText(scheme))
                    .lineLimit(1)
                if let album = appState.currentItem?.displayAlbum, !album.isEmpty {
                    Text(album.uppercased())
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(KlimPalette.muted(scheme))
                        .lineLimit(1)
                }
            }
            Spacer()
            if let media = appState.currentItem?.mediaItem {
                Button {
                    appState.toggleFavorite(item: media)
                } label: {
                    PixelSpriteView(
                        glyph: media.favorite ? .heartFull : .heart,
                        size: 22,
                        primary: KlimPalette.soft(scheme),
                        highlight: KlimPalette.text(scheme),
                        accent: KlimPalette.accent
                    )
                    .frame(width: 44, height: 44)
                }
                .buttonStyle(KlimSecondaryButtonStyle(active: media.favorite, compact: true))
            }
        }
        .pixelPanel(raised: false, rivets: false, padding: 12, notch: 3)
    }

    private var seekBlock: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = max(1, appState.currentItem?.displayDuration ?? 1)
            let shownTime = isDraggingSeek ? dragSeekValue : appState.currentElapsedTime(at: context.date)

            VStack(spacing: 6) {
                PixelSlider(
                    value: Binding(
                        get: { min(duration, max(0, shownTime)) },
                        set: { dragSeekValue = $0 }
                    ),
                    range: 0...duration,
                    tint: KlimPalette.accent,
                    onEditingChanged: { editing in
                        isDraggingSeek = editing
                        if !editing {
                            appState.seek(to: dragSeekValue)
                        }
                    }
                )

                HStack {
                    Text(formatDuration(shownTime))
                    Spacer()
                    Text("-\(formatDuration(max(0, duration - shownTime)))")
                }
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundColor(KlimPalette.muted(scheme))
            }
            .pixelPanel(raised: true, rivets: false, padding: 10, notch: 3)
        }
    }

    private var transportBlock: some View {
        let q = appState.activeQueue
        return HStack(spacing: 10) {
            Button {
                appState.toggleShuffle()
            } label: {
                PixelSpriteView(
                    glyph: .shuffle,
                    size: 18,
                    primary: q?.shuffleEnabled == true ? KlimPalette.accent : KlimPalette.muted(scheme),
                    highlight: q?.shuffleEnabled == true ? Color.white : KlimPalette.soft(scheme),
                    accent: KlimPalette.accent
                )
                .frame(width: 36, height: 36)
            }
            .buttonStyle(KlimSecondaryButtonStyle(active: q?.shuffleEnabled == true, compact: true))

            Button {
                appState.previousTrack()
            } label: {
                PixelSpriteView(glyph: .prev, size: 22, primary: KlimPalette.text(scheme), highlight: Color.white, accent: KlimPalette.accent)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(KlimSecondaryButtonStyle(compact: true))

            Button {
                appState.togglePlayPause()
            } label: {
                PixelSpriteView(
                    glyph: appState.isPlaying ? .pause : .play,
                    size: 26,
                    primary: KlimPalette.ink,
                    highlight: Color.white,
                    accent: KlimPalette.ink
                )
                .frame(width: 58, height: 46)
            }
            .buttonStyle(KlimPrimaryButtonStyle(compact: true))

            Button {
                appState.nextTrack()
            } label: {
                PixelSpriteView(glyph: .next, size: 22, primary: KlimPalette.text(scheme), highlight: Color.white, accent: KlimPalette.accent)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(KlimSecondaryButtonStyle(compact: true))

            Button {
                appState.cycleRepeat()
            } label: {
                PixelSpriteView(
                    glyph: .repeatAll,
                    size: 18,
                    primary: (q?.repeatMode ?? .off) != .off ? KlimPalette.accent : KlimPalette.muted(scheme),
                    highlight: (q?.repeatMode ?? .off) != .off ? Color.white : KlimPalette.soft(scheme),
                    accent: q?.repeatMode == .one ? KlimPalette.ok(scheme) : KlimPalette.accent
                )
                .frame(width: 36, height: 36)
            }
            .buttonStyle(KlimSecondaryButtonStyle(active: (q?.repeatMode ?? .off) != .off, compact: true))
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
                    PixelSpriteView(
                        glyph: muted ? .mute : .speaker,
                        size: 20,
                        primary: muted ? KlimPalette.bad(scheme) : KlimPalette.soft(scheme),
                        highlight: KlimPalette.text(scheme),
                        accent: muted ? KlimPalette.bad(scheme) : KlimPalette.accent
                    )
                    .frame(width: 32, height: 30)
                }
                .buttonStyle(.plain)

                PixelSlider(
                    value: $localVolume,
                    range: 0...100,
                    step: 1,
                    tint: muted ? KlimPalette.bad(scheme) : KlimPalette.info(scheme),
                    onEditingChanged: { editing in
                        isDraggingVolume = editing
                        if !editing {
                            appState.setVolume(playerId: player.playerId, level: Int(round(localVolume)))
                        }
                    }
                )
                .onChange(of: localVolume) { _, val in
                    if isDraggingVolume {
                        appState.setVolume(playerId: player.playerId, level: Int(round(val)))
                    }
                }

                Text("\(Int(round(localVolume)))%")
                    .font(.system(size: 11, weight: .heavy, design: .monospaced))
                    .foregroundColor(KlimPalette.accentText(scheme))
                    .frame(width: 38, alignment: .trailing)
            }
            .pixelPanel(raised: true, rivets: false, padding: 10, notch: 3)
        )
    }

    private var actionDock: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                dockButton(glyph: .stage, label: "59 FX", highlight: true) {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        appState.showLyricsStage = true
                    }
                }
                dockButton(glyph: .lyrics, label: "LYRICS") {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        appState.showLyricsSheet = true
                    }
                }
                dockButton(glyph: .dsp, label: "DSP") {
                    dismiss()
                    appState.activeTab = .dsp
                }
                dockButton(glyph: .queue, label: "QUEUE") {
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
                    HStack(spacing: 6) {
                        KlimStatusLamp(state: active ? .ok : .idle, size: 7)
                        Text(active ? "ENDLOS-RADIO: AN" : "ENDLOS-RADIO: AUS")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(KlimSecondaryButtonStyle(active: appState.activeQueue?.dontStopTheMusicEnabled == true, compact: true))

                AirPlayButton()
                    .frame(width: 42, height: 36)
                    .background(KlimPalette.raised(scheme))
                    .overlay(Rectangle().stroke(KlimPalette.lineStrong(scheme), lineWidth: 1.5))
            }
        }
    }

    private func dockButton(glyph: PixelGlyph, label: String, highlight: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                PixelSpriteView(
                    glyph: glyph,
                    size: 20,
                    primary: highlight ? KlimPalette.accentText(scheme) : KlimPalette.soft(scheme),
                    highlight: Color.white,
                    accent: KlimPalette.accent
                )
                Text(label)
                    .font(.system(size: 9, weight: .heavy, design: .monospaced))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .buttonStyle(KlimSecondaryButtonStyle(active: highlight, compact: true))
    }
}
