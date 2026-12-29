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
        GeometryReader { geo in
            let w = max(320, geo.size.width)
            let h = max(560, geo.size.height)
            let isCompactW = w <= 380
            let isCompactH = h < 720
            let isLargeW = w >= 420
            let hPad: CGFloat = isCompactW ? 14 : (isLargeW ? 22 : 18)
            let artworkSize = min(
                max(176, w - (isCompactH ? 104 : 56)),
                isCompactH ? 216 : min(h * 0.35, 320)
            )
            let sectionSpacing: CGFloat = isCompactH ? 12 : (h > 880 ? 20 : 16)

            ZStack {
                PixelWorkshopBackground()

                if let cover = appState.currentCoverImage {
                    Image(uiImage: cover)
                        .resizable()
                        .scaledToFill()
                        .frame(width: w, height: h)
                        .clipped()
                        .blur(radius: 56)
                        .opacity(scheme == .dark ? 0.22 : 0.12)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }

                LinearGradient(
                    colors: [
                        KlimPalette.bg(scheme).opacity(scheme == .dark ? 0.72 : 0.65),
                        KlimPalette.bg(scheme).opacity(scheme == .dark ? 0.48 : 0.45),
                        KlimPalette.bg(scheme).opacity(scheme == .dark ? 0.88 : 0.82),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: sectionSpacing) {
                        topHandleBar(isCompactW: isCompactW)
                        Spacer(minLength: isCompactH ? 2 : 6)
                        heroArtworkBlock(size: artworkSize, isCompactH: isCompactH)
                        Spacer(minLength: isCompactH ? 2 : 4)
                        titleBlock(isCompactW: isCompactW, isLargeW: isLargeW)
                        seekBlock
                        transportBlock(isCompactW: isCompactW)
                        volumeBlock
                        actionDock(isCompactW: isCompactW)
                    }
                    .padding(.horizontal, hPad)
                    .padding(.top, isCompactH ? 8 : 12)
                    .padding(.bottom, max(18, geo.safeAreaInsets.bottom + 14))
                    .frame(width: w, alignment: .center)
                    .frame(minHeight: h, alignment: .center)
                }
            }
            .frame(width: w, height: h)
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

    private func topHandleBar(isCompactW: Bool) -> some View {
        HStack(spacing: 10) {
            Button {
                Haptics.selection()
                dismiss()
            } label: {
                Text("▼")
                    .font(.system(size: 12, weight: .heavy, design: .monospaced))
                    .foregroundColor(KlimPalette.text(scheme))
                    .frame(width: 36, height: 36)
                    .background(KlimPalette.raised(scheme).opacity(0.92))
                    .clipShape(KlimNotchShape(notch: 3))
                    .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1.5))
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            VStack(spacing: 2) {
                HStack(spacing: 6) {
                    KlimStatusLamp(state: appState.isPlaying ? .ok : (appState.selectedPlayer != nil ? .warn : .idle), size: 7)
                    Text((appState.selectedPlayer?.name ?? "PLAYER").uppercased())
                        .font(.system(size: isCompactW ? 10.5 : 11.5, weight: .heavy, design: .monospaced))
                        .foregroundColor(KlimPalette.text(scheme))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                if let badge = appState.currentItem?.streamDetails?.audioFormat?.badgeText, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundColor(KlimPalette.accentText(scheme))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .frame(maxWidth: .infinity)

            Spacer(minLength: 4)

            Button {
                Haptics.selection()
                dismiss()
                appState.activeTab = .players
            } label: {
                PixelSpriteView(
                    glyph: .players,
                    size: 17,
                    primary: KlimPalette.soft(scheme),
                    highlight: KlimPalette.text(scheme),
                    accent: KlimPalette.accent
                )
                .frame(width: 36, height: 36)
                .background(KlimPalette.raised(scheme).opacity(0.92))
                .clipShape(KlimNotchShape(notch: 3))
                .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1.5))
            }
            .buttonStyle(.plain)
        }
    }

    private func heroArtworkBlock(size: CGFloat, isCompactH: Bool) -> some View {
        VStack(spacing: isCompactH ? 8 : 12) {
            ZStack {
                KlimNotchShape(notch: 6)
                    .fill(Color.black.opacity(scheme == .dark ? 0.55 : 0.18))
                    .frame(width: size + 12, height: size + 12)
                    .offset(x: 4, y: 4)

                ArtworkView(image: appState.currentItem?.bestImage, size: size, notch: 5)
                    .padding(6)
                    .background(KlimPalette.surface(scheme).opacity(0.9))
                    .clipShape(KlimNotchShape(notch: 6))
                    .overlay(
                        KlimNotchShape(notch: 6)
                            .stroke(
                                appState.isPlaying ? KlimPalette.accent.opacity(0.9) : KlimPalette.lineStrong(scheme),
                                lineWidth: appState.isPlaying ? 2 : 1.5
                            )
                    )
            }
            .frame(maxWidth: .infinity)

            if appState.currentLyrics.found {
                Button {
                    Haptics.selection()
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        appState.showLyricsStage = true
                    }
                } label: {
                    HStack(spacing: 6) {
                        PixelVinylDisc(isPlaying: appState.isPlaying, size: 14)
                        Text(appState.currentLyrics.wordSynced ? "WORT-SYNC LYRICS BEREIT" : "LYRICS BEREIT")
                            .font(.system(size: 10, weight: .heavy, design: .monospaced))
                            .foregroundColor(KlimPalette.ok(scheme))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(KlimPalette.surface(scheme).opacity(0.88))
                    .clipShape(KlimNotchShape(notch: 2))
                    .overlay(KlimNotchShape(notch: 2).stroke(KlimPalette.ok(scheme).opacity(0.65), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func titleBlock(isCompactW: Bool, isLargeW: Bool) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(appState.currentItem?.displayTitle ?? "Nichts aktiv")
                    .font(.system(size: isCompactW ? 19 : (isLargeW ? 24 : 21), weight: .heavy))
                    .foregroundColor(KlimPalette.text(scheme))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)

                if let artist = appState.currentItem?.displayArtist, !artist.isEmpty {
                    Text(artist)
                        .font(.system(size: isCompactW ? 14 : 16, weight: .bold))
                        .foregroundColor(KlimPalette.accentText(scheme))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                if let album = appState.currentItem?.displayAlbum, !album.isEmpty {
                    Text(album)
                        .font(.system(size: isCompactW ? 11.5 : 12.5, weight: .medium))
                        .foregroundColor(KlimPalette.muted(scheme))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let media = appState.currentItem?.mediaItem {
                Button {
                    Haptics.selection()
                    appState.toggleFavorite(item: media)
                } label: {
                    PixelSpriteView(
                        glyph: media.favorite ? .heartFull : .heart,
                        size: 20,
                        primary: KlimPalette.soft(scheme),
                        highlight: KlimPalette.text(scheme),
                        accent: KlimPalette.accent
                    )
                    .frame(width: 40, height: 40)
                    .background(media.favorite ? KlimPalette.tint(scheme) : KlimPalette.raised(scheme).opacity(0.9))
                    .clipShape(KlimNotchShape(notch: 3))
                    .overlay(
                        KlimNotchShape(notch: 3)
                            .stroke(media.favorite ? KlimPalette.accent : KlimPalette.lineStrong(scheme), lineWidth: 1.5)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var seekBlock: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = max(1, appState.currentItem?.displayDuration ?? 1)
            let shownTime = isDraggingSeek ? dragSeekValue : appState.currentElapsedTime(at: context.date)

            VStack(spacing: 5) {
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
                        .monospacedDigit()
                    Spacer()
                    Text("-\(formatDuration(max(0, duration - shownTime)))")
                        .monospacedDigit()
                }
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundColor(KlimPalette.muted(scheme))
            }
            .pixelPanel(raised: true, rivets: false, padding: 10, notch: 3)
        }
    }

    private func transportBlock(isCompactW: Bool) -> some View {
        let q = appState.activeQueue
        let shuffleOn = q?.shuffleEnabled == true
        let repeatMode = q?.repeatMode ?? .off
        let sideSize: CGFloat = isCompactW ? 36 : 38
        let skipSize: CGFloat = isCompactW ? 46 : 48
        let playW: CGFloat = isCompactW ? 62 : 66
        let playH: CGFloat = isCompactW ? 52 : 56

        return HStack(spacing: 0) {
            Button {
                Haptics.selection()
                appState.toggleShuffle()
            } label: {
                PixelSpriteView(
                    glyph: .shuffle,
                    size: 17,
                    primary: shuffleOn ? KlimPalette.accent : KlimPalette.muted(scheme),
                    highlight: shuffleOn ? Color.white : KlimPalette.soft(scheme),
                    accent: KlimPalette.accent
                )
                .frame(width: sideSize, height: sideSize)
                .background(shuffleOn ? KlimPalette.tint(scheme) : KlimPalette.raised(scheme).opacity(0.9))
                .clipShape(KlimNotchShape(notch: 3))
                .overlay(KlimNotchShape(notch: 3).stroke(shuffleOn ? KlimPalette.accent : KlimPalette.lineStrong(scheme), lineWidth: 1.5))
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            Button {
                Haptics.selection()
                appState.previousTrack()
            } label: {
                PixelSpriteView(
                    glyph: .prev,
                    size: 21,
                    primary: KlimPalette.text(scheme),
                    highlight: Color.white,
                    accent: KlimPalette.accent
                )
                .frame(width: skipSize, height: skipSize)
                .background(KlimPalette.raised(scheme).opacity(0.95))
                .clipShape(KlimNotchShape(notch: 3))
                .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1.5))
                .background(
                    KlimNotchShape(notch: 3)
                        .fill(Color.black.opacity(scheme == .dark ? 0.55 : 0.18))
                        .offset(x: 2, y: 2)
                )
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            Button {
                Haptics.selection()
                appState.togglePlayPause()
            } label: {
                ZStack {
                    KlimPalette.accent
                    VStack {
                        Rectangle().fill(Color.white.opacity(0.32)).frame(height: 2)
                        Spacer()
                        Rectangle().fill(Color.black.opacity(0.32)).frame(height: 3)
                    }
                    PixelSpriteView(
                        glyph: appState.isPlaying ? .pause : .play,
                        size: 26,
                        primary: KlimPalette.ink,
                        highlight: Color.white,
                        accent: KlimPalette.ink
                    )
                }
                .frame(width: playW, height: playH)
                .clipShape(KlimNotchShape(notch: 4))
                .overlay(KlimNotchShape(notch: 4).stroke(KlimPalette.ink, lineWidth: 1.5))
                .background(
                    KlimNotchShape(notch: 4)
                        .fill(Color.black.opacity(0.72))
                        .offset(x: 3, y: 3)
                )
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            Button {
                Haptics.selection()
                appState.nextTrack()
            } label: {
                PixelSpriteView(
                    glyph: .next,
                    size: 21,
                    primary: KlimPalette.text(scheme),
                    highlight: Color.white,
                    accent: KlimPalette.accent
                )
                .frame(width: skipSize, height: skipSize)
                .background(KlimPalette.raised(scheme).opacity(0.95))
                .clipShape(KlimNotchShape(notch: 3))
                .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1.5))
                .background(
                    KlimNotchShape(notch: 3)
                        .fill(Color.black.opacity(scheme == .dark ? 0.55 : 0.18))
                        .offset(x: 2, y: 2)
                )
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            Button {
                Haptics.selection()
                appState.cycleRepeat()
            } label: {
                ZStack(alignment: .topTrailing) {
                    PixelSpriteView(
                        glyph: .repeatAll,
                        size: 17,
                        primary: repeatMode != .off ? KlimPalette.accent : KlimPalette.muted(scheme),
                        highlight: repeatMode != .off ? Color.white : KlimPalette.soft(scheme),
                        accent: repeatMode == .one ? KlimPalette.ok(scheme) : KlimPalette.accent
                    )
                    .frame(width: sideSize, height: sideSize)

                    if repeatMode == .one {
                        Text("1")
                            .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                            .foregroundColor(KlimPalette.ink)
                            .frame(width: 12, height: 12)
                            .background(KlimPalette.ok(scheme))
                            .offset(x: -2, y: 2)
                    }
                }
                .background(repeatMode != .off ? KlimPalette.tint(scheme) : KlimPalette.raised(scheme).opacity(0.9))
                .clipShape(KlimNotchShape(notch: 3))
                .overlay(
                    KlimNotchShape(notch: 3)
                        .stroke(
                            repeatMode == .one ? KlimPalette.ok(scheme) : (repeatMode != .off ? KlimPalette.accent : KlimPalette.lineStrong(scheme)),
                            lineWidth: 1.5
                        )
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 2)
    }

    @ViewBuilder
    private var volumeBlock: some View {
        if let player = appState.selectedPlayer {
            let muted = player.volumeMuted ?? false
            HStack(spacing: 10) {
                Button {
                    Haptics.selection()
                    appState.toggleMute(playerId: player.playerId)
                } label: {
                    PixelSpriteView(
                        glyph: muted ? .mute : .speaker,
                        size: 18,
                        primary: muted ? KlimPalette.bad(scheme) : KlimPalette.soft(scheme),
                        highlight: KlimPalette.text(scheme),
                        accent: muted ? KlimPalette.bad(scheme) : KlimPalette.accent
                    )
                    .frame(width: 30, height: 30)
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
                    .monospacedDigit()
                    .foregroundColor(KlimPalette.accentText(scheme))
                    .frame(width: 38, alignment: .trailing)
            }
            .pixelPanel(raised: true, rivets: false, padding: 8, notch: 3)
        }
    }

    private func actionDock(isCompactW: Bool) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: isCompactW ? 6 : 8) {
                dockButton(glyph: .stage, label: "STAGE", highlight: true) {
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
                let radioActive = appState.activeQueue?.dontStopTheMusicEnabled == true
                Button {
                    Haptics.selection()
                    appState.toggleDontStopTheMusic()
                } label: {
                    HStack(spacing: 6) {
                        KlimStatusLamp(state: radioActive ? .ok : .idle, size: 7)
                        Text(radioActive ? "ENDLOS-RADIO: AN" : "ENDLOS-RADIO: AUS")
                            .font(.system(size: 11, weight: .heavy, design: .monospaced))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundColor(radioActive ? KlimPalette.accentText(scheme) : KlimPalette.text(scheme))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(radioActive ? KlimPalette.tint(scheme) : KlimPalette.raised(scheme).opacity(0.92))
                    .clipShape(KlimNotchShape(notch: 3))
                    .overlay(
                        KlimNotchShape(notch: 3)
                            .stroke(radioActive ? KlimPalette.accent : KlimPalette.lineStrong(scheme), lineWidth: 1.5)
                    )
                }
                .buttonStyle(.plain)

                AirPlayButton()
                    .frame(width: 42, height: 36)
                    .background(KlimPalette.raised(scheme).opacity(0.92))
                    .clipShape(KlimNotchShape(notch: 3))
                    .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1.5))
            }
        }
    }

    private func dockButton(glyph: PixelGlyph, label: String, highlight: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            VStack(spacing: 5) {
                PixelSpriteView(
                    glyph: glyph,
                    size: 18,
                    primary: highlight ? KlimPalette.accentText(scheme) : KlimPalette.soft(scheme),
                    highlight: Color.white,
                    accent: KlimPalette.accent
                )
                Text(label)
                    .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .foregroundColor(highlight ? KlimPalette.accentText(scheme) : KlimPalette.text(scheme))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .padding(.horizontal, 4)
            .background(highlight ? KlimPalette.tint(scheme) : KlimPalette.raised(scheme).opacity(0.92))
            .clipShape(KlimNotchShape(notch: 3))
            .overlay(
                KlimNotchShape(notch: 3)
                    .stroke(highlight ? KlimPalette.accent : KlimPalette.lineStrong(scheme), lineWidth: 1.5)
            )
            .background(
                KlimNotchShape(notch: 3)
                    .fill(Color.black.opacity(scheme == .dark ? 0.5 : 0.16))
                    .offset(x: 2, y: 2)
            )
        }
        .buttonStyle(.plain)
    }
}
