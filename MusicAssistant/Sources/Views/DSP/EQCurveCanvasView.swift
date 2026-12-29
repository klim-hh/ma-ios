import SwiftUI
import UIKit

struct EQCurveCanvasView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        EQCurveContentView(rta: appState.rtaService)
    }
}

private struct EQCurveContentView: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject var rta: RTAService
    @Environment(\.colorScheme) private var scheme

    @State private var selectedBandIndex = 0
    @State private var showRTA = true

    private var bands: [ParametricEQBand] {
        appState.dspConfig?.eqBands ?? ParametricEQBand.defaultBands
    }

    private var preamp: Double {
        appState.dspConfig?.eqPreamp ?? 0
    }

    private var safeIndex: Int {
        min(max(0, selectedBandIndex), max(0, bands.count - 1))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            rtaHeaderRow
            eqCanvasCard
            bandPillsRow
            selectedBandEditor
            preampAndActions
        }
    }

    private var rtaHeaderRow: some View {
        HStack(spacing: 10) {
            KlimStatusLamp(state: rta.isBeatFlash ? .warn : (rta.isConnected ? .ok : .idle), size: 9)
            Text(rta.statusText.uppercased())
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundColor(KlimPalette.soft(scheme))
            Spacer()
            Text(String(format: "RMS %+.0f dB · PK %+.0f dB", rta.rmsDB, rta.peakDB))
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(KlimPalette.muted(scheme))
            Button(showRTA ? "RTA AN" : "RTA AUS") {
                showRTA.toggle()
            }
            .buttonStyle(KlimSecondaryButtonStyle(active: showRTA, compact: true))
        }
    }

    private var eqCanvasCard: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Canvas { ctx, size in
                    drawGrid(ctx: &ctx, size: size)
                    if showRTA {
                        drawRTA(ctx: &ctx, size: size)
                    }
                    drawSelectedBandCurve(ctx: &ctx, size: size)
                    drawTotalEQCurve(ctx: &ctx, size: size)
                    drawBandNodes(ctx: &ctx, size: size)
                }
                .contentShape(Rectangle())
                .overlay(
                    EQCanvasTouchOverlay(
                        nodePositions: bands.map { band in
                            CGPoint(
                                x: CGFloat(BiquadMath.freqToNormalized(band.frequency)) * w,
                                y: dbToY(band.type.hasGain ? band.gain : 0, height: h)
                            )
                        },
                        hitRadius: 34,
                        onSelectBand: { idx in
                            selectedBandIndex = idx
                        },
                        onMoveBand: { idx, loc in
                            moveBand(index: idx, location: loc, size: CGSize(width: w, height: h))
                        }
                    )
                )
            }
        }
        .frame(height: 230)
        .background(KlimPalette.bg(scheme))
        .clipShape(KlimNotchShape(notch: 4))
        .overlay(KlimNotchShape(notch: 4).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))
    }

    private func drawGrid(ctx: inout GraphicsContext, size: CGSize) {
        let freqs: [Double] = [50, 100, 250, 500, 1000, 2000, 5000, 10000]
        let gridCol = Color.white.opacity(scheme == .dark ? 0.08 : 0.14)
        for f in freqs {
            let x = BiquadMath.freqToNormalized(f) * size.width
            var p = Path()
            p.move(to: CGPoint(x: x, y: 0))
            p.addLine(to: CGPoint(x: x, y: size.height))
            ctx.stroke(p, with: .color(gridCol), lineWidth: 1)
            let label = f >= 1000 ? "\(Int(f / 1000))k" : "\(Int(f))"
            ctx.draw(
                Text(label).font(.system(size: 8, design: .monospaced)).foregroundColor(KlimPalette.muted(scheme)),
                at: CGPoint(x: x, y: size.height - 8)
            )
        }
        for db in [-12.0, -6.0, 0.0, 6.0, 12.0] {
            let y = dbToY(db, height: size.height)
            var p = Path()
            p.move(to: CGPoint(x: 0, y: y))
            p.addLine(to: CGPoint(x: size.width, y: y))
            let col = db == 0 ? KlimPalette.lineStrong(scheme) : gridCol
            ctx.stroke(p, with: .color(col), lineWidth: db == 0 ? 1.2 : 1)
        }
    }

    private func drawRTA(ctx: inout GraphicsContext, size: CGSize) {
        let bins = rta.bins
        let peaks = rta.peakBins
        let count = bins.count
        guard count > 0 else { return }
        let barW = size.width / CGFloat(count)
        let blockH: CGFloat = 5
        let blockGap: CGFloat = 2
        let rows = Int(size.height / (blockH + blockGap))

        // Blocky 16-bit LED spectrum columns
        for i in 0..<count {
            let norm = max(0.0, min(1.0, Double((bins[i] + 84.0) / 84.0)))
            let litRows = Int((norm * Double(rows)).rounded())
            let x = CGFloat(i) * barW + 0.5
            let w = max(1.5, barW - 1.5)
            for row in 0..<litRows {
                let y = size.height - CGFloat(row + 1) * (blockH + blockGap)
                let frac = Double(row) / Double(max(1, rows))
                let col: Color = frac > 0.85
                    ? KlimPalette.bad(scheme).opacity(0.65)
                    : (frac > 0.65 ? KlimPalette.warn(scheme).opacity(0.55) : KlimPalette.accent.opacity(0.42))
                ctx.fill(Path(CGRect(x: x, y: y, width: w, height: blockH)), with: .color(col))
            }
            let pNorm = max(0.0, min(1.0, Double((peaks[i] + 84.0) / 84.0)))
            let pRow = max(0, min(rows - 1, Int((pNorm * Double(rows)).rounded())))
            let py = size.height - CGFloat(pRow + 1) * (blockH + blockGap)
            ctx.fill(Path(CGRect(x: x, y: py, width: w, height: 3)), with: .color(KlimPalette.ok(scheme).opacity(0.85)))
        }
    }

    private func drawSelectedBandCurve(ctx: inout GraphicsContext, size: CGSize) {
        guard bands.indices.contains(safeIndex) else { return }
        let band = bands[safeIndex]
        guard band.enabled else { return }
        let col = KlimPalette.bandColor(index: safeIndex, total: bands.count)
        var path = Path()
        let steps = 110
        for s in 0...steps {
            let t = Double(s) / Double(steps)
            let f = BiquadMath.normalizedToFreq(t)
            let g = BiquadMath.bandGainDB(band: band, at: f)
            let pt = CGPoint(x: t * size.width, y: dbToY(g, height: size.height))
            if s == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        ctx.stroke(path, with: .color(col.opacity(0.5)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
    }

    private func drawTotalEQCurve(ctx: inout GraphicsContext, size: CGSize) {
        var line = Path()
        var fill = Path()
        let zeroY = dbToY(0, height: size.height)
        let steps = 128
        for s in 0...steps {
            let t = Double(s) / Double(steps)
            let f = BiquadMath.normalizedToFreq(t)
            let g = BiquadMath.totalGainDB(bands: bands, preamp: preamp, at: f)
            let pt = CGPoint(x: t * size.width, y: dbToY(g, height: size.height))
            if s == 0 {
                line.move(to: pt)
                fill.move(to: CGPoint(x: pt.x, y: zeroY))
                fill.addLine(to: pt)
            } else {
                line.addLine(to: pt)
                fill.addLine(to: pt)
            }
        }
        fill.addLine(to: CGPoint(x: size.width, y: zeroY))
        fill.closeSubpath()
        ctx.fill(fill, with: .color(KlimPalette.accent.opacity(0.16)))
        ctx.stroke(line, with: .color(KlimPalette.accent), lineWidth: 2.5)
    }

    private func drawBandNodes(ctx: inout GraphicsContext, size: CGSize) {
        for (idx, band) in bands.enumerated() {
            let x = BiquadMath.freqToNormalized(band.frequency) * size.width
            let y = dbToY(band.type.hasGain ? band.gain : 0, height: size.height)
            let isSel = idx == safeIndex
            let r: CGFloat = isSel ? 10 : 7
            let col = KlimPalette.bandColor(index: idx, total: bands.count)
            let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
            ctx.fill(Path(rect), with: .color(band.enabled ? col : KlimPalette.lineStrong(scheme)))
            ctx.stroke(Path(rect), with: .color(isSel ? .white : KlimPalette.ink), lineWidth: isSel ? 2 : 1)
        }
    }

    private func dbToY(_ db: Double, height: CGFloat) -> CGFloat {
        let clamped = max(-15.0, min(15.0, db))
        return CGFloat((15.0 - clamped) / 30.0) * height
    }

    private func yToDB(_ y: CGFloat, height: CGFloat) -> Double {
        let norm = max(0.0, min(1.0, Double(y / max(1, height))))
        return 15.0 - norm * 30.0
    }

    private func moveBand(index idx: Int, location: CGPoint, size: CGSize) {
        var list = bands
        guard list.indices.contains(idx) else { return }
        let freq = BiquadMath.normalizedToFreq(Double(location.x / max(1, size.width)))
        list[idx].frequency = round(freq)
        if list[idx].type.hasGain {
            list[idx].gain = (yToDB(location.y, height: size.height) * 10).rounded() / 10
        }
        appState.mutateDSP { $0.setEQ(bands: list) }
    }

    private var bandPillsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(bands.enumerated()), id: \.element.id) { idx, band in
                    let isSel = idx == safeIndex
                    let col = KlimPalette.bandColor(index: idx, total: bands.count)
                    Button {
                        Haptics.selection()
                        selectedBandIndex = idx
                    } label: {
                        HStack(spacing: 5) {
                            Rectangle()
                                .fill(band.enabled ? col : KlimPalette.lineStrong(scheme))
                                .frame(width: 6, height: 14)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("B\(idx + 1) · \(band.type.shortLabel)")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                Text(formatFrequency(band.frequency))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundColor(KlimPalette.muted(scheme))
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .foregroundColor(KlimPalette.text(scheme))
                        .background(isSel ? KlimPalette.tint(scheme) : KlimPalette.raised(scheme))
                        .clipShape(KlimNotchShape(notch: 2))
                        .overlay(KlimNotchShape(notch: 2).stroke(isSel ? col : KlimPalette.line(scheme), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    var list = bands
                    guard list.count < 15 else { return }
                    list.append(ParametricEQBand(frequency: 1000, q: 1.0, gain: 0, type: .peak))
                    selectedBandIndex = list.count - 1
                    appState.mutateDSP(immediate: true) { $0.setEQ(bands: list) }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(KlimPalette.accent)
                        .frame(width: 34, height: 34)
                        .background(KlimPalette.raised(scheme))
                        .clipShape(KlimNotchShape(notch: 2))
                        .overlay(KlimNotchShape(notch: 2).stroke(KlimPalette.lineStrong(scheme), lineWidth: 1))
                }
            }
        }
    }

    @ViewBuilder
    private var selectedBandEditor: some View {
        if bands.indices.contains(safeIndex) {
            let band = bands[safeIndex]
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("BAND \(safeIndex + 1)")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(KlimPalette.bandColor(index: safeIndex, total: bands.count))
                    Spacer()
                    if bands.count > 1 {
                        Button(role: .destructive) {
                            var list = bands
                            list.remove(at: safeIndex)
                            selectedBandIndex = max(0, safeIndex - 1)
                            appState.mutateDSP(immediate: true) { $0.setEQ(bands: list) }
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 13))
                        }
                    }
                    PixelToggle(isOn: Binding(
                        get: { band.enabled },
                        set: { val in
                            var list = bands
                            list[safeIndex].enabled = val
                            appState.mutateDSP(immediate: true) { $0.setEQ(bands: list) }
                        }
                    ))
                }

                HStack(spacing: 8) {
                    Picker("Typ", selection: Binding(
                        get: { band.type },
                        set: { val in
                            var list = bands
                            list[safeIndex].type = val
                            appState.mutateDSP(immediate: true) { $0.setEQ(bands: list) }
                        }
                    )) {
                        ForEach(EQBandType.allCases) { t in Text(t.label).tag(t) }
                    }
                    .pickerStyle(.menu)

                    Picker("Kanal", selection: Binding(
                        get: { band.channel },
                        set: { val in
                            var list = bands
                            list[safeIndex].channel = val
                            appState.mutateDSP(immediate: true) { $0.setEQ(bands: list) }
                        }
                    )) {
                        ForEach(EQChannel.allCases) { ch in Text(ch.label).tag(ch) }
                    }
                    .pickerStyle(.menu)
                }

                labeledSlider(
                    title: "Frequenz",
                    valueText: formatFrequency(band.frequency),
                    value: Binding(
                        get: { BiquadMath.freqToNormalized(band.frequency) },
                        set: { norm in
                            var list = bands
                            list[safeIndex].frequency = round(BiquadMath.normalizedToFreq(norm))
                            appState.mutateDSP { $0.setEQ(bands: list) }
                        }
                    ),
                    range: 0...1,
                    step: 0.002
                )

                if band.type.hasGain {
                    labeledSlider(
                        title: "Gain",
                        valueText: String(format: "%+.1f dB", band.gain),
                        value: Binding(
                            get: { band.gain },
                            set: { g in
                                var list = bands
                                list[safeIndex].gain = g
                                appState.mutateDSP { $0.setEQ(bands: list) }
                            }
                        ),
                        range: -15...15,
                        step: 0.1
                    )
                }

                labeledSlider(
                    title: "Q (Güte)",
                    valueText: String(format: "%.2f", band.q),
                    value: Binding(
                        get: { band.q },
                        set: { q in
                            var list = bands
                            list[safeIndex].q = q
                            appState.mutateDSP { $0.setEQ(bands: list) }
                        }
                    ),
                    range: 0.2...10.0,
                    step: 0.05
                )
            }
            .klimCard()
        }
    }

    private var preampAndActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            labeledSlider(
                title: "EQ Preamp",
                valueText: String(format: "%+.1f dB", preamp),
                value: Binding(
                    get: { preamp },
                    set: { p in appState.mutateDSP { $0.setEQ(preamp: p) } }
                ),
                range: -15...15,
                step: 0.5
            )
            HStack {
                Button("Flat Reset (0 dB)") {
                    var list = bands
                    for i in list.indices { list[i].gain = 0 }
                    appState.mutateDSP(immediate: true) { $0.setEQ(preamp: 0, bands: list) }
                }
                .buttonStyle(KlimSecondaryButtonStyle(compact: true))
                Spacer()
                HStack {
                    Text("EQ AKTIV")
                        .font(.system(size: 11, weight: .heavy, design: .monospaced))
                        .foregroundColor(KlimPalette.soft(scheme))
                    PixelToggle(isOn: Binding(
                        get: { appState.dspConfig?.eqEnabled ?? false },
                        set: { on in appState.mutateDSP(immediate: true) { $0.setEQ(enabled: on) } }
                    ))
                }
            }
        }
        .klimCard(raised: true)
    }

    private func labeledSlider(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(KlimPalette.soft(scheme))
                Spacer()
                Text(valueText)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundColor(KlimPalette.accentText(scheme))
            }
            PixelSlider(value: value, range: range, step: step, tint: KlimPalette.accent)
        }
    }
}

private struct EQCanvasTouchOverlay: UIViewRepresentable {
    let nodePositions: [CGPoint]
    let hitRadius: CGFloat
    let onSelectBand: (Int) -> Void
    let onMoveBand: (Int, CGPoint) -> Void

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

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)

        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: EQCanvasTouchOverlay
        private var activeBandIndex: Int?

        init(parent: EQCanvasTouchOverlay) {
            self.parent = parent
        }

        private func nearestBand(to point: CGPoint) -> (index: Int, distance: CGFloat)? {
            guard !parent.nodePositions.isEmpty else { return nil }
            var bestIdx = 0
            var bestDist = CGFloat.greatestFiniteMagnitude
            for (idx, pos) in parent.nodePositions.enumerated() {
                let d = hypot(point.x - pos.x, point.y - pos.y)
                if d < bestDist {
                    bestDist = d
                    bestIdx = idx
                }
            }
            return (bestIdx, bestDist)
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let view = pan.view,
                  let hit = nearestBand(to: pan.location(in: view)),
                  hit.distance <= parent.hitRadius else {
                return false
            }
            activeBandIndex = hit.index
            parent.onSelectBand(hit.index)
            Haptics.selection()
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }

        @objc func handlePan(_ pan: UIPanGestureRecognizer) {
            guard let view = pan.view, let idx = activeBandIndex else { return }
            switch pan.state {
            case .changed:
                parent.onMoveBand(idx, pan.location(in: view))
            case .ended, .cancelled, .failed:
                activeBandIndex = nil
            default:
                break
            }
        }

        @objc func handleTap(_ tap: UITapGestureRecognizer) {
            guard tap.state == .ended,
                  let view = tap.view,
                  let hit = nearestBand(to: tap.location(in: view)),
                  hit.distance <= parent.hitRadius else {
                return
            }
            parent.onSelectBand(hit.index)
            Haptics.selection()
        }
    }
}
