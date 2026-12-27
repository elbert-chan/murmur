# Development

English | [简体中文](zh-CN/DEVELOPMENT.md)

## Requirements

- macOS 14+ on Apple silicon or Intel (the build targets both `arm64-apple-macos14.0` and `x86_64-apple-macos14.0`)
- Xcode Command Line Tools (`xcrun swiftc`, `codesign`, `hdiutil`, `iconutil`)
- Node.js 22+ and npm
- Python 3 + Pillow (only if `Resources/AppIcon.icns` is missing and needs regenerating)

## Build

```bash
./scripts/build.sh
```

This script:

1. compiles `Sources/Murmur/**/*.swift` twice, for `arm64-apple-macos14.0` and `x86_64-apple-macos14.0`, and combines both slices with `lipo` into a universal `Murmur` executable;
2. stages `Resources/Helper` and runs `npm ci --ignore-scripts --omit=dev` for the host architecture;
3. installs the other architecture's optional native modules into the same helper tree, downloads the matching official Node runtime from nodejs.org when it is not cached (override with `MURMUR_OTHER_NODE`), and combines both Node binaries into a universal `runtime/node`;
4. verifies that both app slices, both Node slices, both transcribe.cpp native packages (`darwin-arm64-metal` and `darwin-x64-cpu`) and both koffi architecture packages are present;
5. generates the icon only if `Resources/AppIcon.icns` is absent;
6. assembles `dist/Murmur.app`, copies `en.lproj` and `zh-Hans.lproj`, license texts and the helper, and ad-hoc signs with identifier `com.cyy.murmur`;
7. runs `dist/Murmur.app/Contents/MacOS/Murmur --self-test`.

For the disk image:

```bash
./scripts/make_dmg.sh   # writes dist/Murmur-<version>-universal.dmg
```

`make_dmg.sh` verifies the signature, runs the self-test again, adds an Applications shortcut and a bilingual `Read Me.txt`, then mount-checks the image. If `hdiutil create` fails transiently it retries up to five times with increasing delays.

`Package.swift` exists so `swift build` can type-check/compile the Swift sources directly during development. It does not bundle the helper, resources, app icon, or `.lproj` tables; use `scripts/build.sh` for a runnable app.

The universal build needs network access on a first run (for the non-host Node runtime, in addition to `npm ci`), unless `MURMUR_OTHER_NODE` points at a local node binary for the missing architecture. Check a build with:

```bash
lipo -archs dist/Murmur.app/Contents/MacOS/Murmur     # x86_64 arm64
lipo -archs dist/Murmur.app/Contents/Resources/Helper/runtime/node
lipo -archs dist/Murmur.app/Contents/Resources/Helper/node_modules/@transcribe-cpp/darwin-x64-cpu/libggml.dylib
```

To smoke-test the Intel slice on an Apple silicon Mac with Rosetta installed:

```bash
arch -x86_64 dist/Murmur.app/Contents/MacOS/Murmur --self-test
```

Apple silicon runs the helper with Metal; Intel runs it with the CPU backend.

Version is defined once in `Resources/Info.plist` (`CFBundleShortVersionString` / `CFBundleVersion`). `scripts/make_dmg.sh`, the release workflow, and the UI read it from there. Do not hard-code a version in Swift or the build scripts.
When the binary runs outside an app bundle (for example from `swift build`), `AppPaths.version` falls back to `dev`.

## Running and data isolation

Normal runs use:

- `~/Library/Application Support/Murmur/` for models, logs and history
- UserDefaults key `murmur.settings.v1` for settings

For tests, avoid touching those. Supported environment overrides:

| Variable | Purpose |
|---|---|
| `MURMUR_SUPPORT_DIR` | Alternate Application Support directory (models, logs, history) |
| `MURMUR_DEFAULTS_SUITE` | Alternate UserDefaults suite |
| `MURMUR_QA=1` | Enable the isolated QA command channel |
| `MURMUR_QA_SESSION` | Only accept QA commands carrying this session string |
| `MURMUR_QA_LID_CLOSED` | QA only: `1` makes `AudioDevices.hasOnlineBuiltInDisplay()` return false, exercising the closed-lid microphone path |
| `NODE_BINARY` | Build only: host Node.js binary (22+) to stage; defaults to `node` on PATH |
| `MURMUR_OTHER_NODE` | Build only: path to the Node binary for the non-host architecture instead of downloading it |

Built-in checks:

```bash
dist/Murmur.app/Contents/MacOS/Murmur --self-test
```

The self-test covers text cleanup, the Chinese number writing standard (including an 80-case benchmark and adversarial edge cases), model catalog invariants and ITN capability/policy, settings migration, history persistence, RMS, key codes, bundle resources, and the localization layer (language resolution, locale-aware defaults, and string-table lookup). It does not require microphone permission or downloaded models (the bundle-resource checks use the app bundle).

## Localization

Murmur ships an English and a Simplified Chinese interface. Keep the interface language and the dictation language separate:

- `AppSettings.uiLanguage` — `system` (default), `en`, or `zh-Hans`. Shown in Settings → Language → App language; changes apply immediately.
- `AppSettings.languageCode` — `auto`, `zh`, `en`, `yue`, `ja`, or `ko`. Passed to the transcription helper.

`AppLanguage.resolved(_:preferredLanguages:)` resolves `system` to Simplified Chinese when the first macOS preferred language starts with `zh`, and to English otherwise. Explicit choices win. Tests can pass preferred languages explicitly, so they do not depend on the host Mac's language.

### Strings and placeholders

- `L("…")` is the lookup helper. The source copy is the Simplified Chinese string, and that string is also the key.
- English translations live in `Resources/en.lproj/Localizable.strings`. A missing entry falls back to the Chinese source copy.
- `Resources/zh-Hans.lproj/Localizable.strings` is an identity table (`"key" = "key";`). It keeps SwiftUI's locale lookup from falling back to English. Every key needs an identity entry as well as an English entry.
- `Resources/en.lproj/InfoPlist.strings` and `Resources/zh-Hans.lproj/InfoPlist.strings` localize system-presented text (`NSMicrophoneUsageDescription`, `NSHumanReadableCopyright`). macOS selects these from the system's preferred languages; the in-app language picker does not change them. `Info.plist` keeps `CFBundleDevelopmentRegion = en` and `CFBundleLocalizations = [en, zh-Hans]`.
- `scripts/build.sh` copies both `.lproj` folders into the app bundle. String tables are read from the bundle, so rebuild before checking an edit in the app.

To add or change interface copy:

1. Use `L("源文案")` in the view or state code. For dynamic values, use named placeholders: `L("按住 {key} 说话", ["key": key])`. Do not use positional format specifiers such as `%@` or `%d`.
2. Add the English entry with the same key and placeholder names to `Resources/en.lproj/Localizable.strings`.
3. Add the identity entry to `Resources/zh-Hans.lproj/Localizable.strings`.
4. Run `plutil -lint` on the tables, rebuild, and check both interface languages.

Rules:

- Every user-visible string — windows, menus, HUD copy, toasts, errors, accessibility labels — goes through `L(...)`. Do not render hardcoded Chinese or English UI copy. Product and model names, keyboard glyphs, and language autonyms (`English`, `简体中文`) may stay literal.
- Keep a complete sentence in one string; do not concatenate translated fragments. Translators may reorder placeholders.
- Do not branch on `Locale.current` at call sites. Use `L10n.language` / `L10n.locale` and the model-catalog helpers below.
- The language setting takes effect without a restart. Editing a `.strings` file requires a rebuild.

English and Simplified Chinese are the supported pair. Adding a third language would also mean extending `AppLanguage`, `ResolvedAppLanguage`, and `L10n` (which currently loads only the English table), adding a translated `<locale>.lproj`, declaring it in `CFBundleLocalizations`, staging it in `scripts/build.sh`, and defining its model defaults.

### Language-aware defaults and tests

First-launch defaults follow the system language:

- Chinese systems: `activeModelID = "qwen3-0.6b"` and `preferMirror = true`.
- English systems: `activeModelID = "whisper-large-v3-turbo"` and `preferMirror = false`.

`AppSettings.firstLaunch()` applies these only when no settings are saved (`SettingsStore.load()`). `ModelCatalog.recommendedFinalModelID(for:)` and `ModelCatalog.onboardingModelIDs(for:)` own the per-language model choices. Onboarding follows the resolved interface language and keeps an active model that is outside the suggested list at the top. Existing saved settings are never rewritten by a language change.

`Sources/Murmur/Support/SelfTest.swift` covers language resolution, explicit overrides, both recommended models, onboarding picks, first-launch settings, and English/Chinese string lookup. When you change a default, a model list, or the resolution rule, update those checks for both languages. Prefer calling `AppLanguage.resolved(_:preferredLanguages:)` with explicit arrays so tests do not depend on the host Mac's preferred languages. For a first-launch QA pass, use a fresh `MURMUR_DEFAULTS_SUITE` and `MURMUR_SUPPORT_DIR` so no saved settings exist.

## QA harness

`AppDelegate` creates `QAController` only when `MURMUR_QA=1`. It listens for distributed notifications on `com.cyy.murmur.qa` and accepts a dictionary including `action` and optional `session`.

Supported actions:

- Onboarding: `openOnboarding step=N`, `setStep step=N`, `pickOnboardingModel id=...`, `finishOnboarding`
- Windows and language: `openMain tab=overview|models|history|preferences`, `setTab ...`, `closeMain`, `setUILanguage value=system|en|zh-Hans`
- HUD and state: `hud value=listening|transcribing|success|failure|copied|info|hide`, `toast text=...`, `snapshot target=main|hud|onboarding path=/abs/file.png`, `dumpState path=/abs/state.json`
- Microphone and recording: `setMicrophone value=<uid or empty>`, `beginRecording`, `finishRecording`, `cancelDictation`
- Models: `selectModel id=...`, `downloadModel id=...`, `reloadModel`, `quit`
- Fixtures: `transcribeFixture path=... language=... output=...`, `insertText text=... output=...`

Run QA with a separate support directory and defaults suite, and do not point it at your real history or model downloads. Always use absolute paths. QA snapshots and HUD copy use the current interface language; switch languages in Settings and capture the same state in both.

A minimal trigger (compile once; post the notification from a small Swift helper or any tool that can post distributed notifications):

```swift
DistributedNotificationCenter.default().postNotificationName(
    Notification.Name("com.cyy.murmur.qa"),
    object: nil,
    userInfo: ["action": "snapshot", "target": "hud", "path": "/tmp/hud.png", "session": "dev"],
    deliverImmediately: true
)
```

For HUD snapshots, set `hud value=...`, wait for the transition, then request the snapshot. The panel is a non-activating floating window and can be captured without focusing the app.

Never insert test text into an editor containing an unsent user draft. Use TextEdit or an isolated browser test field for insertion tests.

## Code conventions

- `AppState` is the central `@MainActor` coordinator for dictation, model, history, and window state. `AppDelegate`, `WindowCoordinator`, `HUDController`, `QAController`, and `ModelStore` are also `@MainActor`.
- UI views use `@EnvironmentObject var state: AppState`. Local view state uses `@StateObject` with `ViewState` (this toolchain lacks the SwiftUI macro plugin needed for `@State`).
- No storyboards or Xcode project; resources are assembled by the scripts.
- `TextInserter` sends synthetic paste key events to the system; always check focus first and never send them to untrusted targets.
- All user-visible copy goes through `L(...)`; keep the English translation and the `zh-Hans` identity entry in sync, and use named placeholders. See [Localization](#localization).
- Interface language and dictation language are separate; do not derive one from the other. Language-aware model choices belong in `ModelCatalog` and `AppSettings.firstLaunch()`, not in views.
- Comments should explain constraints and non-obvious decisions, not narrate change history. Put release history in `CHANGELOG.md`.
- Version lives only in `Resources/Info.plist`; do not hard-code it in Swift or the scripts.
- Do not add analytics, network upload, or disk persistence for audio.
- Privacy: never commit `history.json`, test recordings, real transcripts, screenshots containing personal text, credentials, or machine-specific paths.

## Release workflow

`.github/workflows/release.yml` is the repository's only CI workflow. It runs on `v*` tag pushes and on manual `workflow_dispatch`, on a `macos-15` runner, with `contents: write` permission.

It:

1. checks out the repository, sets up Node.js 22, and frees runner disk space;
2. runs `./scripts/build.sh` and `./scripts/make_dmg.sh` (both run the self-test; `make_dmg.sh` also verifies the signature and mount-checks the image);
3. reads `CFBundleShortVersionString` from `Resources/Info.plist` and derives `TAG=v<version>`;
4. uploads `dist/Murmur-<version>-universal.dmg` with `--clobber` when the release exists, or creates the release with `--latest` when it does not, using the GitHub CLI and the workflow token;
5. uses the top `## [version]` section of `CHANGELOG.md` as the release notes;
6. deletes the superseded `v0.2.2`, `v0.2.3`, and `v0.2.4` releases when present (the list is hard-coded).

The tag is derived from `Info.plist`, not from the pushed ref, so tag the commit `v<version>` with the same version. A manual run publishes the current version from the selected branch. There is no pull-request CI: run `./scripts/build.sh` locally before pushing. The workflow does not notarize the app; releases are ad-hoc signed.

## Release checklist

1. Update `Resources/Info.plist` version and build number.
2. Update `CHANGELOG.md` and refresh README screenshots if the UI changed. The top `## [version]` section is used as release notes.
3. Run `./scripts/build.sh`; confirm all self-tests pass.
4. Run `./scripts/make_dmg.sh`; verify the mounted image, the signature, and the bilingual `Read Me.txt`.
5. Exercise first-run onboarding in English and Simplified Chinese in an isolated profile: language-aware defaults and onboarding picks, the language switch without a restart, model load, hold-to-talk, hands-free, Esc, copy fallback, and a long dictation.
6. Check `git status --ignored` and `git diff` for build products, local data, or personal paths.
7. Commit, tag `v<version>`, and push the branch and tag. The Release workflow builds and uploads the DMG and creates or updates the GitHub Release; watch the run. Uploading the DMG by hand is a fallback only.

## Useful commands

```bash
# Rebuild just the Swift binary into the .app
./scripts/build.sh

# Regenerate the app icon (requires Pillow)
python3 scripts/generate_icon.py

# Type-check / compile the Swift package only
swift build

# Lint localization tables
plutil -lint Resources/en.lproj/Localizable.strings Resources/zh-Hans.lproj/Localizable.strings

# Inspect helper dependencies
cat Resources/Helper/package.json
```
