import SwiftUI

struct OverviewView: View {
    @EnvironmentObject var state: AppState

    private var setupReady: Bool {
        state.permissions.allGranted && state.activeModelInstalled
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 0..<5: return L("夜深了")
        case 5..<11: return L("早上好")
        case 11..<14: return L("中午好")
        case 14..<18: return L("下午好")
        default: return L("晚上好")
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                HeroCard(setupReady: setupReady)
                permissionsSection
                dictationModes
                privacyFootnote
            }
            .padding(.horizontal, 42)
            .padding(.top, 45)
            .padding(.bottom, 36)
            .pageFrame(maxWidth: 940)
        }
        .scrollIndicators(.hidden)
        .background(DS.paper)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(greeting)
                    .font(DS.text(12.5, .medium))
                    .foregroundStyle(DS.muted)
                Text(L("开口，即成文。"))
                    .font(DS.display(32, .semibold))
                    .foregroundStyle(DS.ink)
                    .kerning(-0.4)
            }
            Spacer(minLength: 12)
            EngineStatusPill()
        }
    }

    private var permissionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(
                title: L("系统权限"),
                trailing: state.permissions.allGranted ? L("都已就绪") : L("还差授权")
            )
            HStack(spacing: 12) {
                PermissionCard(kind: .microphone)
                PermissionCard(kind: .accessibility)
            }
        }
    }

    @ViewBuilder
    private var dictationModes: some View {
        if let shortcut = state.settings.handsFreeShortcut.hint {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(L("快捷键设置"))
                        .font(DS.text(13, .semibold))
                        .foregroundStyle(DS.muted)
                    Spacer()
                    Button(L("更改")) {
                        state.selectedTab = .preferences
                    }
                    .buttonStyle(.plain)
                    .font(DS.text(11.5, .semibold))
                    .foregroundStyle(DS.sageDeep)
                }
                .padding(.horizontal, 4)

                HStack(alignment: .top, spacing: 12) {
                    DictationModeCard(
                        title: L("按住说话"),
                        detail: L("按住 {key} 说话，松开完成", ["key": state.currentKeyGlyph]),
                        glyph: state.currentKeyGlyph,
                        isDefault: state.settings.holdKey == AppSettings.defaultHoldKey
                    )
                    DictationModeCard(
                        title: L("免按住"),
                        detail: L("按 {shortcut} 开始，再按一次结束", ["shortcut": shortcut]),
                        glyph: shortcut,
                        isDefault: state.settings.handsFreeShortcut == AppSettings.defaultHandsFreeShortcut
                    )
                }
            }
        }
    }

    private var privacyFootnote: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "lock.fill")
                .font(.system(size: 9.5, weight: .semibold))
                .padding(.top, 2)
            Text(L("声音只在内存里停留片刻。Murmur 不会保存录音，也不会上传任何内容。"))
                .font(DS.text(11.5))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(DS.muted.opacity(0.9))
        .padding(.top, 1)
    }
}

// MARK: - Header status

private struct EngineStatusPill: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        Button {
            state.selectedTab = .models
        } label: {
            HStack(spacing: 7) {
                Circle()
                    .fill(color)
                    .frame(width: 6, height: 6)
                Text(label)
                    .font(DS.text(12, .semibold))
                    .foregroundStyle(DS.ink.opacity(0.78))
                if state.isEngineBusyLoading {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.72)
                        .frame(width: 12, height: 12)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(DS.panel.opacity(0.9), in: Capsule())
            .overlay {
                Capsule().stroke(DS.line.opacity(0.9), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .help(L("查看本地模型"))
    }

    private var label: String {
        switch state.engineState {
        case .ready: return L("本地 · 已就绪")
        case .loading: return L("本地模型加载中")
        case .failed: return L("模型加载失败")
        case .stopped: return state.activeModelInstalled ? L("本地 · 待加载") : L("还没有模型")
        }
    }

    private var color: Color {
        switch state.engineState {
        case .ready: return DS.success
        case .loading: return DS.ember
        case .failed: return DS.danger
        case .stopped: return state.activeModelInstalled ? DS.faint : DS.ember
        }
    }
}

// MARK: - Hero

private struct HeroCard: View {
    @EnvironmentObject var state: AppState
    let setupReady: Bool

    private var primaryTitle: String {
        if !setupReady { return L("继续设置") }
        switch state.activity {
        case .idle: return L("试说一句")
        case .recording: return state.isManualRecording ? L("说完了，转写") : L("正在聆听…")
        case .transcribing: return L("取消转写")
        }
    }

    private var primaryIcon: String {
        if !setupReady { return "arrow.right" }
        switch state.activity {
        case .idle: return "mic.fill"
        case .recording: return state.isManualRecording ? "stop.fill" : "waveform"
        case .transcribing: return "xmark"
        }
    }

    private var primaryDisabled: Bool {
        if state.activity == .recording && !state.isManualRecording { return true }
        if state.activity == .transcribing { return false }
        return false
    }

    private var missingLabel: String? {
        guard !setupReady else { return nil }
        var missing: [String] = []
        if state.permissions.microphone != .granted { missing.append(L("麦克风")) }
        if state.permissions.accessibility != .granted { missing.append(L("辅助功能")) }
        if !state.activeModelInstalled { missing.append(L("本地模型")) }
        if missing.isEmpty { return nil }
        return L("还缺少：{items}", ["items": missing.joined(separator: L("、"))])
    }

    private func primaryAction() {
        if !setupReady {
            let needsPermissions = state.permissions.microphone != .granted || state.permissions.accessibility != .granted
            state.beginOnboarding(step: needsPermissions ? 1 : 2)
            return
        }
        switch state.activity {
        case .idle, .recording:
            state.toggleManualDictation()
        case .transcribing:
            state.cancelDictation()
        }
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: "#101E17"), Color(hex: "#1A3025")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Circle()
                .fill(DS.ember.opacity(0.16))
                .frame(width: 210, height: 210)
                .blur(radius: 70)
                .offset(x: 240, y: 70)

            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 13) {
                    if let missingLabel {
                        HStack(spacing: 6) {
                            Circle().fill(DS.ember).frame(width: 5, height: 5)
                            Text(missingLabel)
                                .font(DS.text(11.5, .semibold))
                                .foregroundStyle(DS.paperRaised.opacity(0.8))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.08), in: Capsule())
                    } else if state.activity == .recording {
                        HStack(spacing: 7) {
                            PulsingDot(color: DS.ember)
                            Text(L("正在聆听 · {time}", ["time": formatClock(state.elapsed)]))
                                .font(DS.mono(11.5, .medium))
                                .foregroundStyle(DS.paperRaised.opacity(0.8))
                        }
                    } else if state.activity == .transcribing {
                        HStack(spacing: 7) {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.68)
                                .frame(width: 12, height: 12)
                                .tint(DS.paperRaised.opacity(0.8))
                            Text(L("正在本地转写…"))
                                .font(DS.text(11.5, .semibold))
                                .foregroundStyle(DS.paperRaised.opacity(0.8))
                        }
                    }

                    HStack(alignment: .center, spacing: 9) {
                        Text(L("按住"))
                        Keycap(glyph: state.currentKeyGlyph, size: 38, theme: .hero)
                        Text(L("说你想说的。"))
                    }
                    .font(DS.display(27, .semibold))
                    .foregroundStyle(DS.paperRaised)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .kerning(-0.3)

                    Text(L("松开后，Murmur 会在这台 Mac 上完成转写，并把文字放进光标所在的位置。"))
                        .font(DS.text(13.5))
                        .foregroundStyle(DS.paperRaised.opacity(0.65))
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 390, alignment: .leading)

                    HStack(spacing: 14) {
                        Button(action: primaryAction) {
                            HStack(spacing: 7) {
                                Image(systemName: primaryIcon)
                                    .font(.system(size: 11, weight: .bold))
                                Text(primaryTitle)
                            }
                        }
                        .buttonStyle(MurmurButtonStyle(kind: .light))
                        .disabled(primaryDisabled)
                        .accessibilityIdentifier("hero-primary-action")

                        Button(L("换个快捷键")) {
                            state.selectedTab = .preferences
                        }
                        .buttonStyle(.plain)
                        .font(DS.text(12.5, .semibold))
                        .foregroundStyle(DS.paperRaised.opacity(0.64))
                        .disabled(state.isDictationBusy)
                        .opacity(state.isDictationBusy ? 0.4 : 1)
                    }
                    .padding(.top, 2)
                }
                .padding(.leading, 28)
                .padding(.vertical, 22)

                Spacer(minLength: 4)

                HeroArtView(glyph: state.currentKeyGlyph, isLive: state.activity == .recording)
                    .frame(width: 244, height: 218)
                    .padding(.trailing, 12)
            }
        }
        .frame(height: 238)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

private struct PulsingDot: View {
    let color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let pulse = 0.5 + 0.5 * sin(t * 3.1)
            ZStack {
                Circle().fill(color.opacity(0.25)).frame(width: 14, height: 14)
                    .scaleEffect(0.72 + 0.5 * pulse)
                    .opacity(0.25 + 0.6 * (1 - pulse))
                Circle().fill(color).frame(width: 6, height: 6)
            }
            .frame(width: 12, height: 12)
        }
    }
}

/// The one deliberately dramatic piece of art: a physical keycap floating among
/// rings of sound. It only moves while Murmur is actually listening.
private struct HeroArtView: View {
    let glyph: String
    let isLive: Bool

    private var glyphFontSize: CGFloat {
        if glyph == "fn" { return 34 }
        if glyph.count > 1 { return 29 }
        return 44
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isLive)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let breathe = isLive ? sin(t * 2.2) : 0

            ZStack {
                Circle()
                    .fill(DS.ember.opacity(0.24))
                    .frame(width: 160, height: 160)
                    .blur(radius: 44)
                    .offset(x: 34, y: 38)

                Circle()
                    .stroke(DS.sage.opacity(0.19), lineWidth: 1)
                    .frame(width: 206, height: 206)
                    .scaleEffect(1 + 0.035 * breathe)
                Circle()
                    .stroke(DS.sage.opacity(0.10), lineWidth: 1)
                    .frame(width: 260, height: 260)
                    .scaleEffect(1 + 0.055 * breathe)

                // The thick underside of the keycap.
                RoundedRectangle(cornerRadius: 32, style: .continuous)
                    .fill(Color(hex: "#09130E"))
                    .frame(width: 128, height: 128)
                    .offset(x: 6, y: 13)

                RoundedRectangle(cornerRadius: 32, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#476653"), Color(hex: "#253F32")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 128, height: 128)
                    .overlay {
                        RoundedRectangle(cornerRadius: 32, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.19), lineWidth: 1)
                    }
                    .overlay(alignment: .top) {
                        RoundedRectangle(cornerRadius: 32, style: .continuous)
                            .fill(
                                LinearGradient(colors: [Color.white.opacity(0.16), Color.clear],
                                               startPoint: .top, endPoint: .center)
                            )
                    }
                    .overlay {
                        Text(glyph)
                            .font(.system(size: glyphFontSize, weight: .semibold, design: .rounded))
                            .foregroundStyle(DS.paperRaised)
                    }
                    .rotationEffect(.degrees(-7 + (isLive ? breathe * 0.8 : 0)))
                    .offset(x: 3, y: 2)
                    .shadow(color: Color.black.opacity(0.45), radius: 22, x: 0, y: 18)

                Circle()
                    .fill(DS.ember)
                    .frame(width: 10, height: 10)
                    .shadow(color: DS.ember.opacity(0.85), radius: 8)
                    .offset(x: 71, y: -83)
                    .opacity(isLive ? 1 : 0.86)

                HStack(spacing: 5) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 8, weight: .bold))
                    Text(L("只在本机"))
                        .font(DS.text(10.5, .semibold))
                }
                .foregroundStyle(DS.paperRaised.opacity(0.75))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.08), in: Capsule())
                .offset(x: 46, y: 92)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Permissions

private struct DictationModeCard: View {
    let title: String
    let detail: String
    let glyph: String
    let isDefault: Bool

    var body: some View {
        HStack(spacing: 12) {
            Keycap(glyph: glyph, size: 32, theme: .light)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(DS.text(13.5, .semibold))
                        .foregroundStyle(DS.ink)
                    if isDefault {
                        Pill(text: L("默认"), kind: .outline)
                    }
                }
                Text(detail)
                    .font(DS.text(11.5))
                    .foregroundStyle(DS.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(cornerRadius: 16)
        .accessibilityElement(children: .combine)
    }
}

private struct PermissionCard: View {
    enum Kind { case microphone, accessibility }
    @EnvironmentObject var state: AppState
    let kind: Kind

    private var permission: PermissionState {
        kind == .microphone ? state.permissions.microphone : state.permissions.accessibility
    }

    private var icon: String {
        kind == .microphone ? "mic.fill" : "accessibility"
    }

    private var title: String {
        kind == .microphone ? L("麦克风") : L("辅助功能")
    }

    private var detail: String {
        if permission == .granted {
            return kind == .microphone ? L("可以听到你说话") : L("可以监听说话键并写入文字")
        }
        return kind == .microphone ? L("用来捕捉你的声音") : L("用来监听说话键、把文字写进其他 App")
    }

    private var actionTitle: String {
        switch (kind, permission) {
        case (.microphone, .denied): return L("去设置")
        case (.microphone, _): return L("允许")
        case (.accessibility, .denied): return L("去设置")
        default: return L("开启")
        }
    }

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(permission == .granted ? DS.successSoft : DS.emberSoft)
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(permission == .granted ? DS.success : DS.emberDeep)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(DS.text(13, .semibold))
                        .foregroundStyle(DS.ink)
                    if permission == .granted {
                        Text(L("已允许"))
                            .font(DS.text(10.5, .semibold))
                            .foregroundStyle(DS.success)
                    }
                }
                Text(detail)
                    .font(DS.text(11.5))
                    .foregroundStyle(DS.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }

            Spacer(minLength: 6)

            if permission == .granted {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(DS.success)
            } else {
                Button(actionTitle) {
                    if kind == .microphone {
                        state.requestMicrophonePermission()
                    } else {
                        state.requestAccessibilityPermission()
                    }
                }
                .buttonStyle(MurmurButtonStyle(kind: .secondary, compact: true))
                .accessibilityLabel(L("{title}：{action}", ["title": title, "action": actionTitle]))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(cornerRadius: 16)
        .accessibilityIdentifier(kind == .microphone ? "permission-microphone" : "permission-accessibility")
    }
}
