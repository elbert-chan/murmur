# Murmur

English | [简体中文](README.zh-CN.md)

**[v0.3.0](https://github.com/elbert-chan/murmur/releases/tag/v0.3.0)** · Local voice input for macOS. Hold Option, speak, and let go — Murmur transcribes on this Mac and writes the finished text into the focused field in one piece.  
<sub>Private, local-first voice dictation for macOS. No cloud, no account, no audio on disk.</sub>

![Murmur overview](docs/images/overview.png)

## Features

- **Hold to talk, or go hands-free** — both dictation shortcuts are on by default: hold either Option key (or Fn, right Command, or F5), or press the hands-free shortcut (`⌃⇧ Space` by default; `⌥ Space`, `⌃ Space`, or off) to start and press it again to finish. `Esc` cancels. Pressing another key while holding Option passes the shortcut through without dictating, except for the hands-free shortcut.
- **Headset friendly** — with the lid closed, Murmur skips the disabled built-in microphone and uses the system default headset microphone; if no external mic is available it says so clearly.
- **Speak, release, done** — hold Option (or go hands-free); when you stop, the active local model transcribes the whole clip and writes the finished text in one piece. There is no live draft and no separate streaming model to download.
- **Arabic digits** — exact quantities from ten up, dates, times, money, percentages, units, versions and phone numbers are written as Arabic numerals in the final text. 1–9 ordinary counts and all approximations stay in Chinese; English number words stay as spoken, and idioms/fractions/fixed phrases are untouched.
- **ITN compensation** — SenseVoice Small and Fun-ASR-MLT-Nano ship with built-in ITN for digits, dates and punctuation, and Murmur uses it by default while it is available. Qwen3-ASR and Whisper do not support ITN, so Murmur compensates with its own Chinese number normalization; with **Always compensate** as the default, Murmur also re-scans after the model's ITN to catch numbers it left in spoken form. Settings → Numbers & ITN still offers automatic, always, and no compensation.
- **A quiet voice strip** — the listening, transcribing, and settled states all share a 260×30 pt strip. While listening, each bar's height, brightness and color follow its volume: quiet bars are grey-green, medium volume turns warm orange, and loud syllables brighten to vivid orange. On completion, the wave gathers into a small hollow full stop. No large pop-up, no text, no timer.
- **Local by design** — audio stays in memory; models, history, and settings stay on this Mac. No network requests except model downloads.
- **Bilingual interface** — English and Simplified Chinese, switchable in Settings → Language without a restart. Dictation language is a separate setting.
- **Universal build** — one DMG runs natively on Apple silicon and Intel Macs. Apple silicon uses Metal; Intel uses the CPU backend.
- **Language-aware first launch** — Chinese systems start with Qwen3-ASR 0.6B and the China mirror; English systems start with Whisper Large v3 Turbo and Hugging Face. Onboarding offers Whisper Large v3 Turbo and Qwen3-ASR 0.6B on English systems, and Qwen3-ASR 0.6B and SenseVoice Small on Chinese systems; saved choices are kept.
- **Model choice** — Qwen3-ASR 0.6B, Fun-ASR-MLT-Nano, SenseVoice Small, and Whisper Large v3 Turbo — all under 2 GB — with download, SHA-256 verification, and switching built in.

| Listening | Transcribing | Settled |
|:---:|:---:|:---:|
| ![](docs/images/hud-listening.png) | ![](docs/images/hud-transcribing.png) | ![](docs/images/hud-settled.png) |

## Install

Requires an Apple silicon or Intel Mac and macOS 14+. Download `Murmur-0.3.0-universal.dmg` from [Releases](https://github.com/elbert-chan/murmur/releases), or build from source:

```bash
git clone git@github.com:elbert-chan/murmur.git
cd murmur
./scripts/build.sh       # needs Xcode Command Line Tools and Node.js 22+
./scripts/make_dmg.sh    # builds dist/Murmur-0.3.0-universal.dmg
open dist/Murmur.app
```

The build is universal (`arm64` + `x86_64`): it compiles both Swift slices, bundles a universal Node runtime with both architectures' transcription modules, and downloads the matching Node runtime for the non-host architecture from nodejs.org (set `MURMUR_OTHER_NODE` to use a local binary instead).

On first launch, the four-step guide walks you through Microphone and Accessibility permissions and downloads a model. Murmur is ad-hoc signed and not notarized; a local rebuild changes the signature, so macOS may ask you to grant permissions again.

## Usage

| Action | Result |
|---|---|
| Hold `Option` and speak; release | Dictates and commits the finished text to the focused field |
| Press `⌃⇧ Space`, then press again | Starts / ends hands-free dictation (configurable in Settings) |
| `Esc` | Cancels the current recording or in-flight transcription |

Both dictation shortcuts are on by default: hold `Option` to talk, or press `⌃⇧ Space` to start hands-free. You can also start and stop dictation from the Murmur menu-bar icon or the Overview “Try a sentence” button.

Text is inserted through the clipboard and `⌘V` once transcription finishes; if focus is not in a text field, Murmur copies the result and prompts you to paste with `⌘V`. Models, history, and logs live in `~/Library/Application Support/Murmur/`. Model entries pin a revision and SHA-256.

## Documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Development, testing, and QA](docs/DEVELOPMENT.md)
- [Changelog](CHANGELOG.md)
- [HUD animation studies](docs/design/hud-animations/README.md) (design archive, Chinese)
- [Chinese documentation](docs/zh-CN/README.md)
- More screens: [Models](docs/images/models.png) · [Settings](docs/images/preferences.png)

## Known limitations

Universal binary for Apple silicon and Intel; Intel transcription uses the CPU backend and is slower than on Apple silicon. Ad-hoc signed and not notarized; no automatic updates. A single recording is capped at 3 minutes and does not stop on silence. No translation, rewriting, or speaker separation. Text appears only after you stop, not while you speak.

## License

Code is [MIT](LICENSE). Third-party components and model licenses: [docs/THIRD_PARTY_NOTICES.md](docs/THIRD_PARTY_NOTICES.md). The model catalog is inspired by [pi-voice](https://github.com/earendil-works/pi-voice); the transcription engine is [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp).
