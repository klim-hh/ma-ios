import SwiftUI

struct DSPProFiltersView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            pitchCard
            stereoWidthCard
            toneControlCard
            compressorCard
            crossoverCard
            balanceCard
            crossfeedCard
            limiterCard
        }
    }

    private func filterDict(_ type: String) -> [String: JSONValue] {
        appState.dspConfig?.filterObject(of: type) ?? [:]
    }

    private func updateFilter(_ type: String, immediate: Bool = false, _ mutate: @escaping (inout [String: JSONValue]) -> Void) {
        appState.mutateDSP(immediate: immediate) { cfg in
            cfg.upsertFilter(type: type, mutate: mutate)
        }
    }

    // MARK: Pitch / Transpose

    private var pitchCard: some View {
        let semi = filterDict("transpose")["semitones"]?.doubleValue ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            KlimSectionHeader(title: "Pitch / Transpose", badge: String(format: "%+.2f HT", semi))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(PitchPreset.all) { preset in
                        let active = abs(semi - preset.combinedSemitones) < 0.05
                        Button(preset.label) {
                            updateFilter("transpose", immediate: true) {
                                $0["semitones"] = .double(preset.combinedSemitones)
                                $0["enabled"] = .bool(abs(preset.combinedSemitones) > 0.01)
                            }
                        }
                        .buttonStyle(KlimSecondaryButtonStyle(active: active, compact: true))
                    }
                }
            }
            PixelSlider(
                value: Binding(
                    get: { semi },
                    set: { v in
                        updateFilter("transpose") {
                            $0["semitones"] = .double(v)
                            $0["enabled"] = .bool(abs(v) > 0.01)
                        }
                    }
                ),
                range: -12...12,
                step: 0.25,
                tint: KlimPalette.accent
            )
        }
        .klimCard()
    }

    // MARK: Stereo Width

    private var stereoWidthCard: some View {
        let width = filterDict("stereo_width")["width"]?.doubleValue ?? 1.0
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                KlimSectionHeader(title: "Stereo-Breite", badge: String(format: "%.2fx", width))
                Button("Reset") {
                    updateFilter("stereo_width", immediate: true) {
                        $0["width"] = .double(1.0)
                        $0["enabled"] = .bool(false)
                    }
                }
                .buttonStyle(KlimSecondaryButtonStyle(compact: true))
            }
            PixelSlider(
                value: Binding(
                    get: { width },
                    set: { v in
                        updateFilter("stereo_width") {
                            $0["width"] = .double(v)
                            $0["enabled"] = .bool(abs(v - 1.0) > 0.01)
                        }
                    }
                ),
                range: 0...2,
                step: 0.05,
                tint: KlimPalette.info(scheme)
            )
        }
        .klimCard()
    }

    // MARK: Tone Control

    private var toneControlCard: some View {
        let f = filterDict("tone_control")
        let enabled = f["enabled"]?.boolValue ?? false
        return VStack(alignment: .leading, spacing: 8) {
            filterHeader("Tone Control", type: "tone_control", enabled: enabled)
            paramSlider("Bass", val: f["bass_level"]?.doubleValue ?? 0, range: -15...15, step: 0.5, fmt: { String(format: "%+.1f dB", $0) }) { v in
                updateFilter("tone_control") { $0["bass_level"] = .double(v) }
            }
            paramSlider("Mid", val: f["mid_level"]?.doubleValue ?? 0, range: -15...15, step: 0.5, fmt: { String(format: "%+.1f dB", $0) }) { v in
                updateFilter("tone_control") { $0["mid_level"] = .double(v) }
            }
            paramSlider("Treble", val: f["treble_level"]?.doubleValue ?? 0, range: -15...15, step: 0.5, fmt: { String(format: "%+.1f dB", $0) }) { v in
                updateFilter("tone_control") { $0["treble_level"] = .double(v) }
            }
        }
        .klimCard()
    }

    // MARK: Compressor

    private var compressorCard: some View {
        let f = filterDict("compressor")
        let enabled = f["enabled"]?.boolValue ?? false
        return VStack(alignment: .leading, spacing: 8) {
            filterHeader("Kompressor", type: "compressor", enabled: enabled)
            paramSlider("Threshold", val: f["threshold"]?.doubleValue ?? -18, range: -48...0, step: 0.5, fmt: { String(format: "%.1f dB", $0) }) { v in
                updateFilter("compressor") { $0["threshold"] = .double(v) }
            }
            paramSlider("Ratio", val: f["ratio"]?.doubleValue ?? 3, range: 1...20, step: 0.5, fmt: { String(format: "%.1f:1", $0) }) { v in
                updateFilter("compressor") { $0["ratio"] = .double(v) }
            }
            paramSlider("Attack", val: f["attack"]?.doubleValue ?? 20, range: 1...200, step: 1, fmt: { "\(Int($0)) ms" }) { v in
                updateFilter("compressor") { $0["attack"] = .double(v) }
            }
            paramSlider("Release", val: f["release"]?.doubleValue ?? 250, range: 10...1500, step: 10, fmt: { "\(Int($0)) ms" }) { v in
                updateFilter("compressor") { $0["release"] = .double(v) }
            }
            paramSlider("Knee", val: f["knee"]?.doubleValue ?? 9, range: 0...24, step: 0.5, fmt: { String(format: "%.1f dB", $0) }) { v in
                updateFilter("compressor") { $0["knee"] = .double(v) }
            }
            paramSlider("Makeup", val: f["makeup"]?.doubleValue ?? 0, range: 0...18, step: 0.5, fmt: { String(format: "+%.1f dB", $0) }) { v in
                updateFilter("compressor") { $0["makeup"] = .double(v) }
            }
        }
        .klimCard()
    }

    // MARK: High / Low Pass

    private enum PassMode: String, CaseIterable, Identifiable {
        case highPass = "high_pass"
        case lowPass = "low_pass"
        var id: String { rawValue }
        var label: String { self == .highPass ? "High-Pass" : "Low-Pass" }
    }

    private var crossoverCard: some View {
        let f = filterDict("high_low_pass")
        let enabled = f["enabled"]?.boolValue ?? false
        let mode = PassMode(rawValue: f["mode"]?.stringValue ?? "high_pass") ?? .highPass
        let freq = f["frequency"]?.doubleValue ?? 80
        let slope = f["slope"]?.intValue ?? 12

        return VStack(alignment: .leading, spacing: 8) {
            filterHeader("High-/Low-Pass", type: "high_low_pass", enabled: enabled)
            HStack {
                PixelSegmentedControl(
                    options: PassMode.allCases,
                    selection: Binding(
                        get: { mode },
                        set: { m in updateFilter("high_low_pass", immediate: true) { $0["mode"] = .string(m.rawValue) } }
                    )
                ) { $0.label }

                Picker("Flanke", selection: Binding(
                    get: { slope },
                    set: { s in updateFilter("high_low_pass", immediate: true) { $0["slope"] = .int(s) } }
                )) {
                    Text("12 dB").tag(12)
                    Text("24 dB").tag(24)
                    Text("48 dB").tag(48)
                }
                .pickerStyle(.menu)
            }
            paramSlider("Frequenz", val: BiquadMath.freqToNormalized(freq), range: 0...1, step: 0.005, fmt: { _ in formatFrequency(freq) }) { norm in
                let hz = round(BiquadMath.normalizedToFreq(norm))
                updateFilter("high_low_pass") { $0["frequency"] = .double(hz) }
            }
        }
        .klimCard()
    }

    // MARK: Balance

    private var balanceCard: some View {
        let f = filterDict("balance")
        let enabled = f["enabled"]?.boolValue ?? false
        let bal = f["balance"]?.doubleValue ?? 0
        return VStack(alignment: .leading, spacing: 8) {
            filterHeader("Stereo Balance / Pan", type: "balance", enabled: enabled)
            paramSlider(
                "Links ↔ Rechts",
                val: bal,
                range: -100...100,
                step: 1,
                fmt: { v in v == 0 ? "CENTER" : (v < 0 ? "L \(Int(abs(v)))" : "R \(Int(v))") }
            ) { v in
                updateFilter("balance") { $0["balance"] = .double(v) }
            }
        }
        .klimCard()
    }

    // MARK: Crossfeed

    private var crossfeedCard: some View {
        let f = filterDict("crossfeed")
        let enabled = f["enabled"]?.boolValue ?? false
        return VStack(alignment: .leading, spacing: 8) {
            filterHeader("Headphone Crossfeed", type: "crossfeed", enabled: enabled)
            paramSlider("Stärke", val: (f["strength"]?.doubleValue ?? 0.25) * 100, range: 0...100, step: 1, fmt: { "\(Int($0))%" }) { v in
                updateFilter("crossfeed") { $0["strength"] = .double(v / 100.0) }
            }
            paramSlider("Bühne", val: (f["soundstage"]?.doubleValue ?? 0.5) * 100, range: 0...100, step: 1, fmt: { "\(Int($0))%" }) { v in
                updateFilter("crossfeed") { $0["soundstage"] = .double(v / 100.0) }
            }
        }
        .klimCard()
    }

    // MARK: Limiter

    private var limiterCard: some View {
        let f = filterDict("safety_limiter")
        let enabled = f["enabled"]?.boolValue ?? false
        return VStack(alignment: .leading, spacing: 8) {
            filterHeader("Safety Limiter", type: "safety_limiter", enabled: enabled)
            paramSlider("Ceiling", val: f["ceiling"]?.doubleValue ?? -2.0, range: -12...0, step: 0.5, fmt: { String(format: "%.1f dB", $0) }) { v in
                updateFilter("safety_limiter") { $0["ceiling"] = .double(v) }
            }
        }
        .klimCard()
    }

    private func filterHeader(_ title: String, type: String, enabled: Bool) -> some View {
        HStack {
            KlimStatusLamp(state: enabled ? .ok : .idle)
            Text(title.uppercased())
                .font(.system(size: 12, weight: .bold))
                .tracking(0.8)
                .foregroundColor(KlimPalette.text(scheme))
            Spacer()
            PixelToggle(isOn: Binding(
                get: { enabled },
                set: { on in updateFilter(type, immediate: true) { $0["enabled"] = .bool(on) } }
            ))
        }
    }

    private func paramSlider(
        _ title: String,
        val: Double,
        range: ClosedRange<Double>,
        step: Double,
        fmt: (Double) -> String,
        onChange: @escaping (Double) -> Void
    ) -> some View {
        VStack(spacing: 1) {
            HStack {
                Text(title)
                    .font(.system(size: 12))
                    .foregroundColor(KlimPalette.soft(scheme))
                Spacer()
                Text(fmt(val))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(KlimPalette.accentText(scheme))
            }
            PixelSlider(
                value: Binding(get: { val }, set: { onChange($0) }),
                range: range,
                step: step,
                tint: KlimPalette.accent
            )
        }
    }
}
