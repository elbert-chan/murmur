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
│   └── AppState.swift        the single @MainActor coordinator
├── Audio/
│   ├── AudioDevices.swift    CoreAudio input-device enumeration
│   ├── AudioRecorder.swift   AVCaptureSession → 16 kHz mono Float32 PCM
│   ├── HotkeyMonitor.swift   CGEventTap for hold key, hands-free chord, Esc
│   └── TranscriptionClient.swift  JSON-lines bridge to the Node helper
├── Dictation/
│   ├── TextNormalizer.swift  conservative cleanup and prefix helpers
│   ├── TextInserter.swift    AX focus check, clipboard snapshot/restore, ⌘V
│   ├── LiveTextWriter.swift  live draft updates and final corrections
│   └── LiveCanonicalPolicy.swift  append-only fallback without a draft model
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
              ├─ HUD .listening (260×30 voice strip)
              └─ streamStart → streamAudio … → streamUpdate
                                        │
                                        ▼
                              applyStreamingUpdate
                                        │ appended suffix only
                                        ▼
                              LiveTextWriter → ⌘V into focused input
```

On release the flow becomes:

```
release / second shortcut
  └─ finishRecording
       ├─ HUD .transcribing (quiet breathing line)
       ├─ finishStreamingDraft: feed tail → finalize stream
       ├─ final model pass over the full PCM buffer
       ├─ LiveTextWriter.replace(final) — Backspace divergent suffix, paste suffix
       ├─ HistoryStore.add
       └─ HUD .settled (句读 / Full Stop, ~1.8 s) → hidden
```

### Recording

`AudioRecorder` uses an input-only `AVCaptureSession` with `AVCaptureAudioDataOutput.audioSettings` requesting 16 kHz mono Float32. This avoids `AVAudioEngine`'s implicit output/aggregate device, which can fail silently when the system default output is a Bluetooth headset. `AudioRecorder.snapshotSamples()` exposes a lock-protected copy for live transcription; the full buffer (max 3 minutes) is passed to the final pass.

If no microphone was explicitly chosen and the system default is Bluetooth, `AppState` selects the built-in microphone before starting capture. If the input later delivers no buffers for 1.2 s, it only shows a warning; it never restarts the capture session from inside an audio callback.

### Helper protocol

`TranscriptionClient` spawns:

```
Contents/Resources/Helper/runtime/node helper.mjs
```

Requests and responses are newline-delimited JSON over stdin/stdout.

| Command | Purpose |
|---|---|
| `load {modelPath}` | Load or reuse the final model |
| `transcribe {pcm, language}` | Full-clip final pass |
| `streamStart {modelPath, language}` | Start a draft stream (loads the draft model if needed) |
| `streamAudio {pcm}` | Feed a 16 kHz Float32 chunk; returns `committed`, `tentative`, `full` |
| `streamFinish` | Flush and return final draft text |
| `streamCancel` | Reset and dispose the active draft stream |
| `cancel` | Abort the in-flight final transcription |
| `shutdown` | Exit helper |

`HelperMessage` exposes `committed`, `tentative`, and `full`. `full` is what lets the app keep live text flowing when `committed` stalls.

### Live draft policy

While recording, `runStreamingDraft` polls new audio every 180 ms and feeds it in ~200 ms slices.

1. Prefer `committed` when it grows.
2. `transcribe.cpp`'s `committed` can stop advancing mid-sentence on long audio while `full` keeps growing. In that case `applyStreamingUpdate` uses the common prefix of two consecutive `full` hypotheses as the new stable boundary.
3. Only text that starts with the already-inserted text is written. If a new hypothesis contradicts what is shown, no correction is forced during recording; the final pass will settle it.

`LiveTextWriter` maps that growing text to the input field: it computes the common prefix with `insertedText`, sends Backspace for the removed tail, writes the suffix to the pasteboard, posts `⌘V`, and updates its bookkeeping. During normal live drafting the suffix is append-only, so no visible rewriting occurs.

`LiveCanonicalPolicy` + `runLiveTranscription` remain as a fallback when the streaming model is not installed. They use the active final model, strip punctuation, and commit only prefixes shared by two hypotheses. This path is less smooth and is not used when the streaming model is present.

### Final correction and clipboard safety

On release, the app feeds the remaining samples to the stream, finalizes it, then transcribes the complete buffer with the active final model (Qwen3-ASR 0.6B by default on Chinese systems, Whisper Large v3 Turbo on English systems). The authoritative text is passed to `LiveTextWriter.replace`.

A large final correction can require hundreds of Backspaces followed by one `⌘V`. `endSession` therefore uses an adaptive clipboard restore delay:

```
min(4.5s, 0.6s + 0.012s × backspaceCount + 0.003s × pastedCharacters)
```

This keeps the suffix on the pasteboard until the target editor has drained the key-event queue. The restore is skipped if `NSPasteboard.general.changeCount` changed in the meantime (the user copied something else).

`TextInserter` falls back to copy-only if focus moved or the focused control is clearly non-text. It snapshots all pasteboard items and restores them only when the clipboard is still ours.

### HUD

`HUDController` owns a non-activating, click-through `NSPanel` (620×170 pt). `HUDView` renders content in a 260×30 pt strip near the bottom:

- `.listening` — `VoiceWaveform` driven by `state.levels`;
- `.transcribing` — `QuietWaveform`, a low-amplitude breathing line;
- `.settled` — `FullStopMark`: the wave gathers into a 10 pt hollow full stop, pulses once, then fades;
- `.hint` — a compact two-row capsule after onboarding: one row for hold-to-talk and one for hands-free, shown only when hands-free is enabled. The copy is localized through `L10n`; there is no title, icon block, or wordmark.
- `.message` — compact text only for clipboard fallback and failures.

The success path never displays transcript text, model names, timing, or a large result card. The selected completion animation (05 句读 / Full Stop) is archived in `docs/design/hud-animations/`.

The listening strip is intentionally slow: `AudioRecorder` emits a smoothed RMS level every 80 ms, `AppState` keeps the previous and current 28-bar histories plus the update epoch, and `VoiceWaveform` interpolates between them with smoothstep. A full sweep takes about 2.24 s; a small ripple (1.15 rad/s) adds a breathing texture.

### Model management

`ModelCatalog` pins exact repository, revision, filename, byte size, and SHA-256 for every model. `ModelStore` downloads via HTTP Range in multiple connections, resumes partial files, verifies SHA-256, and atomically installs into:

```
~/Library/Application Support/Murmur/Models/
```

The live draft model is marked `isLiveDraftOnly` and is excluded from final-model choices. When Live typing is enabled and the draft model is missing, it is downloaded automatically. The mirror preference (`preferMirror`, stored as `true` on Chinese first launch and `false` on English first launch) selects `hf-mirror.com` or `huggingface.co` for all model downloads.

### State ownership

- `AppState` is `@MainActor`; it owns activity state, settings, history, model state, and dictation orchestration.
- `AudioRecorder`, `TranscriptionClient`, `ModelStore`, and `HotkeyMonitor` are not actors; they use locks/queues and call back onto the main actor.
- `LiveTextWriter` is `@MainActor` and must be used from the main actor.
- `L10n` is process-wide static state. `AppState` owns its lifecycle: it applies the saved `uiLanguage` during initialization and reapplies it when the setting changes.
- UI views observe `AppState` via `@EnvironmentObject`; local view state uses the small `ViewState` helper with `@StateObject`.

## Failure behavior

| Failure | Behavior |
|---|---|
| Microphone denied | HUD asks for permission and opens permissions/onboarding |
| No audio buffers | Warning toast at 1.2 s; on release the HUD shows a “No microphone audio” error |
| Draft model missing | Falls back to the active final model's pseudo-stream |
| Draft model fails to load | Falls back to the active final model's pseudo-stream during the same take |
| Focus leaves target / non-text focus | Live writing stops; final text goes to clipboard with a toast |
| Final pass fails but draft exists | Draft is kept; final draft fallback is used if available |
| Final pass empty | Existing live draft is kept, or a failure HUD is shown |
| Esc during recording/transcribing | Stream is canceled, inserted live text removed, clipboard restored |
| English string missing | The Simplified Chinese source string is shown; no raw key or crash |

## Data locations

| Data | Path |
|---|---|
| Models | `~/Library/Application Support/Murmur/Models/` |
| History | `~/Library/Application Support/Murmur/history.json` |
| Logs | `~/Library/Application Support/Murmur/Logs/` |
| Settings | UserDefaults key `murmur.settings.v1` (includes `uiLanguage` and `languageCode`) |
| Live audio | Memory only (max 3 minutes) |

No network request is made except model downloads.

## Release and distribution

- `Resources/Info.plist` is the single version source (`CFBundleShortVersionString` / `CFBundleVersion`). The UI, `scripts/make_dmg.sh`, and the release workflow read it from there.
- `scripts/build.sh` compiles the Swift sources, stages the Node helper and runtime, stages both `.lproj` directories, ad-hoc signs the app with identifier `com.cyy.murmur`, and runs `--self-test`.
- `scripts/make_dmg.sh` verifies the signature, runs the self-test again, stages `Murmur.app` with an Applications shortcut and a bilingual `Read Me.txt`, and writes `dist/Murmur-<version>-arm64.dmg`.
- `.github/workflows/release.yml` runs on `macos-15` for `v*` tags and for manual `workflow_dispatch`. It sets up Node.js 22, frees runner disk space, runs both scripts, reads the version from `Resources/Info.plist`, and creates or updates the GitHub Release with the DMG using the GitHub CLI and the workflow token (`contents: write`). The top `## [version]` section of `CHANGELOG.md` supplies the release notes.
- Distribution is ad-hoc signed and not notarized. There is no automatic update. macOS may treat each local rebuild as a new app for permission grants.
- `.github/workflows/release.yml` is the only CI workflow in the repository; there is no separate pull-request workflow.
