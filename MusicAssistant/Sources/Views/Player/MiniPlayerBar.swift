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

            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    ArtworkView(image: item?.bestImage, size: 42, notch: 2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item?.displayTitle ?? "—")
                            .font(.system(size: 12, weight: .heavy, design: .monospaced))
                            .foregroundColor(KlimPalette.text(scheme))
                            .lineLimit(1)
                        HStack(spacing: 5) {
                            KlimStatusLamp(state: appState.isPlaying ? .ok : .warn, size: 6)
                            Text((appState.selectedPlayer?.name ?? "").uppercased())
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundColor(KlimPalette.muted(scheme))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    Button {
                        appState.showLyricsStage = true
                    } label: {
                        PixelSpriteView(glyph: .stage, size: 18, primary: KlimPalette.soft(scheme), highlight: KlimPalette.text(scheme), accent: KlimPalette.accent)
                            .frame(width: 32, height: 32)
                            .background(KlimPalette.raised(scheme))
                            .overlay(Rectangle().stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        appState.togglePlayPause()
                    } label: {
                        PixelSpriteView(
                            glyph: appState.isPlaying ? .pause : .play,
                            size: 16,
                            primary: KlimPalette.ink,
                            highlight: Color.white,
                            accent: KlimPalette.ink
                        )
                        .frame(width: 34, height: 32)
                        .background(KlimPalette.accent)
                        .overlay(Rectangle().stroke(KlimPalette.ink, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)

                    Button {
                        appState.nextTrack()
                    } label: {
                        PixelSpriteView(glyph: .next, size: 16, primary: KlimPalette.soft(scheme), highlight: KlimPalette.text(scheme), accent: KlimPalette.accent)
                            .frame(width: 30, height: 32)
                            .background(KlimPalette.raised(scheme))
                            .overlay(Rectangle().stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                PixelProgressBar(progress: progress, segments: 28, height: 5)
            }
            .pixelPanel(raised: false, accentBorder: appState.isPlaying, rivets: false, padding: 8, notch: 3)
            .contentShape(Rectangle())
            .onTapGesture {
                appState.showNowPlaying = true
            }
        }
    }
}
