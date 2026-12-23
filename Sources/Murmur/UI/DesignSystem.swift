import SwiftUI
import AppKit

enum DS {
    // A quiet lichen-paper base, forest ink for structure, and persimmon only
    // for the moments that need attention (live voice, recording, warnings).
    static let paper = Color(hex: "#F1F1EA")
    static let paperRaised = Color(hex: "#FCFBF6")
    static let panel = Color(hex: "#FBFAF5")
    static let sidebar = Color(hex: "#E7E9E1")
    static let ink = Color(hex: "#13211A")
    static let inkSoft = Color(hex: "#1D3026")
    static let muted = Color(hex: "#6F7B73")
    static let faint = Color(hex: "#98A299")
    static let line = Color(hex: "#D8DCD1")
    static let lineSoft = Color(hex: "#E7E9E1")
    static let sage = Color(hex: "#AFC4B4")
    static let sageSoft = Color(hex: "#DEE7DF")
    static let sageDeep = Color(hex: "#4F7B63")
    static let ember = Color(hex: "#EA6F47")
    static let emberSoft = Color(hex: "#FAE5DC")
    static let emberDeep = Color(hex: "#9F4529")
    // Listening waveform (01 燃点 / Heat): quiet grey-green → warm orange at
    // medium volume → vivid orange at loud peaks.
    static let waveQuiet = Color(hex: "#96B3A1")
    static let waveWarm = Color(hex: "#E2874C")
    static let waveVivid = Color(hex: "#F66B1F")
    static let success = Color(hex: "#4C8A6C")
    static let successSoft = Color(hex: "#DFEEE4")
    static let danger = Color(hex: "#C05038")

    static func display(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r, g, b, a: Double
        switch cleaned.count {
        case 3:
            r = Double((value >> 8) & 0xFF) / 255
            g = Double((value >> 4) & 0xFF) / 255
            b = Double(value & 0xFF) / 255
            a = 1
        case 8:
            r = Double((value >> 24) & 0xFF) / 255
            g = Double((value >> 16) & 0xFF) / 255
            b = Double((value >> 8) & 0xFF) / 255
            a = Double(value & 0xFF) / 255
        default:
            r = Double((value >> 16) & 0xFF) / 255
            g = Double((value >> 8) & 0xFF) / 255
            b = Double(value & 0xFF) / 255
            a = 1
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}

extension NSColor {
    convenience init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r = CGFloat((value >> 16) & 0xFF) / 255
        let g = CGFloat((value >> 8) & 0xFF) / 255
        let b = CGFloat(value & 0xFF) / 255
        self.init(srgbRed: r, green: g, blue: b, alpha: 1)
    }
}

// MARK: - Buttons

struct MurmurButtonStyle: ButtonStyle {
    enum Kind {
        case primary
        case light
        case secondary
        case quiet
        case danger
    }

    var kind: Kind = .primary
    var compact = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12.5 : 13.5, weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 7 : 9.5)
            .background(background, in: RoundedRectangle(cornerRadius: compact ? 9 : 11, style: .continuous))
            .overlay {
                if kind == .secondary {
                    RoundedRectangle(cornerRadius: compact ? 9 : 11, style: .continuous)
                        .stroke(DS.line, lineWidth: 1)
                }
            }
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Rectangle())
    }

    private var foreground: Color {
        switch kind {
        case .primary: return DS.paperRaised
        case .light: return DS.ink
        case .secondary: return DS.ink
        case .quiet: return DS.ink.opacity(0.78)
        case .danger: return DS.emberDeep
        }
    }

    private var background: Color {
        switch kind {
        case .primary: return DS.ink
        case .light: return DS.paperRaised
        case .secondary: return DS.panel
        case .quiet: return Color.clear
        case .danger: return DS.emberSoft
        }
    }
}

struct RoundIconButtonStyle: ButtonStyle {
    var tint: Color = DS.muted
    var width: CGFloat = 28
    var height: CGFloat = 28

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: width, height: height)
            .background(configuration.isPressed ? DS.sageSoft : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(configuration.isPressed ? 0.55 : 1)
            .contentShape(Rectangle())
    }
}

// MARK: - Surfaces

struct PanelBackground: ViewModifier {
    var cornerRadius: CGFloat = 18
    var fill: Color = DS.panel
    var border: Color = DS.line.opacity(0.85)

    func body(content: Content) -> some View {
        content
            .background(fill, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(border, lineWidth: 1)
            }
    }
}

extension View {
    func panel(cornerRadius: CGFloat = 18,
               fill: Color = DS.panel,
               border: Color = DS.line.opacity(0.85)) -> some View {
        modifier(PanelBackground(cornerRadius: cornerRadius, fill: fill, border: border))
    }

    /// For scroll content: keeps a comfortable measure and consistent gutters.
    func pageFrame(maxWidth: CGFloat = 860) -> some View {
        self.frame(maxWidth: maxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
