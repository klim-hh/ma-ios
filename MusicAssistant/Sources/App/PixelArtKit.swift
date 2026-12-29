import SwiftUI
import UIKit

// MARK: - 16-Bit Pixel-Art Sprite Icons

enum PixelGlyph {
    case home
    case library
    case search
    case dsp
    case players
    case play
    case pause
    case next
    case prev
    case shuffle
    case repeatAll
    case heart
    case heartFull
    case speaker
    case mute
    case lyrics
    case stage
    case queue
    case settings
    case power
    case link
    case plus
    case trash
    case vinyl
    case cassette
    case sparkle
    case airplay

    /// 12×12 pixel art bitmaps:
    /// `.` empty, `#` primary fill, `H` highlight, `A` accent, `G` ok LED
    var rows: [String] {
        switch self {
        case .home:
            return [
                ".....HH.....",
                "....HHHH....",
                "...HH##HH...",
                "..HH####HH..",
                ".HH######HH.",
                "HH########HH",
                ".##########.",
                ".###AAAA###.",
                ".###A..A###.",
                ".###A..A###.",
                ".###A..A###.",
                ".##########.",
            ]
        case .library:
            return [
                ".HH..HH..AA.",
                ".##..##..AA.",
                ".##..##..AA.",
                ".##..##..AA.",
                ".##..##..#A.",
                ".##..##..##.",
                ".##..##..##.",
                ".##..##..##.",
                ".##..##..##.",
                ".##..##..##.",
                ".######..##.",
                ".######..##.",
            ]
        case .search:
            return [
                "...HHHHHH...",
                "..H######H..",
                ".H##....##H.",
                ".##.H....##.",
                ".##......##.",
                ".##......##.",
                ".H##....##H.",
                "..H######H..",
                "...HHHHH##..",
                "........###.",
                ".........#A.",
                "..........AA",
            ]
        case .dsp:
            return [
                ".##..##..##.",
                ".AA..##..##.",
                ".AA..##..##.",
                ".##..AA..##.",
                ".##..AA..##.",
                ".##..##..GG.",
                ".##..##..GG.",
                ".##..##..##.",
                ".##..##..##.",
                ".##..##..##.",
                ".##..##..##.",
                ".##..##..##.",
            ]
        case .players:
            return [
                ".HHHHHHHHHH.",
                ".##GGGGGG##.",
                ".##.####.##.",
                ".##.#AA#.##.",
                ".##.#AA#.##.",
                ".##.####.##.",
                ".##......##.",
                ".##..HH..##.",
                ".##.H##H.##.",
                ".##.#AA#.##.",
                ".##.H##H.##.",
                ".##########.",
            ]
        case .play:
            return [
                "..H#........",
                "..H###......",
                "..H#####....",
                "..H#######..",
                "..H########.",
                "..H#########",
                "..H#########",
                "..H########.",
                "..H#######..",
                "..H#####....",
                "..H###......",
                "..H#........",
            ]
        case .pause:
            return [
                "..HHH..HHH..",
                "..H##..H##..",
                "..H##..H##..",
                "..H##..H##..",
                "..H##..H##..",
                "..H##..H##..",
                "..H##..H##..",
                "..H##..H##..",
                "..H##..H##..",
                "..H##..H##..",
                "..H##..H##..",
                "..###..###..",
            ]
        case .next:
            return [
                ".H#......HH.",
                ".H###....##.",
                ".H#####..##.",
                ".H######.##.",
                ".H#######HH.",
                ".H########H.",
                ".H########H.",
                ".H#######HH.",
                ".H######.##.",
                ".H#####..##.",
                ".H###....##.",
                ".H#......##.",
            ]
        case .prev:
            return [
                ".HH......#H.",
                ".##....###H.",
                ".##..#####H.",
                ".##.######H.",
                ".HH#######H.",
                ".H########H.",
                ".H########H.",
                ".HH#######H.",
                ".##.######H.",
                ".##..#####H.",
                ".##....###H.",
                ".##......#H.",
            ]
        case .shuffle:
            return [
                ".........AA.",
                ".HHH...##AAA",
                "...##.##.AA.",
                "....###.....",
                ".....#......",
                "....###.....",
                "...##.##....",
                ".HHH...##GG.",
                ".........GGG",
                ".........GG.",
                "............",
                "............",
            ]
        case .repeatAll:
            return [
                "........AA..",
                "..HHHHHHHH..",
                ".##......AA.",
                ".##......##.",
                ".##......##.",
                ".##......##.",
                ".##......##.",
                ".GG......##.",
                "..########..",
                "..GG........",
                "............",
                "............",
            ]
        case .heart:
            return [
                "............",
                "..HH...HH...",
                ".H##H.H##H..",
                ".#...#...#..",
                ".#.......#..",
                ".#.......#..",
                "..#.....#...",
                "...#...#....",
                "....#.#.....",
                ".....#......",
                "............",
                "............",
            ]
        case .heartFull:
            return [
                "............",
                "..HH...HH...",
                ".HAAH.HAAH..",
                ".AAAAAAAAA..",
                ".AAAAAAAAA..",
                ".AAAAAAAAA..",
                "..AAAAAAA...",
                "...AAAAA....",
                "....AAA.....",
                ".....A......",
                "............",
                "............",
            ]
        case .speaker:
            return [
                "......#.....",
                ".....##..A..",
                "...####...A.",
                ".HH####.A.A.",
                ".######..AA.",
                ".######..AA.",
                ".######.A.A.",
                ".######...A.",
                "...####..A..",
                ".....##.....",
                "......#.....",
                "............",
            ]
        case .mute:
            return [
                "......#.....",
                ".....##.A..A",
                "...####..AA.",
                ".HH####..AA.",
                ".######.A..A",
                ".######.....",
                ".######.A..A",
                ".######..AA.",
                "...####..AA.",
                ".....##.A..A",
                "......#.....",
                "............",
            ]
        case .lyrics:
            return [
                ".HHHHHHHHHH.",
                ".##......##.",
                ".##.AAAA.##.",
                ".##......##.",
                ".##.####.##.",
                ".##......##.",
                ".##.GG##.##.",
                ".##......##.",
                ".##.####.##.",
                ".##......##.",
                ".##......##.",
                ".##########.",
            ]
        case .stage:
            return [
                ".....AA.....",
                ".HHHHHHHHHH.",
                "##........##",
                "##.GG..AA.##",
                "##..AAAA..##",
                "##.AAAAAA.##",
                "##..AAAA..##",
                "##.AA..GG.##",
                "##........##",
                ".##########.",
                "....####....",
                "..########..",
            ]
        case .queue:
            return [
                "............",
                ".AA.HHHHHHH.",
                ".AA.........",
                ".##.#######.",
                "............",
                ".##.#######.",
                "............",
                ".##.#######.",
                "............",
                ".GG.#######.",
                "............",
                "............",
            ]
        case .settings:
            return [
                "....####....",
                ".#..#HH#..#.",
                ".####AA####.",
                "..##AAAA##..",
                "###AA..AA###",
                "###A....A###",
                "###A....A###",
                "###AA..AA###",
                "..##AAAA##..",
                ".####AA####.",
                ".#..####..#.",
                "....####....",
            ]
        case .power:
            return [
                ".....AA.....",
                ".....AA.....",
                "..H..AA..H..",
                ".##..AA..##.",
                ".#...AA...#.",
                ".#........#.",
                ".#........#.",
                ".##......##.",
                "..########..",
                "...######...",
                "............",
                "............",
            ]
        case .link:
            return [
                "............",
                "..HHHH......",
                ".##..##.....",
                ".##..##.....",
                "..HHAAAAHH..",
                "....####.##.",
                "....##...##.",
                ".....##..##.",
                "......####..",
                "............",
                "............",
                "............",
            ]
        case .plus:
            return [
                "............",
                ".....HH.....",
                ".....##.....",
                ".....##.....",
                ".....##.....",
                ".HHH####HHH.",
                ".###AAAA###.",
                ".....##.....",
                ".....##.....",
                ".....##.....",
                ".....##.....",
                "............",
            ]
        case .trash:
            return [
                "....####....",
                ".HHHHHHHHHH.",
                "..##.##.##..",
                "..##.##.##..",
                "..##.##.##..",
                "..##.##.##..",
                "..##.##.##..",
                "..##.##.##..",
                "..##.##.##..",
                "..########..",
                "...######...",
                "............",
            ]
        case .vinyl:
            return [
                "...HHHHHH...",
                "..H######H..",
                ".H##....##H.",
                ".##.####.##.",
                "###.#AA#.###",
                "###.A..A.###",
                "###.A..A.###",
                "###.#AA#.###",
                ".##.####.##.",
                ".H##....##H.",
                "..H######H..",
                "...######...",
            ]
        case .cassette:
            return [
                "............",
                ".HHHHHHHHHH.",
                "##AAAAAAAA##",
                "##.##..##.##",
                "##.#H..H#.##",
                "##.##..##.##",
                "##.######.##",
                "##..####..##",
                "##.#.##.#.##",
                ".##########.",
                "............",
                "............",
            ]
        case .sparkle:
            return [
                ".....AA.....",
                ".....AA.....",
                "....AAAA....",
                "..H.AAAA.H..",
                ".HHHAAAAHHH.",
                "AAAAAAAAAAAA",
                "AAAAAAAAAAAA",
                ".HHHAAAAHHH.",
                "..H.AAAA.H..",
                "....AAAA....",
                ".....GG.....",
                ".....GG.....",
            ]
        case .airplay:
            return [
                ".HHHHHHHHHH.",
                "##........##",
                "##........##",
                "##...HH...##",
                "##..####..##",
                "##.######.##",
                "##..AAAA..##",
                "...AAAAAA...",
                "..AAAAAAAA..",
                ".AAAAAAAAAA.",
                "............",
                "............",
            ]
        }
    }
}

struct PixelSpriteView: View {
    let glyph: PixelGlyph
    var size: CGFloat = 20
    var primary: Color = Color(hex: 0xF3F1EC)
    var highlight: Color = Color.white
    var accent: Color = KlimPalette.accent
    var led: Color = KlimPalette.okDark

    var body: some View {
        Canvas { ctx, canvasSize in
            let grid = glyph.rows
            let rowCount = grid.count
            guard rowCount > 0 else { return }
            let colCount = grid[0].count
            let pxW = canvasSize.width / CGFloat(colCount)
            let pxH = canvasSize.height / CGFloat(rowCount)
            for (r, row) in grid.enumerated() {
                for (c, ch) in row.enumerated() {
                    let color: Color?
                    switch ch {
                    case "#": color = primary
                    case "H": color = highlight
                    case "A": color = accent
                    case "G": color = led
                    default: color = nil
                    }
                    if let color {
                        // Tiny overdraw avoids sub-pixel hairline gaps on Retina displays.
                        let rect = CGRect(
                            x: floor(CGFloat(c) * pxW),
                            y: floor(CGFloat(r) * pxH),
                            width: ceil(pxW) + 0.25,
                            height: ceil(pxH) + 0.25
                        )
                        ctx.fill(Path(rect), with: .color(color))
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .drawingGroup(opaque: false)
    }
}

// MARK: - 16-Bit Pixel Workshop Background (Grid + Subtle Dither + Scanlines)

struct PixelWorkshopBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            KlimPalette.bg(scheme)
            Canvas { ctx, size in
                let isDark = scheme == .dark
                let gridCol = isDark ? Color.white.opacity(0.032) : Color.black.opacity(0.04)
                let scanCol = isDark ? Color.black.opacity(0.18) : Color.black.opacity(0.025)
                let dotCol = isDark ? Color(hex: 0xFF6B1A, opacity: 0.045) : Color(hex: 0xFF6B1A, opacity: 0.05)

                let step: CGFloat = 16
                var x: CGFloat = 0
                while x < size.width {
                    ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(gridCol))
                    x += step
                }
                var y: CGFloat = 0
                while y < size.height {
                    ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(gridCol))
                    y += step
                }
                // Crosshair accent pixels every 64pt
                var py: CGFloat = 32
                while py < size.height {
                    var px: CGFloat = 32
                    while px < size.width {
                        ctx.fill(Path(CGRect(x: px - 1, y: py - 1, width: 2, height: 2)), with: .color(dotCol))
                        px += 64
                    }
                    py += 64
                }
                // Subtle CRT scanlines
                var sy: CGFloat = 0
                while sy < size.height {
                    ctx.fill(Path(CGRect(x: 0, y: sy, width: size.width, height: 1)), with: .color(scanCol))
                    sy += 4
                }
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - 16-Bit Bevel Pixel Panel with Hard Drop Shadow & Optional Corner Rivets

struct PixelPanelModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var raised: Bool = false
    var accentBorder: Bool = false
    var rivets: Bool = false
    var padding: CGFloat = 12
    var notch: CGFloat = 4

    func body(content: Content) -> some View {
        let isDark = scheme == .dark
        let fillCol = raised ? KlimPalette.raised(scheme) : KlimPalette.surface(scheme)
        let borderCol = accentBorder ? KlimPalette.accent : KlimPalette.lineStrong(scheme)
        let hiCol = isDark ? Color.white.opacity(accentBorder ? 0.25 : 0.10) : Color.white.opacity(0.65)
        let loCol = isDark ? Color.black.opacity(0.45) : Color.black.opacity(0.14)
        let shadowCol = isDark ? Color.black.opacity(0.72) : Color(hex: 0x14161F, opacity: 0.22)

        content
            .padding(padding)
            .background(
                ZStack {
                    fillCol
                    // Top & Left pixel bevel highlight
                    VStack {
                        Rectangle().fill(hiCol).frame(height: 2)
                        Spacer()
                        Rectangle().fill(loCol).frame(height: 2)
                    }
                    HStack {
                        Rectangle().fill(hiCol).frame(width: 2)
                        Spacer()
                        Rectangle().fill(loCol).frame(width: 2)
                    }
                }
            )
            .overlay {
                if rivets {
                    PixelRivetsOverlay(isDark: isDark)
                }
            }
            .clipShape(KlimNotchShape(notch: notch))
            .overlay(
                KlimNotchShape(notch: notch)
                    .stroke(borderCol, lineWidth: accentBorder ? 2 : 1.5)
            )
            .background(
                KlimNotchShape(notch: notch)
                    .fill(shadowCol)
                    .offset(x: 4, y: 4)
            )
    }
}

private struct PixelRivetsOverlay: View {
    let isDark: Bool
    var body: some View {
        let outer = isDark ? Color(hex: 0x3A4056) : Color(hex: 0x9C9586)
        let hi = isDark ? Color(hex: 0x848BA2) : Color(hex: 0xF5F1E8)
        GeometryReader { geo in
            let pts: [CGPoint] = [
                CGPoint(x: 7, y: 7),
                CGPoint(x: geo.size.width - 11, y: 7),
                CGPoint(x: 7, y: geo.size.height - 11),
                CGPoint(x: geo.size.width - 11, y: geo.size.height - 11),
            ]
            ForEach(0..<pts.count, id: \.self) { i in
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(outer).frame(width: 4, height: 4)
                    Rectangle().fill(hi).frame(width: 2, height: 2)
                }
                .position(x: pts[i].x + 2, y: pts[i].y + 2)
            }
        }
        .allowsHitTesting(false)
    }
}

extension View {
    func pixelPanel(
        raised: Bool = false,
        accentBorder: Bool = false,
        rivets: Bool = false,
        padding: CGFloat = 12,
        notch: CGFloat = 4
    ) -> some View {
        modifier(PixelPanelModifier(raised: raised, accentBorder: accentBorder, rivets: rivets, padding: padding, notch: notch))
    }
}

// MARK: - Segmented Pixel Progress Bar

struct PixelProgressBar: View {
    @Environment(\.colorScheme) private var scheme
    let progress: Double
    var segments: Int = 24
    var height: CGFloat = 8
    var fillColor: Color = KlimPalette.accent
    var headColor: Color = Color(hex: 0xF3F1EC)

    var body: some View {
        Canvas { ctx, size in
            let clamped = max(0, min(1, progress))
            let totalGap = CGFloat(max(0, segments - 1)) * 2
            let segW = max(2, (size.width - totalGap) / CGFloat(segments))
            let activeCount = Int((clamped * Double(segments)).rounded(.up))
            for i in 0..<segments {
                let x = CGFloat(i) * (segW + 2)
                let rect = CGRect(x: x, y: 0, width: segW, height: size.height)
                if i < activeCount && clamped > 0 {
                    let isHead = i == activeCount - 1
                    ctx.fill(Path(rect), with: .color(isHead ? headColor : fillColor))
                    if !isHead {
                        ctx.fill(
                            Path(CGRect(x: x, y: 0, width: segW, height: max(1, size.height * 0.35))),
                            with: .color(Color.white.opacity(0.28))
                        )
                    }
                } else {
                    ctx.fill(Path(rect), with: .color(KlimPalette.line(scheme)))
                }
            }
        }
        .frame(height: height)
    }
}

// MARK: - 16-Bit Pixel Hardware Slider (Safe Inside Vertical ScrollViews)

struct PixelSlider: View {
    @Environment(\.colorScheme) private var scheme
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double? = nil
    var tint: Color = KlimPalette.accent
    var onEditingChanged: ((Bool) -> Void)? = nil

    @State private var isDragging = false

    private var normalized: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return max(0, min(1, (value - range.lowerBound) / span))
    }

    var body: some View {
        GeometryReader { geo in
            let trackW = max(1, geo.size.width)
            let capW: CGFloat = 16
            let usableW = max(1, trackW - capW)
            let capX = usableW * CGFloat(normalized)

            ZStack(alignment: .leading) {
                // Recessed pixel track
                ZStack(alignment: .leading) {
                    Rectangle().fill(KlimPalette.bg(scheme))
                    // Tick marks
                    HStack(spacing: 0) {
                        ForEach(0..<11, id: \.self) { idx in
                            if idx > 0 { Spacer(minLength: 0) }
                            Rectangle()
                                .fill(KlimPalette.lineStrong(scheme).opacity(idx == 5 ? 0.9 : 0.45))
                                .frame(width: 1, height: idx == 5 ? 10 : 6)
                        }
                    }
                    .padding(.horizontal, 4)
                    // Segmented LED fill
                    PixelProgressBar(progress: normalized, segments: 20, height: 8, fillColor: tint, headColor: tint)
                        .padding(.horizontal, 2)
                }
                .frame(height: 14)
                .overlay(Rectangle().stroke(KlimPalette.lineStrong(scheme), lineWidth: 1.5))

                // Chunky 16-bit hardware fader cap
                ZStack {
                    Rectangle()
                        .fill(Color.black.opacity(0.65))
                        .frame(width: capW, height: 22)
                        .offset(x: 2, y: 2)
                    Rectangle()
                        .fill(isDragging ? KlimPalette.accentHover : KlimPalette.text(scheme))
                        .frame(width: capW, height: 22)
                    Rectangle()
                        .stroke(KlimPalette.ink, lineWidth: 1.5)
                        .frame(width: capW, height: 22)
                    // Vertical fader grip line
                    Rectangle()
                        .fill(isDragging ? KlimPalette.ink : tint)
                        .frame(width: 2, height: 12)
                }
                .offset(x: capX)
            }
            .frame(height: 30)
            .contentShape(Rectangle())
            .overlay(
                PixelSliderPanOverlay(
                    value: $value,
                    range: range,
                    step: step,
                    capWidth: capW,
                    isDragging: $isDragging,
                    onEditingChanged: onEditingChanged
                )
            )
        }
        .frame(height: 30)
    }
}

private struct PixelSliderPanOverlay: UIViewRepresentable {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double?
    let capWidth: CGFloat
    @Binding var isDragging: Bool
    let onEditingChanged: ((Bool) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = true
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = true
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: PixelSliderPanOverlay
        private var dragStartedOnCap = false
        private var dragStartValue: Double = 0

        init(parent: PixelSliderPanOverlay) {
            self.parent = parent
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let view = pan.view else { return false }
            let trackW = view.bounds.width
            guard trackW > 0 else { return false }
            let span = parent.range.upperBound - parent.range.lowerBound
            guard span > 0 else { return false }

            let vel = pan.velocity(in: view)
            let loc = pan.location(in: view)
            let usableW = max(1, trackW - parent.capWidth)
            let norm = max(0, min(1, (parent.value - parent.range.lowerBound) / span))
            let capCenterX = parent.capWidth * 0.5 + usableW * CGFloat(norm)
            let startedOnCap = abs(loc.x - capCenterX) <= 28

            let shouldBegin: Bool
            if startedOnCap {
                shouldBegin = abs(vel.x) > abs(vel.y) * 1.15 && abs(vel.x) > 10
            } else {
                shouldBegin = abs(vel.x) > abs(vel.y) * 1.5 && abs(vel.x) > 20
            }

            if shouldBegin {
                dragStartedOnCap = startedOnCap
                dragStartValue = parent.value
            }
            return shouldBegin
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }

        @objc func handlePan(_ pan: UIPanGestureRecognizer) {
            guard let view = pan.view else { return }
            let trackW = max(1, view.bounds.width)
            let usableW = max(1, trackW - parent.capWidth)
            let span = parent.range.upperBound - parent.range.lowerBound
            guard span > 0 else { return }

            switch pan.state {
            case .began:
                parent.isDragging = true
                Haptics.selection()
                parent.onEditingChanged?(true)
            case .changed:
                var next: Double
                if dragStartedOnCap {
                    let loc = pan.location(in: view)
                    let ratio = max(0, min(1, Double((loc.x - parent.capWidth * 0.5) / usableW)))
                    next = parent.range.lowerBound + ratio * span
                } else {
                    let tx = pan.translation(in: view).x
                    next = dragStartValue + Double(tx / usableW) * span
                }
                if let step = parent.step, step > 0 {
                    next = (next / step).rounded() * step
                }
                parent.value = max(parent.range.lowerBound, min(parent.range.upperBound, next))
            case .ended, .cancelled, .failed:
                parent.isDragging = false
                parent.onEditingChanged?(false)
            default:
                break
            }
        }
    }
}

// MARK: - 16-Bit Pixel Hardware Toggle Switch

struct PixelToggle: View {
    @Environment(\.colorScheme) private var scheme
    @Binding var isOn: Bool
    var onLabel: String = "ON"
    var offLabel: String = "OFF"

    var body: some View {
        Button {
            Haptics.selection()
            withAnimation(.linear(duration: 0.08)) { isOn.toggle() }
        } label: {
            HStack(spacing: 4) {
                if isOn {
                    Text(onLabel)
                        .font(.system(size: 9, weight: .heavy, design: .monospaced))
                        .foregroundColor(KlimPalette.ok(scheme))
                        .padding(.leading, 5)
                    Spacer(minLength: 2)
                    ZStack {
                        Rectangle()
                            .fill(KlimPalette.ok(scheme))
                            .frame(width: 20, height: 18)
                        Rectangle()
                            .fill(Color.white.opacity(0.45))
                            .frame(width: 14, height: 3)
                            .offset(y: -5)
                    }
                    .padding(2)
                } else {
                    Rectangle()
                        .fill(KlimPalette.lineStrong(scheme))
                        .frame(width: 20, height: 18)
                        .padding(2)
                    Spacer(minLength: 2)
                    Text(offLabel)
                        .font(.system(size: 9, weight: .heavy, design: .monospaced))
                        .foregroundColor(KlimPalette.muted(scheme))
                        .padding(.trailing, 4)
                }
            }
            .frame(width: 58, height: 24)
            .background(KlimPalette.bg(scheme))
            .overlay(
                Rectangle()
                    .stroke(isOn ? KlimPalette.ok(scheme) : KlimPalette.lineStrong(scheme), lineWidth: 1.5)
            )
            .background(
                Rectangle()
                    .fill(Color.black.opacity(0.5))
                    .offset(x: 2, y: 2)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 16-Bit Pixel Segmented Control

struct PixelSegmentedControl<T: Identifiable & Hashable>: View {
    @Environment(\.colorScheme) private var scheme
    let options: [T]
    @Binding var selection: T
    let title: (T) -> String

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options) { opt in
                let active = selection == opt
                Button {
                    Haptics.selection()
                    selection = opt
                } label: {
                    Text(title(opt).uppercased())
                        .font(.system(size: 10, weight: .heavy, design: .monospaced))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundColor(active ? KlimPalette.ink : KlimPalette.soft(scheme))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 4)
                        .background(
                            ZStack {
                                active ? KlimPalette.accent : KlimPalette.raised(scheme)
                                VStack {
                                    Rectangle()
                                        .fill(Color.white.opacity(active ? 0.35 : 0.08))
                                        .frame(height: 2)
                                    Spacer()
                                }
                            }
                        )
                        .overlay(
                            Rectangle()
                                .stroke(active ? KlimPalette.accentHover : KlimPalette.lineStrong(scheme), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(KlimPalette.bg(scheme))
        .overlay(Rectangle().stroke(KlimPalette.lineStrong(scheme), lineWidth: 1.5))
    }
}

// MARK: - Custom 16-Bit Pixel Bottom Tab Bar

struct PixelTabBar: View {
    @Environment(\.colorScheme) private var scheme
    @Binding var activeTab: MainTab

    private func glyph(for tab: MainTab) -> PixelGlyph {
        switch tab {
        case .home: return .home
        case .library: return .library
        case .search: return .search
        case .dsp: return .dsp
        case .players: return .players
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(MainTab.allCases) { tab in
                let active = activeTab == tab
                Button {
                    Haptics.selection()
                    activeTab = tab
                } label: {
                    VStack(spacing: 3) {
                        PixelSpriteView(
                            glyph: glyph(for: tab),
                            size: 20,
                            primary: active ? KlimPalette.ink : KlimPalette.soft(scheme),
                            highlight: active ? Color.white : KlimPalette.text(scheme),
                            accent: active ? KlimPalette.ink : KlimPalette.accent,
                            led: active ? Color(hex: 0x0A0B10) : KlimPalette.ok(scheme)
                        )
                        Text(tab.title.uppercased())
                            .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                            .padding(.horizontal, 2)
                            .foregroundColor(active ? KlimPalette.ink : KlimPalette.muted(scheme))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        ZStack {
                            active ? KlimPalette.accent : KlimPalette.raised(scheme)
                            VStack {
                                Rectangle()
                                    .fill(Color.white.opacity(active ? 0.35 : 0.08))
                                    .frame(height: 2)
                                Spacer()
                                Rectangle()
                                    .fill(Color.black.opacity(active ? 0.25 : 0.35))
                                    .frame(height: 2)
                            }
                        }
                    )
                    .clipShape(KlimNotchShape(notch: 2))
                    .overlay(
                        KlimNotchShape(notch: 2)
                            .stroke(active ? KlimPalette.accentHover : KlimPalette.line(scheme), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 6)
        .padding(.top, 6)
        .padding(.bottom, 6)
        .background(KlimPalette.surface(scheme))
        .overlay(alignment: .top) {
            Rectangle().fill(KlimPalette.lineStrong(scheme)).frame(height: 2)
        }
    }
}

// MARK: - Animated 16-Bit Pixel Vinyl Disc

struct PixelVinylDisc: View {
    let isPlaying: Bool
    var size: CGFloat = 156

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !isPlaying)) { ctx in
            let angle = isPlaying ? (ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3.0) / 3.0) * 360.0 : 0.0
            Canvas { c, s in
                let grid = 24
                let px = s.width / CGFloat(grid)
                let half = Double(grid - 1) / 2.0
                for y in 0..<grid {
                    for x in 0..<grid {
                        let dx = Double(x) - half
                        let dy = Double(y) - half
                        let r = sqrt(dx * dx + dy * dy)
                        if r > 11.4 { continue }
                        let ang = (atan2(dy, dx) * 180.0 / .pi + 360.0 - angle).truncatingRemainder(dividingBy: 360.0)
                        let col: Color
                        if r < 1.3 {
                            col = Color(hex: 0x0A0B10)
                        } else if r < 4.2 {
                            col = (r > 2.9 && r < 3.6) ? Color(hex: 0xFFB347) : KlimPalette.accent
                        } else if (ang > 20 && ang < 50) || (ang > 200 && ang < 230) {
                            col = Color(hex: 0x3D4357)
                        } else if Int(r.rounded()) % 2 == 0 {
                            col = Color(hex: 0x161924)
                        } else {
                            col = Color(hex: 0x222634)
                        }
                        c.fill(
                            Path(CGRect(x: floor(CGFloat(x) * px), y: floor(CGFloat(y) * px), width: ceil(px) + 0.25, height: ceil(px) + 0.25)),
                            with: .color(col)
                        )
                    }
                }
            }
            .frame(width: size, height: size)
        }
    }
}
