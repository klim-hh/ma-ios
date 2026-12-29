import SwiftUI

struct MainTabView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $appState.activeTab) {
                NavigationStack {
                    HomeView()
                }
                .tabItem { Label(MainTab.home.title, systemImage: MainTab.home.symbolName) }
                .tag(MainTab.home)

                NavigationStack {
                    LibraryView()
                }
                .tabItem { Label(MainTab.library.title, systemImage: MainTab.library.symbolName) }
                .tag(MainTab.library)

                NavigationStack {
                    SearchView()
                }
                .tabItem { Label(MainTab.search.title, systemImage: MainTab.search.symbolName) }
                .tag(MainTab.search)

                NavigationStack {
                    DSPStudioView()
                }
                .tabItem { Label(MainTab.dsp.title, systemImage: MainTab.dsp.symbolName) }
                .tag(MainTab.dsp)

                NavigationStack {
                    PlayersView()
                }
                .tabItem { Label(MainTab.players.title, systemImage: MainTab.players.symbolName) }
                .tag(MainTab.players)
            }
            .onChange(of: appState.activeTab) { _, tab in
                if tab == .dsp {
                    appState.startRTAIfNeeded()
                } else {
                    appState.stopRTA()
                }
            }

            if appState.selectedPlayer != nil && appState.currentItem != nil {
                MiniPlayerBar()
                    .padding(.horizontal, 10)
                    .padding(.bottom, 54)
            }

            if let toast = appState.toastMessage {
                VStack {
                    HStack(spacing: 8) {
                        KlimStatusLamp(state: appState.toastIsError ? .bad : .ok)
                        Text(toast)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(KlimPalette.text(scheme))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(KlimPalette.raised(scheme))
                    .clipShape(KlimNotchShape(notch: 3))
                    .overlay(KlimNotchShape(notch: 3).stroke(appState.toastIsError ? KlimPalette.bad(scheme) : KlimPalette.accent, lineWidth: 1))
                    .shadow(color: .black.opacity(0.45), radius: 8, y: 4)
                    .padding(.top, 8)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.easeOut(duration: 0.2), value: appState.toastMessage)
            }
        }
        .sheet(isPresented: $appState.showNowPlaying) {
            NowPlayingView()
                .environmentObject(appState)
        }
        .sheet(isPresented: $appState.showQueueSheet) {
            NavigationStack {
                QueueView()
                    .environmentObject(appState)
            }
        }
        .sheet(isPresented: $appState.showLyricsSheet) {
            NavigationStack {
                LyricsContainerView()
                    .environmentObject(appState)
            }
        }
        .sheet(isPresented: $appState.showSettings) {
            NavigationStack {
                SettingsView()
                    .environmentObject(appState)
            }
        }
        .fullScreenCover(isPresented: $appState.showLyricsStage) {
            LyricsStageFullScreenView()
                .environmentObject(appState)
        }
    }
}
