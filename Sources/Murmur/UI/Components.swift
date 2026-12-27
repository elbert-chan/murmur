import SwiftUI
import AppKit
import Combine

/// A tiny reference-backed state box. The installed command-line toolchain
/// ships without SwiftUI's `@State` macro plugin, so local view state lives in
/// `@StateObject` (a plain property wrapper) instead of `@State`.
final class ViewState<Value>: ObservableObject {
    @Published var value: Value

    init(_ value: Value) {
        self.value = value
    }
}

// MARK: - Brand

struct BrandMark: View {
    var size: CGFloat = 30
    var onDark: Bool = false

    var body: some View {
        let tile = onDark ? DS.paperRaised : DS.ink
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
                .fill(tile)
            HStack(alignment: .center, spacing: size * 0.065) {
                Capsule().fill(DS.sage).frame(width: size * 0.095, height: size * 0.29)
                Capsule().fill(DS.paperRaised).frame(width: size * 0.095, height: size * 0.56)
                Capsule().fill(DS.paperRaised).frame(width: size * 0.095, height: size * 0.41)
                Capsule().fill(DS.ember).frame(width: size * 0.095, height: size * 0.22)
            }
            .foregroundStyle(DS.paperRaised)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

enum KeycapTheme {
    case hero
    case light
    case dark
}

struct Keycap: View {
    let glyph: String
    var size: CGFloat = 44
    var theme: KeycapTheme = .light

    private var face: Color {
        switch theme {
        case .hero: return DS.paperRaised
        case .light: return Color(hex: "#FFFFFF")
        case .dark: return Color.white.opacity(0.12)
        }
    }

    private var edge: Color {
        switch theme {
        case .hero: return Color(hex: "#C9C7BA")
        case .light: return DS.line
        case .dark: return Color.white.opacity(0.08)
        }
    }

    private var foreground: Color {
        switch theme {
        case .dark: return DS.paperRaised
        default: return DS.ink
        }
    }

    private var width: CGFloat {
        if glyph.contains(" ") { return size * 2.15 }
        if glyph.count > 1 { return size * 1.42 }
        return size
    }

    private var fontSize: CGFloat {
        if glyph == "fn" { return size * 0.42 }
        if glyph.count > 1 { return size * 0.37 }
        return size * 0.48
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(edge)
                .offset(y: max(2.5, size * 0.055))
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(face)
                .overlay {
                    RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                        .strokeBorder(theme == .dark ? Color.white.opacity(0.15) : Color.black.opacity(0.06), lineWidth: 1)
                }
                .overlay(alignment: .top) {
                    RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                        .fill(
                            LinearGradient(colors: [Color.white.opacity(theme == .dark ? 0.10 : 0.6), Color.clear],
                                           startPoint: .top, endPoint: .center)
                        )
                        .allowsHitTesting(false)
                }
            Text(glyph)
                .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                .foregroundStyle(foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 4)
        }
        .frame(width: width, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Typography helpers

struct PageHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(DS.display(31, .semibold))
                .foregroundStyle(DS.ink)
                .kerning(-0.4)
            Text(subtitle)
                .font(DS.text(13.5))
                .foregroundStyle(DS.muted)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct SectionTitle: View {
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(DS.text(13, .semibold))
                .foregroundStyle(DS.muted)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(DS.text(12))
                    .foregroundStyle(DS.faint)
            }
        }
    }
}

struct Pill: View {
    enum Kind { case neutral, accent, success, dark, outline }
    let text: String
    var kind: Kind = .neutral
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon).font(.system(size: 9.5, weight: .bold))
            }
            Text(text)
                .font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(background, in: Capsule())
        .overlay {
            if kind == .outline {
                Capsule().stroke(DS.line, lineWidth: 1)
            }
        }
    }

    private var foreground: Color {
        switch kind {
        case .neutral: return DS.muted
        case .accent: return DS.emberDeep
        case .success: return DS.sageDeep
        case .dark: return DS.paperRaised
        case .outline: return DS.muted
        }
    }

    private var background: Color {
        switch kind {
        case .neutral: return DS.sidebar.opacity(0.8)
        case .accent: return DS.emberSoft
        case .success: return DS.successSoft
        case .dark: return DS.ink
        case .outline: return Color.clear
        }
    }
}

// MARK: - Settings building blocks

struct SettingRow<Control: View>: View {
    let title: String
    let detail: String
    @ViewBuilder var control: () -> Control

    var body: some View {
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(DS.text(13.5, .semibold))
                    .foregroundStyle(DS.ink)
                Text(detail)
                    .font(DS.text(12.5))
                    .foregroundStyle(DS.muted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 16)
            control()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }
}

struct SettingDivider: View {
    var body: some View {
        Rectangle()
            .fill(DS.lineSoft)
            .frame(height: 1)
            .padding(.leading, 18)
    }
}

struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(DS.text(12.5, .semibold))
                .foregroundStyle(DS.muted)
                .padding(.leading, 2)
            VStack(spacing: 0) {
                content()
            }
            .panel(cornerRadius: 18)
        }
    }
}

struct SettingsToggle: View {
    @Binding var isOn: Bool
    var disabled: Bool = false

    var body: some View {
        Toggle("", isOn: $isOn)
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(DS.ember)
            .controlSize(.small)
            .disabled(disabled)
    }
}

// MARK: - Toast

struct ToastView: View {
    let toast: ToastMessage

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: iconName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(iconColor)
            Text(toast.text)
                .font(DS.text(12.5, .medium))
                .foregroundStyle(DS.paperRaised)
                .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(DS.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.18), radius: 18, y: 8)
        .accessibilityElement(children: .combine)
    }

    private var iconName: String {
        switch toast.style {
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        }
    }

    private var iconColor: Color {
        switch toast.style {
        case .info: return DS.sage
        case .success: return DS.sage
        case .error: return DS.ember
        }
    }
}

struct ToastOverlay: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack {
            if let toast = state.toast {
                ToastView(toast: toast)
                    .padding(.top, 54)
                    .padding(.trailing, 26)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { state.dismissToast() }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: state.toast)
        .allowsHitTesting(state.toast != nil)
    }
}

// MARK: - Utilities

func formatClock(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds))
    return String(format: "%02d:%02d", total / 60, total % 60)
}

func relativeTime(_ date: Date) -> String {
    let formatter = RelativeDateTimeFormatter()
    formatter.locale = L10n.locale
    formatter.unitsStyle = .short
    return formatter.localizedString(for: date, relativeTo: Date())
}

func durationLabel(_ duration: TimeInterval) -> String {
    if duration < 60 { return L("{seconds} 秒", ["seconds": String(format: "%.1f", max(duration, 0))]) }
    let minutes = Int(duration) / 60
    let seconds = Int(duration) % 60
    return L("{minutes} 分 {seconds} 秒", ["minutes": "\(minutes)", "seconds": "\(seconds)"])
}
