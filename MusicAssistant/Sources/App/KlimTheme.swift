import SwiftUI

enum AppThemeMode: String, CaseIterable, Identifiable {
    case dark
    case light
    case system

    var id: String { rawValue }

    var label: String {
        switch self {
        case .dark: return "KLIM Dunkel"
        case .light: return "KLIM Hell"
        case .system: return "System"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}

/// Canonical KLIM Pixel-Workshop Design System tokens mirroring `klim-tokens.css`.
enum KlimPalette {
    static let accent = Color(hex: 0xFF6B1A)
    static let accentHover = Color(hex: 0xFF8F45)
    static let ink = Color(hex: 0x0A0B10)

    static let okDark = Color(hex: 0x5AE082)
    static let badDark = Color(hex: 0xFF8080)
    static let warnDark = Color(hex: 0xFFB347)
    static let infoDark = Color(hex: 0x72D5FF)

    static let okLight = Color(hex: 0x14794A)
    static let badLight = Color(hex: 0xB9283A)
    static let warnLight = Color(hex: 0x8A5A00)
    static let infoLight = Color(hex: 0x1C6584)

    static func bg(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x0A0B10) : Color(hex: 0xEFECE5)
    }

    static func surface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x12141C) : Color(hex: 0xFBFAF7)
    }

    static func raised(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x191C27) : Color(hex: 0xF1EEE7)
    }

    static func hover(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x222634) : Color(hex: 0xE8E4DA)
    }

    static func line(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x262A38) : Color(hex: 0xD8D3C7)
    }

    static func lineStrong(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x3A4056) : Color(hex: 0xB9B3A5)
    }

    static func text(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xF3F1EC) : Color(hex: 0x14161F)
    }

    static func soft(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xCFCCC5) : Color(hex: 0x3D404D)
    }

    static func muted(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xA19F99) : Color(hex: 0x65635E)
    }

    static func tint(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x2C1C14) : Color(hex: 0xFFE6D6)
    }

    static func accentText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? accentHover : Color(hex: 0xAD3F00)
    }

    static func ok(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? okDark : okLight
    }

    static func bad(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? badDark : badLight
    }

    static func warn(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? warnDark : warnLight
    }

    static func info(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? infoDark : infoLight
    }

    static func bandColor(index: Int, total: Int) -> Color {
        let hue = Double(index) / Double(max(1, total))
        return Color(hue: hue, saturation: 0.78, brightness: 0.95)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

/// Stepped pixel-corner notch matching KLIM's `--k-notch` clip-path motif.
struct KlimNotchShape: Shape {
    var notch: CGFloat = 4

    func path(in rect: CGRect) -> Path {
        let n = min(notch, min(rect.width, rect.height) * 0.25)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + n, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - n, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - n, y: rect.minY + n))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + n))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - n))
        p.addLine(to: CGPoint(x: rect.maxX - n, y: rect.maxY - n))
        p.addLine(to: CGPoint(x: rect.maxX - n, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + n, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + n, y: rect.maxY - n))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - n))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + n))
        p.addLine(to: CGPoint(x: rect.minX + n, y: rect.minY + n))
        p.closeSubpath()
        return p
    }
}

struct KlimCardModifier: ViewModifier {
    var raised: Bool = false
    var padding: CGFloat = 14
    var notch: CGFloat = 4

    func body(content: Content) -> some View {
        content
            .pixelPanel(raised: raised, accentBorder: false, rivets: true, padding: padding, notch: notch)
    }
}

extension View {
    func klimCard(raised: Bool = false, padding: CGFloat = 14, notch: CGFloat = 4) -> some View {
        modifier(KlimCardModifier(raised: raised, padding: padding, notch: notch))
    }
}

struct KlimPrimaryButtonStyle: ButtonStyle {
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 14, weight: .heavy, design: .monospaced))
            .foregroundColor(KlimPalette.ink)
            .padding(.horizontal, compact ? 12 : 18)
            .padding(.vertical, compact ? 8 : 12)
            .background(
                ZStack {
                    configuration.isPressed ? KlimPalette.accentHover : KlimPalette.accent
                    VStack {
                        Rectangle().fill(Color.white.opacity(0.32)).frame(height: 2)
                        Spacer()
                        Rectangle().fill(Color.black.opacity(0.32)).frame(height: configuration.isPressed ? 1 : 3)
                    }
                }
            )
            .clipShape(KlimNotchShape(notch: 3))
            .overlay(KlimNotchShape(notch: 3).stroke(KlimPalette.ink, lineWidth: 1.5))
            .background(
                KlimNotchShape(notch: 3)
                    .fill(Color.black.opacity(configuration.isPressed ? 0.25 : 0.72))
                    .offset(x: configuration.isPressed ? 1 : 3, y: configuration.isPressed ? 1 : 3)
            )
            .offset(x: configuration.isPressed ? 2 : 0, y: configuration.isPressed ? 2 : 0)
    }
}

struct KlimSecondaryButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    var active: Bool = false
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11 : 13, weight: .bold, design: .monospaced))
            .foregroundColor(active ? KlimPalette.accentText(scheme) : KlimPalette.text(scheme))
            .padding(.horizontal, compact ? 10 : 14)
            .padding(.vertical, compact ? 7 : 10)
            .background(
                ZStack {
                    active ? KlimPalette.tint(scheme) : (configuration.isPressed ? KlimPalette.hover(scheme) : KlimPalette.raised(scheme))
                    VStack {
                        Rectangle().fill(Color.white.opacity(scheme == .dark ? 0.12 : 0.55)).frame(height: 2)
                        Spacer()
                        Rectangle().fill(Color.black.opacity(scheme == .dark ? 0.35 : 0.12)).frame(height: 2)
                    }
                }
            )
            .clipShape(KlimNotchShape(notch: 3))
            .overlay(
                KlimNotchShape(notch: 3)
                    .stroke(active ? KlimPalette.accent : KlimPalette.lineStrong(scheme), lineWidth: 1.5)
            )
            .background(
                KlimNotchShape(notch: 3)
                    .fill(Color.black.opacity(scheme == .dark ? 0.55 : 0.18))
                    .offset(x: configuration.isPressed ? 1 : 2, y: configuration.isPressed ? 1 : 2)
            )
            .offset(x: configuration.isPressed ? 1 : 0, y: configuration.isPressed ? 1 : 0)
    }
}

enum KlimLampState {
    case ok, warn, bad, info, idle
}

struct KlimStatusLamp: View {
    @Environment(\.colorScheme) private var scheme
    let state: KlimLampState
    var size: CGFloat = 8

    var color: Color {
        switch state {
        case .ok: return KlimPalette.ok(scheme)
        case .warn: return KlimPalette.warn(scheme)
        case .bad: return KlimPalette.bad(scheme)
        case .info: return KlimPalette.info(scheme)
        case .idle: return KlimPalette.lineStrong(scheme)
        }
    }

    var body: some View {
        Rectangle()
            .fill(color)
            .frame(width: size, height: size)
            .shadow(color: state == .idle ? .clear : color.opacity(0.6), radius: 3)
    }
}

struct KlimSectionHeader: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    var badge: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(KlimPalette.accent)
                .frame(width: 4, height: 14)
            Text(title.uppercased())
                .font(.system(size: 12, weight: .bold))
                .tracking(1.1)
                .foregroundColor(KlimPalette.soft(scheme))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if let badge, !badge.isEmpty {
                Text(badge)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(KlimPalette.accentText(scheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(KlimPalette.tint(scheme))
                    .clipShape(KlimNotchShape(notch: 2))
            }
            Spacer()
        }
    }
}
