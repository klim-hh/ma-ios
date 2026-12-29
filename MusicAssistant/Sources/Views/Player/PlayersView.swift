import AVKit
import SwiftUI
import UIKit

struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = UIColor(red: 1.0, green: 0.42, blue: 0.10, alpha: 1.0)
        picker.activeTintColor = UIColor.white
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct PlayersView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme

    @State private var groupingTarget: MAPlayer?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SendspinCardView(sp: appState.sendspinService)
                airPlayRow
                KlimSectionHeader(title: "Music Assistant Player", badge: "\(appState.availablePlayers.count)")
                ForEach(appState.availablePlayers) { player in
                    playerCard(player)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 148)
        }
        .background(PixelWorkshopBackground())
        .navigationTitle("Player & Gruppen")
        .refreshable {
            await appState.loadInitialData()
        }
        .sheet(item: $groupingTarget) { leader in
            NavigationStack {
                GroupEditorSheet(leader: leader)
                    .environmentObject(appState)
            }
        }
    }

    private var airPlayRow: some View {
        HStack {
            Image(systemName: "airplayaudio")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(KlimPalette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("AirPlay / Bluetooth Ausgabe")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(KlimPalette.text(scheme))
                Text("Lokales Audio-Ziel für das iPhone wählen")
                    .font(.system(size: 11))
                    .foregroundColor(KlimPalette.muted(scheme))
            }
            Spacer()
            AirPlayButton()
                .frame(width: 40, height: 34)
        }
        .klimCard(padding: 12)
    }

    private func playerCard(_ player: MAPlayer) -> some View {
        let selected = player.playerId == appState.selectedPlayerId
        let vol = player.volumeLevel ?? 0
        let muted = player.volumeMuted ?? false
        let queue = appState.queues[player.playerId]

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                KlimStatusLamp(state: player.playbackState == .playing ? .ok : (player.playbackState == .paused ? .warn : .idle))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(player.name)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(KlimPalette.text(scheme))
                            .lineLimit(1)
                        if selected {
                            Text("AKTIV")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundColor(KlimPalette.ink)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(KlimPalette.accent)
                                .clipShape(KlimNotchShape(notch: 2))
                        }
                    }
                    Text(queue?.currentItem?.displayTitle ?? (player.provider ?? "Player"))
                        .font(.system(size: 11))
                        .foregroundColor(KlimPalette.muted(scheme))
                        .lineLimit(1)
                }
                Spacer()
                if player.powered != nil {
                    Button {
                        Task { try? await appState.client.setPower(playerId: player.playerId, powered: !(player.powered ?? true)) }
                    } label: {
                        Image(systemName: "power")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(player.powered == true ? KlimPalette.ok(scheme) : KlimPalette.muted(scheme))
                            .frame(width: 34, height: 34)
                            .background(KlimPalette.raised(scheme))
                            .clipShape(KlimNotchShape(notch: 2))
                    }
                    .buttonStyle(.plain)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                Haptics.selection()
                appState.selectPlayer(player.playerId)
            }

            if player.supportsVolume {
                HStack(spacing: 8) {
                    Button {
                        appState.toggleMute(playerId: player.playerId)
                    } label: {
                        Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .foregroundColor(muted ? KlimPalette.bad(scheme) : KlimPalette.soft(scheme))
                            .frame(width: 28)
                    }
                    PixelSlider(
                        value: Binding(
                            get: { vol },
                            set: { appState.setVolume(playerId: player.playerId, level: Int(round($0))) }
                        ),
                        range: 0...100,
                        step: 1,
                        tint: muted ? KlimPalette.bad(scheme) : KlimPalette.accent,
                        onEditingChanged: { editing in
                            if !editing {
                                appState.setVolume(playerId: player.playerId, level: Int(round(vol)), immediate: true)
                            }
                        }
                    )
                    Text("\(Int(round(vol)))%")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(KlimPalette.muted(scheme))
                        .frame(width: 36, alignment: .trailing)
                }
            }

            HStack(spacing: 8) {
                Button {
                    appState.selectPlayer(player.playerId)
                    Task { try? await appState.client.playPause(playerId: player.playerId) }
                } label: {
                    Label(player.playbackState == .playing ? "Pause" : "Play", systemImage: player.playbackState == .playing ? "pause.fill" : "play.fill")
                }
                .buttonStyle(KlimSecondaryButtonStyle(active: player.playbackState == .playing, compact: true))

                if player.supportsGrouping {
                    Button {
                        groupingTarget = player
                    } label: {
                        Label(player.groupMembers.count > 1 ? "Gruppe (\(player.groupMembers.count))" : "Gruppieren", systemImage: "link")
                    }
                    .buttonStyle(KlimSecondaryButtonStyle(active: player.groupMembers.count > 1, compact: true))
                }

                if player.syncedTo != nil {
                    Button("Lösen") {
                        Task { try? await appState.client.ungroupPlayer(playerId: player.playerId) }
                    }
                    .buttonStyle(KlimSecondaryButtonStyle(compact: true))
                }

                if player.sourceList.count > 1 {
                    Menu {
                        ForEach(player.sourceList) { src in
                            Button(src.name) {
                                Task { try? await appState.client.selectSource(playerId: player.playerId, source: src.id) }
                            }
                        }
                    } label: {
                        Label("Quelle", systemImage: "arrow.triangle.branch")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(KlimPalette.soft(scheme))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(KlimPalette.raised(scheme))
                            .clipShape(KlimNotchShape(notch: 3))
                            .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))
                    }
                }
                Spacer()
            }
        }
        .padding(14)
        .background(selected ? KlimPalette.tint(scheme).opacity(0.45) : KlimPalette.surface(scheme))
        .clipShape(KlimNotchShape(notch: 4))
        .overlay(KlimNotchShape(notch: 4).stroke(selected ? KlimPalette.accent : KlimPalette.line(scheme), lineWidth: selected ? 1.5 : 1))
    }
}

struct SendspinCardView: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject var sp: SendspinPlayerService
    @Environment(\.colorScheme) private var scheme

    private var lamp: KlimLampState {
        switch sp.state {
        case .playing: return .ok
        case .ready: return .info
        case .connecting: return .warn
        case .error: return .bad
        case .idle: return .idle
        }
    }

    private var registeredPlayer: MAPlayer? {
        appState.availablePlayers.first(where: { $0.playerId == sp.clientId })
    }

    private var needsReconnect: Bool {
        switch sp.state {
        case .error, .idle: return true
        default: return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                KlimStatusLamp(state: lamp)
                Text("iPhone als lokaler Player (Sendspin)")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(KlimPalette.text(scheme))
                Spacer()
                PixelToggle(isOn: Binding(
                    get: { sp.isEnabled },
                    set: { appState.setSendspinEnabled($0) }
                ))
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("Status: \(sp.state.label)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(KlimPalette.soft(scheme))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if !sp.endpointLabel.isEmpty {
                        Text(sp.endpointLabel)
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundColor(KlimPalette.ink)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(KlimPalette.accent)
                            .clipShape(KlimNotchShape(notch: 2))
                    }
                }
                Text(sp.clientId)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(KlimPalette.muted(scheme))
            }
            if sp.isEnabled {
                HStack(spacing: 8) {
                    if let player = registeredPlayer {
                        if appState.selectedPlayerId == player.playerId {
                            Text("AKTIV")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundColor(KlimPalette.ink)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .background(KlimPalette.accent)
                                .clipShape(KlimNotchShape(notch: 2))
                        } else {
                            Button {
                                Haptics.selection()
                                appState.selectPlayer(player.playerId)
                            } label: {
                                Label("Als Player wählen", systemImage: "iphone")
                            }
                            .buttonStyle(KlimSecondaryButtonStyle(active: true, compact: true))
                        }
                    }
                    if needsReconnect {
                        Button {
                            Haptics.selection()
                            appState.reconnectSendspin()
                        } label: {
                            Label("Neu verbinden", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(KlimSecondaryButtonStyle(compact: true))
                    }
                    Spacer()
                }
            }
            Text("Streamt PCM-Audio über /sendspin (mit LAN-Fallback :8927) direkt auf dieses iPhone (AVAudioEngine, Hintergrund-Audio aktiv).")
                .font(.system(size: 11))
                .foregroundColor(KlimPalette.muted(scheme))
        }
        .klimCard(raised: true)
    }
}

struct GroupEditorSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    let leader: MAPlayer
    @State private var selectedMembers: Set<String> = []

    private var candidates: [MAPlayer] {
        appState.availablePlayers.filter {
            $0.playerId != leader.playerId && (leader.canGroupWith.isEmpty || leader.canGroupWith.contains($0.playerId))
        }
    }

    var body: some View {
        List {
            ForEach(candidates) { candidate in
                let isOn = selectedMembers.contains(candidate.playerId)
                Button {
                    if isOn { selectedMembers.remove(candidate.playerId) }
                    else { selectedMembers.insert(candidate.playerId) }
                } label: {
                    HStack {
                        Image(systemName: isOn ? "checkmark.square.fill" : "square")
                            .foregroundColor(isOn ? KlimPalette.accent : KlimPalette.muted(scheme))
                        Text(candidate.name)
                            .foregroundColor(KlimPalette.text(scheme))
                        Spacer()
                        Text(candidate.provider ?? "")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(KlimPalette.muted(scheme))
                    }
                }
                .listRowBackground(KlimPalette.surface(scheme))
            }
        }
        .scrollContentBackground(.hidden)
        .background(KlimPalette.bg(scheme).ignoresSafeArea())
        .navigationTitle("Gruppe: \(leader.name)")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Abbrechen") { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Übernehmen") {
                    let members = Array(selectedMembers)
                    Task {
                        try? await appState.client.setGroupMembers(leaderId: leader.playerId, memberIds: members)
                        appState.showToast("Gruppe aktualisiert")
                        dismiss()
                    }
                }
                .fontWeight(.bold)
            }
        }
        .onAppear {
            selectedMembers = Set(leader.groupMembers.filter { $0 != leader.playerId })
        }
    }
}
