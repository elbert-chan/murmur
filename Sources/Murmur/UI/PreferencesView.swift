import SwiftUI

struct PreferencesView: View {
    @EnvironmentObject var state: AppState

    private var languageBinding: Binding<String> {
        Binding(
            get: { state.settings.languageCode },
            set: { state.settings.languageCode = $0 }
        )
    }

    private var handsFreeBinding: Binding<HandsFreeShortcut> {
        Binding(
            get: { state.settings.handsFreeShortcut },
            set: { state.settings.handsFreeShortcut = $0 }
        )
    }

    private var uiLanguageBinding: Binding<AppLanguage> {
        Binding(
            get: { state.settings.uiLanguage },
            set: { state.settings.uiLanguage = $0 }
        )
    }

    private var microphoneBinding: Binding<String> {
        Binding(
            get: { state.settings.microphoneUID ?? "__default__" },
            set: { value in
                state.settings.microphoneUID = value == "__default__" ? nil : value
            }
        )
    }

    private var autoPasteBinding: Binding<Bool> {
        Binding(get: { state.settings.autoPaste }, set: { state.settings.autoPaste = $0 })
    }

    private var restoreBinding: Binding<Bool> {
        Binding(get: { state.settings.restoreClipboard }, set: { state.settings.restoreClipboard = $0 })
    }

    private var soundBinding: Binding<Bool> {
        Binding(get: { state.settings.soundFeedback }, set: { state.settings.soundFeedback = $0 })
    }

    private var preloadBinding: Binding<Bool> {
        Binding(get: { state.settings.preloadModel }, set: { state.settings.preloadModel = $0 })
    }

    private var mirrorBinding: Binding<Bool> {
        Binding(get: { state.settings.preferMirror }, set: { state.settings.preferMirror = $0 })
    }

    private var modelITNBinding: Binding<Bool> {
        Binding(
            get: { activeModelSupportsITN && state.settings.useModelITN },
            set: { state.settings.useModelITN = $0 }
        )
    }

    private var numberNormalizationBinding: Binding<NumberNormalizationMode> {
        Binding(
            get: { state.settings.numberNormalizationMode },
            set: { state.settings.numberNormalizationMode = $0 }
        )
    }

    private var activeModelSupportsITN: Bool {
        state.activeModel?.supportsITN == true
    }

    private var micDetail: String {
        if let uid = state.settings.microphoneUID {
            if let device = state.microphoneDevices.first(where: { $0.uid == uid }) {
                if device.uid == AudioDevices.builtInMicrophoneUID {
                    return L("正在使用 {name}。屏幕合上时它会自动停用，改用系统默认麦克风。", ["name": device.name])
                }
                return L("正在使用 {name}。拔掉或断开时会自动改用系统默认麦克风。", ["name": device.name])
            }
            return L("之前选择的麦克风暂时不可用，会自动改用系统默认设备。")
        }
        if let defaultDevice = state.microphoneDevices.first(where: { $0.isDefault }) {
            return L("使用系统默认输入设备：{name}。", ["name": defaultDevice.name])
        }
        return L("使用系统当前的默认输入设备。")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageHeader(
                    title: L("把 Murmur 调成你的习惯。"),
                    subtitle: L("这里的改动会立即生效，没有“保存”按钮。")
                )

                SettingsGroup(title: L("界面与语言")) {
                    SettingRow(
                        title: L("界面语言"),
                        detail: L("跟随系统会使用 macOS 的首选语言；更改后界面立即切换，不影响识别语言。")
                    ) {
                        Picker(L("界面语言"), selection: uiLanguageBinding) {
                            ForEach(AppLanguage.allCases) { language in
                                Text(language.displayName).tag(language)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 140)
                    }
                }

                SettingsGroup(title: L("说话方式")) {
                    SettingRow(
                        title: L("按住说话键"),
                        detail: L("按住开始，松开后转写。默认是左 / 右 Option；也可以换成 Fn、右侧 Command 或 F5。按住 Option 时按其它键会放行并取消这次听写；免按住快捷键除外。Esc 随时取消。")
                    ) {
                        HoldKeySelector()
                    }
                    SettingDivider()
                    SettingRow(
                        title: L("免按住快捷键"),
                        detail: L("按一次开始连续听写，再按一次结束并转写；Esc 取消。默认 ⌃⇧ Space；可选 ⌥ Space、⌃ Space 或关闭；⌃ Space 可能与系统输入法切换冲突。")
                    ) {
                        Picker(L("免按住快捷键"), selection: handsFreeBinding) {
                            ForEach(HandsFreeShortcut.allCases) { shortcut in
                                Text(shortcut.title).tag(shortcut)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 120)
                        .disabled(state.isDictationBusy)
                    }
                    SettingDivider()
                    SettingRow(
                        title: L("识别语言"),
                        detail: L("自动识别适合中英混说；固定语言后，短句和口音的识别会更稳定。")
                    ) {
                        Picker(L("识别语言"), selection: languageBinding) {
                            ForEach(LanguageOption.all) { option in
                                Text(option.title).tag(option.id)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 132)
                        .disabled(state.isDictationBusy)
                    }
                    SettingDivider()
                    SettingRow(title: L("麦克风"), detail: micDetail) {
                        Picker(L("麦克风"), selection: microphoneBinding) {
                            Text(L("系统默认")).tag("__default__")
                            ForEach(state.microphoneDevices) { device in
                                Text(device.isDefault ? L("{name}（系统默认）", ["name": device.name]) : device.name)
                                    .tag(device.uid)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(maxWidth: 220)
                        .disabled(state.isDictationBusy)
                    }
                }

                SettingsGroup(title: L("写入方式")) {
                    SettingRow(
                        title: L("自动粘贴到当前输入框"),
                        detail: L("说完松开后，本地模型完成转写，再把整段文字写进光标所在的位置。原窗口不在前台时，会保留在剪贴板里。")
                    ) {
                        SettingsToggle(isOn: autoPasteBinding)
                            .accessibilityLabel(L("自动粘贴到当前输入框"))
                    }
                    SettingDivider()
                    SettingRow(
                        title: L("粘贴后恢复剪贴板"),
                        detail: L("开启后，Murmur 只会临时把这段文字放进剪贴板：粘贴完成后，如果剪贴板里仍是这段文字，就恢复原来的剪贴板内容。")
                    ) {
                        SettingsToggle(isOn: restoreBinding, disabled: !state.settings.autoPaste)
                            .accessibilityLabel(L("粘贴后恢复剪贴板"))
                    }
                    SettingDivider()
                    SettingRow(
                        title: L("声音反馈"),
                        detail: L("开始和结束听写时播放一个很轻的系统提示音。")
                    ) {
                        SettingsToggle(isOn: soundBinding)
                            .accessibilityLabel(L("声音反馈"))
                    }
                }

                SettingsGroup(title: L("数字与 ITN")) {
                    SettingRow(
                        title: L("使用模型自带的 ITN"),
                        detail: activeModelSupportsITN
                            ? L("模型会把口语中的数字、日期、标点整理成书面形式。关闭后由 Murmur 补偿 ITN。")
                            : L("当前模型不支持 ITN，由 Murmur 补偿 ITN。")
                    ) {
                        SettingsToggle(isOn: modelITNBinding, disabled: !activeModelSupportsITN)
                            .accessibilityLabel(L("使用模型自带的 ITN"))
                    }
                    SettingDivider()
                    SettingRow(
                        title: L("Murmur 补偿 ITN"),
                        detail: L("默认始终补偿：模型 ITN 之后，Murmur 再补扫漏掉的数字。自动模式会在模型 ITN 生效时跳过，也可以选择不补偿。")
                    ) {
                        Picker(L("Murmur 补偿 ITN"), selection: numberNormalizationBinding) {
                            ForEach(NumberNormalizationMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 176)
                    }
                }

                SettingsGroup(title: L("启动与模型")) {
                    SettingRow(
                        title: L("启动时预热模型"),
                        detail: L("打开 Murmur 后就把当前模型载入内存，第一句话不用等。")
                    ) {
                        SettingsToggle(isOn: preloadBinding)
                            .accessibilityLabel(L("启动时预热模型"))
                    }
                    SettingDivider()
                    SettingRow(
                        title: L("登录时自动启动"),
                        detail: L("登录 macOS 后在后台启动，随时可以按住说话。如果系统要求确认，会打开“登录项”设置。")
                    ) {
                        SettingsToggle(
                            isOn: Binding(
                                get: { state.settings.launchAtLogin },
                                set: { state.setLaunchAtLogin($0) }
                            )
                        )
                        .accessibilityLabel(L("登录时自动启动"))
                    }
                    SettingDivider()
                    SettingRow(
                        title: L("优先使用国内镜像下载"),
                        detail: L("先尝试 hf-mirror.com；连不上时自动回退到 Hugging Face。已下载的模型不受影响。")
                    ) {
                        SettingsToggle(isOn: mirrorBinding)
                            .accessibilityLabel(L("优先使用国内镜像下载"))
                    }
                }

                SettingsGroup(title: L("数据与本机")) {
                    SettingRow(
                        title: L("应用数据"),
                        detail: L("模型、历史和日志都在 ~/Library/Application Support/Murmur，不会同步到云端；偏好设置也只保存在本机。")
                    ) {
                        Button(L("打开文件夹")) {
                            state.revealSupportInFinder()
                        }
                        .buttonStyle(MurmurButtonStyle(kind: .secondary, compact: true))
                    }
                    SettingDivider()
                    SettingRow(
                        title: L("重新打开设置向导"),
                        detail: L("再看一遍权限、模型与使用步骤。已经下载的模型不会重复下载。")
                    ) {
                        Button(L("打开向导")) {
                            state.beginOnboarding(step: 0)
                        }
                        .buttonStyle(MurmurButtonStyle(kind: .secondary, compact: true))
                    }
                    SettingDivider()
                    SettingRow(
                        title: L("本地引擎日志"),
                        detail: L("排查问题时可以查看转写引擎的输出；日志只留在本机。")
                    ) {
                        Button(L("查看日志")) {
                            state.openLogsInFinder()
                        }
                        .buttonStyle(MurmurButtonStyle(kind: .secondary, compact: true))
                    }
                }

                Text(L("Murmur {version}  ·  转写引擎 transcribe.cpp 0.4.0  ·  模型目录源自 pi-voice", ["version": AppPaths.version]))
                    .font(DS.text(11))
                    .foregroundStyle(DS.faint)
                    .padding(.top, 2)
                    .padding(.leading, 2)
            }
            .padding(.horizontal, 42)
            .padding(.top, 45)
            .padding(.bottom, 36)
            .pageFrame(maxWidth: 940)
        }
        .scrollIndicators(.hidden)
        .background(DS.paper)
        .onAppear { state.refreshMicrophones() }
    }
}

private struct HoldKeySelector: View {
    @EnvironmentObject var state: AppState

    private func shortTitle(_ key: HoldKey) -> String {
        switch key {
        case .fn: return "Fn"
        case .option: return "Option"
        case .rightCommand: return L("右 Cmd")
        case .f5: return "F5"
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(HoldKey.allCases) { key in
                let selected = state.settings.holdKey == key
                Button {
                    guard !state.isDictationBusy else { return }
                    state.settings.holdKey = key
                } label: {
                    VStack(spacing: 2) {
                        Text(key.glyph)
                            .font(.system(size: key.glyph.count > 1 ? 14 : 16, weight: .semibold, design: .rounded))
                        Text(shortTitle(key))
                            .font(DS.text(9.5, .medium))
                    }
                    .foregroundStyle(selected ? DS.paperRaised : DS.ink.opacity(0.7))
                    .frame(width: 62, height: 40)
                    .background(
                        selected ? DS.ink : Color.clear,
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(state.isDictationBusy)
                .accessibilityLabel(L("按住说话键：{key}", ["key": key.title]))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(DS.sidebar.opacity(0.72), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(DS.line.opacity(0.6), lineWidth: 1)
        }
        .opacity(state.isDictationBusy ? 0.5 : 1)
    }
}
