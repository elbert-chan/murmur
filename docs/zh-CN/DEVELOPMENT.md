# 开发

[English](../DEVELOPMENT.md) | 简体中文

## 环境要求

- macOS 14+，Apple 芯片或 Intel（构建目标同时包含 `arm64-apple-macos14.0` 与 `x86_64-apple-macos14.0`）
- Xcode Command Line Tools（`xcrun swiftc`、`codesign`、`hdiutil`、`iconutil`）
- Node.js 22+ 与 npm
- Python 3 + Pillow（仅在缺少 `Resources/AppIcon.icns` 需要重新生成时需要）

## 构建

```bash
./scripts/build.sh
```

这个脚本会：

1. 用 `swiftc -O -whole-module-optimization` 分别编译 `arm64-apple-macos14.0` 与 `x86_64-apple-macos14.0` 两个 Swift 切片，再用 `lipo` 合成通用 `Murmur` 可执行文件；
2. 装配 `Resources/Helper`，并运行 `npm ci --ignore-scripts --omit=dev` 安装宿主架构的 helper 依赖；
3. 把另一架构的可选原生模块安装进同一份 helper，在需要时从 nodejs.org 下载匹配的官方 Node 运行时（可用 `MURMUR_OTHER_NODE` 指向本地文件），并把两份 Node 二进制合成通用的 `runtime/node`；
4. 校验两个应用切片、两个 Node 切片、两个 transcribe.cpp 原生包（`darwin-arm64-metal` 与 `darwin-x64-cpu`）及两个 koffi 架构包都存在；
5. 仅在缺少 `Resources/AppIcon.icns` 时生成图标；
6. 组装 `dist/Murmur.app`，复制 `en.lproj` 与 `zh-Hans.lproj`、许可文本与 helper，并以标识 `com.cyy.murmur` 做 ad-hoc 签名；
7. 运行 `dist/Murmur.app/Contents/MacOS/Murmur --self-test`。

生成磁盘映像：

```bash
./scripts/make_dmg.sh   # 生成 dist/Murmur-<version>-universal.dmg
```

`make_dmg.sh` 会校验签名、再次运行自检、加入 Applications 快捷方式与双语 `Read Me.txt`，然后挂载校验磁盘映像。`hdiutil create` 若瞬时失败，会以递增的等待时间最多重试 5 次。

`Package.swift` 让 `swift build` 在开发时可直接做类型检查/编译 Swift 源码。它不会打包 helper、资源、应用图标或 `.lproj` 文案表；要得到可运行的应用请用 `scripts/build.sh`。

通用构建第一次运行需要联网（除 `npm ci` 外，还要下载另一架构的 Node 运行时）；可用 `MURMUR_OTHER_NODE` 指向缺少架构的本地 node 二进制。构建后可检查：

```bash
lipo -archs dist/Murmur.app/Contents/MacOS/Murmur     # x86_64 arm64
lipo -archs dist/Murmur.app/Contents/Resources/Helper/runtime/node
lipo -archs dist/Murmur.app/Contents/Resources/Helper/node_modules/@transcribe-cpp/darwin-x64-cpu/libggml.dylib
```

在装有 Rosetta 的 Apple 芯片 Mac 上，可这样冒烟测试 Intel 切片：

```bash
arch -x86_64 dist/Murmur.app/Contents/MacOS/Murmur --self-test
```

Apple 芯片上的 helper 使用 Metal；Intel 上使用 CPU 后端。

版本只在 `Resources/Info.plist` 中定义一次（`CFBundleShortVersionString` / `CFBundleVersion`）。`scripts/make_dmg.sh`、发布工作流与界面都从那里读取。不要在 Swift 或构建脚本里硬编码版本。
当可执行文件不在 app bundle 中运行（例如 `swift build`）时，`AppPaths.version` 回退为 `dev`。

## 运行与数据隔离

正常运行时使用：

- `~/Library/Application Support/Murmur/` 存放模型、日志与历史
- UserDefaults 键 `murmur.settings.v1` 存放设置

测试时避免触碰这些真实数据。支持的环境变量覆盖：

| 变量 | 用途 |
|---|---|
| `MURMUR_SUPPORT_DIR` | 备用的 Application Support 目录（模型、日志、历史） |
| `MURMUR_DEFAULTS_SUITE` | 备用的 UserDefaults suite |
| `MURMUR_QA=1` | 启用隔离的 QA 命令通道 |
| `MURMUR_QA_SESSION` | 仅接受携带该 session 字符串的 QA 命令 |
| `MURMUR_QA_LID_CLOSED` | 仅 QA：设为 `1` 会让 `AudioDevices.hasOnlineBuiltInDisplay()` 返回 false，用于演练合盖麦克风路径 |
| `NODE_BINARY` | 仅构建：要装配的宿主 Node.js 可执行文件（22+）；默认取 PATH 上的 `node` |
| `MURMUR_OTHER_NODE` | 仅构建：非宿主架构 Node 二进制的路径，用它替代下载 |

内置检查：

```bash
dist/Murmur.app/Contents/MacOS/Murmur --self-test
```

自检覆盖文本清理、中文数字书写规范（含 80 句基准和对抗边界）、模型目录不变量与 ITN 能力/策略、设置迁移、历史持久化、RMS、按键码、bundle 资源，以及本地化层（语言解析、随语言而变的默认值、英中查表）。它不需要麦克风权限或已下载的模型（bundle 资源检查使用应用 bundle 本身）。

## 本地化

Murmur 提供 English 与简体中文界面。界面语言与识别语言保持独立：

- `AppSettings.uiLanguage` — `system`（默认）、`en`、`zh-Hans`。位于「设置 → 界面与语言」；改动立即生效。
- `AppSettings.languageCode` — `auto`、`zh`、`en`、`yue`、`ja`、`ko`。传给转写 helper。

`AppLanguage.resolved(_:preferredLanguages:)` 在 macOS 首选语言第一项以 `zh` 开头时把 `system` 解析为简体中文，否则解析为 English。显式选择优先。测试可以显式传入首选语言，因此不依赖运行测试的 Mac 的语言。

### 文案与占位符

- `L("…")` 是查表辅助函数。源文案是简体中文，同时也是键。
- 英文译文位于 `Resources/en.lproj/Localizable.strings`。缺少条目时回退到中文源文案。
- `Resources/zh-Hans.lproj/Localizable.strings` 是恒等表（`"key" = "key";`），避免 SwiftUI 的 locale 查询回退到英文。每个键都要同时有恒等条目和英文条目。
- `Resources/en.lproj/InfoPlist.strings` 与 `Resources/zh-Hans.lproj/InfoPlist.strings` 本地化系统展示的文案（`NSMicrophoneUsageDescription`、`NSHumanReadableCopyright`）。macOS 根据系统首选语言选择它们；应用内语言选择器不会改变它们。`Info.plist` 保持 `CFBundleDevelopmentRegion = en` 和 `CFBundleLocalizations = [en, zh-Hans]`。
- `scripts/build.sh` 会把两个 `.lproj` 目录复制进应用 bundle。文案表从 bundle 读取，所以修改后要重新构建才能在应用中看到。

添加或修改界面文案：

1. 在视图或状态代码中使用 `L("源文案")`。动态值使用命名占位符：`L("按住 {key} 说话", ["key": key])`。不要用 `%@` 或 `%d` 这类位置化格式说明符。
2. 把英文条目加入 `Resources/en.lproj/Localizable.strings`，键与占位符名称保持一致。
3. 把恒等条目加入 `Resources/zh-Hans.lproj/Localizable.strings`。
4. 对文案表运行 `plutil -lint`，重新构建，并检查两种界面语言。

规则：

- 所有用户可见文案——窗口、菜单、HUD、toast、错误、辅助功能标签——都通过 `L(...)`。不要渲染硬编码的中文或英文界面文案。产品名与模型名、键盘符号、语言自称（`English`、`简体中文`）可以保留字面量。
- 一句话放在一个字符串里；不要拼接翻译片段。译者可以调整占位符顺序。
- 不要在调用处根据 `Locale.current` 分支。使用 `L10n.language` / `L10n.locale` 以及下面的模型目录辅助函数。
- 界面语言设置无需重启即可生效；修改 `.strings` 文件需要重新构建。

支持的组合是 English 与简体中文。增加第三种语言还需要扩展 `AppLanguage`、`ResolvedAppLanguage` 与 `L10n`（目前只载入英文表），新增翻译后的 `<locale>.lproj`，在 `CFBundleLocalizations` 中声明，加入 `scripts/build.sh` 的装配，并定义其模型默认值。

### 随语言而变的默认值与测试

首次启动默认值随系统语言而定：

- 中文系统：`activeModelID = "qwen3-0.6b"`，`preferMirror = true`。
- 英文系统：`activeModelID = "whisper-large-v3-turbo"`，`preferMirror = false`。

`AppSettings.firstLaunch()` 只在没有已保存设置时应用这些默认值（`SettingsStore.load()`）。`ModelCatalog.recommendedFinalModelID(for:)` 与 `ModelCatalog.onboardingModelIDs(for:)` 管理各语言的模型选择。引导页跟随解析后的界面语言，并把不在推荐列表中的当前主模型放在最前面。界面语言变化从不改写已有设置。

`Sources/Murmur/Support/SelfTest.swift` 覆盖语言解析、显式覆盖、两种推荐主模型、引导页推荐、首次启动设置，以及英中查表。修改默认值、模型列表或解析规则时，请为两种语言更新这些检查。测试应优先用显式数组调用 `AppLanguage.resolved(_:preferredLanguages:)`，避免依赖运行 Mac 的首选语言。做首次启动 QA 时，使用全新的 `MURMUR_DEFAULTS_SUITE` 与 `MURMUR_SUPPORT_DIR`，确保没有已保存设置。

## QA 测试通道

`AppDelegate` 仅在 `MURMUR_QA=1` 时创建 `QAController`。它监听 `com.cyy.murmur.qa` 上的分布式通知，接受一个包含 `action` 与可选 `session` 的字典。

支持的操作：

- 引导：`openOnboarding step=N`、`setStep step=N`、`pickOnboardingModel id=...`、`finishOnboarding`
- 窗口与语言：`openMain tab=overview|models|history|preferences`、`setTab ...`、`closeMain`、`setUILanguage value=system|en|zh-Hans`
- HUD 与状态：`hud value=listening|transcribing|success|failure|copied|info|hide`、`toast text=...`、`snapshot target=main|hud|onboarding path=/abs/file.png`、`dumpState path=/abs/state.json`
- 麦克风与录音：`setMicrophone value=<uid or empty>`、`beginRecording`、`finishRecording`、`cancelDictation`
- 模型：`selectModel id=...`、`downloadModel id=...`、`reloadModel`、`quit`
- 夹具：`transcribeFixture path=... language=... output=...`、`insertText text=... output=...`

在独立的 support 目录与 defaults suite 下运行 QA，不要指向真实历史或模型下载。始终使用绝对路径。QA 快照与 HUD 文案使用当前界面语言；在设置里切换语言，并在两种语言下分别抓取同一状态。

一个最小触发示例（先编译；再用一个小 Swift helper 或任意能发送分布式通知的工具发出通知）：

```swift
DistributedNotificationCenter.default().postNotificationName(
    Notification.Name("com.cyy.murmur.qa"),
    object: nil,
    userInfo: ["action": "snapshot", "target": "hud", "path": "/tmp/hud.png", "session": "dev"],
    deliverImmediately: true
)
```

抓取 HUD 快照时，先设置 `hud value=...`，等待转场完成，再请求快照。面板是不激活应用的浮动窗口，可以在不聚焦应用的情况下截图。

不要向含有未发送用户草稿的编辑器插入测试文本。使用 TextEdit 或隔离的浏览器测试输入框做插入测试。

## 代码约定

- `AppState` 是听写、模型、历史与窗口状态的核心 `@MainActor` 协调器。`AppDelegate`、`WindowCoordinator`、`HUDController`、`QAController` 与 `ModelStore` 同样是 `@MainActor`。
- UI 视图使用 `@EnvironmentObject var state: AppState`。局部视图状态使用 `@StateObject` + `ViewState`（当前工具链缺少 `@State` 所需的 SwiftUI 宏插件）。
- 没有 storyboard 或 Xcode 工程；资源由脚本装配。
- `TextInserter` 会向系统发送合成粘贴按键事件；务必先检查焦点，绝不要发送给不受信任的目标。
- 所有用户可见文案都通过 `L(...)`；保持英文译文与 `zh-Hans` 恒等条目同步，并使用命名占位符。详见[本地化](#本地化)。
- 界面语言与识别语言相互独立；不要互相推导。随语言而变的模型选择放在 `ModelCatalog` 与 `AppSettings.firstLaunch()`，不要放在视图里。
- 注释应解释约束与不明显的决策，不要叙述修改历史。发布历史写在 `CHANGELOG.md`。
- 版本只放在 `Resources/Info.plist`；不要在 Swift 或脚本里硬编码。
- 不要添加分析、网络上传或音频落盘。
- 隐私：绝不要提交 `history.json`、测试录音、真实转写、含个人文字的截图、凭据或机器相关路径。

## 发布工作流

`.github/workflows/release.yml` 是仓库唯一的 CI 工作流。它在 `v*` 标签推送和手动 `workflow_dispatch` 时运行，使用 `macos-15` runner，权限为 `contents: write`。

它会：

1. 检出仓库、安装 Node.js 22，并清理 runner 磁盘空间；
2. 运行 `./scripts/build.sh` 与 `./scripts/make_dmg.sh`（两者都会运行自检；`make_dmg.sh` 还会校验签名并挂载检查映像）；
3. 从 `Resources/Info.plist` 读取 `CFBundleShortVersionString`，得到 `TAG=v<version>`；
4. 发布已存在时用 `--clobber` 上传 `dist/Murmur-<version>-universal.dmg`，否则用 `--latest` 创建 release；使用 GitHub CLI 与工作流令牌；
5. 使用 `CHANGELOG.md` 最上方的 `## [version]` 章节作为发布说明；
6. 在这些旧 release 存在时将其删除：`v0.2.2`、`v0.2.3`、`v0.2.4`（硬编码列表）。

标签由 `Info.plist` 推导，而不是取自推送的 ref，所以请给提交打上与版本一致的 `v<version>` 标签。手动运行会发布所选分支当前的版本。没有 pull request CI：推送前请在本地运行 `./scripts/build.sh`。工作流不会公证应用；发布版本为 ad-hoc 签名。

## 发布清单

1. 更新 `Resources/Info.plist` 的版本号与 build number。
2. 更新 `CHANGELOG.md`；界面有改动时更新 README 截图。最上方的 `## [version]` 章节会用作发布说明。
3. 运行 `./scripts/build.sh`，确认所有自检通过。
4. 运行 `./scripts/make_dmg.sh`，检查挂载的映像、签名与双语 `Read Me.txt`。
5. 在隔离配置下分别用 English 与简体中文走一遍首次启动引导：随语言而变的默认值与推荐、无需重启的语言切换、模型加载、按住说话、免按住、Esc、复制回退和一次长听写。
6. 检查 `git status --ignored` 与 `git diff`，确认没有构建产物、本地数据或个人路径。
7. 提交、打 `v<version>` 标签，并推送分支与标签。Release 工作流会构建并上传 DMG、创建或更新 GitHub Release；关注这次运行。手动上传 DMG 只作为后备。

## 常用命令

```bash
# 重新构建 .app 里的 Swift 二进制
./scripts/build.sh

# 重新生成应用图标（需要 Pillow）
python3 scripts/generate_icon.py

# 仅对 Swift package 做类型检查 / 编译
swift build

# 校验本地化文案表
plutil -lint Resources/en.lproj/Localizable.strings Resources/zh-Hans.lproj/Localizable.strings

# 查看 helper 依赖
cat Resources/Helper/package.json
```
