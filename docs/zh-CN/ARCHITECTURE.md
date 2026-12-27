# 架构

[English](../ARCHITECTURE.md) | 简体中文

Murmur 是一个原生 macOS 菜单栏应用（SwiftUI + AppKit），另有一个小而常驻的 Node 辅助进程负责本地转写。没有服务器、账号或云服务。界面提供 English 与简体中文；音频、模型、历史与设置都留在本机。

## 源码地图

```
Sources/Murmur/
├── App/
│   ├── main.swift            NSApplication 入口
│   ├── AppDelegate.swift     状态栏图标、菜单、窗口与应用生命周期
│   ├── AppPaths.swift        数据/资源位置与 bundle 版本
│   └── AppState.swift        核心 @MainActor 协调器
├── Audio/
│   ├── AudioDevices.swift    CoreAudio 输入设备枚举
│   ├── AudioRecorder.swift   AVCaptureSession → 16 kHz 单声道 Float32 PCM
│   ├── HotkeyMonitor.swift   CGEventTap：按住键、免按住组合键、Esc
│   └── TranscriptionClient.swift  与 Node helper 的 JSON-lines 桥接
├── Dictation/
│   ├── TextNormalizer.swift  保守清理与 cleanFinal
│   ├── NumberNormalizer.swift  中文数字书写规范的确定性后处理
│   └── TextInserter.swift    AX 焦点检查、剪贴板快照/恢复、⌘V
├── Domain/
│   ├── Localization.swift    AppLanguage、ResolvedAppLanguage、L10n 查表
│   ├── Models.swift          设置、活动/HUD 类型、错误、界面枚举
│   ├── ModelCatalog.swift    固定模型元数据、URL、随语言而变的默认值
│   ├── ModelStore.swift      断点续传下载、校验、安装/移除
│   ├── HistoryStore.swift    本地 JSON 历史
│   └── Permissions.swift     麦克风/辅助功能状态与请求
├── Support/
│   ├── SelfTest.swift        `--self-test` 的内置检查
│   └── QAController.swift    可选 QA 测试通道（`MURMUR_QA=1`）
└── UI/
    ├── ...                   视图、HUD 控制器、窗口协调器
```

```
Resources/
├── Info.plist                bundle 元数据、版本、声明的本地化
├── en.lproj/                 Localizable.strings、InfoPlist.strings
├── zh-Hans.lproj/            Localizable.strings 恒等表、InfoPlist.strings
├── AppIcon.icns              应用图标
└── Helper/                   helper.mjs 及其 npm 清单

.github/workflows/release.yml GitHub Release 流水线
scripts/                      build.sh、make_dmg.sh、generate_icon.py
docs/zh-CN/                   本文档与 DEVELOPMENT.md 的简体中文译本
```

`Resources/Helper/helper.mjs` 是我们唯一随应用分发的 JavaScript。`scripts/build.sh` 会用 Node 及其锁定文件固定的依赖把它装进应用 bundle，并把两个 `.lproj` 目录复制到 `Contents/Resources/`。

## 本地化与语言

Murmur 有两个相互独立的语言设置：

| 设置 | 存储位置 | 选项 | 控制范围 |
|---|---|---|---|
| 界面语言 | `AppSettings.uiLanguage` | 跟随系统（`system`）、English（`en`）、简体中文（`zh-Hans`） | 窗口、菜单、HUD 文案、toast、错误、辅助功能标签 |
| 识别语言 | `AppSettings.languageCode` | `auto`、`zh`、`en`、`yue`、`ja`、`ko` | 传给转写 helper 的语言 |

「设置 → 界面与语言」中的界面语言选择器写入 `uiLanguage`；识别语言选择器写入 `languageCode`，两者互不影响。

`AppLanguage` 是用户保存的选择；`ResolvedAppLanguage` 是实际生效的界面语言（`en` 或 `zh-Hans`）。`AppLanguage.resolved(_:preferredLanguages:)` 在 macOS 首选语言的第一项以 `zh` 开头时把 `system` 解析为简体中文，否则解析为 English。显式选择会覆盖系统偏好。修改识别语言不会改变界面语言，反之亦然。

`AppState` 在启动时以及 `uiLanguage` 变化时应用语言，因此切换无需重启。`L10n` 是界面文案的唯一查表入口：

- 源键是简体中文文案。缺少英文条目时会回退到可读的中文原文，而不是暴露原始键。
- 英文文案由 `Resources/en.lproj/Localizable.strings` 一次性载入。
- `Resources/zh-Hans.lproj/Localizable.strings` 是恒等表：每个键都映射到自身，避免 SwiftUI 的 locale 查询回退到英文。
- 动态文案使用命名占位符（`{key}`、`{version}`），由 `L("…", ["key": value])` 填充；译文不依赖位置化的格式说明符。
- 视图会设置 `L10n.locale`；主窗口与引导页还把 `uiLanguage` 作为视图标识（`.id`），切换语言时会重建。

`Resources/en.lproj/InfoPlist.strings` 与 `Resources/zh-Hans.lproj/InfoPlist.strings` 用于本地化系统展示的文案，例如麦克风用途说明与版权。macOS 根据系统首选语言选择它们，不受应用内界面语言设置影响。`Resources/Info.plist` 声明 `CFBundleDevelopmentRegion = en` 和 `CFBundleLocalizations = [en, zh-Hans]`；`scripts/build.sh` 会把两个 `.lproj` 目录打进应用 bundle。

### 首次启动默认值

全新安装时，`AppSettings.firstLaunch()` 根据系统语言选择主模型与下载源：

| 系统语言 | 默认最终模型 | 下载源 |
|---|---|---|
| 中文（首选语言第一项以 `zh` 开头） | Qwen3-ASR 0.6B | 优先使用国内镜像（`hf-mirror.com`） |
| English 或其他语言 | Whisper Large v3 Turbo | Hugging Face（`huggingface.co`），不启用镜像 |

`ModelCatalog.recommendedFinalModelID(for:)` 集中管理模型选择；`ModelCatalog.onboardingModelIDs(for:)` 按解析后的界面语言提供引导页的两个推荐：English 为 Whisper Large v3 Turbo 与 Qwen3-ASR 0.6B，中文为 Qwen3-ASR 0.6B 与 SenseVoice Small。重新打开引导页时，若当前主模型不在推荐列表中，会把它放在最前面。

这些默认值只在没有已保存设置时生效。`SettingsStore.load()` 只要发现 `murmur.settings.v1` 的 JSON 就原样返回，所以已有用户选择的模型与镜像偏好会被保留；之后再改界面语言也不会改写这两项选择。

## 运行时流程

```
hotkey ──▶ AppState.beginRecording
              ├─ AVCaptureSession (16 kHz mono Float32 in memory)
              └─ HUD .listening (260×30 voice strip)
```

松开按键（或第二次按免按住快捷键）后：

```
release / second shortcut
  └─ finishRecording
       ├─ HUD .transcribing (quiet breathing line)
       ├─ active final model transcribes the full PCM buffer
       ├─ TextNormalizer.cleanFinal (cleanup + Arabic digit normalization)
       ├─ TextInserter.insert — one clipboard + ⌘V paste into the focused field
       ├─ HistoryStore.add
       └─ HUD .settled (句读 / Full Stop, ~2 s) → hidden
```

### 录音

`AudioRecorder` 使用只输入、不输出的 `AVCaptureSession`，通过 `AVCaptureAudioDataOutput.audioSettings` 请求 16 kHz 单声道 Float32。这样可以避开 `AVAudioEngine` 隐式的输出/聚合设备——当系统默认输出是蓝牙耳机时，那条路径可能静默失败。`AudioRecorder.snapshotSamples()` 提供受锁保护的副本供采集看门狗检查；完整缓冲区（最长 3 分钟）在停止录音后用于最终转写。

`AppState` 在采集前调用 `AudioDevices.planMicrophone`：内置显示屏在线（开盖）时，蓝牙默认输入会改用内置麦克风；合盖时，已选的内置麦克风会回退到系统默认输入（若不是内置麦克风）或其他已连接的蓝牙麦克风；两者都不可用时 HUD 会提示需要麦克风。若之后 1.2 秒内没有收到音频缓冲区，采集看门狗只发出警告；蓝牙输入会显示“正在连接”，再等最多 4.8 秒才再次警告。它绝不会从音频回调里重启采集会话。

### Helper 协议

`TranscriptionClient` 会启动：

```
Contents/Resources/Helper/runtime/node helper.mjs
```

请求与响应是经 stdin/stdout 传输的换行分隔 JSON。

| 命令 | 用途 |
|---|---|
| `load {modelPath}` | 加载或复用最终模型 |
| `transcribe {pcm, language, itn?}` | 整段音频转写（唯一的转写路径；仅对支持 ITN 的模型发送显式 `itn`） |
| `cancel` | 中止进行中的转写 |
| `ping` | 存活探测，回复 `pong` |
| `unload` | 释放已加载的模型 |
| `shutdown` | 退出 helper |

`loaded` 返回 `backend` 与 `device`；`result` 返回 `text`、`rawText`、`language`、`elapsedMs` 与 `timings`。`HelperMessage` 会解码文本、原文、语言、后端、设备与耗时，但不解码 `timings`。协议中没有流式或部分转写接口。

### 最终转写与剪贴板安全

松开按键后，应用用当前主模型（中文系统默认 Qwen3-ASR 0.6B，英文系统默认 Whisper Large v3 Turbo）转写完整缓冲区。用户说话期间不会插入任何文字；本地转写完成后，整段文字一次性出现在光标处。

在插入和记录历史之前，最终文本会经过 `TextNormalizer.cleanFinal`。支持 ITN 的模型（`SenseVoice Small`、`Fun-ASR-MLT-Nano`）会从 `AppSettings.itnParameter(for:)` 得到一个显式的 `itn` 参数：当 `useModelITN` 开启时默认为 `on`，由模型自己把口语数字、日期和标点整理成书面形式。默认情况下，`cleanFinal` 随后还会执行 `NumberNormalizer.normalize`，即确定性的 Murmur ITN 补偿（中文数字书写规范）：十及以上的确切数量、日期、时间、金额、百分比、单位、版本号和电话号码转成阿拉伯数字。它也会补上模型 ITN 漏掉的残余（例如孤立的 `三点一四一五九二六` 或 `v零点二点零`）。一至九的普通数量、所有约数（两三个人 / 一百多人 / 大约十个人）、英文数词、成语、分数与固定搭配保持原样。它会拒绝 `万一` 这类畸形数字序列，并区分序数语境：第一章 / 第一点 / 第一次 保持汉字，第1名 / 第2题 / 排名第二 使用阿拉伯数字。

`AppSettings.numberNormalizationMode` 默认是 `alwaysOn`。`automatic` 只在模型的 ITN 未生效时执行本地规范化，`alwaysOff` 则关闭它。不支持 ITN 的模型不会收到 `itn` 参数。设置 schema 2 之前保存的 `automatic` 选择会一次性迁移到 `alwaysOn`。

`TextInserter.insert` 通过剪贴板加一次 `⌘V` 粘贴文本。它会快照所有剪贴板条目；开启“粘贴后恢复剪贴板”时，0.45 秒后且仅当剪贴板仍是我们写入的内容时才恢复。焦点移走或焦点控件明显不是文本输入时，回退为仅复制。由于最终转写前不会插入任何文字，录音期间按 Esc 不会产生需要撤回的草稿；转写期间按 Esc 则取消进行中的 helper 请求。

### HUD

`HUDController` 持有一个不激活应用、可点击穿透的 `NSPanel`（620×170 pt）。`HUDView` 在底部 260×30 pt 的声纹丝里渲染内容：

- `.listening` — 由 `state.levels` 驱动的 `VoiceWaveform`。已选用的 **01 燃点 / Heat** 让每根柱子的高度、透明度与颜色跟随各自的音量（安静是灰绿、中等音量是暖橙、大声时是鲜橙），不再是固定的右侧强调色；带噪声门的自动增益（取当前/前一组共 56 根中第三低作为环境底噪，并留 0.04 的归一化电平门限）让环境噪声停在 4.4 pt 基线、静音时声纹丝不动，门限之上的部分再按最近峰值归一化到最高 28.5 pt；归档在 `docs/design/waveform-animations/`；
- `.transcribing` — `QuietWaveform`，一条低幅度的呼吸线；
- `.settled` — `FullStopMark`：声纹聚成一个 10 pt 空心句号，轻脉冲一次，再淡出；
- `.hint` — 引导完成后的紧凑双行胶囊：一行按住说话，一行免按住；免按住关闭时只显示按住行。文案经 `L10n` 本地化；没有标题、图标块或字标。
- `.message` — 仅在剪贴板回退和失败时显示的 568×114 pt 胶囊：含图标、标题、一行说明和很小的字标。

成功路径从不显示转写文本、模型名、耗时或大号结果卡片。选用的收束动画（05 句读 / Full Stop）归档在 `docs/design/hud-animations/`。

聆听声纹丝刻意放慢：`AudioRecorder` 每 80 ms 发出一次平滑后的 RMS 电平（-55…-12 dB 映射，45 ms attack / 130 ms release），`AppState` 保留前一组与当前 28 根柱的历史以及更新 epoch，`VoiceWaveform` 用 smoothstep 在两组之间插值，一次完整扫过约 2.24 秒。显示高度使用噪声门 + 自动增益：底噪取当前/前一组共 56 根中的第三低值，门限 = 底噪 + 0.04 且不低于 0.05（归一化电平），其上的部分按最近峰值归一化。呼吸涟漪按有声程度缩放，静音时完全静止；静音色为 `#96B3A1`。

### 模型管理

`ModelCatalog` 为每个模型固定具体的仓库、revision、文件名、字节数与 SHA-256。`ModelStore` 通过多连接 HTTP Range 下载、续传未完成的文件、校验 SHA-256，并原子安装到：

```
~/Library/Application Support/Murmur/Models/
```

提供四个模型：Qwen3-ASR 0.6B、Fun-ASR-MLT-Nano、SenseVoice Small、Whisper Large v3 Turbo。目录单模型上限为 2 GB，每条模型目录记录也会注明其家族是否提供 ITN。镜像偏好（`preferMirror`，中文首次启动为 `true`，英文首次启动为 `false`）决定所有模型下载使用 `hf-mirror.com` 还是 `huggingface.co`。已退役的 Nemotron 实时草稿模型和已移除的 2.19 GB Qwen3-ASR 1.7B 不再在目录中；启动时 `ModelStore.removeRetiredModelArtifacts()` 会一次性删除 `Models/` 中遗留的 GGUF 与分片下载文件，避免旧安装长期占用无用数据。

### 状态归属

- `AppState` 是 `@MainActor`，负责活动状态、设置、历史、模型状态与听写编排。
- `ModelStore` 同样是 `@MainActor`；它负责下载状态与已安装模型。
- `AudioRecorder`、`TranscriptionClient` 与 `HotkeyMonitor` 不是 actor；它们用锁/队列，并回调到主 actor。
- `L10n` 是进程级静态状态。`AppState` 管理其生命周期：初始化时应用已保存的 `uiLanguage`，设置变化时重新应用。
- UI 视图通过 `@EnvironmentObject` 观察 `AppState`；局部视图状态使用 `@StateObject` + 小型 `ViewState` 辅助。

## 失败时的行为

| 失败情况 | 行为 |
|---|---|
| 麦克风被拒绝 | HUD 请求权限并打开权限/引导页面 |
| 没有音频缓冲区 | 1.2 秒时显示警告 toast；松开后 HUD 显示“没有收到麦克风声音”错误 |
| 合盖且只有内置麦克风 | HUD 说明需要可用的麦克风（内置麦克风已停用）；不录音 |
| 录音太短 / 没有清楚声音 | HUD 说明原因；不写入任何文字 |
| 焦点移走 / 非文本焦点 | 最终文本复制到剪贴板并显示 toast |
| 最终转写失败 | 失败 HUD；不写入任何文字，剪贴板不受影响 |
| 最终转写为空 | 失败 HUD（“没有听清”）；不写入任何文字 |
| 录音期间按 Esc | 停止录音；不写入任何文字 |
| 转写期间按 Esc | 取消进行中的 helper 请求；不写入任何文字 |
| 缺少英文译文 | 显示简体中文源文案；不显示原始键，也不会崩溃 |

## 数据位置

| 数据 | 路径 |
|---|---|
| 模型 | `~/Library/Application Support/Murmur/Models/` |
| 历史 | `~/Library/Application Support/Murmur/history.json` |
| 日志 | `~/Library/Application Support/Murmur/Logs/` |
| 设置 | UserDefaults 键 `murmur.settings.v1`（包含 `uiLanguage` 与 `languageCode`） |
| 音频缓冲区 | 仅内存（最长 3 分钟） |

除模型下载外不发起任何网络请求。

## 发布与分发

- `Resources/Info.plist` 是唯一的版本来源（`CFBundleShortVersionString` / `CFBundleVersion`）。界面、`scripts/make_dmg.sh` 与发布工作流都从这里读取。
- `scripts/build.sh` 分别编译 `arm64` 与 `x86_64` 的 Swift 切片并用 `lipo` 合成通用可执行文件；把两种架构的 transcribe.cpp 原生包（`darwin-arm64-metal` 与 `darwin-x64-cpu`）装进同一份 helper，把宿主 Node 与下载的匹配 Node 合成通用运行时，装配两份 `.lproj`，使用标识 `com.cyy.murmur` 做 ad-hoc 签名，并运行 `--self-test`。
- `scripts/make_dmg.sh` 校验签名、再次运行自检，将 `Murmur.app`、Applications 快捷方式和双语 `Read Me.txt` 装入磁盘映像，生成 `dist/Murmur-<version>-universal.dmg`。`hdiutil create` 若瞬时失败，会以递增的等待时间最多重试 5 次。
- 运行时 Node 会按当前进程架构选择对应原生模块：Apple 芯片使用 transcribe.cpp 的 Metal 后端，Intel Mac 使用 CPU 后端（`darwin-x64-cpu`）。
- `.github/workflows/release.yml` 在 `macos-15` runner 上响应 `v*` 标签和手动 `workflow_dispatch`。它安装 Node.js 22、清理 runner 磁盘空间、运行两个脚本、从 `Resources/Info.plist` 读取版本，并通过 GitHub CLI 与工作流令牌（`contents: write`）创建或更新包含 DMG 的 GitHub Release。`CHANGELOG.md` 最上方的 `## [version]` 章节作为发布说明。发布后会在这些旧 release 存在时将其删除：`v0.2.2`、`v0.2.3`、`v0.2.4`（硬编码列表）。
- 分发版本为 ad-hoc 签名、未公证，也没有自动更新。macOS 可能把每次本地重新构建都当作新应用来重新授权。
- `.github/workflows/release.yml` 是仓库里唯一的 CI 工作流；没有单独的 pull request 工作流。
