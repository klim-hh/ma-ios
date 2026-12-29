import SwiftUI

struct LyricsContainerView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    @State private var showSearchSheet = false

    var body: some View {
        VStack(spacing: 0) {
            if let item = appState.currentItem {
                songMiniBar(item: item)
            }
            topControlBar
            NativeLyricsView()
        }
        .background(PixelWorkshopBackground())
        .navigationTitle("Lyrics")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Fertig") { dismiss() }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    showSearchSheet = true
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                Button {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        appState.showLyricsStage = true
                    }
                } label: {
                    Label("Stage", systemImage: "sparkles.tv.fill")
                }
            }
        }
        .sheet(isPresented: $showSearchSheet) {
            NavigationStack {
                LyricsSearchSheet()
                    .environmentObject(appState)
            }
        }
    }

    private func songMiniBar(item: MAQueueItem) -> some View {
        HStack(spacing: 10) {
            ArtworkView(image: item.bestImage, size: 34, notch: 2)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.displayTitle)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(KlimPalette.text(scheme))
                    .lineLimit(1)
                if !item.displayArtist.isEmpty {
                    Text(item.displayArtist)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(KlimPalette.muted(scheme))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                Haptics.selection()
                appState.togglePlayPause()
            } label: {
                PixelSpriteView(
                    glyph: appState.isPlaying ? .pause : .play,
                    size: 14,
                    primary: KlimPalette.ink,
                    highlight: Color.white,
                    accent: KlimPalette.ink
                )
                .frame(width: 32, height: 30)
                .background(KlimPalette.accent)
                .clipShape(KlimNotchShape(notch: 2))
                .overlay(KlimNotchShape(notch: 2).stroke(KlimPalette.ink, lineWidth: 1.5))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(KlimPalette.surface(scheme))
        .overlay(alignment: .bottom) {
            Rectangle().fill(KlimPalette.line(scheme)).frame(height: 1)
        }
    }

    private var topControlBar: some View {
        HStack(spacing: 8) {
            if !appState.currentLyrics.source.isEmpty {
                Text(appState.currentLyrics.source.uppercased())
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundColor(KlimPalette.accentText(scheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .layoutPriority(0)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(KlimPalette.tint(scheme))
                    .clipShape(KlimNotchShape(notch: 2))
            }
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                Button {
                    Haptics.selection()
                    appState.lyricsOffset = (appState.lyricsOffset * 10 - 1).rounded() / 10
                } label: {
                    Text("−")
                        .font(.system(size: 14, weight: .heavy, design: .monospaced))
                        .foregroundColor(KlimPalette.text(scheme))
                        .frame(width: 28, height: 28)
                        .background(KlimPalette.raised(scheme))
                        .clipShape(KlimNotchShape(notch: 2))
                        .overlay(KlimNotchShape(notch: 2).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))
                }
                .buttonStyle(.plain)

                Text(String(format: "%+.1fs", appState.lyricsOffset))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(KlimPalette.text(scheme))
                    .frame(minWidth: 42)

                Button {
                    Haptics.selection()
                    appState.lyricsOffset = (appState.lyricsOffset * 10 + 1).rounded() / 10
                } label: {
                    Text("+")
                        .font(.system(size: 14, weight: .heavy, design: .monospaced))
                        .foregroundColor(KlimPalette.text(scheme))
                        .frame(width: 28, height: 28)
                        .background(KlimPalette.raised(scheme))
                        .clipShape(KlimNotchShape(notch: 2))
                        .overlay(KlimNotchShape(notch: 2).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .layoutPriority(1)

            Button {
                Haptics.selection()
                Task { await appState.reloadLyrics(force: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundColor(KlimPalette.text(scheme))
                    .frame(width: 30, height: 28)
                    .background(KlimPalette.raised(scheme))
                    .clipShape(KlimNotchShape(notch: 2))
                    .overlay(KlimNotchShape(notch: 2).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(KlimPalette.surface(scheme))
        .overlay(alignment: .bottom) {
            Rectangle().fill(KlimPalette.lineStrong(scheme)).frame(height: 1)
        }
    }
}

struct LyricsSearchSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var candidates: [LyricsCandidate] = []
    @State private var isSearching = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Titel Interpret", text: $query)
                    .textFieldStyle(.plain)
                    .padding(10)
                    .background(KlimPalette.raised(scheme))
                    .clipShape(KlimNotchShape(notch: 3))
                    .onSubmit { Task { await runSearch() } }
                Button("Suchen") {
                    Task { await runSearch() }
                }
                .buttonStyle(KlimPrimaryButtonStyle(compact: true))
            }
            .padding(14)

            if isSearching {
                Spacer()
                ProgressView("Durchsuche LRCLIB & Karalyr...").tint(KlimPalette.accent)
                Spacer()
            } else {
                List(candidates) { cand in
                    Button {
                        Task {
                            await appState.selectLyricsCandidate(cand)
                            dismiss()
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(cand.title)
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(KlimPalette.text(scheme))
                                    .lineLimit(1)
                                Spacer(minLength: 6)
                                Text(cand.synced ? "SYNC" : "TEXT")
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .foregroundColor(cand.synced ? KlimPalette.ok(scheme) : KlimPalette.muted(scheme))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(KlimPalette.raised(scheme))
                                Text(cand.source)
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .foregroundColor(KlimPalette.accentText(scheme))
                                    .lineLimit(1)
                            }
                            Text("\(cand.artist) · \(formatDuration(cand.duration))")
                                .font(.system(size: 11))
                                .foregroundColor(KlimPalette.muted(scheme))
                                .lineLimit(1)
                            Text(cand.preview)
                                .font(.system(size: 11))
                                .foregroundColor(KlimPalette.soft(scheme))
                                .lineLimit(2)
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(KlimPalette.bg(scheme))
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .background(KlimPalette.bg(scheme).ignoresSafeArea())
        .navigationTitle("Lyrics suchen")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Schließen") { dismiss() }
            }
        }
        .onAppear {
            if let item = appState.currentItem {
                query = "\(item.displayArtist) \(item.displayTitle)"
                Task { await runSearch() }
            }
        }
    }

    private func runSearch() async {
        isSearching = true
        defer { isSearching = false }
        let dur = appState.currentItem?.displayDuration ?? 0
        candidates = await appState.lyricsService.searchCandidates(query: query, duration: dur)
    }
}
