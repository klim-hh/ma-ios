import SwiftUI

struct MainTabView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $appState.activeTab) {
                NavigationStack {
                    HomeView()
                        .toolbar(.hidden, for: .tabBar)
                }
                .tag(MainTab.home)

                NavigationStack {
                    LibraryView()
                        .toolbar(.hidden, for: .tabBar)
                }
                .tag(MainTab.library)

                NavigationStack {
                    SearchView()
                        .toolbar(.hidden, for: .tabBar)
                }
                .tag(MainTab.search)

                NavigationStack {
                    DSPStudioView()
                        .toolbar(.hidden, for: .tabBar)
                }
                .tag(MainTab.dsp)

                NavigationStack {
                    PlayersView()
                        .toolbar(.hidden, for: .tabBar)
                }
                .tag(MainTab.players)
            }
            .onChange(of: appState.activeTab) { _, tab in
                if tab == .dsp {
                    appState.startRTAIfNeeded()
                } else {
                    appState.stopRTA()
                }
            }

            VStack(spacing: 6) {
                if appState.selectedPlayer != nil && appState.currentItem != nil {
                    MiniPlayerBar()
                        .padding(.horizontal, 10)
                }
                PixelTabBar(activeTab: $appState.activeTab)
            }

            if let toast = appState.toastMessage {
                VStack {
                    HStack(spacing: 8) {
                        KlimStatusLamp(state: appState.toastIsError ? .bad : .ok)
                        Text(toast.uppercased())
                            .font(.system(size: 11, weight: .heavy, design: .monospaced))
                            .foregroundColor(KlimPalette.text(scheme))
                    }
                    .pixelPanel(
                        raised: true,
                        accentBorder: !appState.toastIsError,
                        padding: 10,
                        notch: 3
                    )
                    .padding(.top, 8)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.easeOut(duration: 0.16), value: appState.toastMessage)
                .allowsHitTesting(false)
            }
        }
        .sheet(isPresented: $appState.showNowPlaying, onDismiss: { appState.flushPendingPresentation() }) {
            NowPlayingView()
                .environmentObject(appState)
        }
        .sheet(isPresented: $appState.showQueueSheet) {
            NavigationStack {
                QueueView()
                    .environmentObject(appState)
            }
        }
        .sheet(isPresented: $appState.showLyricsSheet, onDismiss: { appState.flushPendingPresentation() }) {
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
