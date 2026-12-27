# Architecture

English | [简体中文](zh-CN/ARCHITECTURE.md)

Murmur is a native macOS menu-bar app (SwiftUI + AppKit) with a small, long-lived Node helper for local transcription. There is no server, account, or cloud service. The interface ships in English and Simplified Chinese; audio, models, history, and settings stay on the Mac.

## Source map

```
Sources/Murmur/
├── App/
│   ├── main.swift            NSApplication entry
│   ├── AppDelegate.swift     status item, menus, windows, app lifecycle
│   ├── AppPaths.swift        data/resource locations and bundle version
│   └── AppState.swift        the central @MainActor coordinator
├── Audio/
│   ├── AudioDevices.swift    CoreAudio input-device enumeration
│   ├── AudioRecorder.swift   AVCaptureSession → 16 kHz mono Float32 PCM
│   ├── HotkeyMonitor.swift   CGEventTap for hold key, hands-free chord, Esc
│   └── TranscriptionClient.swift  JSON-lines bridge to the Node helper
├── Dictation/
│   ├── TextNormalizer.swift  conservative cleanup and cleanFinal
│   ├── NumberNormalizer.swift  deterministic Chinese/English numeral → digit pass
│   └── TextInserter.swift    AX focus check, clipboard snapshot/restore, ⌘V
├── Domain/
│   ├── Localization.swift    AppLanguage, ResolvedAppLanguage, L10n lookup
│   ├── Models.swift          settings, activity/HUD types, errors, UI enums
│   ├── ModelCatalog.swift    pinned metadata, URLs, language-aware defaults
│   ├── ModelStore.swift      resumable downloads, verification, install/remove
│   ├── HistoryStore.swift    local JSON history
│   └── Permissions.swift     microphone/accessibility status and prompts
├── Support/
│   ├── SelfTest.swift        built-in checks behind `--self-test`
│   └── QAController.swift    opt-in QA harness (`MURMUR_QA=1`)
└── UI/
    ├── ...                   views, HUD controller, window coordinator
```

```
Resources/
├── Info.plist                bundle metadata, version, localizations
├── en.lproj/                 Localizable.strings, InfoPlist.strings
├── zh-Hans.lproj/            identity Localizable.strings, InfoPlist.strings
├── AppIcon.icns              app icon
└── Helper/                   helper.mjs and its npm manifest

.github/workflows/release.yml GitHub Release pipeline
scripts/                      build.sh, make_dmg.sh, generate_icon.py
docs/zh-CN/                   Chinese translations of this file and DEVELOPMENT.md
```

`Resources/Helper/helper.mjs` is the only JavaScript we ship. `scripts/build.sh` stages it with Node and its lockfile-pinned dependencies into the app bundle, and copies both `.lproj` folders into `Contents/Resources/`.

## Localization and language

Murmur has two independent language settings:

| Setting | Stored as | Choices | Controls |
|---|---|---|---|
| Interface language | `AppSettings.uiLanguage` | Follow System (`system`), English (`en`), Simplified Chinese (`zh-Hans`) | Windows, menus, HUD copy, toasts, errors, accessibility labels |
| Dictation language | `AppSettings.languageCode` | `auto`, `zh`, `en`, `yue`, `ja`, `ko` | Language passed to the transcription helper |

The App language picker in Settings → Language writes `uiLanguage`; the recognition language picker writes `languageCode` and stays independent.

`AppLanguage` is the stored choice; `ResolvedAppLanguage` is the concrete interface language (`en` or `zh-Hans`). `AppLanguage.resolved(_:preferredLanguages:)` maps `system` to Simplified Chinese when the first macOS preferred language starts with `zh`, and to English otherwise. An explicit choice overrides the system preference. Changing the dictation language never changes the interface language, and vice versa.

`AppState` applies the language at launch and whenever `uiLanguage` changes, so switching takes effect without a restart. `L10n` is the single lookup point for interface copy:

- Source keys are the Simplified Chinese strings. A missing English entry falls back to readable Chinese copy rather than exposing a raw key.
- English text is loaded once from `Resources/en.lproj/Localizable.strings`.
- `Resources/zh-Hans.lproj/Localizable.strings` is an identity table: each key maps to itself so SwiftUI's locale lookup never falls back to English.
- Dynamic copy uses named placeholders (`{key}`, `{version}`), filled by `L("…", ["key": value])`. Translations do not depend on positional format specifiers.
- Views apply `L10n.locale`; the main window and onboarding are also keyed by `uiLanguage`, so a language switch rebuilds them.

`Resources/en.lproj/InfoPlist.strings` and `Resources/zh-Hans.lproj/InfoPlist.strings` localize system-presented text such as the microphone usage description and copyright. macOS selects them from the system's preferred languages, not from the in-app interface setting. `Resources/Info.plist` declares `CFBundleDevelopmentRegion = en` and `CFBundleLocalizations = [en, zh-Hans]`; `scripts/build.sh` stages both `.lproj` directories into the app bundle.

### First-launch defaults

On a fresh install, `AppSettings.firstLaunch()` chooses the active model and download host from the system language:

| System language | Default final model | Download host |
|---|---|---|
| Chinese (first preferred language starts with `zh`) | Qwen3-ASR 0.6B | China mirror (`hf-mirror.com`) preferred |
| English or any other language | Whisper Large v3 Turbo | Hugging Face (`huggingface.co`), no mirror |

`ModelCatalog.recommendedFinalModelID(for:)` centralizes the model choice, and `ModelCatalog.onboardingModelIDs(for:)` supplies the two onboarding suggestions for the resolved interface language: Whisper Large v3 Turbo and Qwen3-ASR 0.6B for English; Qwen3-ASR 0.6B and SenseVoice Small for Chinese. If the guide is reopened with an active model that is not in that list, the active model is shown first.

These defaults are used only when no settings are saved. `SettingsStore.load()` returns the stored `murmur.settings.v1` JSON whenever it exists, so existing users keep their chosen model and mirror preference. Changing the interface language later never rewrites either choice.

## Runtime flow

```
hotkey ──▶ AppState.beginRecording
              ├─ AVCaptureSession (16 kHz mono Float32 in memory)
              └─ HUD .listening (260×30 voice strip)
```

On release (or the second hands-free shortcut press) the flow becomes:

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

### Recording

`AudioRecorder` uses an input-only `AVCaptureSession` with `AVCaptureAudioDataOutput.audioSettings` requesting 16 kHz mono Float32. This avoids `AVAudioEngine`'s implicit output/aggregate device, which can fail silently when the system default output is a Bluetooth headset. `AudioRecorder.snapshotSamples()` exposes a lock-protected copy for the capture watchdog; the full buffer (max 3 minutes) is passed to the final transcription after capture stops.

`AppState` calls `AudioDevices.planMicrophone` before capture. With the built-in display online (the lid open), a Bluetooth default is replaced by the built-in microphone. With the lid closed, a saved built-in microphone falls back to the system default input (if it is not built-in) or another connected Bluetooth microphone; if neither exists, the HUD explains that a microphone is needed. If the input later delivers no buffers for 1.2 s, the capture watchdog only warns; for Bluetooth inputs it reports that the microphone is connecting and waits up to another 4.8 s before warning again. It never restarts the capture session from inside an audio callback.

### Helper protocol

`TranscriptionClient` spawns:

```
Contents/Resources/Helper/runtime/node helper.mjs
```

Requests and responses are newline-delimited JSON over stdin/stdout.

| Command | Purpose |
|---|---|
| `load {modelPath}` | Load or reuse the final model |
| `transcribe {pcm, language, itn?}` | Full-clip transcription (the only transcription path; explicit `itn` is sent only for capable models) |
| `cancel` | Abort the in-flight transcription |
| `ping` | Liveness reply (`pong`) |
| `unload` | Release the loaded model |
| `shutdown` | Exit helper |

`loaded` returns `backend` and `device`; `result` returns `text`, `rawText`, `language`, `elapsedMs` and `timings`. `HelperMessage` decodes the text, raw text, language, backend, device and elapsed time; it does not decode `timings`. There is no streaming or partial-transcription protocol.

### Final transcription and clipboard safety

On release, the app transcribes the complete buffer with the active final model (Qwen3-ASR 0.6B by default on Chinese systems, Whisper Large v3 Turbo on English systems). No text is inserted while the user is still speaking: the finished utterance appears at the caret in one piece after the local transcription completes.

Before insertion and history, the final text passes `TextNormalizer.cleanFinal`. Models with the ITN capability (`SenseVoice Small`, `Fun-ASR-MLT-Nano`) receive an explicit `itn` value from `AppSettings.itnParameter(for:)`: it is `on` by default while `useModelITN` is on, so the model normalizes spoken numbers, dates and punctuation itself. By default `cleanFinal` then also runs `NumberNormalizer.normalize`, Murmur's deterministic Chinese-number ITN compensation: exact Chinese counts from ten up, dates, clock times, money, percentages, units, versions and phone numbers become Arabic digits. This also catches residuals the model's own ITN missed (for example standalone `三点一四一五九二六` or `v零点二点零`). 1–9 ordinary counts, all approximations (两三个人 / 一百多人 / 大约十个人), English number words, idioms, fractions and fixed phrases stay as spoken. It rejects malformed numeral runs such as 万一 and uses discourse-aware ordinals: 第一章 / 第一点 / 第一次 stay Chinese while 第1名 / 第2题 / 排名第二 use digits.

`AppSettings.numberNormalizationMode` is `alwaysOn` by default. `automatic` runs the local pass only when the model's ITN is not active, and `alwaysOff` disables it. Models without the ITN capability receive no `itn` parameter. A saved `automatic` choice from before settings schema 2 is migrated once to `alwaysOn`.

`TextInserter.insert` pastes the text with the clipboard and one `⌘V`. It snapshots all pasteboard items and, when "restore clipboard" is on, restores them 0.45 s later only if the clipboard still holds our text. It falls back to copy-only if focus moved or the focused control is clearly non-text. Because nothing is inserted before the final pass, Esc during recording produces no text to retract, and Esc during transcription cancels the pending helper request.

### HUD

`HUDController` owns a non-activating, click-through `NSPanel` (620×170 pt). `HUDView` renders content in a 260×30 pt strip near the bottom:

- `.listening` — `VoiceWaveform` driven by `state.levels`. The selected **01 燃点 / Heat** design makes height, opacity and color follow each bar's own amplitude: grey-green when quiet, warm orange at medium volume, vivid orange at loud peaks — never a fixed right-side accent. A noise-gated auto-gain (adaptive floor from the third-lowest of the 56 current/previous bars, plus a 0.04 margin in normalized level) keeps room noise at the 4.4 pt baseline and stills the strip at rest; above the gate, the loudest recent bar normalizes heights up to 28.5 pt. Archived in `docs/design/waveform-animations/`;
- `.transcribing` — `QuietWaveform`, a low-amplitude breathing line;
- `.settled` — `FullStopMark`: the wave gathers into a 10 pt hollow full stop, pulses once, then fades;
- `.hint` — a compact two-row capsule after onboarding: one row for hold-to-talk and one for hands-free, with the hands-free row shown only when hands-free is enabled. The copy is localized through `L10n`; there is no title, icon block, or wordmark.
- `.message` — a 568×114 pt pill with an icon, a title, one line of detail and a small wordmark, used only for clipboard fallback and failures.

The success path never displays transcript text, model names, timing, or a large result card. The selected completion animation (05 句读 / Full Stop) is archived in `docs/design/hud-animations/`.

The listening strip is intentionally slow: `AudioRecorder` emits a smoothed RMS level every 80 ms (mapped from -55…-12 dB, 45 ms attack / 130 ms release), `AppState` keeps the previous and current 28-bar histories plus the update epoch, and `VoiceWaveform` interpolates between them with smoothstep. A full sweep takes about 2.24 s. Display height uses noise-gated auto-gain: the recent floor is the third-lowest of the 56 current/previous bars, the gate is that floor + 0.04 in normalized level with a 0.05 minimum, and the remainder is normalized to the loudest recent bar. The breathing ripple is scaled by voice activity, so silent bars are still; the quiet color is `#96B3A1`.

### Model management

`ModelCatalog` pins exact repository, revision, filename, byte size, and SHA-256 for every model. `ModelStore` downloads via HTTP Range in multiple connections, resumes partial files, verifies SHA-256, and atomically installs into:

```
~/Library/Application Support/Murmur/Models/
```

Four models are offered: Qwen3-ASR 0.6B, Fun-ASR-MLT-Nano, SenseVoice Small, and Whisper Large v3 Turbo. The catalog is capped at 2 GB per model, and each entry also records whether its family exposes ITN. The mirror preference (`preferMirror`, stored as `true` on Chinese first launch and `false` on English first launch) selects `hf-mirror.com` or `huggingface.co` for all model downloads. The retired Nemotron live-draft model and the removed 2.19 GB Qwen3-ASR 1.7B are no longer in the catalog; on startup `ModelStore.removeRetiredModelArtifacts()` deletes their leftover GGUFs and partial download files from `Models/` once, so old installs do not keep unused data.

### State ownership

- `AppState` is `@MainActor`; it owns activity state, settings, history, model state, and dictation orchestration.
- `ModelStore` is also `@MainActor`; it owns download state and the installed models.
- `AudioRecorder`, `TranscriptionClient`, and `HotkeyMonitor` are not actors; they use locks/queues and call back onto the main actor.
- `L10n` is process-wide static state. `AppState` owns its lifecycle: it applies the saved `uiLanguage` during initialization and reapplies it when the setting changes.
- UI views observe `AppState` via `@EnvironmentObject`; local view state uses the small `ViewState` helper with `@StateObject`.

## Failure behavior

| Failure | Behavior |
|---|---|
| Microphone denied | HUD asks for permission and opens permissions/onboarding |
| No audio buffers | Warning toast at 1.2 s; on release the HUD shows a “No microphone audio” error |
| Lid closed with only the built-in microphone | HUD explains that a microphone is needed (the built-in mic is disabled); nothing is recorded |
| Recording too short / too quiet | HUD explains why; nothing is inserted |
| Focus moved / non-text focus | Final transcript is copied to the clipboard with a toast |
| Final pass fails | Failure HUD; nothing is inserted |
| Final pass empty | Failure HUD (“没有听清”); nothing is inserted |
| Esc during recording | Recording stops; nothing is inserted |
| Esc during transcription | In-flight helper request is cancelled; nothing is inserted |
| English string missing | The Simplified Chinese source string is shown; no raw key or crash |

## Data locations

| Data | Path |
|---|---|
| Models | `~/Library/Application Support/Murmur/Models/` |
| History | `~/Library/Application Support/Murmur/history.json` |
| Logs | `~/Library/Application Support/Murmur/Logs/` |
| Settings | UserDefaults key `murmur.settings.v1` (includes `uiLanguage` and `languageCode`) |
| Audio buffer | Memory only (max 3 minutes) |

No network request is made except model downloads.

## Release and distribution

- `Resources/Info.plist` is the single version source (`CFBundleShortVersionString` / `CFBundleVersion`). The UI, `scripts/make_dmg.sh`, and the release workflow read it from there.
- `scripts/build.sh` compiles the Swift sources for both `arm64` and `x86_64` and `lipo`s them into a universal executable. It stages the helper with both architecture's native transcribe.cpp packages (`darwin-arm64-metal`, `darwin-x64-cpu`), combines the host and downloaded matching Node binaries into a universal runtime, stages both `.lproj` directories, ad-hoc signs the app with identifier `com.cyy.murmur`, and runs `--self-test`.
- `scripts/make_dmg.sh` verifies the signature, runs the self-test again, stages `Murmur.app` with an Applications shortcut and a bilingual `Read Me.txt`, and writes `dist/Murmur-<version>-universal.dmg`. A transient `hdiutil create` failure is retried up to five times with increasing delays.
- At runtime Node selects the native module matching the current process architecture. Apple silicon therefore uses transcribe.cpp's Metal backend; Intel Macs use the CPU backend (`darwin-x64-cpu`).
- `.github/workflows/release.yml` runs on `macos-15` for `v*` tags and for manual `workflow_dispatch`. It sets up Node.js 22, frees runner disk space, runs both scripts, reads the version from `Resources/Info.plist`, and creates or updates the GitHub Release with the DMG using the GitHub CLI and the workflow token (`contents: write`). The top `## [version]` section of `CHANGELOG.md` supplies the release notes. After publishing, it deletes the superseded `v0.2.2`, `v0.2.3`, and `v0.2.4` releases when present (the list is hard-coded).
- Distribution is ad-hoc signed and not notarized. There is no automatic update. macOS may treat each local rebuild as a new app for permission grants.
- `.github/workflows/release.yml` is the only CI workflow in the repository; there is no separate pull-request workflow.
