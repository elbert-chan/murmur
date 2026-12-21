# Murmur

[English](README.md) | 简体中文

**[v0.1.0](https://github.com/elbert-chan/murmur/releases/tag/v0.1.0)** · 本地语音输入 for macOS。按住 Fn 说话，文字边说边出现，松开后自动校正并写入当前输入框。  
<sub>Private, local-first voice dictation for macOS. No cloud, no account, no audio on disk.</sub>

![Murmur 总览](docs/images/zh-CN/overview.png)

## 特性

- **按住说话 / 免按住**：按住 Fn（可改右 Option、右 Command、F5），或按 `⌥Space` 开始、再按一次结束；`Esc` 取消。
- **边说边写**：Nemotron 3.5 Streaming 0.6B 生成实时草稿；按停后由最终模型对整段音频校正并补全标点。
- **安静的声纹丝**：聆听、转写、完成都只占 260×30 pt；完成时收束成一个小小的“句读”空心圆。无大弹窗、无文字、无计时。
- **完全本地**：音频只在内存；模型、历史与设置都在本机；除模型下载外无网络请求。
- **中英双语界面**：English 与简体中文可在「设置 → 界面与语言」随时切换，无需重启；识别语言是独立设置。
- **首次启动默认值随系统语言而定**：中文系统默认 Qwen3-ASR 0.6B + 国内镜像；英文系统默认 Whisper Large v3 Turbo + Hugging Face（不启用镜像）。引导页为英文推荐 Whisper，为中文推荐 Qwen3 / SenseVoice；已保存的选择保持不变。
- **多种模型**：Qwen3-ASR 0.6B / 1.7B、SenseVoice Small、Whisper Large v3 Turbo；支持下载、SHA-256 校验与切换。

| 聆听 | 转写 | 完成 |
|:---:|:---:|:---:|
| ![](docs/images/hud-listening.png) | ![](docs/images/hud-transcribing.png) | ![](docs/images/hud-settled.png) |

## 安装

要求：Apple Silicon、macOS 14+。从 [Releases](https://github.com/elbert-chan/murmur/releases) 下载 `Murmur-0.1.0-arm64.dmg`，或按下方从源码构建：

```bash
git clone git@github.com:elbert-chan/murmur.git
cd murmur
./scripts/build.sh       # 需要 Xcode Command Line Tools、Node.js 22+
./scripts/make_dmg.sh    # 生成 dist/Murmur-0.1.0-arm64.dmg
open dist/Murmur.app
```

首次启动按四步向导允许**麦克风**与**辅助功能**，并下载主模型。Murmur 目前为 ad-hoc 签名、未公证；每次本地重新构建后签名会变化，macOS 可能要求重新授权。

## 使用

| 操作 | 行为 |
|---|---|
| 按住 `Fn` 说话，松开 | 听写并定稿到当前输入框 |
| `⌥Space`，再按一次 | 开始 / 结束免按住听写（可在设置修改） |
| `Esc` | 取消并撤回实时草稿 |

文字通过剪贴板 + `⌘V` 写入当前焦点输入框；焦点不在输入框时改为复制并提示 `⌘V`。模型、历史与日志在 `~/Library/Application Support/Murmur/`；模型条目固定 revision 与 SHA-256，流式草稿模型随「边说边写」按需安装。

## 文档

- [架构与设计](docs/zh-CN/ARCHITECTURE.md)
- [开发、测试与 QA](docs/zh-CN/DEVELOPMENT.md)
- [更新日志](CHANGELOG.md)
- [收束动画样张](docs/design/hud-animations/README.md)
- [English docs](docs/ARCHITECTURE.md) · [English README](README.md)
- 更多界面：[模型页](docs/images/zh-CN/models.png) · [设置页](docs/images/zh-CN/preferences.png)

## 已知限制

仅 Apple Silicon；本地 ad-hoc 签名，未公证、无自动更新。单次录音最长 3 分钟，无静音自动结束；不做翻译、改写或说话人分离。实时草稿可能有少量错字与英文标点，最终以主模型校正为准。

## 许可

代码 [MIT](LICENSE) · 第三方组件与模型许可见 [docs/THIRD_PARTY_NOTICES.md](docs/THIRD_PARTY_NOTICES.md) · 模型目录思路来自 [pi-voice](https://github.com/earendil-works/pi-voice) · 转写引擎 [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp)
