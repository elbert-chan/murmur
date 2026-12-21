import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject var state: AppState

    private var step: Int { state.onboardingStep }
    /// Two recommended choices for this language; an installed active model
    /// that is not among them (e.g. when reopening the guide) is kept on top.
    private var onboardingModels: [CatalogModel] {
        var models = ModelCatalog.onboardingModelIDs(for: L10n.language).compactMap { ModelCatalog.model(for: $0) }
        if let active = ModelCatalog.model(for: state.settings.activeModelID),
           !models.contains(where: { $0.id == active.id }) {
            models.insert(active, at: 0)
        }
        return models
    }

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                OnboardingPoster()
                    .frame(width: 308)
                    .frame(maxHeight: .infinity)
                    .clipped()

                VStack(alignment: .leading, spacing: 0) {
                    stepHeader
                        .padding(.top, 44)

                    ZStack(alignment: .topLeading) {
                        stepContent
                            .id(step)
                            .transition(.asymmetric(
                                insertion: .opacity.combined(with: .offset(x: 12)),
                                removal: .opacity
                            ))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.top, 24)
                    .animation(.easeOut(duration: 0.22), value: step)

                    footer
                        .padding(.top, 14)
                }
                .padding(.horizontal, 36)
                .padding(.bottom, 26)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(DS.paper)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .background(DS.paper)
        }
        .ignoresSafeArea()
        .preferredColorScheme(.light)
        .environment(\.locale, L10n.locale)
        .id(state.settings.uiLanguage)
        .onAppear { state.refreshMicrophones() }
    }

    // MARK: Header

    private var stepHeader: some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                ForEach(0..<4, id: \.self) { index in
                    Capsule()
                        .fill(index == step ? DS.ink : (index < step ? DS.sageDeep.opacity(0.55) : DS.line))
                        .frame(width: index == step ? 24 : 8, height: 4)
                }
            }
            .animation(.easeOut(duration: 0.2), value: step)
            Spacer()
            Text(L("第 {step} 步，共 4 步", ["step": "\(step + 1)"]))
                .font(DS.text(11, .medium))
                .foregroundStyle(DS.muted)
        }
    }

    // MARK: Step content

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case 0: welcomeStep
        case 1: permissionsStep
        case 2: modelStep
        default: readyStep
        }
    }

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 9) {
                Text(L("嗨，我是 Murmur。"))
                    .font(DS.display(30, .semibold))
                    .foregroundStyle(DS.ink)
                    .kerning(-0.4)
                Text(L("一个住在菜单栏里的本地听写工具。你只管说，转写和整理都在这台 Mac 上完成。"))
                    .font(DS.text(14))
                    .foregroundStyle(DS.muted)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 15) {
                WelcomeFeature(
                    symbol: "waveform",
                    title: L("按住说，松开完成"),
                    detail: L("不用切换窗口，也不用找录音按钮。")
                )
                WelcomeFeature(
                    symbol: "text.cursor",
                    title: L("文字直接写进当前 App"),
                    detail: L("光标在哪里，话就落在哪里。")
                )
                WelcomeFeature(
                    symbol: "lock.shield",
                    title: L("从声音到文字，都不离开本机"),
                    detail: L("没有云端账号，也没有订阅。模型下载一次，之后离线可用。")
                )
            }
            .padding(.top, 4)
        }
    }

    private var permissionsStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 9) {
                Text(L("给 Murmur 两项系统权限。"))
                    .font(DS.display(29, .semibold))
                    .foregroundStyle(DS.ink)
                    .kerning(-0.4)
                Text(L("macOS 需要你亲自允许，Murmur 才能听到你，并把文字写进其他 App。"))
                    .font(DS.text(13.5))
                    .foregroundStyle(DS.muted)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 10) {
                OnboardingPermissionRow(kind: .microphone)
                OnboardingPermissionRow(kind: .accessibility)
            }

            HStack(spacing: 6) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10, weight: .semibold))
                Text(state.permissions.allGranted
                     ? L("两项权限都已就绪，可以继续了。")
                     : L("授权后回到这里，状态会自动更新。"))
                    .font(DS.text(12))
            }
            .foregroundStyle(state.permissions.allGranted ? DS.success : DS.muted)

            if state.permissions.microphone == .denied || state.permissions.accessibility != .granted {
                Text(L("没有看到开关？点「去设置」会在系统设置里打开对应页面。"))
                    .font(DS.text(11.5))
                    .foregroundStyle(DS.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var modelStep: some View {
        let selected = ModelCatalog.model(for: state.onboardingSelectedModelID) ?? onboardingModels[0]
        let selectedState = state.models.state(for: selected.id)
        let installed = state.models.isInstalled(selected.id)
        let optionsLocked = !state.models.activeDownloads.isEmpty

        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("选一个本地模型。"))
                    .font(DS.display(29, .semibold))
                    .foregroundStyle(DS.ink)
                    .kerning(-0.4)
                Text(L10n.language.isChinese
                     ? L("第一次需要下载一次；之后断网也能用。不确定就选推荐的 Qwen3，中文最稳。")
                     : L("下载一次后即可离线使用。不确定？英文推荐 Whisper Large v3 Turbo。"))
                    .font(DS.text(13.5))
                    .foregroundStyle(DS.muted)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 10) {
                ForEach(onboardingModels) { model in
                    OnboardingModelOption(
                        model: model,
                        selected: state.onboardingSelectedModelID == model.id,
                        installed: state.models.isInstalled(model.id)
                    ) {
                        guard optionsLocked else { return }
                        state.onboardingSelectedModelID = model.id
                        if state.models.isInstalled(model.id) {
                            state.selectModel(model)
                        }
                    }
                    .disabled(optionsLocked && state.onboardingSelectedModelID != model.id)
                }
            }

            modelStatus(selected: selected, state: selectedState, installed: installed)
        }
    }

    @ViewBuilder
    private func modelStatus(selected: CatalogModel,
                             state downloadState: ModelDownloadState,
                             installed: Bool) -> some View {
        switch downloadState {
        case .downloading(let progress, let received, let total):
            VStack(alignment: .leading, spacing: 7) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(DS.lineSoft)
                        Capsule()
                            .fill(LinearGradient(colors: [DS.sageDeep, DS.ember], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(5, geometry.size.width * max(0.008, progress)))
                    }
                }
                .frame(height: 6)

                HStack {
                    Text(L("正在下载 {percent}%  ·  {received} / {total}", [
                        "percent": "\(Int((progress * 100).rounded()))",
                        "received": ModelCatalog.formatBytes(received),
                        "total": ModelCatalog.formatBytes(total)
                    ]))
                        .font(DS.mono(10.5))
                        .foregroundStyle(DS.muted)
                    Spacer()
                    Button(L("取消")) {
                        state.cancelDownload(selected)
                    }
                    .buttonStyle(.plain)
                    .font(DS.text(11.5, .semibold))
                    .foregroundStyle(DS.muted)
                }
            }
            .padding(.top, 2)
        case .verifying:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).scaleEffect(0.8)
                Text(L("下载完成，正在校验文件完整性…"))
                    .font(DS.text(12))
                    .foregroundStyle(DS.muted)
            }
        case .error(let message):
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.top, 1)
                Text(message)
                    .font(DS.text(12))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Button(L("关闭")) { state.dismissModelError(selected) }
                    .buttonStyle(.plain)
                    .font(DS.text(11.5, .semibold))
            }
            .foregroundStyle(DS.emberDeep)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(DS.emberSoft.opacity(0.72), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        case .idle:
            if installed {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                    Text(L("{name} 已安装，可以继续。", ["name": selected.name]))
                }
                .font(DS.text(12))
                .foregroundStyle(DS.success)
            } else {
                Text(L("下载只进行一次。模型文件会校验后保存在本机，不上传任何内容。"))
                    .font(DS.text(11.5))
                    .foregroundStyle(DS.faint)
            }
        }
    }

    private var readyStep: some View {
        let selected = ModelCatalog.model(for: state.onboardingSelectedModelID) ?? ModelCatalog.all[0]
        let activeReady = state.activeModelInstalled && state.settings.activeModelID == selected.id
        let handsFreeTitle = state.settings.handsFreeShortcut == .off ? nil : state.settings.handsFreeShortcut.title

        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(handsFreeTitle.map {
                    L("好了，按住 {key} 或按 {shortcut} 来试。", ["key": state.currentKeyGlyph, "shortcut": $0])
                } ?? L("好了，按住 {key} 试试看。", ["key": state.currentKeyGlyph]))
                    .font(DS.display(29, .semibold))
                    .foregroundStyle(DS.ink)
                    .kerning(-0.4)
                Text(handsFreeTitle.map {
                    L("在任意 App 的输入框里，按住 {key} 说话，松开即定稿；或按 {shortcut} 开始免按住，再按一次结束。Murmur 会在本机转写，然后把文字放到光标所在的位置。",
                      ["key": state.currentKeyGlyph, "shortcut": $0])
                } ?? L("在任意 App 的输入框里按住 {key}，说完再松开。Murmur 会在本机转写，然后把文字放到光标所在的位置。",
                        ["key": state.currentKeyGlyph]))
                    .font(DS.text(13.5))
                    .foregroundStyle(DS.muted)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Keycap(glyph: state.currentKeyGlyph, size: 58, theme: .light)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 3)

            HStack(spacing: 8) {
                ReadyFlowStep(symbol: "mic.fill", title: L("按住说话"))
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(DS.faint)
                ReadyFlowStep(symbol: "waveform", title: L("松开转写"))
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(DS.faint)
                ReadyFlowStep(symbol: "text.cursor", title: L("文字出现"))
            }
            .frame(maxWidth: .infinity)

            VStack(alignment: .leading, spacing: 8) {
                if !state.permissions.allGranted {
                    OnboardingWarning(
                        text: L("系统权限还没有全部开启，按住说话键暂时不会生效。"),
                        buttonTitle: L("去开启")
                    ) {
                        withAnimation(.easeOut(duration: 0.2)) { state.onboardingStep = 1 }
                    }
                }
                if !activeReady {
                    OnboardingWarning(
                        text: state.activeModelInstalled
                            ? L("请选定刚才下载的模型，然后再开始使用。")
                            : L("还需要一个本地模型。"),
                        buttonTitle: L("去选模型")
                    ) {
                        withAnimation(.easeOut(duration: 0.2)) { state.onboardingStep = 2 }
                    }
                }
                if let handsFreeTitle {
                    ReadyTip(symbol: "hand.tap", text: L("按 {shortcut} 可以开始免按住听写，再按一次结束；两种方式随时可用。", ["shortcut": handsFreeTitle]))
                }
                ReadyTip(symbol: "doc.on.clipboard", text: L("如果原窗口不在前台，文字会留在剪贴板里，按 ⌘V 也可以粘贴。"))
                ReadyTip(symbol: "escape", text: L("按住 Esc 可以随时取消。正在说的内容不会被写入。"))
            }
            .padding(.top, 2)
        }
    }

    // MARK: Footer

    @ViewBuilder
    private var footer: some View {
        switch step {
        case 0:
            HStack {
                Spacer()
                Button(L("开始设置")) {
                    go(1)
                }
                .buttonStyle(MurmurButtonStyle(kind: .primary))
                .accessibilityIdentifier("onboarding-start")
            }
        case 1:
            HStack(spacing: 12) {
                Button(L("上一步")) { go(0) }
                    .buttonStyle(MurmurButtonStyle(kind: .quiet))
                Spacer()
                Button(L("暂时跳过")) { go(2) }
                    .buttonStyle(MurmurButtonStyle(kind: .quiet))
                    .accessibilityIdentifier("onboarding-skip-permissions")
                Button(L("下一步")) { go(2) }
                    .buttonStyle(MurmurButtonStyle(kind: .primary))
                    .disabled(!state.permissions.allGranted)
                    .accessibilityIdentifier("onboarding-permissions-next")
            }
        case 2:
            modelFooter
        default:
            HStack(spacing: 12) {
                Button(L("上一步")) { go(2) }
                    .buttonStyle(MurmurButtonStyle(kind: .quiet))
                Spacer()
                Button(L("开始使用 Murmur")) {
                    if let selected = ModelCatalog.model(for: state.onboardingSelectedModelID),
                       state.models.isInstalled(selected.id),
                       state.settings.activeModelID != selected.id {
                        state.selectModel(selected)
                    }
                    state.finishOnboarding()
                }
                .buttonStyle(MurmurButtonStyle(kind: .primary))
                .disabled(!state.activeModelInstalled)
                .accessibilityIdentifier("onboarding-finish")
            }
        }
    }

    @ViewBuilder
    private var modelFooter: some View {
        let selected = ModelCatalog.model(for: state.onboardingSelectedModelID) ?? onboardingModels[0]
        let selectedState = state.models.state(for: selected.id)
        let installed = state.models.isInstalled(selected.id)

        HStack(spacing: 12) {
            Button(L("上一步")) { go(1) }
                .buttonStyle(MurmurButtonStyle(kind: .quiet))

            Spacer()

            switch selectedState {
            case .downloading, .verifying:
                Button(L("正在下载…")) {}
                    .buttonStyle(MurmurButtonStyle(kind: .primary))
                    .disabled(true)
            case .error:
                Button(L("重试下载")) {
                    state.retryDownload(selected)
                }
                .buttonStyle(MurmurButtonStyle(kind: .primary))
                .accessibilityIdentifier("onboarding-retry-download")
            case .idle:
                if installed {
                    Button(L("继续")) {
                        go(3)
                    }
                    .buttonStyle(MurmurButtonStyle(kind: .primary))
                    .accessibilityIdentifier("onboarding-model-next")
                } else {
                    Button(L("下载 {size}", ["size": selected.sizeText])) {
                        state.onboardingSelectedModelID = selected.id
                        state.downloadModel(selected)
                    }
                    .buttonStyle(MurmurButtonStyle(kind: .primary))
                    .disabled(!state.models.activeDownloads.isEmpty)
                    .accessibilityIdentifier("onboarding-download")
                }
            }
        }
    }

    private func go(_ value: Int) {
        withAnimation(.easeOut(duration: 0.2)) {
            state.onboardingStep = max(0, min(3, value))
        }
    }
}

// MARK: - Poster

private struct OnboardingPoster: View {
    var body: some View {
        ZStack {
            DS.ink

            Circle()
                .fill(DS.sage.opacity(0.20))
                .frame(width: 290, height: 290)
                .blur(radius: 82)
                .offset(x: 140, y: -210)
            Circle()
                .fill(DS.ember.opacity(0.16))
                .frame(width: 190, height: 190)
                .blur(radius: 60)
                .offset(x: 130, y: 170)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    BrandMark(size: 30, onDark: true)
                    Text("Murmur")
                        .font(DS.display(20, .bold))
                        .foregroundStyle(DS.paperRaised)
                }
                .padding(.top, 48)
                .padding(.horizontal, 28)

                Text(L("让说的话，\n直接落成文字。"))
                    .font(DS.display(30, .semibold))
                    .foregroundStyle(DS.paperRaised)
                    .lineSpacing(7)
                    .kerning(-0.3)
                    .padding(.top, 66)
                    .padding(.horizontal, 28)

                Text(L("不切换窗口，不等云端。\n按住一个键，说完就松开。"))
                    .font(DS.text(13.5))
                    .foregroundStyle(DS.paperRaised.opacity(0.57))
                    .lineSpacing(5)
                    .padding(.top, 17)
                    .padding(.horizontal, 28)

                Spacer(minLength: 10)

                OnboardingWaveArt()
                    .frame(height: 148)
                    .frame(maxWidth: .infinity)

                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(L("声音只留在这台 Mac"))
                        .font(DS.text(11.5, .medium))
                }
                .foregroundStyle(DS.paperRaised.opacity(0.48))
                .padding(.horizontal, 28)
                .padding(.bottom, 26)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct OnboardingWaveArt: View {
    private let heights: [CGFloat] = [18, 38, 64, 88, 52, 108, 76, 42, 26, 58, 34]
    private let colors: [Color] = [
        DS.sage.opacity(0.22), DS.sage.opacity(0.35), DS.sage.opacity(0.55),
        DS.sage.opacity(0.8), DS.sage.opacity(0.42), DS.ember, DS.paperRaised.opacity(0.85),
        DS.sage.opacity(0.65), DS.sage.opacity(0.4), DS.sage.opacity(0.28), DS.sage.opacity(0.18)
    ]

    var body: some View {
        ZStack {
            Circle()
                .stroke(DS.sage.opacity(0.13), lineWidth: 1)
                .frame(width: 220, height: 220)
            Circle()
                .stroke(DS.sage.opacity(0.07), lineWidth: 1)
                .frame(width: 290, height: 290)
            HStack(alignment: .center, spacing: 9) {
                ForEach(Array(heights.enumerated()), id: \.offset) { index, height in
                    Capsule()
                        .fill(colors[index])
                        .frame(width: 8, height: height)
                }
            }
        }
    }
}

// MARK: - Step pieces

private struct WelcomeFeature: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(DS.sageSoft)
                Image(systemName: symbol)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(DS.sageDeep)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(DS.text(13.5, .semibold))
                    .foregroundStyle(DS.ink)
                Text(detail)
                    .font(DS.text(12.5))
                    .foregroundStyle(DS.muted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct OnboardingPermissionRow: View {
    enum Kind { case microphone, accessibility }
    @EnvironmentObject var state: AppState
    let kind: Kind

    private var permission: PermissionState {
        kind == .microphone ? state.permissions.microphone : state.permissions.accessibility
    }

    private var granted: Bool { permission == .granted }

    private var title: String { kind == .microphone ? L("麦克风") : L("辅助功能") }

    private var detail: String {
        kind == .microphone
            ? L("用来听到你说话。录音只留在内存里，不会写入磁盘。")
            : L("用来监听说话键并模拟 ⌘V 粘贴。Murmur 不会读取或收集你的文档。")
    }

    private var icon: String { kind == .microphone ? "mic.fill" : "accessibility" }

    private var buttonTitle: String {
        switch (kind, permission) {
        case (.microphone, .notDetermined): return L("允许麦克风")
        case (.microphone, _): return L("去系统设置")
        case (.accessibility, .notDetermined): return L("开启辅助功能")
        default: return L("去系统设置")
        }
    }

    private func act() {
        if kind == .microphone {
            state.requestMicrophonePermission()
        } else {
            state.requestAccessibilityPermission()
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(granted ? DS.successSoft : (kind == .microphone ? DS.sageSoft : DS.emberSoft))
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(granted ? DS.success : (kind == .microphone ? DS.sageDeep : DS.emberDeep))
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(DS.text(13.5, .semibold))
                    .foregroundStyle(DS.ink)
                Text(detail)
                    .font(DS.text(11.5))
                    .foregroundStyle(DS.muted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            if granted {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.circle.fill")
                    Text(L("已允许"))
                }
                .font(DS.text(12, .semibold))
                .foregroundStyle(DS.success)
            } else {
                Button(buttonTitle, action: act)
                    .buttonStyle(MurmurButtonStyle(kind: .secondary, compact: true))
                    .accessibilityIdentifier(kind == .microphone ? "onboarding-permit-microphone" : "onboarding-permit-accessibility")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .panel(cornerRadius: 16)
    }
}

private struct OnboardingModelOption: View {
    let model: CatalogModel
    let selected: Bool
    let installed: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .strokeBorder(selected ? DS.ink : DS.line, lineWidth: selected ? 5.5 : 1)
                        .frame(width: 18, height: 18)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text(model.name)
                            .font(DS.display(14.5, .semibold))
                            .foregroundStyle(DS.ink)
                        if let badge = model.badge {
                            Pill(text: badge, kind: .accent)
                        }
                        if installed {
                            HStack(spacing: 3) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                                Text(L("已安装"))
                            }
                            .font(DS.text(10.5, .semibold))
                            .foregroundStyle(DS.success)
                        }
                    }
                    Text(model.summary)
                        .font(DS.text(11.5))
                        .foregroundStyle(DS.muted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 6)
                Text(model.sizeText)
                    .font(DS.mono(10.5))
                    .foregroundStyle(DS.muted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                selected ? Color(hex: "#F8FBF7") : DS.panel,
                in: RoundedRectangle(cornerRadius: 15, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(selected ? DS.sageDeep.opacity(0.52) : DS.line.opacity(0.85),
                                  lineWidth: selected ? 1.4 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(installed
            ? L("{name}，{tagline}，{size}，已安装", ["name": model.name, "tagline": model.tagline, "size": model.sizeText])
            : L("{name}，{tagline}，{size}", ["name": model.name, "tagline": model.tagline, "size": model.sizeText]))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("onboarding-model-\(model.id)")
    }
}

private struct OnboardingWarning: View {
    let text: String
    let buttonTitle: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DS.emberDeep)
            Text(text)
                .font(DS.text(12))
                .foregroundStyle(DS.emberDeep)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(buttonTitle, action: action)
                .buttonStyle(MurmurButtonStyle(kind: .danger, compact: true))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(DS.emberSoft.opacity(0.75), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

private struct ReadyTip: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(DS.muted)
                .frame(width: 14)
                .padding(.top, 2)
            Text(text)
                .font(DS.text(12))
                .foregroundStyle(DS.muted)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ReadyFlowStep: View {
    let symbol: String
    let title: String

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle().fill(DS.sageSoft)
                Image(systemName: symbol)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(DS.sageDeep)
            }
            .frame(width: 34, height: 34)
            Text(title)
                .font(DS.text(11, .medium))
                .foregroundStyle(DS.muted)
        }
        .frame(maxWidth: .infinity)
    }
}
