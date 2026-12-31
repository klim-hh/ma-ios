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
        let target = Int(size * 3)
        let quantized = MAImage.quantizeImageSize(target)
        return appState.client.resolveImageURL(image, size: quantized)
    }

    var body: some View {
        ZStack {
            KlimPalette.raised(scheme)
            if let loaded {
                Image(uiImage: loaded)
                    .resizable()
                    .scaledToFill()
            } else {
                PixelSpriteView(
                    glyph: fallbackSymbol.contains("radio") ? .cassette : .vinyl,
                    size: max(20, size * 0.5),
                    primary: KlimPalette.lineStrong(scheme),
                    highlight: KlimPalette.soft(scheme),
                    accent: KlimPalette.accent
                )
            }
        }
        .frame(width: size, height: size)
        .clipShape(KlimNotchShape(notch: notch))
        .overlay(
            KlimNotchShape(notch: notch)
                .stroke(KlimPalette.lineStrong(scheme), lineWidth: 2)
        )
        .overlay(
            KlimNotchShape(notch: notch)
                .stroke(KlimPalette.ink.opacity(0.6), lineWidth: 1)
                .padding(1)
        )
        .background(
            KlimNotchShape(notch: notch)
                .fill(Color.black.opacity(scheme == .dark ? 0.65 : 0.22))
                .offset(x: 3, y: 3)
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
