import Foundation

/// Fast, dependency-free checks that run with `Murmur --self-test`.
/// They cover the pure logic and on-disk persistence, not TCC or audio hardware.
enum SelfTestRunner {
    static func runAndExit() -> Never {
        var passed = 0
        var failed = 0

        func check(_ condition: Bool, _ name: String) {
            if condition {
                passed += 1
                print("PASS  \(name)")
            } else {
                failed += 1
                print("FAIL  \(name)")
            }
        }

        // Text cleanup
        let chinese = TextNormalizer.clean("  <|zh|>你好 ， 这是 一次\n本地语音 输入测试。<|end|>  ")
        check(chinese == "你好，这是一次本地语音输入测试。", "Chinese whitespace and model tags are cleaned")

        let english = TextNormalizer.clean("  Hey,   this is\nMurmur.  ")
        check(english == "Hey, this is Murmur.", "English keeps natural spacing")

        let mixed = TextNormalizer.clean("请帮我 review 这个 pull request，然后 merge 到 main 分支。")
        check(mixed == "请帮我 review 这个 pull request，然后 merge 到 main 分支。", "Mixed Chinese/English dictation is preserved")

        check(TextNormalizer.clean("   \n  ") == "", "Empty output is rejected")
        check(TextNormalizer.clean("。。。") == "", "Punctuation-only output is rejected")
        check(TextNormalizer.clean("第一行\n第二行").contains("\n") == false, "Hard line breaks become one utterance")
        // Live draft policy: commit only a growing, punctuation-free prefix.
        check(TextNormalizer.liveCanonical("你好，世界！") == "你好世界", "Live draft strips CJK punctuation")
        check(TextNormalizer.liveCanonical("Hello, world.") == "Hello world", "Live draft strips English punctuation")
        var livePolicy = LiveCanonicalPolicy()
        var committed = ""
        var proposals = 0
        var everShrank = false
        let liveHypotheses = [
            "大家好，今天我们来。",
            "大家好，今天我们来测试实时语音输入。",
            "大家好，今天我们来测试实时语音输入这个功能。会在说话的。",
            "大家好，今天我们来测试实时语音输入这个功能，会在说话的同时把识别到的文。",
            "大家好，今天我们来测试实时语音输入这个功能，会在说话的同时把识别到的文字一段一段地写进输入。",
            "大家好，今天我们来测试实时语音输入这个功能。会在说话的同时，把识别到的文字一段一段地写进输入框里，最后松开按。",
            "大家好，今天我们来测试实时语音输入这个功能。会在说话的同时，把识别到的文字一段一段地写进输入框里。最后松开按键的时候，再做一次。",
            "大家好，今天我们来测试实时语音输入这个功能。会在说话的同时，把识别到的文字一段一段地写进输入框里。最后松开按键的时候，再做一次最终确认。"
        ]
        for hypothesis in liveHypotheses {
            if let next = livePolicy.proposal(currentCommitted: committed, rawHypothesis: hypothesis) {
                if !next.hasPrefix(committed) || next.count <= committed.count { everShrank = true }
                committed = next
                proposals += 1
            }
        }
        check(!livePolicy.locked && !everShrank && proposals == 7,
              "Live commits grow monotonically across progressively longer hypotheses")
        check(TextInserter.clipboardRestoreDelay(backspaces: 250, pastedCharacters: 242) > 3.0,
              "Large final correction keeps clipboard until its key burst can drain")
        check(TextInserter.clipboardRestoreDelay(backspaces: 0, pastedCharacters: 10) <= 1.0,
              "Small replacements still restore clipboard promptly")

        var recoveryPolicy = LiveCanonicalPolicy()
        var recoveryCommitted = ""
        var recovered = false
        for hypothesis in [
            "今天天气很好",
            "今天天气很好我们去公园",
            "今天天气很好我们去散步",
            "今天天气不错我们去散步吧",
            "今天天气不错我们去散步吧然后回家"
        ] {
            if let next = recoveryPolicy.proposal(currentCommitted: recoveryCommitted, rawHypothesis: hypothesis) {
                recoveryCommitted = next
                if next == "今天天气不错我们去散步吧" { recovered = true }
            }
        }
        check(recovered && !recoveryPolicy.locked,
              "Live policy resumes after a contradicted prefix once the new prefix is confirmed")

        // Catalog integrity
        let models = ModelCatalog.all
        check(Set(models.map(\.id)).count == models.count, "Model IDs are unique")
        check(Set(models.map(\.filename)).count == models.count, "Model filenames are unique")
        check(models.allSatisfy { $0.sha256.count == 64 }, "Every model has a SHA-256 digest")
        check(models.allSatisfy { $0.revision.count == 40 }, "Every model pins an immutable revision")
        check(models.allSatisfy { ModelCatalog.downloadURL(for: $0, mirror: true).host == "hf-mirror.com" }, "Mirror URLs are built correctly")
        check(models.allSatisfy { ModelCatalog.downloadURL(for: $0, mirror: false).host == "huggingface.co" }, "Primary URLs are built correctly")
        check(ModelCatalog.model(for: ModelCatalog.defaultModelID)?.id == "qwen3-0.6b", "Chinese-language default model is Qwen3-ASR 0.6B")
        check(ModelCatalog.all.first(where: { $0.id == "qwen3-0.6b" })?.sizeBytes == 850_423_456, "Qwen3 size matches pi-voice catalog")
        check(ModelCatalog.liveDraftModel?.id == "nemotron-3.5-streaming-0.6b"
              && !ModelCatalog.finalModels.contains(where: { $0.isLiveDraftOnly }),
              "Streaming draft model is kept out of final-model choices")

        // Settings persistence / backwards compatible decoding
        var settings = AppSettings()
        settings.holdKey = .rightOption
        settings.languageCode = "zh"
        settings.autoPaste = false
        settings.restoreClipboard = false
        settings.activeModelID = "sensevoice-small"
        if let data = try? JSONEncoder().encode(settings),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            check(decoded == settings, "AppSettings round-trips through JSON")
        } else {
            check(false, "AppSettings round-trips through JSON")
        }
        let legacy = Data("{\"autoPaste\":false}".utf8)
        if let decoded = try? JSONDecoder().decode(AppSettings.self, from: legacy) {
            check(decoded.autoPaste == false && decoded.holdKey == .fn && decoded.activeModelID == "qwen3-0.6b",
                  "Older settings files gain new defaults")
        } else {
            check(false, "Older settings files gain new defaults")
        }

        // History store round-trip in a temporary directory
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("murmur-selftest-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let historyURL = tempDir.appendingPathComponent("history.json")
        let store = HistoryStore(fileURL: historyURL)
        let entry = HistoryEntry(
            text: "你好，这是本地听写。",
            date: Date(timeIntervalSince1970: 1_790_000_000),
            duration: 2.4,
            modelID: "qwen3-0.6b",
            language: "zh",
            insertMethod: "inserted"
        )
        store.add(entry)
        let reloaded = HistoryStore(fileURL: historyURL)
        check(reloaded.entries.count == 1 && reloaded.entries[0].text == entry.text, "History persists to disk")
        check(reloaded.entries[0].modelID == "qwen3-0.6b", "History keeps model metadata")
        reloaded.delete(id: entry.id)
        check(HistoryStore(fileURL: historyURL).entries.isEmpty, "History deletion persists")

        // Audio math
        check(AudioRecorder.rms(of: []) == 0, "RMS of empty audio is zero")
        check(abs(AudioRecorder.rms(of: [1, -1, 1, -1]) - 1) < 0.0001, "RMS computes correctly")

        // Hold keys
        check(HoldKey.fn.keyCode == 63 && HoldKey.rightOption.keyCode == 61, "Physical hold-key codes are correct")
        check(HoldKey.allCases.allSatisfy { !$0.glyph.isEmpty && !$0.releaseHint.isEmpty }, "Every hold key has HUD copy")

        // Language resolution, locale-aware defaults and string tables
        let englishSystem = AppLanguage.resolved(.system, preferredLanguages: ["en-CN", "zh-Hans-CN"])
        let chineseSystem = AppLanguage.resolved(.system, preferredLanguages: ["zh-Hans-CN", "en-US"])
        check(englishSystem == .english && chineseSystem == .simplifiedChinese,
              "Follow System resolves macOS preferred language")
        check(AppLanguage.resolved(.english, preferredLanguages: ["zh-Hans-CN"]) == .english
              && AppLanguage.resolved(.simplifiedChinese, preferredLanguages: ["en-US"]) == .simplifiedChinese,
              "Explicit UI language overrides the system")
        check(ModelCatalog.recommendedFinalModelID(for: .english) == "whisper-large-v3-turbo"
              && ModelCatalog.recommendedFinalModelID(for: .simplifiedChinese) == "qwen3-0.6b",
              "Final-model defaults follow language")
        check(ModelCatalog.onboardingModelIDs(for: .english).first == "whisper-large-v3-turbo"
              && ModelCatalog.onboardingModelIDs(for: .simplifiedChinese).first == "qwen3-0.6b",
              "Onboarding recommends the language-appropriate model")
        let firstLaunch = AppSettings.firstLaunch()
        let systemLanguage = AppLanguage.resolved(.system)
        check(firstLaunch.activeModelID == ModelCatalog.recommendedFinalModelID(for: systemLanguage)
              && firstLaunch.preferMirror == systemLanguage.isChinese
              && firstLaunch.uiLanguage == .system,
              "First-launch settings follow system language")
        L10n.apply(.english, preferredLanguages: ["en-US"])
        let englishSettings = L("设置")
        let englishSystemKey = L("跟随系统")
        L10n.apply(.simplifiedChinese, preferredLanguages: ["en-US"])
        check(englishSettings == "Settings" && englishSystemKey == "Follow System" && L("设置") == "设置",
              "English string table resolves and Chinese stays intact")

        // Bundle sanity when run from the packaged app
        let resourceDir = Bundle.main.resourceURL
        if let resourceDir, FileManager.default.fileExists(atPath: resourceDir.appendingPathComponent("Helper/helper.mjs").path) {
            check(FileManager.default.isExecutableFile(atPath: resourceDir.appendingPathComponent("Helper/runtime/node").path), "Bundled Node runtime is executable")
            check(FileManager.default.fileExists(atPath: resourceDir.appendingPathComponent("Helper/node_modules/transcribe-cpp/package.json").path), "Bundled transcribe-cpp binding is present")
        }

        print("\n\(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
