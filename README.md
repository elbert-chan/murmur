# Murmur

English | [简体中文](README.zh-CN.md)

**[v0.1.0](https://github.com/elbert-chan/murmur/releases/tag/v0.1.0)** · Local voice input for macOS. Hold Fn and speak — text appears as you talk, then gets corrected and written into the focused field when you let go.  
<sub>Private, local-first voice dictation for macOS. No cloud, no account, no audio on disk.</sub>

![Murmur overview](docs/images/overview.png)

## Features

- **Hold to talk, or go hands-free** — hold Fn (or right Option, right Command, or F5), or press `⌥Space` to start and press it again to finish; `Esc` cancels.
- **Type as you speak** — Nemotron 3.5 Streaming 0.6B produces a live draft; when you stop, the final model corrects the full clip and adds punctuation.
- **A quiet voice strip** — the listening, transcribing, and settled states all share a 260×30 pt strip; on completion, the wave gathers into a small hollow full stop. No large pop-up, no text, no timer.
- **Local by design** — audio stays in memory; models, history, and settings stay on this Mac. No network requests except model downloads.
- **Bilingual interface** — English and Simplified Chinese, switchable in Settings → Language without a restart. Dictation language is a separate setting.
- **Language-aware first launch** — Chinese systems start with Qwen3-ASR 0.6B and the China mirror; English systems start with Whisper Large v3 Turbo and Hugging Face. Onboarding suggests Whisper for English and Qwen3 / SenseVoice for Chinese; saved choices are kept.
- **Model choice** — Qwen3-ASR 0.6B / 1.7B, SenseVoice Small, and Whisper Large v3 Turbo, with download, SHA-256 verification, and switching built in.

| Listening | Transcribing | Settled |
|:---:|:---:|:---:|
| ![](docs/images/hud-listening.png) | ![](docs/images/hud-transcribing.png) | ![](docs/images/hud-settled.png) |

## Install

Requires Apple Silicon and macOS 14+. Download `Murmur-0.1.0-arm64.dmg` from [Releases](https://github.com/elbert-chan/murmur/releases), or build from source:

```bash
git clone git@github.com:elbert-chan/murmur.git
cd murmur
./scripts/build.sh       # needs Xcode Command Line Tools and Node.js 22+
./scripts/make_dmg.sh    # builds dist/Murmur-0.1.0-arm64.dmg
open dist/Murmur.app
```

On first launch, the four-step guide walks you through Microphone and Accessibility permissions and downloads a model. Murmur is ad-hoc signed and not notarized; a local rebuild changes the signature, so macOS may ask you to grant permissions again.

## Usage

| Action | Result |
|---|---|
| Hold `Fn` and speak; release | Dictates and commits text to the focused field |
| Press `⌥Space`, then press again | Starts / ends hands-free dictation (configurable in Settings) |
| `Esc` | Cancels and retracts the live draft |

Text is inserted through the clipboard and `⌘V`; if focus is not in a text field, Murmur copies the result and prompts you to paste with `⌘V`. Models, history, and logs live in `~/Library/Application Support/Murmur/`. Model entries pin a revision and SHA-256, and the streaming draft model installs on demand when Live typing is on.

## Documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Development, testing, and QA](docs/DEVELOPMENT.md)
- [Changelog](CHANGELOG.md)
- [HUD animation studies](docs/design/hud-animations/README.md) (design archive, Chinese)
- [Chinese documentation](docs/zh-CN/README.md)
- More screens: [Models](docs/images/models.png) · [Settings](docs/images/preferences.png)

## Known limitations

Apple Silicon only. Ad-hoc signed and not notarized; no automatic updates. A single recording is capped at 3 minutes and does not stop on silence. No translation, rewriting, or speaker separation. Live drafts can contain a few wrong words and English punctuation; the final pass is authoritative.

## License

Code is [MIT](LICENSE). Third-party components and model licenses: [docs/THIRD_PARTY_NOTICES.md](docs/THIRD_PARTY_NOTICES.md). The model catalog is inspired by [pi-voice](https://github.com/earendil-works/pi-voice); the transcription engine is [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp).
