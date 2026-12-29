import SwiftUI

struct StudioFXView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme

    @State private var selectedFX: StudioFXType = .hall

    private var state: StudioFXState {
        appState.studioFXStates[selectedFX] ?? selectedFX.defaultState
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            fxSelectorGrid
            activeFXRackCard
        }
    }

    private var fxSelectorGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            ForEach(StudioFXType.allCases) { fx in
                let st = appState.studioFXStates[fx] ?? fx.defaultState
                let isSel = selectedFX == fx
                Button {
                    Haptics.selection()
                    selectedFX = fx
                } label: {
                    HStack(spacing: 8) {
                        KlimStatusLamp(state: st.busy ? .warn : (st.enabled ? .ok : .idle), size: 7)
                        Image(systemName: fx.symbolName)
                            .font(.system(size: 13, weight: .bold))
                        Text(fx.label)
                            .font(.system(size: 12, weight: .bold))
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .foregroundColor(isSel ? KlimPalette.accentText(scheme) : KlimPalette.text(scheme))
                    .background(isSel ? KlimPalette.tint(scheme) : KlimPalette.raised(scheme))
                    .clipShape(KlimNotchShape(notch: 3))
                    .overlay(KlimNotchShape(notch: 3).stroke(isSel ? KlimPalette.accent : KlimPalette.line(scheme), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var activeFXRackCard: some View {
        let labels = selectedFX.paramLabels
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: selectedFX.symbolName)
                    .foregroundColor(KlimPalette.accent)
                Text(selectedFX.label.uppercased())
                    .font(.system(size: 14, weight: .heavy))
                    .tracking(0.8)
                    .foregroundColor(KlimPalette.text(scheme))
                Spacer()
                if state.busy {
                    ProgressView().tint(KlimPalette.accent)
                }
                Toggle("", isOn: Binding(
                    get: { state.enabled },
                    set: { on in
                        var next = state
                        next.enabled = on
                        appState.studioFXStates[selectedFX] = next
                        Task { await appState.applyStudioFX(selectedFX) }
                    }
                ))
                .labelsHidden()
                .tint(KlimPalette.accent)
            }

            if let note = selectedFX.note {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundColor(KlimPalette.muted(scheme))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(selectedFX.presets) { preset in
                        Button(preset.label) {
                            var next = state
                            next.room = preset.room
                            next.decay = preset.decay
                            next.damp = preset.damp
                            next.pre = preset.pre
                            next.mix = preset.mix
                            appState.studioFXStates[selectedFX] = next
                        }
                        .buttonStyle(KlimSecondaryButtonStyle(compact: true))
                    }
                }
            }

            fxSlider(labels.room, value: state.room, range: 0.1...1.0, fmt: { "\(Int(round($0 * 100)))%" }) { v in
                var next = state; next.room = v; appState.studioFXStates[selectedFX] = next
            }
            fxSlider(labels.decay, value: state.decay, range: 0.05...1.0, fmt: { "\(Int(round($0 * 100)))%" }) { v in
                var next = state; next.decay = v; appState.studioFXStates[selectedFX] = next
            }
            fxSlider(labels.damp, value: state.damp, range: 0...1.0, fmt: { "\(Int(round($0 * 100)))%" }) { v in
                var next = state; next.damp = v; appState.studioFXStates[selectedFX] = next
            }
            fxSlider(labels.pre, value: state.pre, range: 0...150, fmt: { "\(Int(round($0))) ms" }) { v in
                var next = state; next.pre = v; appState.studioFXStates[selectedFX] = next
            }
            fxSlider("Mix (Dry/Wet)", value: state.mix, range: 0...1.0, fmt: { "\(Int(round($0 * 100)))%" }) { v in
                var next = state; next.mix = v; appState.studioFXStates[selectedFX] = next
            }

            Button {
                var next = state
                next.enabled = true
                appState.studioFXStates[selectedFX] = next
                Task { await appState.applyStudioFX(selectedFX) }
            } label: {
                HStack {
                    Image(systemName: "waveform.badge.plus")
                    Text(state.busy ? "SYNTHETISIERE IR..." : "IMPULSANTWORT ANWENDEN")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(KlimPrimaryButtonStyle(compact: true))
            .disabled(state.busy)
        }
        .klimCard()
    }

    private func fxSlider(
        _ label: String,
        value: Double,
        range: ClosedRange<Double>,
        fmt: (Double) -> String,
        onChange: @escaping (Double) -> Void
    ) -> some View {
        VStack(spacing: 1) {
            HStack {
                Text(label)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(KlimPalette.soft(scheme))
                Spacer()
                Text(fmt(value))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(KlimPalette.accentText(scheme))
            }
            Slider(value: Binding(get: { value }, set: { onChange($0) }), in: range)
                .tint(KlimPalette.accent)
        }
    }
}
