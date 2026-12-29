import SwiftUI

struct DSPStudioView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme

    enum DSPTab: String, CaseIterable, Identifiable {
        case eq = "EQ & RTA"
        case pro = "Pro-Filter"
        case fx = "Studio FX"
        case lights = "Lights"
        var id: String { rawValue }
    }

    @State private var selectedTab: DSPTab = .eq
    @State private var showSavePresetAlert = false
    @State private var newPresetName = ""

    private var tabs: [DSPTab] {
        appState.haLights.isConnected ? DSPTab.allCases : [.eq, .pro, .fx]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                headerControls
                gainBar
                Picker("DSP Bereich", selection: $selectedTab) {
                    ForEach(tabs) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)

                if appState.dspConfig == nil {
                    VStack(spacing: 10) {
                        ProgressView().tint(KlimPalette.accent)
                        Text("Lade DSP-Konfiguration...")
                            .font(.system(size: 13))
                            .foregroundColor(KlimPalette.muted(scheme))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                } else {
                    switch selectedTab {
                    case .eq:
                        EQCurveCanvasView()
                    case .pro:
                        DSPProFiltersView()
                    case .fx:
                        StudioFXView()
                    case .lights:
                        LightSyncSectionView(haLights: appState.haLights)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 120)
        }
        .background(KlimPalette.bg(scheme).ignoresSafeArea())
        .navigationTitle("DSP Studio")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await appState.saveDSPNow() }
                } label: {
                    Text(appState.dspDirty ? "Apply *" : "Apply")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundColor(appState.dspDirty ? KlimPalette.warn(scheme) : KlimPalette.accent)
                }
            }
        }
        .task {
            if appState.dspConfig == nil {
                await appState.loadDSPForSelectedPlayer()
            }
            appState.startRTAIfNeeded()
        }
        .onDisappear {
            appState.stopRTA()
        }
        .alert("DSP Preset speichern", isPresented: $showSavePresetAlert) {
            TextField("Preset-Name", text: $newPresetName)
            Button("Abbrechen", role: .cancel) {}
            Button("Speichern") {
                Task { await appState.saveCurrentAsPreset(name: newPresetName) }
            }
        }
    }

    private var headerControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(appState.availablePlayers) { p in
                        Button(p.name) {
                            appState.selectPlayer(p.playerId)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        KlimStatusLamp(state: appState.dspConfig?.enabled == true ? .ok : .idle)
                        Text(appState.selectedPlayer?.name ?? "Player wählen")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(KlimPalette.text(scheme))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(KlimPalette.muted(scheme))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(KlimPalette.raised(scheme))
                    .clipShape(KlimNotchShape(notch: 3))
                    .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))
                }

                Spacer()

                Text(appState.dspSyncStatus)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(appState.dspSyncStatus == "OK" ? KlimPalette.ok(scheme) : KlimPalette.warn(scheme))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(KlimPalette.raised(scheme))
                    .clipShape(KlimNotchShape(notch: 2))

                Button(appState.dspBypassed ? "BYPASS" : "A/B") {
                    appState.toggleDSPBypass()
                }
                .buttonStyle(KlimSecondaryButtonStyle(active: appState.dspBypassed, compact: true))

                Toggle("", isOn: Binding(
                    get: { appState.dspConfig?.enabled ?? false },
                    set: { on in appState.mutateDSP(immediate: true) { $0.enabled = on } }
                ))
                .labelsHidden()
                .tint(KlimPalette.accent)
            }

            HStack(spacing: 8) {
                Menu {
                    if appState.dspPresets.isEmpty {
                        Text("Keine Presets vorhanden")
                    } else {
                        ForEach(appState.dspPresets) { preset in
                            Button(preset.name) {
                                Task { await appState.applyDSPPreset(preset) }
                            }
                        }
                    }
                } label: {
                    Label("Presets (\(appState.dspPresets.count))", systemImage: "square.grid.2x2")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(KlimPalette.text(scheme))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(KlimPalette.raised(scheme))
                        .clipShape(KlimNotchShape(notch: 3))
                        .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))
                }

                Button("Speichern") {
                    newPresetName = ""
                    showSavePresetAlert = true
                }
                .buttonStyle(KlimSecondaryButtonStyle(compact: true))

                Button(appState.dspAutoSync ? "Auto-Sync" : "Manuell") {
                    appState.dspAutoSync.toggle()
                }
                .buttonStyle(KlimSecondaryButtonStyle(active: appState.dspAutoSync, compact: true))
                Spacer()
            }
        }
        .klimCard(padding: 12)
    }

    private var gainBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("INPUT")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(KlimPalette.muted(scheme))
                    Spacer()
                    Text(String(format: "%+.1f dB", appState.dspConfig?.inputGain ?? 0))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(KlimPalette.accentText(scheme))
                }
                Slider(
                    value: Binding(
                        get: { appState.dspConfig?.inputGain ?? 0 },
                        set: { val in appState.mutateDSP { $0.inputGain = val } }
                    ),
                    in: -15...15,
                    step: 0.5
                )
                .tint(KlimPalette.info(scheme))
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("OUTPUT")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(KlimPalette.muted(scheme))
                    Spacer()
                    Text(String(format: "%+.1f dB", appState.dspConfig?.outputGain ?? 0))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(KlimPalette.accentText(scheme))
                }
                Slider(
                    value: Binding(
                        get: { appState.dspConfig?.outputGain ?? 0 },
                        set: { val in appState.mutateDSP { $0.outputGain = val } }
                    ),
                    in: -15...15,
                    step: 0.5
                )
                .tint(KlimPalette.accent)
            }
        }
        .klimCard(raised: true, padding: 10)
    }
}

private struct LightSyncSectionView: View {
    @ObservedObject var haLights: HomeAssistantLightService

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                KlimSectionHeader(title: "Light Sync Shows", badge: haLights.statusText)
                Toggle("", isOn: Binding(
                    get: { haLights.enabled },
                    set: { on in
                        haLights.enabled = on
                        Task { await haLights.applyConfig() }
                    }
                ))
                .labelsHidden()
                .tint(KlimPalette.accent)
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(LightShowPreset.all) { preset in
                    let active = haLights.pattern == preset.pattern && haLights.colorMode == preset.colorMode
                    Button {
                        Task { await haLights.applyPreset(preset) }
                    } label: {
                        Text(preset.label)
                            .font(.system(size: 12, weight: .bold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(KlimSecondaryButtonStyle(active: active, compact: true))
                }
            }
        }
        .klimCard()
    }
}
