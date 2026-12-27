# Changelog

All notable changes to Murmur are documented here.

## [0.3.0] — 2026-12-27

Fun-ASR-MLT-Nano joins the model list, Murmur adds model-aware ITN handling with always-on compensation, and the catalog drops the 2.19 GB Qwen3-ASR 1.7B. Fresh installs now use Option and `⌃⇧ Space` by default.

### Added

- **Fun-ASR-MLT-Nano-2512** (Q8_0, 891 MB): 31-language model from FunAudioLLM, pinned to the `handy-computer/Fun-ASR-MLT-Nano-2512-gguf` repository revision `08f28dad…` with SHA-256 verification. It joins Qwen3-ASR, SenseVoice and Whisper in the model list.
- ITN compensation: ITN-capable models (SenseVoice Small, Fun-ASR-MLT-Nano) receive an explicit `itn` setting (`on` by default). **Always compensate** is now the default: after the model's ITN, Murmur's `NumberNormalizer` re-scans for missed Chinese numerals such as standalone decimals and versions. Settings → Numbers & ITN still offers automatic / always compensate / no fallback, plus a toggle for using the model's built-in ITN; old saved automatic selections migrate once to the new default. The built-in self-test now runs 74 checks.

### Changed

- Fresh-install defaults are now hold either Option key and hands-free `⌃⇧ Space`; previous releases used Fn and `⌥ Space`. Saved settings are preserved, and Fn, right Command, F5, `⌥ Space`, `⌃ Space` and off remain selectable.
- Overview shows the two dictation shortcuts side by side under “Keyboard shortcuts”, each labeled Default when it matches the current default value, with a Change link to the full settings page. The README, its screenshots and the promo cards now show both modes and their default shortcuts.
- The sidebar no longer draws the system's blue keyboard-focus ring around navigation items when the window opens or the tab is selected.

### Removed

- Qwen3-ASR 1.7B (2.19 GB) is no longer offered, keeping every catalog model under 2 GB. Saved selections of the removed model fall back to the language default, and `ModelStore.removeRetiredModelArtifacts()` cleans up any existing GGUF, assembly and part files with a generic old-model cleanup toast.

## [0.2.0] — 2026-12-23

International-ready, universal release with final-only dictation, a context-aware Chinese number writing standard, the noise-gated 01 燃点 / Heat listening waveform, and closed-lid microphone support.

### Added

- Bilingual interface: English and Simplified Chinese across windows, menus, HUD, toasts, errors and accessibility labels. App language is selectable in Settings → Language (Follow System / English / 简体中文), switches without a restart, and is independent of the dictation language.
- Central localization layer: `Localization.swift`, `en.lproj` / `zh-Hans.lproj` resource tables, named placeholders for dynamic copy, and localized `InfoPlist.strings` for the microphone permission and copyright text.
- Language-aware first-launch defaults: Chinese systems start with Qwen3-ASR 0.6B and the China mirror; English systems start with Whisper Large v3 Turbo and Hugging Face. Onboarding offers Whisper Large v3 Turbo and Qwen3-ASR 0.6B on English systems, and Qwen3-ASR 0.6B and SenseVoice Small on Chinese systems; saved model and mirror choices are kept.
- English-primary README, architecture and development docs, a Simplified Chinese README, Chinese translations under `docs/zh-CN/`, bilingual screenshots, and a bilingual `Read Me.txt` inside the disk image. The current version is shown in the product sidebar and at the top of the README.
- Universal macOS binary containing both `arm64` and `x86_64` slices, so one `Murmur-0.2.0-universal.dmg` runs natively on Apple silicon and Intel Macs. The bundled Node runtime is a universal Mach-O binary, and the helper ships both `@transcribe-cpp/darwin-arm64-metal` and `@transcribe-cpp/darwin-x64-cpu` plus both koffi architecture packages.
- The build script cross-compiles both Swift slices, verifies both architectures, downloads the matching official Node runtime for the non-host architecture when needed (`MURMUR_OTHER_NODE` can point to a local binary), and stages both helper architectures.
- Deterministic Chinese number writing standard (`NumberNormalizer`) applied to the final transcript: exact counts from ten up, decimals, percentages (`百分之八十七点五` → `87.5%`), dates (`二零二六年十二月二十二日` → `2026年12月22日`), clock times (`下午三点十五分` → `下午3点15分`), phone/ID digit strings (`幺三八…` → `138…`), versions (`v零点二点零` → `v0.2.0`), money/units (`3.5公里`, `20块钱`, `十万→100000`, `三块五毛→3块5毛`) and rank/question ordinals (`第1名`, `第2题`, `排名第二→排名第2`) use Arabic digits. 1–9 ordinary counts (`一个想法`, `两杯咖啡`, `三个人`), all approximations (`两三个人`, `一百多人`, `大约十个人`, `大约三点`, `十点左右`, `百分之十几`), discourse ordinals (`第一章`, `第一点`, `第一次`), English number words (`two apples`), idioms/fixed phrases (`万一`, `万分感谢`, `一路平安`, `一块去`, `一日三餐`, `三角函数` …) and fractions stay Chinese. Existing Arabic digits are left untouched; it runs once on the finished utterance only and is idempotent.
- Selected **01 燃点 / Heat** listening waveform with noise-gated auto-gain: bar height, opacity and color follow each sample's own amplitude — quiet is grey-green (`#96B3A1`), medium volume is warm orange (`#E2874C`), loud peaks brighten to vivid orange (`#F66B1F`). A robust recent floor (third-lowest of the 56 current/previous bars) plus a 0.04 normalized-level margin gates room noise and stops the strip breathing at rest; above the gate, the loudest recent bar normalizes the height range (4.4 pt base up to 28.5 pt), so normal speech visibly rises and louder syllables go higher. Position never selects the color; the old fixed right-side accent is gone.
- Listening-waveform design archive under `docs/design/waveform-animations/` with five live candidates, a README, and an animated before/after palette preview; 01 燃点 was chosen, the other four remain design-only.
- QA harness actions `beginRecording`, `finishRecording`, `cancelDictation`, `setMicrophone`, `transcribeFixture`, `insertText` and more, plus a richer `dumpState` (microphone list, selected mic, built-in display state, live levels).
- On startup, the retired-model cleanup removes leftover files from the retired streaming draft model (GGUF, assembly and part files) and reports freed space with a toast.
- Built-in `--self-test` with **72 checks**, including an 80-pair Chinese number writing benchmark (47 standard sentences + 33 adversarial edges), language resolution, locale-aware defaults, string tables, Bluetooth / wired / closed-lid microphone selection, history, settings migration and model catalog invariants.

### Changed

- **Final-only dictation.** Recording no longer inserts text while you speak. After you release the hold key (or finish hands-free), the active local model transcribes the whole clip and the finished text is inserted in one piece through one clipboard + `⌘V` paste. Esc during recording discards the recording; Esc during transcription cancels the pending request; nothing is inserted in either case.
- Model choice is now four final models only: Qwen3-ASR 0.6B / 1.7B, SenseVoice Small, Whisper Large v3 Turbo. The catalog no longer offers or auto-downloads a separate streaming draft model (previously about 751 MB).
- Models page lists only the transcription models; Settings has no live-draft engine or live-typing controls. Auto-paste copy states that the finished text is written after the local transcription completes.
- Model badges make the language recommendation explicit: “Chinese pick” for Qwen3-ASR 0.6B and “English pick” for Whisper Large v3 Turbo. The ready hint names both ways to talk in the active language.
- **Option is now a two-sided hold key.** Left and right Option both start hold-to-talk. Pressing another key or modifier while Option is held passes that shortcut through and cancels the hold without transcribing (the hands-free shortcut is the exception). Hands-free can be set to `⌥Space`, `⌃Space`, `⌃⇧Space`, or off; `⌃⇧Space` avoids the system input-source `⌃Space` shortcut.
- Listening waveform: noise-gated auto-gain over the current and previous 28-bar windows (56 bars), height from `4.4 + normalized × 24.1 pt`, opacity from 0.76 → 1.0, and a three-stage color ramp driven by `smoothstep(0.12, 0.48, normalized)` and `smoothstep(0.56, 0.90, normalized)`. Quiet bars are static (no ripple); the quiet tint is `#96B3A1`.
- Audio level mapping spans -55…-12 dB (was -55…-20 dB) to leave headroom above ordinary speech; level smoothing is 45 ms attack / 130 ms release. The 80 ms scroll cadence and 2.24 s sweep are unchanged.
- README, architecture, development docs and third-party notices describe the final-only flow; no streaming protocol or draft model remains.

### Fixed

- **Spoken numbers are normalized with a context-aware Chinese writing standard.** Qwen3-ASR has no inverse text normalization in transcribe.cpp (`itn` is unsupported for the family), so Chinese dictation returned `一千二百三十四点五六` / `三点一二` / `幺四`. `NumberNormalizer` runs once on the final text (before insertion and history) and now distinguishes small counts, approximations, discourse ordinals and idioms from exact numbers/dates/units; malformed numeral runs such as `万一` are rejected; `三点一刻` only becomes `3点一刻`; wording and punctuation are never edited. Verified by the 47-sentence standard benchmark, 33 adversarial edge cases and the 80-pair self-test suite. Real-audio probes on Qwen3-ASR 0.6B turned `这个项目预算是1234.56元，完成率87.5%。会议定在2026年12月22日下午3点15分，联系电话是13800138000。` into digits.
- Settings saved by earlier builds that contain the removed `liveTyping` key still decode cleanly; existing settings, history and downloaded final models are preserved on upgrade.
- Closing the MacBook lid no longer leaves the app trying to record from the disabled built-in microphone. The built-in display's online state is checked before selecting it: a saved built-in mic falls back to the system default headset microphone (or another connected Bluetooth mic), and the automatic built-in-over-Bluetooth preference only applies while the lid is open.
- With no saved microphone and a wired/USB input as the system default, Murmur passes that CoreAudio UID explicitly instead of depending on AVFoundation's default device.
- If the lid is closed and no usable external microphone exists, Murmur shows a clear HUD error explaining that a headset with a microphone is needed, instead of failing silently.
- Bluetooth headsets can take a few seconds to switch into HFP and deliver their first buffers; the capture watchdog now shows “Connecting to the Bluetooth microphone…” and keeps waiting up to 6 s while the user holds the key.
- Microphone settings copy explains that the built-in mic turns off when the lid is closed and that Murmur will switch to the system default microphone.

### Removed

- Live typing: `LiveTextWriter`, `LiveCanonicalPolicy`, the `liveTyping` setting, the “Live draft engine” / “Live typing” UI, `--self-test` live-draft checks and the QA `liveTypeFixture` action.
- The Nemotron 3.5 Streaming 0.6B draft model and the helper's `streamStart` / `streamAudio` / `streamFinish` / `streamCancel` protocol.

### Notes

- On Apple silicon the helper uses Metal; Intel uses the CPU backend and is slower but still fully local.
- Distribution is ad-hoc signed and not notarized; macOS treats local rebuilds as a new app for permission purposes.
- Audio is never written to disk. Model downloads are the only network activity.
- A first universal build needs network access (for the non-host Node runtime, in addition to `npm ci`) unless that runtime is already cached.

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
- Model catalog with pinned Hugging Face revisions and SHA-256 verification: Qwen3-ASR 0.6B / 1.7B, SenseVoice Small, Whisper Large v3 Turbo, plus the live-only Nemotron streaming model.
- Multi-connection resumable model downloads with mirror preference (`hf-mirror.com` / `huggingface.co`).
- Input-only microphone capture using `AVCaptureSession`; built-in microphone preferred when the system default input is a Bluetooth device.
- Clipboard snapshot/restore with adaptive delay for large final corrections; focus checks before synthetic key events.
- Local history (up to 300 entries), language selection, microphone selection, launch-at-login, sound feedback, preload option.
- Four-step onboarding, permissions guidance, model manager, preferences, overview and history views.
- Built-in `--self-test` and an isolated QA harness behind `MURMUR_QA=1`.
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
