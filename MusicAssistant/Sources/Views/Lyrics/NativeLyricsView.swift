import SwiftUI

struct NativeLyricsView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geo in
            let w = max(320, geo.size.width)
            let isCompact = w <= 380
            let isLarge = w >= 420
            let hPad: CGFloat = isCompact ? 16 : (isLarge ? 24 : 20)
            let activeFontSize: CGFloat = isCompact ? 21 : (isLarge ? 26 : 23.5)
            let inactiveFontSize: CGFloat = isCompact ? 16.5 : (isLarge ? 19.5 : 18)
            let lineSpacing: CGFloat = isCompact ? 14 : 18

            if appState.isLoadingLyrics {
                VStack(spacing: 12) {
                    Spacer()
                    ProgressView().tint(KlimPalette.accent)
                    Text("Suche Lyrics (MA · LyricsPlus · LRCLIB · Karalyr)...")
                        .font(.system(size: isCompact ? 11.5 : 12.5, design: .monospaced))
                        .foregroundColor(KlimPalette.muted(scheme))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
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
                        .font(.system(size: isCompact ? 15.5 : 17, weight: .bold))
                        .foregroundColor(KlimPalette.text(scheme))
                    Text("Tippe oben auf die Lupe, um manuell in LRCLIB & Karalyr zu suchen.")
                        .font(.system(size: isCompact ? 12 : 13))
                        .foregroundColor(KlimPalette.muted(scheme))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if appState.currentLyrics.synced {
                syncedList(
                    hPad: hPad,
                    activeFontSize: activeFontSize,
                    inactiveFontSize: inactiveFontSize,
                    lineSpacing: lineSpacing,
                    viewportHeight: geo.size.height
                )
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(appState.currentLyrics.plainLines.enumerated()), id: \.offset) { _, line in
                            Text(line.isEmpty ? " " : line)
                                .font(.system(size: inactiveFontSize, weight: .semibold))
                                .lineSpacing(6)
                                .foregroundColor(KlimPalette.soft(scheme))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, hPad)
                    .padding(.vertical, 24)
                    .padding(.bottom, max(60, geo.size.height * 0.2))
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func syncedList(
        hPad: CGFloat,
        activeFontSize: CGFloat,
        inactiveFontSize: CGFloat,
        lineSpacing: CGFloat,
        viewportHeight: CGFloat
    ) -> some View {
        TimelineView(.periodic(from: .now, by: 0.12)) { context in
            let now = appState.currentElapsedTime(at: context.date) + appState.lyricsOffset
            let lines = appState.currentLyrics.lines
            let activeId = lines.last(where: { $0.startTime <= now })?.id

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: lineSpacing) {
                        ForEach(lines) { line in
                            let isActive = line.id == activeId
                            let isPast = line.endTime < now
                            Button {
                                Haptics.selection()
                                appState.seek(to: max(0, line.startTime - appState.lyricsOffset))
                            } label: {
                                lineView(
                                    line: line,
                                    now: now,
                                    isActive: isActive,
                                    isPast: isPast,
                                    activeFontSize: activeFontSize,
                                    inactiveFontSize: inactiveFontSize
                                )
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            .id(line.id)
                        }
                    }
                    .padding(.horizontal, hPad)
                    .padding(.top, 28)
                    .padding(.bottom, max(120, viewportHeight * 0.35))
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
    private func lineView(
        line: LyricsLine,
        now: Double,
        isActive: Bool,
        isPast: Bool,
        activeFontSize: CGFloat,
        inactiveFontSize: CGFloat
    ) -> some View {
        if isActive {
            let styled: Text = {
                if !line.words.isEmpty {
                    return line.words.enumerated().reduce(Text("")) { acc, pair in
                        let idx = pair.offset
                        let word = pair.element
                        let activeWord = now >= word.startTime
                        let sep = idx < line.words.count - 1 ? " " : ""
                        let piece = Text("\(word.text)\(sep)")
                            .foregroundColor(activeWord ? KlimPalette.accent : KlimPalette.text(scheme).opacity(0.62))
                            .font(.system(size: activeFontSize, weight: .heavy))
                        return acc + piece
                    }
                }
                return Text(line.text)
                    .foregroundColor(KlimPalette.accent)
                    .font(.system(size: activeFontSize, weight: .heavy))
            }()

            styled
                .lineSpacing(4)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(KlimPalette.raised(scheme).opacity(0.92))
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(KlimPalette.accent)
                        .frame(width: 3)
                }
                .overlay(
                    Rectangle()
                        .stroke(KlimPalette.accent.opacity(0.55), lineWidth: 1)
                )
        } else {
            Text(line.text)
                .font(.system(size: inactiveFontSize, weight: .semibold))
                .lineSpacing(3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundColor(isPast ? KlimPalette.muted(scheme).opacity(0.55) : KlimPalette.soft(scheme).opacity(0.88))
                .padding(.horizontal, 4)
        }
    }
}
