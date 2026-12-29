import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    @State private var haURL = ""
    @State private var haToken = ""
    @State private var showDisconnectAlert = false
    @State private var showLog = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                serverInfoCard
                appearanceCard
                lyricsPrefsCard
                haConfigCard
                maintenanceCard
                if showLog {
                    logCard
                }
            }
            .padding(14)
        }
        .background(KlimPalette.bg(scheme).ignoresSafeArea())
        .navigationTitle("Einstellungen")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Fertig") { dismiss() }
                    .fontWeight(.bold)
            }
        }
        .onAppear {
            haURL = appState.haServerURL
        }
        .alert("Verbindung trennen?", isPresented: $showDisconnectAlert) {
            Button("Abbrechen", role: .cancel) {}
            Button("Trennen", role: .destructive) {
                appState.disconnectAndReset()
                dismiss()
            }
        } message: {
            Text("Das gespeicherte Zugriffstoken wird vom iPhone entfernt.")
        }
    }

    private var serverInfoCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            KlimSectionHeader(title: "Music Assistant Server")
            HStack {
                KlimStatusLamp(state: appState.connectionState == .connected ? .ok : .bad)
                Text(appState.serverInfo?.displayName ?? appState.serverURL)
                    .font(.system(size: 14, weight: .bold))
                Spacer()
            }
            Text(appState.serverURL)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(KlimPalette.muted(scheme))
            if let info = appState.serverInfo {
                Text("Version \(info.serverVersion) · Schema \(info.schemaVersion ?? 0)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(KlimPalette.soft(scheme))
            }
            HStack(spacing: 10) {
                Button("Neu verbinden") {
                    Task { await appState.bootstrap() }
                }
                .buttonStyle(KlimSecondaryButtonStyle(compact: true))
                Button("Abmelden") {
                    showDisconnectAlert = true
                }
                .buttonStyle(KlimSecondaryButtonStyle(compact: true))
            }
            .padding(.top, 4)
        }
        .klimCard()
    }

    private var appearanceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            KlimSectionHeader(title: "Design")
            Picker("Farbschema", selection: $appState.themeMode) {
                ForEach(AppThemeMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }
        .klimCard()
    }

    private var lyricsPrefsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            KlimSectionHeader(title: "Lyrics & Stage")
            HStack {
                Text("Timing-Versatz")
                    .font(.system(size: 13))
                Spacer()
                Text(String(format: "%+.1f s", appState.lyricsOffset))
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundColor(KlimPalette.accentText(scheme))
            }
            Slider(value: $appState.lyricsOffset, in: -5...5, step: 0.1)
                .tint(KlimPalette.accent)
            Toggle("DSP Auto-Sync beim Ziehen", isOn: $appState.dspAutoSync)
                .font(.system(size: 13))
                .tint(KlimPalette.accent)
        }
        .klimCard()
    }

    private var haConfigCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            KlimSectionHeader(title: "Home Assistant Light Sync", badge: appState.haLights.isConnected ? "LIVE" : "OPTIONAL")
            TextField("http://192.168.188.25:8123", text: $haURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 13, design: .monospaced))
                .padding(10)
                .background(KlimPalette.raised(scheme))
                .clipShape(KlimNotchShape(notch: 3))
            SecureField(appState.haTokenConfigured ? "Token gespeichert (neu eingeben zum Ändern)" : "Long-Lived Access Token", text: $haToken)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 12, design: .monospaced))
                .padding(10)
                .background(KlimPalette.raised(scheme))
                .clipShape(KlimNotchShape(notch: 3))
            HStack {
                Button("HA verbinden") {
                    Task {
                        do {
                            try await appState.configureHomeAssistant(url: haURL, token: haToken)
                            appState.showToast("HA Light Sync verbunden")
                        } catch {
                            appState.showToast(error.localizedDescription, isError: true)
                        }
                    }
                }
                .buttonStyle(KlimSecondaryButtonStyle(compact: true))
                if appState.haTokenConfigured {
                    Button("HA trennen") {
                        Task {
                            try? await appState.configureHomeAssistant(url: "", token: "")
                            haURL = ""
                            haToken = ""
                        }
                    }
                    .buttonStyle(KlimSecondaryButtonStyle(compact: true))
                }
            }
        }
        .klimCard()
    }

    private var maintenanceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            KlimSectionHeader(title: "Wartung")
            HStack(spacing: 10) {
                Button("Cover- & Lyrics-Cache leeren") {
                    appState.client.clearImageCache()
                    Task { await appState.lyricsService.clearCache() }
                    appState.showToast("Cache geleert")
                }
                .buttonStyle(KlimSecondaryButtonStyle(compact: true))
                Button(showLog ? "Log verbergen" : "Diagnose-Log") {
                    showLog.toggle()
                }
                .buttonStyle(KlimSecondaryButtonStyle(compact: true))
            }
        }
        .klimCard()
    }

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            KlimSectionHeader(title: "Diagnose-Log")
            ForEach(appState.diagnosticLog.prefix(30), id: \.self) { line in
                Text(line)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(KlimPalette.soft(scheme))
            }
        }
        .klimCard(raised: true)
    }
}
