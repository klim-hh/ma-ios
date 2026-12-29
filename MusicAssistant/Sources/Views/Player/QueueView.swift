import SwiftUI

struct QueueView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    @State private var showSaveAlert = false
    @State private var playlistName = ""
    @State private var showTransferDialog = false

    var body: some View {
        VStack(spacing: 0) {
            if let q = appState.activeQueue {
                HStack(spacing: 8) {
                    Text("\(q.items) Titel · \(q.displayName)")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(KlimPalette.muted(scheme))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer()
                    Button("Transfer") {
                        showTransferDialog = true
                    }
                    .buttonStyle(KlimSecondaryButtonStyle(compact: true))
                    Button("Speichern") {
                        playlistName = ""
                        showSaveAlert = true
                    }
                    .buttonStyle(KlimSecondaryButtonStyle(compact: true))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }

            List {
                ForEach(Array(appState.activeQueueItems.enumerated()), id: \.element.id) { idx, item in
                    let isCurrent = appState.activeQueue?.currentItem?.queueItemId == item.queueItemId
                    HStack(spacing: 12) {
                        if isCurrent {
                            KlimStatusLamp(state: appState.isPlaying ? .ok : .warn, size: 8)
                        } else {
                            Text("\(idx + 1)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(KlimPalette.muted(scheme))
                                .frame(width: 18)
                        }
                        ArtworkView(image: item.bestImage, size: 42, notch: 2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.displayTitle)
                                .font(.system(size: 14, weight: isCurrent ? .heavy : .semibold))
                                .foregroundColor(isCurrent ? KlimPalette.accentText(scheme) : KlimPalette.text(scheme))
                                .lineLimit(1)
                            Text(item.displayArtist)
                                .font(.system(size: 11))
                                .foregroundColor(KlimPalette.muted(scheme))
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(formatDuration(item.displayDuration))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(KlimPalette.muted(scheme))
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard let qid = appState.activeQueue?.queueId else { return }
                        Task {
                            try? await appState.client.playIndex(queueId: qid, indexOrId: item.queueItemId)
                        }
                    }
                    .listRowBackground(isCurrent ? KlimPalette.tint(scheme) : KlimPalette.bg(scheme))
                    .listRowSeparatorTint(KlimPalette.line(scheme))
                }
                .onDelete(perform: deleteItems)
                .onMove(perform: moveItems)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .background(PixelWorkshopBackground())
        .navigationTitle("Warteschlange")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Fertig") { dismiss() }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                EditButton()
                Button(role: .destructive) {
                    guard let qid = appState.activeQueue?.queueId else { return }
                    Task {
                        try? await appState.client.clearQueue(queueId: qid)
                        await appState.loadQueueItems()
                        appState.showToast("Warteschlange geleert")
                    }
                } label: {
                    Image(systemName: "trash")
                }
            }
        }
        .task { await appState.loadQueueItems() }
        .alert("Als Playlist speichern", isPresented: $showSaveAlert) {
            TextField("Playlist-Name", text: $playlistName)
            Button("Abbrechen", role: .cancel) {}
            Button("Speichern") {
                guard let qid = appState.activeQueue?.queueId, !playlistName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                let name = playlistName.trimmingCharacters(in: .whitespaces)
                Task {
                    try? await appState.client.saveQueueAsPlaylist(queueId: qid, name: name)
                    appState.showToast("Playlist „\(name)“ gespeichert")
                }
            }
        }
        .confirmationDialog("Warteschlange übertragen auf...", isPresented: $showTransferDialog) {
            ForEach(appState.availablePlayers.filter { $0.playerId != appState.selectedPlayerId }) { target in
                Button(target.name) {
                    guard let src = appState.activeQueue?.queueId else { return }
                    Task {
                        try? await appState.client.transferQueue(sourceQueueId: src, targetQueueId: target.playerId)
                        appState.selectPlayer(target.playerId)
                        appState.showToast("Übertragen auf \(target.name)")
                    }
                }
            }
            Button("Abbrechen", role: .cancel) {}
        }
    }

    private func deleteItems(at offsets: IndexSet) {
        guard let qid = appState.activeQueue?.queueId else { return }
        let itemsToDelete = offsets.map { appState.activeQueueItems[$0] }
        appState.activeQueueItems.remove(atOffsets: offsets)
        Task {
            for item in itemsToDelete {
                try? await appState.client.deleteQueueItem(queueId: qid, itemIdOrIndex: item.queueItemId)
            }
            await appState.loadQueueItems()
        }
    }

    private func moveItems(from source: IndexSet, to destination: Int) {
        guard let qid = appState.activeQueue?.queueId, let fromIdx = source.first else { return }
        let item = appState.activeQueueItems[fromIdx]
        let targetIdx = destination > fromIdx ? destination - 1 : destination
        let shift = targetIdx - fromIdx
        appState.activeQueueItems.move(fromOffsets: source, toOffset: destination)
        guard shift != 0 else { return }
        Task {
            try? await appState.client.moveQueueItem(queueId: qid, queueItemId: item.queueItemId, posShift: shift)
            await appState.loadQueueItems()
        }
    }
}
