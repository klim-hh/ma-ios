import SwiftUI

struct NativeLyricsView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if appState.isLoadingLyrics {
            VStack(spacing: 12) {
                Spacer()
                ProgressView().tint(KlimPalette.accent)
                Text("Suche Lyrics (MA · LyricsPlus · LRCLIB · Karalyr)...")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(KlimPalette.muted(scheme))
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !appState.currentLyrics.found {
            VStack(spacing: 12) {
                Spacer()
                Image(systemName: "text.quote")
                    .font(.system(size: 36))
                    .foregroundColor(KlimPalette.lineStrong(scheme))
                Text("Keine Lyrics gefunden")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(KlimPalette.text(scheme))
                Text("Tippe oben auf die Lupe, um manuell in LRCLIB & Karalyr zu suchen.")
                    .font(.system(size: 12))
                    .foregroundColor(KlimPalette.muted(scheme))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if appState.currentLyrics.synced {
            syncedList
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(appState.currentLyrics.plainLines.enumerated()), id: \.offset) { _, line in
                        Text(line.isEmpty ? " " : line)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(KlimPalette.soft(scheme))
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var syncedList: some View {
        TimelineView(.periodic(from: .now, by: 0.12)) { context in
            let now = appState.currentElapsedTime(at: context.date) + appState.lyricsOffset
            let lines = appState.currentLyrics.lines
            let activeId = lines.last(where: { $0.startTime <= now })?.id

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(lines) { line in
                            let isActive = line.id == activeId
                            let isPast = line.endTime < now
                            Button {
                                Haptics.selection()
                                appState.seek(to: max(0, line.startTime - appState.lyricsOffset))
                            } label: {
                                lineView(line: line, now: now, isActive: isActive, isPast: isPast)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            .id(line.id)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 32)
                }
                .onChange(of: activeId) { _, nextId in
                    if let nextId {
                        withAnimation(.easeOut(duration: 0.35)) {
                            proxy.scrollTo(nextId, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func lineView(line: LyricsLine, now: Double, isActive: Bool, isPast: Bool) -> some View {
        if isActive && !line.words.isEmpty {
            let styled = line.words.reduce(Text("")) { acc, word in
                let activeWord = now >= word.startTime
                let piece = Text("\(word.text) ")
                    .foregroundColor(activeWord ? KlimPalette.accent : KlimPalette.soft(scheme).opacity(0.6))
                    .font(.system(size: 24, weight: .heavy))
                return acc + piece
            }
            styled
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .pixelPanel(raised: true, accentBorder: true, rivets: false, padding: 6, notch: 3)
        } else {
            Text(line.text)
                .font(.system(size: isActive ? 22 : 18, weight: isActive ? .heavy : .semibold, design: isActive ? .monospaced : .default))
                .foregroundColor(
                    isActive
                        ? KlimPalette.accent
                        : (isPast ? KlimPalette.muted(scheme).opacity(0.6) : KlimPalette.soft(scheme))
                )
                .padding(.horizontal, isActive ? 12 : 0)
                .padding(.vertical, isActive ? 8 : 0)
                .background(isActive ? KlimPalette.raised(scheme) : Color.clear)
                .overlay(isActive ? Rectangle().stroke(KlimPalette.accent, lineWidth: 1.5) : nil)
        }
    }
}
