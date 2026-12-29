import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme

    @State private var selectedType: MAMediaType = .album
    @State private var favoriteOnly = false
    @State private var filterText = ""
    @State private var items: [MAMediaItem] = []
    @State private var isLoading = false
    @State private var canLoadMore = true
    @State private var showNewPlaylistAlert = false
    @State private var newPlaylistName = ""
    @State private var filterTask: Task<Void, Never>?
    @State private var loadGeneration = 0
    private let pageSize = 50

    var body: some View {
        VStack(spacing: 0) {
            categoryBar
            filterRow
            if isLoading && items.isEmpty {
                Spacer()
                ProgressView("Lade \(selectedType.displayName)...")
                    .tint(KlimPalette.accent)
                Spacer()
            } else if items.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: selectedType.symbolName)
                        .font(.system(size: 32))
                        .foregroundColor(KlimPalette.muted(scheme))
                    Text("Keine Einträge gefunden")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(KlimPalette.muted(scheme))
                }
                Spacer()
            } else {
                List {
                    ForEach(items) { item in
                        row(for: item)
                            .listRowBackground(KlimPalette.bg(scheme))
                            .listRowSeparatorTint(KlimPalette.line(scheme))
                    }
                    if canLoadMore {
                        Button {
                            Task { await load(reset: false) }
                        } label: {
                            HStack {
                                Spacer()
                                if isLoading { ProgressView().tint(KlimPalette.accent) }
                                else { Text("Mehr laden").font(.system(size: 13, weight: .bold)) }
                                Spacer()
                            }
                            .padding(.vertical, 8)
                        }
                        .listRowBackground(KlimPalette.bg(scheme))
                    }
                    Color.clear
                        .frame(height: 148)
                        .listRowBackground(KlimPalette.bg(scheme))
                        .listRowSeparator(.hidden)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .refreshable { await load(reset: true) }
            }
        }
        .background(PixelWorkshopBackground())
        .navigationTitle("Mediathek")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if selectedType == .playlist {
                    Button {
                        newPlaylistName = ""
                        showNewPlaylistAlert = true
                    } label: {
                        Image(systemName: "plus.rectangle.on.rectangle")
                            .foregroundColor(KlimPalette.accent)
                    }
                }
            }
        }
        .alert("Neue Playlist", isPresented: $showNewPlaylistAlert) {
            TextField("Name der Playlist", text: $newPlaylistName)
            Button("Abbrechen", role: .cancel) {}
            Button("Erstellen") {
                let name = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                Task {
                    if let _ = try? await appState.client.createPlaylist(name: name) {
                        appState.showToast("Playlist „\(name)“ erstellt")
                        await appState.refreshUserPlaylists()
                        await load(reset: true)
                    }
                }
            }
        }
        .task(id: "\(selectedType.rawValue)||\(favoriteOnly)") {
            await load(reset: true)
        }
        .onChange(of: filterText) { _, _ in
            filterTask?.cancel()
            filterTask = Task {
                try? await Task.sleep(nanoseconds: 350_000_000)
                if !Task.isCancelled {
                    await load(reset: true)
                }
            }
        }
    }

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(MAMediaType.libraryTabs) { type in
                    let active = selectedType == type
                    Button {
                        Haptics.selection()
                        selectedType = type
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: type.symbolName)
                                .font(.system(size: 11, weight: .bold))
                            Text(type.displayName)
                                .font(.system(size: 12, weight: .bold))
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .foregroundColor(active ? KlimPalette.ink : KlimPalette.soft(scheme))
                        .background(active ? KlimPalette.accent : KlimPalette.raised(scheme))
                        .clipShape(KlimNotchShape(notch: 3))
                        .overlay(KlimNotchShape(notch: 3).stroke(active ? KlimPalette.accent : KlimPalette.line(scheme), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
    }

    private var filterRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(KlimPalette.muted(scheme))
                TextField("Filtern...", text: $filterText)
                    .font(.system(size: 13))
                    .autocorrectionDisabled()
                if !filterText.isEmpty {
                    Button { filterText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(KlimPalette.muted(scheme))
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(KlimPalette.raised(scheme))
            .clipShape(KlimNotchShape(notch: 3))
            .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.line(scheme), lineWidth: 1))

            Button {
                favoriteOnly.toggle()
            } label: {
                Image(systemName: favoriteOnly ? "heart.fill" : "heart")
                    .foregroundColor(favoriteOnly ? KlimPalette.accent : KlimPalette.soft(scheme))
                    .frame(width: 36, height: 36)
                    .background(favoriteOnly ? KlimPalette.tint(scheme) : KlimPalette.raised(scheme))
                    .clipShape(KlimNotchShape(notch: 3))
                    .overlay(KlimNotchShape(notch: 3).stroke(favoriteOnly ? KlimPalette.accent : KlimPalette.line(scheme), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func row(for item: MAMediaItem) -> some View {
        let content = HStack(spacing: 12) {
            ArtworkView(image: item.bestImage, fallbackSymbol: item.mediaType.symbolName, size: 48, notch: 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(KlimPalette.text(scheme))
                    .lineLimit(1)
                Text(item.subtitleDisplay)
                    .font(.system(size: 12))
                    .foregroundColor(KlimPalette.muted(scheme))
                    .lineLimit(1)
            }
            Spacer()
            if item.favorite {
                Image(systemName: "heart.fill")
                    .font(.system(size: 11))
                    .foregroundColor(KlimPalette.accent)
            }
            if let dur = item.duration, dur > 0 {
                Text(formatDuration(dur))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(KlimPalette.muted(scheme))
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            MediaContextMenuItems(item: item)
        }

        if item.mediaType == .album || item.mediaType == .artist || item.mediaType == .playlist {
            NavigationLink {
                MediaDetailView(item: item)
            } label: {
                content
            }
        } else {
            Button {
                if let uri = item.uri {
                    appState.playMedia(uris: [uri], option: .play, openNowPlaying: false)
                }
            } label: {
                content
            }
            .buttonStyle(.plain)
        }
    }

    private func load(reset: Bool) async {
        guard appState.connectionState == .connected else { return }
        if !reset && isLoading { return }
        let gen: Int
        if reset {
            loadGeneration += 1
            gen = loadGeneration
        } else {
            gen = loadGeneration
        }
        isLoading = true
        defer {
            if gen == loadGeneration {
                isLoading = false
            }
        }
        let offset = reset ? 0 : items.count
        if let fetched = try? await appState.client.getLibraryItems(
            mediaType: selectedType,
            limit: pageSize,
            offset: offset,
            favoriteOnly: favoriteOnly,
            search: filterText.isEmpty ? nil : filterText
        ) {
            guard gen == loadGeneration else { return }
            if reset {
                items = fetched
            } else {
                items.append(contentsOf: fetched)
            }
            canLoadMore = fetched.count >= pageSize
        }
    }
}

struct MediaContextMenuItems: View {
    @EnvironmentObject private var appState: AppState
    let item: MAMediaItem

    var body: some View {
        if let uri = item.uri {
            ForEach(MAPlayOption.allCases) { opt in
                Button {
                    appState.playMedia(uris: [uri], option: opt)
                } label: {
                    Label(opt.label, systemImage: opt == .play ? "play.fill" : "text.badge.plus")
                }
            }
            Button {
                appState.playMedia(uris: [uri], option: .play, radioMode: true)
            } label: {
                Label("Radio starten", systemImage: "dot.radiowaves.left.and.right")
            }
            Button {
                appState.toggleFavorite(item: item)
            } label: {
                Label(item.favorite ? "Favorit entfernen" : "Als Favorit merken", systemImage: item.favorite ? "heart.slash" : "heart")
            }
            if item.mediaType == .track && !appState.userPlaylists.isEmpty {
                Menu("Zu Playlist hinzufügen") {
                    ForEach(appState.userPlaylists) { pl in
                        Button(pl.name) {
                            Task {
                                try? await appState.client.addPlaylistTracks(playlistId: pl.itemId, uris: [uri])
                                appState.showToast("Zu „\(pl.name)“ hinzugefügt")
                            }
                        }
                    }
                }
            }
        }
    }
}
