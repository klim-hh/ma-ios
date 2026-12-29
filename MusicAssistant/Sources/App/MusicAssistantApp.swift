import SwiftUI

@main
struct MusicAssistantApp: App {
    @StateObject private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if appState.isConfigured {
                    MainTabView()
                } else {
                    ConnectionSetupView()
                }
            }
            .environmentObject(appState)
            .preferredColorScheme(appState.themeMode.colorScheme)
            .tint(KlimPalette.accent)
            .task {
                await appState.bootstrap()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    appState.handleForeground()
                }
            }
        }
    }
}
