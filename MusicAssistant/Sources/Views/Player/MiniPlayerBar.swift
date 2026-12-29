import SwiftUI

struct MiniPlayerBar: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            let item = appState.currentItem
            let duration = item?.displayDuration ?? 0
            let elapsed = appState.currentElapsedTime(at: context.date)
            let progress = duration > 0 ? min(1, max(0, elapsed / duration)) : 0
            let playerName = appState.selectedPlayer?.name ?? ""
            let artist = item?.displayArtist ?? ""
            let subtitle: String = {
                if !artist.isEmpty && !playerName.isEmpty {
                    return "\(artist) · \(playerName)"
                }
                return !artist.isEmpty ? artist : playerName
            }()

            VStack(spacing: 5) {
                HStack(spacing: 9) {
                    ArtworkView(image: item?.bestImage, size: 44, notch: 2)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item?.displayTitle ?? "—")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundColor(KlimPalette.text(scheme))
                            .lineLimit(1)

                        HStack(spacing: 5) {
                            KlimStatusLamp(state: appState.isPlaying ? .ok : .warn, size: 6)
                            Text(subtitle)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(KlimPalette.muted(scheme))
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 6) {
                        Button {
                            Haptics.selection()
                            appState.showLyricsStage = true
                        } label: {
                            PixelSpriteView(
                                glyph: .stage,
                                size: 16,
                                primary: KlimPalette.soft(scheme),
                                highlight: KlimPalette.text(scheme),
                                accent: KlimPalette.accent
                            )
                            .frame(width: 30, height: 30)
                            .background(KlimPalette.raised(scheme))
                            .clipShape(KlimNotchShape(notch: 2))
                            .overlay(KlimNotchShape(notch: 2).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))
                        }
                        .buttonStyle(.plain)

                        Button {
                            Haptics.selection()
                            appState.togglePlayPause()
                        } label: {
                            PixelSpriteView(
                                glyph: appState.isPlaying ? .pause : .play,
                                size: 15,
                                primary: KlimPalette.ink,
                                highlight: Color.white,
                                accent: KlimPalette.ink
                            )
                            .frame(width: 34, height: 30)
                            .background(KlimPalette.accent)
                            .clipShape(KlimNotchShape(notch: 2))
                            .overlay(KlimNotchShape(notch: 2).stroke(KlimPalette.ink, lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)

                        Button {
                            Haptics.selection()
                            appState.nextTrack()
                        } label: {
                            PixelSpriteView(
                                glyph: .next,
                                size: 15,
                                primary: KlimPalette.soft(scheme),
                                highlight: KlimPalette.text(scheme),
                                accent: KlimPalette.accent
                            )
                            .frame(width: 30, height: 30)
                            .background(KlimPalette.raised(scheme))
                            .clipShape(KlimNotchShape(notch: 2))
                            .overlay(KlimNotchShape(notch: 2).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }

                PixelProgressBar(progress: progress, segments: 24, height: 4)
            }
            .pixelPanel(raised: false, accentBorder: appState.isPlaying, rivets: false, padding: 8, notch: 3)
            .contentShape(Rectangle())
            .onTapGesture {
                appState.showNowPlaying = true
            }
        }
    }
}
