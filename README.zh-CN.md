# Murmur

[English](README.md) | 简体中文

**[v0.3.0](https://github.com/elbert-chan/murmur/releases/tag/v0.3.0)** · 本地语音输入 for macOS。按住 Option 说话，松开后由本机模型完成转写，并把整段文字一次性写入当前输入框。  
<sub>Private, local-first voice dictation for macOS. No cloud, no account, no audio on disk.</sub>

![Murmur 总览](docs/images/zh-CN/overview.png)

## 特性

- **按住说话 / 免按住**：两套快捷键默认都可用：按住左 / 右 Option（可改 Fn、右 Command、F5），或按免按住快捷键（默认 `⌃⇧ Space`，可选 `⌥ Space`、`⌃ Space` 或关闭）开始、再按一次结束。`Esc` 取消。按住 Option 再按别的键时直接当作组合键放行，不会听写（免按住快捷键除外）。
- **耳机友好**：合盖时会自动跳过已停用的内置麦克风，改用系统默认的耳机麦克风；如果没有可用的外接麦克风，会明确提示。
- **松开后一次成型**：按住 Option（或免按住）说完后，由当前主模型对整段音频本地转写，再把文字一次性写进当前输入框。不再需要实时草稿，也不用额外下载流式模型。
- **阿拉伯数字**：十及以上的确切数量、日期、时间、金额、百分比、单位、版本号和电话号码写成阿拉伯数字；一至九的普通数量与所有约数保持中文，英文数词保持原样，成语、分数与固定搭配不动。
- **ITN 补偿**：SenseVoice Small 和 Fun-ASR-MLT-Nano 自带 ITN，会自行把数字、日期和标点整理成书面形式，Murmur 默认使用它；Qwen3-ASR 和 Whisper 不支持 ITN，由 Murmur 自己的数字规范化补偿。默认设为**始终补偿**：模型 ITN 之后，Murmur 会再补扫漏掉的数字。可在「设置 → 数字与 ITN」切换自动、始终补偿或不补偿。
- **安静的声纹丝**：聆听、转写、完成都只占 260×30 pt。聆听时每根柱子的高度、亮度与颜色都跟着自己的音量走：安静是灰绿，中等音量是暖橙，大声时变成鲜橙；完成时收束成一个小小的“句读”空心圆。无大弹窗、无文字、无计时。
- **完全本地**：音频只在内存；模型、历史与设置都在本机；除模型下载外无网络请求。
- **中英双语界面**：English 与简体中文可在「设置 → 界面与语言」随时切换，无需重启；识别语言是独立设置。
- **通用构建**：同一个 DMG 原生支持 Apple 芯片与 Intel Mac。Apple 芯片使用 Metal 转写后端，Intel 使用 CPU 后端。
- **首次启动默认值随系统语言而定**：中文系统默认 Qwen3-ASR 0.6B + 国内镜像；英文系统默认 Whisper Large v3 Turbo + Hugging Face（不启用镜像）。引导页在英文系统提供 Whisper Large v3 Turbo 与 Qwen3-ASR 0.6B，在中文系统提供 Qwen3-ASR 0.6B 与 SenseVoice Small；已保存的选择保持不变。
- **多种模型**：Qwen3-ASR 0.6B、Fun-ASR-MLT-Nano、SenseVoice Small、Whisper Large v3 Turbo，均不超过 2 GB；支持下载、SHA-256 校验与切换。

| 聆听 | 转写 | 完成 |
|:---:|:---:|:---:|
| ![](docs/images/hud-listening.png) | ![](docs/images/hud-transcribing.png) | ![](docs/images/hud-settled.png) |

## 安装

要求：Apple 芯片或 Intel Mac、macOS 14+。从 [Releases](https://github.com/elbert-chan/murmur/releases) 下载 `Murmur-0.3.0-universal.dmg`，或按下方从源码构建：

```bash
git clone git@github.com:elbert-chan/murmur.git
cd murmur
./scripts/build.sh       # 需要 Xcode Command Line Tools、Node.js 22+
./scripts/make_dmg.sh    # 生成 dist/Murmur-0.3.0-universal.dmg
open dist/Murmur.app
```

构建是通用二进制（`arm64` + `x86_64`）：会分别编译两个 Swift 切片，打包同时包含两种架构转写模块的通用 Node 运行时，并从 nodejs.org 下载非宿主架构对应的 Node 运行时（可用 `MURMUR_OTHER_NODE` 指向本地文件）。

首次启动按四步向导允许**麦克风**与**辅助功能**，并下载主模型。Murmur 目前为 ad-hoc 签名、未公证；每次本地重新构建后签名会变化，macOS 可能要求重新授权。

## 使用

| 操作 | 行为 |
|---|---|
| 按住 `Option` 说话，松开 | 听写并定稿到当前输入框 |
| `⌃⇧ Space`，再按一次 | 开始 / 结束免按住听写（可在设置修改） |
| `Esc` | 取消当前录音或进行中的转写 |

两套快捷键默认都开启：按住 `Option` 说话，或按 `⌃⇧ Space` 开始免按住。也可以从 Murmur 菜单栏图标或总览页的「试说一句」按钮开始和结束听写。

转写完成后，文字通过剪贴板 + `⌘V` 写入当前焦点输入框；焦点不在输入框时改为复制并提示 `⌘V`。模型、历史与日志在 `~/Library/Application Support/Murmur/`；模型条目固定 revision 与 SHA-256。

## 文档

- [架构与设计](docs/zh-CN/ARCHITECTURE.md)
- [开发、测试与 QA](docs/zh-CN/DEVELOPMENT.md)
- [更新日志](CHANGELOG.md)
- [收束动画样张](docs/design/hud-animations/README.md)
- [English docs](docs/ARCHITECTURE.md) · [English README](README.md)
- 更多界面：[模型页](docs/images/zh-CN/models.png) · [设置页](docs/images/zh-CN/preferences.png)

## 已知限制

通用二进制支持 Apple 芯片与 Intel；Intel 上转写使用 CPU 后端，比 Apple 芯片慢。本地 ad-hoc 签名，未公证、无自动更新。单次录音最长 3 分钟，无静音自动结束；不做翻译、改写或说话人分离。文字在说完松开后出现，不会边说边写。

## 许可

代码 [MIT](LICENSE) · 第三方组件与模型许可见 [docs/THIRD_PARTY_NOTICES.md](docs/THIRD_PARTY_NOTICES.md) · 模型目录思路来自 [pi-voice](https://github.com/earendil-works/pi-voice) · 转写引擎 [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp)
