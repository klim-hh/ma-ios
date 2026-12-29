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

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    ArtworkView(image: item?.bestImage, size: 42, notch: 2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item?.displayTitle ?? "—")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(KlimPalette.text(scheme))
                            .lineLimit(1)
                        HStack(spacing: 5) {
                            KlimStatusLamp(state: appState.isPlaying ? .ok : .warn, size: 6)
                            Text(appState.selectedPlayer?.name ?? "")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(KlimPalette.muted(scheme))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    Button {
                        appState.showLyricsStage = true
                    } label: {
                        Image(systemName: "sparkles.tv")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(KlimPalette.accentText(scheme))
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)

                    Button {
                        appState.togglePlayPause()
                    } label: {
                        Image(systemName: appState.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(KlimPalette.text(scheme))
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)

                    Button {
                        appState.nextTrack()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(KlimPalette.soft(scheme))
                            .frame(width: 32, height: 34)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(KlimPalette.line(scheme))
                        Rectangle()
                            .fill(KlimPalette.accent)
                            .frame(width: geo.size.width * progress)
                    }
                }
                .frame(height: 2)
            }
            .background(KlimPalette.surface(scheme).opacity(0.97))
            .clipShape(KlimNotchShape(notch: 3))
            .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))
            .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
            .contentShape(Rectangle())
            .onTapGesture {
                appState.showNowPlaying = true
            }
        }
    }
}
