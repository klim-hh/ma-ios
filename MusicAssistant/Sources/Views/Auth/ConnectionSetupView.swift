import SwiftUI

struct ConnectionSetupView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme

    enum AuthMode: String, CaseIterable, Identifiable {
        case token = "Access-Token"
        case login = "Benutzer & Passwort"
        var id: String { rawValue }
    }

    @State private var serverURL = "http://192.168.188.25:8095"
    @State private var remoteId = ""
    @State private var authMode: AuthMode = .login
    @State private var username = ""
    @State private var password = ""
    @State private var token = ""
    @State private var haURL = ""
    @State private var haToken = ""
    @State private var showHA = false
    @State private var isWorking = false
    @State private var probeText: String?
    @State private var errorText: String?

    var body: some View {
        ZStack {
            PixelWorkshopBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    headerBlock
                    serverCard
                    remoteCard
                    authCard
                    haSection
                    if let errorText {
                        HStack(spacing: 8) {
                            KlimStatusLamp(state: .bad)
                            Text(errorText)
                                .font(.system(size: 13))
                                .foregroundColor(KlimPalette.bad(scheme))
                        }
                        .klimCard(raised: true, padding: 12)
                    }
                    Button {
                        Task { await connectTapped() }
                    } label: {
                        HStack {
                            if isWorking {
                                ProgressView()
                                    .tint(KlimPalette.ink)
                            }
                            Text(isWorking ? "VERBINDE..." : "MIT MUSIC ASSISTANT VERBINDEN")
                                .font(.system(size: 14, weight: .bold))
                                .tracking(0.8)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(KlimPrimaryButtonStyle())
                    .disabled(isWorking || serverURL.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(20)
                .padding(.top, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            if !appState.serverURL.isEmpty {
                serverURL = appState.serverURL
            }
            if !appState.remoteId.isEmpty {
                remoteId = appState.remoteId
            }
            if !appState.haServerURL.isEmpty {
                haURL = appState.haServerURL
            }
        }
    }

    private var headerBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ZStack {
                    Rectangle()
                        .fill(KlimPalette.raised(scheme))
                        .frame(width: 48, height: 48)
                        .overlay(Rectangle().stroke(KlimPalette.accent, lineWidth: 2))
                    PixelSpriteView(glyph: .cassette, size: 32, primary: KlimPalette.text(scheme), highlight: Color.white, accent: KlimPalette.accent)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("MUSIC ASSISTANT")
                        .font(.system(size: 22, weight: .heavy))
                        .tracking(1.0)
                        .foregroundColor(KlimPalette.text(scheme))
                    Text("KLIM PIXEL WORKSHOP · NATIVE iOS")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(KlimPalette.accentText(scheme))
                }
            }
            Text("Steuere alle Player, DSP-Studio, Live-RTA, 59 animierte Lyrics-Effekte und optional dein iPhone als lokalen Player.")
                .font(.system(size: 13))
                .foregroundColor(KlimPalette.muted(scheme))
                .padding(.top, 4)
        }
    }

    private var serverCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            KlimSectionHeader(title: "Server", badge: "HTTP/WS")
            TextField("http://192.168.188.25:8095", text: $serverURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .font(.system(size: 14, design: .monospaced))
                .padding(12)
                .background(KlimPalette.raised(scheme))
                .clipShape(KlimNotchShape(notch: 3))
                .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))

            HStack {
                Button("Server testen") {
                    Task { await probeTapped() }
                }
                .buttonStyle(KlimSecondaryButtonStyle(compact: true))
                .disabled(isWorking)

                if let probeText {
                    HStack(spacing: 6) {
                        KlimStatusLamp(state: .ok)
                        Text(probeText)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(KlimPalette.ok(scheme))
                            .lineLimit(1)
                    }
                }
                Spacer()
            }
        }
        .klimCard()
    }

    private var remoteCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            KlimSectionHeader(title: "Fernzugriff (Remote-ID)", badge: "AUTO-FALLBACK")
            TextField("26-STELLIGE REMOTE-ID", text: $remoteId)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .padding(12)
                .background(KlimPalette.raised(scheme))
                .clipShape(KlimNotchShape(notch: 3))
                .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))
            Text("Findest du in Music Assistant unter Einstellungen → Fernzugriff. Die App schaltet unterwegs automatisch darauf um.")
                .font(.system(size: 11))
                .foregroundColor(KlimPalette.muted(scheme))
        }
        .klimCard()
    }

    private var authCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            KlimSectionHeader(title: "Anmeldung")
            PixelSegmentedControl(options: AuthMode.allCases, selection: $authMode) { $0.rawValue }

            if authMode == .login {
                TextField("Benutzername", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(12)
                    .background(KlimPalette.raised(scheme))
                    .clipShape(KlimNotchShape(notch: 3))
                    .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))

                SecureField("Passwort", text: $password)
                    .padding(12)
                    .background(KlimPalette.raised(scheme))
                    .clipShape(KlimNotchShape(notch: 3))
                    .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))
            } else {
                SecureField("MA Long-Lived Token", text: $token)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 13, design: .monospaced))
                    .padding(12)
                    .background(KlimPalette.raised(scheme))
                    .clipShape(KlimNotchShape(notch: 3))
                    .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))
                Text("Findest du in Music Assistant → Einstellungen → Zugriffstoken.")
                    .font(.system(size: 11))
                    .foregroundColor(KlimPalette.muted(scheme))
            }
        }
        .klimCard()
    }

    private var haSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showHA.toggle() }
            } label: {
                HStack {
                    KlimSectionHeader(title: "Home Assistant Light Sync", badge: "OPTIONAL")
                    Image(systemName: showHA ? "chevron.up" : "chevron.down")
                        .foregroundColor(KlimPalette.muted(scheme))
                }
            }
            if showHA {
                TextField("http://192.168.188.25:8123", text: $haURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(.system(size: 13, design: .monospaced))
                    .padding(10)
                    .background(KlimPalette.raised(scheme))
                    .clipShape(KlimNotchShape(notch: 3))
                    .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))

                SecureField("HA Long-Lived Access Token", text: $haToken)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 13, design: .monospaced))
                    .padding(10)
                    .background(KlimPalette.raised(scheme))
                    .clipShape(KlimNotchShape(notch: 3))
                    .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))
            }
        }
        .klimCard()
    }

    private func probeTapped() async {
        errorText = nil
        probeText = nil
        isWorking = true
        defer { isWorking = false }
        do {
            let info = try await MAWebSocketClient.probeServer(baseURL: serverURL)
            probeText = "v\(info.serverVersion) · Schema \(info.schemaVersion ?? 0)"
        } catch {
            errorText = "Server nicht erreichbar: \(error.localizedDescription)"
        }
    }

    private func connectTapped() async {
        errorText = nil
        isWorking = true
        defer { isWorking = false }
        do {
            appState.remoteId = MARemoteConnectionManager.normalizeRemoteID(remoteId)
            if authMode == .login {
                try await appState.connectWithCredentials(url: serverURL, username: username, password: password)
            } else {
                try await appState.connectWithToken(url: serverURL, token: token)
            }
            if !haURL.trimmingCharacters(in: .whitespaces).isEmpty && !haToken.trimmingCharacters(in: .whitespaces).isEmpty {
                try? await appState.configureHomeAssistant(url: haURL, token: haToken)
            }
        } catch {
            errorText = error.localizedDescription
        }
    }
}
