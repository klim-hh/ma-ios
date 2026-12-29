import SwiftUI
import UIKit

struct ArtworkView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme
    let image: MAImage?
    var fallbackSymbol: String = "music.note"
    var size: CGFloat = 56
    var notch: CGFloat = 3

    @State private var loaded: UIImage?
    @State private var loadedKey: String = ""

    private var url: URL? {
        appState.client.resolveImageURL(image, size: Int(max(256, min(640, size * 3))))
    }

    var body: some View {
        ZStack {
            KlimPalette.raised(scheme)
            if let loaded {
                Image(uiImage: loaded)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: fallbackSymbol)
                    .font(.system(size: max(14, size * 0.34), weight: .semibold))
                    .foregroundColor(KlimPalette.muted(scheme))
            }
        }
        .frame(width: size, height: size)
        .clipShape(KlimNotchShape(notch: notch))
        .overlay(
            KlimNotchShape(notch: notch)
                .stroke(KlimPalette.line(scheme), lineWidth: 1)
        )
        .task(id: url?.absoluteString ?? "") {
            guard let targetURL = url else {
                loaded = nil
                loadedKey = ""
                return
            }
            let key = targetURL.absoluteString
            if key == loadedKey && loaded != nil { return }
            if let img = await appState.client.fetchImage(from: targetURL) {
                loaded = img
                loadedKey = key
            } else {
                loaded = nil
                loadedKey = key
            }
        }
    }
}
