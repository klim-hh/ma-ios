import SwiftUI
import UIKit
import WebKit

struct LyricsStageFullScreenView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color(hex: 0x0A0B10).ignoresSafeArea()
            LyricsStageWebView(onClose: {
                dismiss()
            })
            .ignoresSafeArea()
        }
        .statusBarHidden(true)
    }
}

/// Hosts the offline bundled 59-effect animated lyrics stage (`Resources/LyricsStage/index.html`)
/// inside WKWebView with a safe JSON bridge for live Music Assistant state & multi-source lyrics.
struct LyricsStageWebView: UIViewRepresentable {
    @EnvironmentObject private var appState: AppState
    var onClose: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(appState: appState, onClose: onClose)
    }

    func makeUIView(context: Context) -> WKWebView {
        let contentController = WKUserContentController()
        contentController.add(context.coordinator, name: "maLyrics")

        let config = WKWebViewConfiguration()
        config.userContentController = contentController
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.039, green: 0.043, blue: 0.063, alpha: 1.0)
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.navigationDelegate = context.coordinator

        context.coordinator.webView = webView

        if let indexURL = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "LyricsStage") {
            let folderURL = indexURL.deletingLastPathComponent()
            webView.loadFileURL(indexURL, allowingReadAccessTo: folderURL)
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.appState = appState
        context.coordinator.pushUpdatesIfNeeded()
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.stopTimer()
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "maLyrics")
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var appState: AppState
        let onClose: () -> Void
        weak var webView: WKWebView?
        private var isReady = false
        private var lastLyricsKey = ""
        private var lastLyricsSource = ""
        private var lastLyricsLineCount = -1
        private var lastCoverLength = 0
        private var syncTimer: Timer?

        init(appState: AppState, onClose: @escaping () -> Void) {
            self.appState = appState
            self.onClose = onClose
            super.init()
            self.syncTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.pushStateOnly()
                }
            }
        }

        func stopTimer() {
            syncTimer?.invalidate()
            syncTimer = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // Fallback ready mark in case postMessage fires early/late.
            isReady = true
            pushInitialPrefs()
            pushUpdatesIfNeeded(force: true)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }
            switch type {
            case "ready":
                isReady = true
                pushInitialPrefs()
                pushUpdatesIfNeeded(force: true)
            case "close":
                onClose()
            case "needLyrics":
                Task { await appState.reloadLyrics(force: false) }
            case "prefs":
                if let p = body["prefs"] as? [String: Any] {
                    if let off = (p["offset"] as? NSNumber)?.doubleValue {
                        appState.lyricsOffset = off
                    }
                    if let st = p["style"] as? String {
                        appState.defaultLyricsStyle = st
                    }
                }
            default:
                break
            }
        }

        private func pushInitialPrefs() {
            evalCall("window.__maStage?.setPrefs", payload: [
                "style": appState.defaultLyricsStyle,
                "offset": appState.lyricsOffset,
            ])
        }

        func pushUpdatesIfNeeded(force: Bool = false) {
            guard isReady else { return }
            pushStateOnly()

            let songId = appState.currentTrackKey
            guard !songId.isEmpty else { return }
            let lyr = appState.currentLyrics
            let changed = force
                || songId != lastLyricsKey
                || lyr.source != lastLyricsSource
                || lyr.lines.count != lastLyricsLineCount
            if changed && (lyr.found || !appState.isLoadingLyrics) {
                lastLyricsKey = songId
                lastLyricsSource = lyr.source
                lastLyricsLineCount = lyr.lines.count
                evalCall("window.__maStage?.pushLyrics", payload: lyr.toStagePayload(songId: songId))
            }
        }

        private func pushStateOnly() {
            guard isReady else { return }
            guard let item = appState.currentItem else {
                evalCall("window.__maStage?.pushState", payload: [:])
                return
            }
            let cover = appState.currentCoverDataURL
            let includeCover = cover.count != lastCoverLength || cover.isEmpty
            lastCoverLength = cover.count
            var payload: [String: Any] = [
                "id": appState.currentTrackKey,
                "title": item.displayTitle,
                "artist": item.displayArtist,
                "album": item.displayAlbum,
                "duration": item.displayDuration,
                "position": appState.currentElapsedTime(),
                "playing": appState.isPlaying,
                "speed": 1.0,
            ]
            if includeCover && !cover.isEmpty {
                payload["cover"] = cover
            }
            evalCall("window.__maStage?.pushState", payload: payload)
        }

        private func evalCall(_ fnExpr: String, payload: [String: Any]) {
            guard let webView,
                  let data = try? JSONSerialization.data(withJSONObject: payload),
                  let json = String(data: data, encoding: .utf8) else {
                return
            }
            webView.evaluateJavaScript("\(fnExpr)(\(json));", completionHandler: nil)
        }
    }
}
