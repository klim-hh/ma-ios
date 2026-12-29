import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme

    @State private var query = ""
    @State private var results = MASearchResults()
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if isSearching {
                    HStack {
                        Spacer()
                        ProgressView("Suche über alle Provider...")
                            .tint(KlimPalette.accent)
                        Spacer()
                    }
                    .padding(.top, 36)
                } else if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 36))
                            .foregroundColor(KlimPalette.lineStrong(scheme))
                        Text("Suche Titel, Alben, Interpreten, Playlists oder Radios über alle verbundenen Music-Assistant-Provider.")
                            .font(.system(size: 13))
                            .foregroundColor(KlimPalette.muted(scheme))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                } else if results.isEmpty {
                    Text("Keine Treffer für „\(query)“.")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(KlimPalette.muted(scheme))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 50)
                } else {
                    section("Titel", items: results.tracks)
                    section("Alben", items: results.albums)
                    section("Interpreten", items: results.artists)
                    section("Playlists", items: results.playlists)
                    section("Radios", items: results.radio)
                    section("Podcasts", items: results.podcasts)
                    section("Hörbücher", items: results.audiobooks)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 148)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(PixelWorkshopBackground())
        .navigationTitle("Suche")
        .searchable(text: $query, prompt: "Titel, Interpret, Album, Radio...")
        .onChange(of: query) { _, newValue in
            searchTask?.cancel()
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                results = MASearchResults()
                isSearching = false
                return
            }
            searchTask = Task {
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled else { return }
                isSearching = true
                if let res = try? await appState.client.search(query: trimmed, limit: 15) {
                    if !Task.isCancelled { results = res }
                }
                isSearching = false
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, items: [MAMediaItem]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                KlimSectionHeader(title: title, badge: "\(items.count)")
                ForEach(items) { item in
                    searchRow(item)
                }
            }
        }
    }

    @ViewBuilder
    private func searchRow(_ item: MAMediaItem) -> some View {
        let content = HStack(spacing: 12) {
            ArtworkView(image: item.bestImage, fallbackSymbol: item.mediaType.symbolName, size: 46, notch: 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(KlimPalette.text(scheme))
                    .lineLimit(1)
                Text(item.subtitleDisplay)
                    .font(.system(size: 11))
                    .foregroundColor(KlimPalette.muted(scheme))
                    .lineLimit(1)
            }
            Spacer()
            if let uri = item.uri {
                Button {
                    appState.playMedia(uris: [uri], option: .play)
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(KlimPalette.accent)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(KlimPalette.surface(scheme))
        .clipShape(KlimNotchShape(notch: 2))
        .overlay(KlimNotchShape(notch: 2).stroke(KlimPalette.line(scheme), lineWidth: 1))
        .contextMenu {
            MediaContextMenuItems(item: item)
        }

        if item.mediaType == .album || item.mediaType == .artist || item.mediaType == .playlist {
            NavigationLink {
                MediaDetailView(item: item)
            } label: {
                content
            }
            .buttonStyle(.plain)
        } else {
            Button {
                if let uri = item.uri {
                    appState.playMedia(uris: [uri], option: .play, openNowPlaying: true)
                }
            } label: {
                content
            }
            .buttonStyle(.plain)
        }
    }
}
