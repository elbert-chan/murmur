# Changelog

All notable changes to Murmur are documented here.

## [0.1.0] — 2026-12-22

First public alpha release.

### Added

- Global push-to-talk with a choice of hold keys (`Fn`, right Option, right Command, F5) and a hands-free toggle (`⌥ Space`, configurable to `⌃ Space` or off).
- Real-time drafting with **Nemotron 3.5 Streaming 0.6B**, followed by a full-clip final pass with **Qwen3-ASR 0.6B** for punctuation and wording correction.
- Live text pipeline that appends stable words to the focused input without rewriting what is already visible; includes a `full`-prefix fallback when `transcribe.cpp`'s `committed` prefix stops advancing on long utterances.
- HUD built around a 260×30 pt hairline voice strip:
  - listening: calm level-reactive voice waveform;
  - transcribing: quiet breathing line;
  - settled: **05 句读** — the wave gathers into a small hollow full stop, breathes once, then fades.
- Calm listening waveform: level history arrives every 80 ms, HUD interpolates between snapshots, input levels use fast-attack / gentle-release smoothing, and the inner ripple is slow and low in amplitude. A full sweep takes about 2.24 s.
- Post-onboarding ready hint that gives both interaction methods equal weight: `按住 [fn] 说话` and `按 [⌥ Space] 免按住，再按结束` (falls back to the hold-only row when hands-free is off). It stays a compact text capsule with no title, icon tile or wordmark.
- The onboarding ready page introduces both hold-to-talk and hands-free in its headline, description and tips.
- Current version is shown in the sidebar of the product page (`v0.1.0`) and at the top of the README.
- Model catalog with pinned Hugging Face revisions and SHA-256 verification: Qwen3-ASR 0.6B / 1.7B, SenseVoice Small, Whisper Large v3 Turbo, plus the live-only Nemotron streaming model.
- Multi-connection resumable model downloads with mirror preference (`hf-mirror.com` / `huggingface.co`).
- Input-only microphone capture using `AVCaptureSession`; built-in microphone preferred when the system default input is a Bluetooth device.
- Clipboard snapshot/restore with adaptive delay for large final corrections; focus checks before synthetic key events.
- Local history (up to 300 entries), language selection, microphone selection, launch-at-login, sound feedback, preload option.
- Four-step onboarding, permissions guidance, model manager, preferences, overview and history views.
- Bilingual interface: English and Simplified Chinese across windows, menus, HUD, toasts, errors and accessibility labels, switchable in Settings → Language without a restart and independent of the dictation language.
- Language-aware first-launch defaults: Chinese systems start with Qwen3-ASR 0.6B and the China mirror; English systems start with Whisper Large v3 Turbo and Hugging Face. Onboarding suggests Whisper for English and Qwen3 / SenseVoice for Chinese; saved model and mirror choices are kept.
- Localized system permission and copyright text via `InfoPlist.strings`, and a bilingual `Read Me.txt` inside the disk image.
- English-primary README, architecture and development docs, with a Chinese README and Simplified Chinese translations under `docs/zh-CN/`.
- Built-in `--self-test` (including language resolution, locale-aware defaults and localization table checks) and an isolated QA harness behind `MURMUR_QA=1`.
- Design archive of ten completion-animation proposals under `docs/design/hud-animations/`; 05 句读 was chosen and integrated.

### Fixed

- Input-box insertion in web editors now uses clipboard + `⌘V` instead of the unreliable `AXSelectedText` path.
- Mid-utterance live-draft stalls caused by a `committed` prefix that stops updating while `full` keeps growing.
- Large final corrections pasting stale clipboard content in slower editors because the 0.5 s clipboard-restore timer fired before queued `⌘V` events were processed.
- Bluetooth microphone stalls and an audio-framework deadlock by replacing `AVAudioEngine` with an input-only `AVCaptureSession` and removing in-recording engine restarts.
- Live-text flicker from rewriting drafts on every re-decode; only stable, appendable text is now shown while speaking.

### Notes

- Distribution is ad-hoc signed and not notarized. macOS treats local rebuilds as a new app for permission purposes.
- Audio is never written to disk. Model downloads are the only network activity.
