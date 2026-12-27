import Foundation
import CoreGraphics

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

        // Final spoken-number normalization (ITN) — Murmur writing standard
        let zhNumbers = TextNormalizer.cleanFinal("这个项目预算是一千二百三十四点五六元，完成率百分之八十七点五。会议定在二零二六年十二月二十二日下午三点十五分，联系电话是幺三八零零幺三八零零零。")
        check(zhNumbers == "这个项目预算是1234.56元，完成率87.5%。会议定在2026年12月22日下午3点15分，联系电话是13800138000。",
              "Chinese money, percent, date, clock time and phone numbers become Arabic digits")
        let mixedNumbers = NumberNormalizer.normalize("我用 Python 三点一二和 MacOS 幺四，版本号是 v零点二点零，错误码是四百零四，三点半开会。")
        check(mixedNumbers == "我用 Python 3.12和 MacOS 14，版本号是 v0.2.0，错误码是404，3点半开会。",
              "Mixed Chinese/English digits, decimals, versions and half-hour times normalize")

        // 1–9 ordinary counts stay Chinese; exact counts from ten up use digits.
        let smallCounts = "我有一个想法，买了两杯咖啡，来了三个人；这是一条好消息。"
        check(NumberNormalizer.normalize(smallCounts) == smallCounts,
              "Small ordinary counts stay in Chinese")
        check(NumberNormalizer.normalize("他们班有二十五个人。今天来了三百人，他今年三十岁，考了九十分。") ==
              "他们班有25个人。今天来了300人，他今年30岁，考了90分。",
              "Exact counts ten and above use Arabic digits")

        // Explicit dates/time/units/location numbers still become digits.
        check(NumberNormalizer.normalize("一月份去，三楼会议室。") == "1月份去，3楼会议室。",
              "Dates and location numbers use Arabic digits")
        check(NumberNormalizer.normalize("他花了三块钱。") == "他花了3块钱。",
              "Small currency amounts use Arabic digits, but 一块去 stays Chinese")
        check(NumberNormalizer.normalize("第一天，三小时，三分钟，三倍。") == "第一天，3小时，3分钟，3倍。",
              "Time durations and multipliers use digits while 第一天 stays Chinese")

        // Approximations always keep Chinese — prefix, tail and quantity.
        let approxText = "两三个人就够了，一百多人参加了活动，十几个、几十个、几百个，大约十个人，近三百人，一百多万。"
        check(NumberNormalizer.normalize(approxText) == approxText,
              "All approximations stay in Chinese, including 大约/近/多/左右")
        check(NumberNormalizer.normalize("几十个，数百人，近百万，近三百人，一百多万。") ==
              "几十个，数百人，近百万，近三百人，一百多万。",
              "Bare-unit and near-number approximations stay Chinese")

        // Discourse ordinals stay Chinese; ranks and question numbers use digits.
        let discourseOrdinals = "第一章讲背景，第一点很重要，第二点也不能忘，第一次来，第三个。"
        check(NumberNormalizer.normalize(discourseOrdinals) == discourseOrdinals,
              "Discourse ordinals stay in Chinese")
        check(NumberNormalizer.normalize("他拿了第1名，做对了第2题，排在第二名。") ==
              "他拿了第1名，做对了第2题，排在第2名。",
              "Rank and question ordinals use Arabic digits")

        // Idioms, fixed phrases and malformed 一/万 sequences stay untouched.
        let idiomText = "十分重要，有一点冷，一点也不累，千万要记住，十万火急，一步一步，一天天，二三十个人，十五六个，二十几个，三分之一，一家人。"
        check(NumberNormalizer.normalize(idiomText) == idiomText,
              "Idioms, approximations, fractions and approximate quantities are left alone")
        let dangerIdioms = "万一他来了呢？万分感谢，一路平安，一分为二，一块去，一心一意，一五一十地说清楚，他一下子明白了。"
        check(NumberNormalizer.normalize(dangerIdioms) == dangerIdioms,
              "万一/万分/一路/一块去 idioms and malformed numeral runs are never converted")

        // Large exact amounts and decimals still normalize.
        check(NumberNormalizer.normalize("金额是五千万元，增长百分之零点五，完成三分之一，二点五倍，两万三千元。") ==
              "金额是50000000元，增长0.5%，完成三分之一，2.5倍，23000元。",
              "Chinese large amounts and percent decimals normalize without touching fractions")
        check(NumberNormalizer.normalize("三角形和三倍。") == "三角形和3倍。",
              "三角形 stays Chinese while numeric units still convert")
        check(NumberNormalizer.normalize("版本 0.2.0，共 53 项，2026 年 12 月 22 日。") == "版本 0.2.0，共 53 项，2026 年 12 月 22 日。",
              "Existing Arabic digits are left untouched")

        // Per the product decision, English number words/dates stay as spoken.
        let englishWords = "I have two apples. One of the best. One more question."
        check(NumberNormalizer.normalize(englishWords) == englishWords,
              "English number words stay as spoken")
        let englishDate = "The total is one thousand two hundred thirty-four point five six dollars. The meeting is on December twenty-second, two thousand twenty-six at three fifteen p.m."
        check(NumberNormalizer.normalize(englishDate) == englishDate,
              "English number words and dates stay untouched")
        // Product writing standard: 47-sentence benchmark + 33 adversarial edges.
        // Expected outputs are what the product owner confirmed; keep them exact.
        let writingCases: [(String, String)] = [
            ("我有一个想法，买了两杯咖啡，来了三个人。", "我有一个想法，买了两杯咖啡，来了三个人。"),
            ("我买了一个苹果。", "我买了一个苹果。"),
            ("他一个人来的。", "他一个人来的。"),
            ("我们一共来了三个人。", "我们一共来了三个人。"),
            ("这是一条好消息。", "这是一条好消息。"),
            ("我有一条狗。", "我有一条狗。"),
            ("四个人抬不动这张桌子。", "四个人抬不动这张桌子。"),
            ("十个梨太多了。", "10个梨太多了。"),
            ("他们班有二十五个人。", "他们班有25个人。"),
            ("今天来了三百人。", "今天来了300人。"),
            ("他今年三十岁。", "他今年30岁。"),
            ("他考了九十分。", "他考了90分。"),
            ("大约十个人。", "大约十个人。"),
            ("两三个人就够了。", "两三个人就够了。"),
            ("一百多人参加了活动。", "一百多人参加了活动。"),
            ("十几个、几十个、几百个。", "十几个、几十个、几百个。"),
            ("会议在三月五日下午三点十五分。", "会议在3月5日下午3点15分。"),
            ("我们一月份去。", "我们1月份去。"),
            ("距离是三点五公里。", "距离是3.5公里。"),
            ("他花了二十块钱。", "他花了20块钱。"),
            ("他有一百块钱。", "他有100块钱。"),
            ("三楼会议室。", "3楼会议室。"),
            ("第一章讲背景，第一点很重要。", "第一章讲背景，第一点很重要。"),
            ("我第一次来。", "我第一次来。"),
            ("这是第二点。", "这是第二点。"),
            ("他拿了第1名，做对了第2题。", "他拿了第1名，做对了第2题。"),
            ("他排在第二名。", "他排在第2名。"),
            ("增长百分之八十七点五。", "增长87.5%。"),
            ("百分之八十的人同意。", "80%的人同意。"),
            ("版本 v零点二点零。", "版本 v0.2.0。"),
            ("电话幺三八零零幺三八零零零。", "电话13800138000。"),
            ("万一他来了呢？", "万一他来了呢？"),
            ("万分感谢。", "万分感谢。"),
            ("一路平安。", "一路平安。"),
            ("一分为二。", "一分为二。"),
            ("一块去。", "一块去。"),
            ("一心一意。", "一心一意。"),
            ("一五一十地说清楚。", "一五一十地说清楚。"),
            ("他一下子明白了。", "他一下子明白了。"),
            ("我想再确认一下。", "我想再确认一下。"),
            ("有一点冷。", "有一点冷。"),
            ("I have two apples.", "I have two apples."),
            ("One of the best.", "One of the best."),
            ("One more question.", "One more question."),
            ("I have 2 apples.", "I have 2 apples."),
            ("It costs 3.5 dollars.", "It costs 3.5 dollars."),
            ("Qwen3-ASR 0.6B 和 v0.2.0。", "Qwen3-ASR 0.6B 和 v0.2.0。"),
            ("目前约有三百人报名，大约有三百人参加，已有近三百人报名，三百人出头。", "目前约有三百人报名，大约有三百人参加，已有近三百人报名，三百人出头。"),
            ("二十来岁，三百余人，一百多公里，三百人左右。", "二十来岁，三百余人，一百多公里，三百人左右。"),
            ("十几二十个人。", "十几二十个人。"),
            ("百分之三，百分之十几。", "3%，百分之十几。"),
            ("大约十公里，十点左右。", "大约十公里，十点左右。"),
            ("一九九八年三月五日。", "1998年3月5日。"),
            ("五公里，三天，三楼会议室。", "5公里，3天，3楼会议室。"),
            ("星期三下午三点五分。", "星期三下午3点5分。"),
            ("会议三点十五开始。", "会议3点15开始。"),
            ("三点一刻出发。", "3点一刻出发。"),
            ("两点意见，三点水，三点一线。", "两点意见，三点水，三点一线。"),
            ("三个苹果，三个小时，三个月。", "三个苹果，3个小时，3个月。"),
            ("第一题，第十名，第十二题。", "第1题，第10名，第12题。"),
            ("第十章，第十点，第十次。", "第十章，第十点，第十次。"),
            ("他这次排名第二。", "他这次排名第2。"),
            ("十字路口。", "十字路口。"),
            ("一日三餐，一年一度。", "一日三餐，一年一度。"),
            ("三天打鱼两天晒网。", "三天打鱼两天晒网。"),
            ("五角星，三角函数，一元一次方程。", "五角星，三角函数，一元一次方程。"),
            ("冰山一角，一元复始。", "冰山一角，一元复始。"),
            ("十万八千里。", "十万八千里。"),
            ("三十而立，十年寒窗。", "三十而立，十年寒窗。"),
            ("一块钱能买什么？一块去也行，一块蛋糕也可以。", "1块钱能买什么？一块去也行，一块蛋糕也可以。"),
            ("三块五毛。", "3块5毛。"),
            ("这本笔记本五块。", "这本笔记本5块。"),
            ("他花了十万元。", "他花了100000元。"),
            ("十个人，百人团队，千人大会。", "10个人，百人团队，千人大会。"),
            ("他考了十分，十分满意，十分钟后十分之一的人到了。", "他考了10分，十分满意，10分钟后十分之一的人到了。"),
            ("版本号是二点零点一，v二点零点一。", "版本号是2.0.1，v2.0.1。"),
            ("报警电话一一九，分机号八八八八。", "报警电话119，分机号8888。"),
            ("万一他来了，我们准备一万份材料，万分感谢。", "万一他来了，我们准备10000份材料，万分感谢。"),
            ("I have two apples. One of the best. One more question.", "I have two apples. One of the best. One more question."),
            ("Qwen3-ASR 0.6B、3.5公里、20块钱、87.5%、第1名、第2题。", "Qwen3-ASR 0.6B、3.5公里、20块钱、87.5%、第1名、第2题。"),
        ]
        let writingFailures = writingCases.filter { NumberNormalizer.normalize($0.0) != $0.1 }
        if let first = writingFailures.first {
            print("  writing-standard mismatch: \(first.0) -> \(NumberNormalizer.normalize(first.0)); expected \(first.1)")
        }
        check(writingFailures.isEmpty, "Writing-standard number benchmark: \(writingCases.count) sentence pairs normalize exactly")

        // Follow-up boundary regressions from the rule review.
        let timeEdges = "三点一刻出发，下午三点五分，会议三点十五开始，两点意见，三点水，三点一线。"
        check(NumberNormalizer.normalize(timeEdges) ==
              "3点一刻出发，下午3点5分，会议3点15开始，两点意见，三点水，三点一线。",
              "Clock minutes/刻 convert without touching 点 nouns")
        let approxEdges = "大约三点开会，三点左右，大约三公里，两天左右，十点左右，百分之十几，百分之八十左右。"
        check(NumberNormalizer.normalize(approxEdges) == approxEdges,
              "Approximations override time, units and percentages too")
        let unitEdges = "一个苹果，三个小时，三个月，一个星期，三岁，一个月亮，一个月饼，一个星期天，一块蛋糕。"
        check(NumberNormalizer.normalize(unitEdges) ==
              "一个苹果，3个小时，3个月，1个星期，3岁，一个月亮，一个月饼，一个星期天，一块蛋糕。",
              "个+time units and age convert; 一个月亮/一个星期天/一块蛋糕 stay Chinese")
        let moneyAndRank = "三块五毛，这本笔记本五块，他这次排名第二，他排第二，版本号是二点零点一，一九九八年三月五日。"
        check(NumberNormalizer.normalize(moneyAndRank) ==
              "3块5毛，这本笔记本5块，他这次排名第2，他排第2，版本号是2.0.1，1998年3月5日。",
              "块 prices, 排名第二, multi-dot versions and spoken years normalize")

        let once = NumberNormalizer.normalize(zhNumbers)
        check(NumberNormalizer.normalize(once) == once, "Number normalization is idempotent")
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
        let modelLimit: Int64 = 2 * 1024 * 1024 * 1024
        check(ModelCatalog.model(for: "nemotron-3.5-streaming-0.6b") == nil
              && ModelCatalog.model(for: "qwen3-1.7b") == nil
              && ModelCatalog.all.count == 4
              && ModelCatalog.all.allSatisfy { $0.sizeBytes <= modelLimit },
              "The catalog excludes retired models and anything over 2 GB")
        let funASR = ModelCatalog.model(for: "fun-asr-mlt-nano")
        let qwen06 = ModelCatalog.model(for: "qwen3-0.6b")
        check(funASR?.sizeBytes == 891_271_392
              && funASR?.sha256 == "419d350b220d5a1d398740ec1511c8ea751517f2157043a73a399b76b60f21e4"
              && funASR?.supportsITN == true
              && ModelCatalog.model(for: "sensevoice-small")?.supportsITN == true
              && qwen06?.supportsITN == false,
              "Fun-ASR-MLT-Nano is pinned and model ITN capabilities are declared")
        if let funASR, let qwen06 {
            var itnSettings = AppSettings()
            let defaultPolicy = itnSettings.numberNormalizationMode == .alwaysOn
            let funModelITN = itnSettings.effectiveModelITN(for: funASR)
            let funItnParameter = itnSettings.itnParameter(for: funASR)
            let funDefaultLocal = itnSettings.shouldUseLocalNumberNormalizer(for: funASR)
            let qwenDefaultLocal = itnSettings.shouldUseLocalNumberNormalizer(for: qwen06)
            let qwenItnParameter = itnSettings.itnParameter(for: qwen06)
            itnSettings.numberNormalizationMode = .automatic
            let funAutomaticLocal = itnSettings.shouldUseLocalNumberNormalizer(for: funASR)
            let qwenAutomaticLocal = itnSettings.shouldUseLocalNumberNormalizer(for: qwen06)
            itnSettings.useModelITN = false
            let funOffLocal = itnSettings.shouldUseLocalNumberNormalizer(for: funASR)
            let funOffParameter = itnSettings.itnParameter(for: funASR)
            itnSettings.numberNormalizationMode = .alwaysOff
            let suppressedLocal = itnSettings.shouldUseLocalNumberNormalizer(for: funASR)
            let rawNumbers = TextNormalizer.cleanFinal("他们班有二十五个人。", normalizeNumbers: false)
            let convertedNumbers = TextNormalizer.cleanFinal("他们班有二十五个人。")
            check(defaultPolicy && funModelITN && funItnParameter == "on"
                  && funDefaultLocal && qwenDefaultLocal && qwenItnParameter == nil
                  && !funAutomaticLocal && qwenAutomaticLocal && funOffLocal
                  && funOffParameter == "off" && !suppressedLocal
                  && rawNumbers == "他们班有二十五个人。" && convertedNumbers == "他们班有25个人。",
                  "Model ITN and Murmur number normalization follow the selected policy")
        } else {
            check(false, "Model ITN and Murmur number normalization follow the selected policy")
        }

        // Settings persistence / backwards compatible decoding
        var settings = AppSettings()
        settings.holdKey = .option
        settings.languageCode = "zh"
        settings.autoPaste = false
        settings.restoreClipboard = false
        settings.activeModelID = "sensevoice-small"
        settings.numberNormalizationMode = .automatic
        if let data = try? JSONEncoder().encode(settings),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            check(decoded == settings, "AppSettings round-trips through JSON")
        } else {
            check(false, "AppSettings round-trips through JSON")
        }
        let legacy = Data("{\"autoPaste\":false,\"numberNormalizationMode\":\"automatic\"}".utf8)
        if let decoded = try? JSONDecoder().decode(AppSettings.self, from: legacy) {
            check(decoded.autoPaste == false && decoded.holdKey == .option
                  && decoded.handsFreeShortcut == .controlShiftSpace
                  && decoded.activeModelID == "qwen3-0.6b"
                  && decoded.numberNormalizationMode == .alwaysOn
                  && decoded.settingsSchemaVersion == 2,
                  "Older settings files gain new defaults")
        } else {
            check(false, "Older settings files gain new defaults")
        }
        let legacyLive = Data("{\"autoPaste\":false,\"liveTyping\":true,\"activeModelID\":\"qwen3-1.7b\",\"uiLanguage\":\"zh-Hans\"}".utf8)
        let legacyEnglish = Data("{\"activeModelID\":\"qwen3-1.7b\",\"uiLanguage\":\"en\"}".utf8)
        if let decoded = try? JSONDecoder().decode(AppSettings.self, from: legacyLive),
           let decodedEnglish = try? JSONDecoder().decode(AppSettings.self, from: legacyEnglish) {
            check(decoded.autoPaste == false && decoded.activeModelID == "qwen3-0.6b"
                  && decodedEnglish.activeModelID == "whisper-large-v3-turbo"
                  && decoded.numberNormalizationMode == .alwaysOn,
                  "Settings from earlier builds migrate off removed models")
        } else {
            check(false, "Settings from earlier builds migrate off removed models")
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

        // Microphone selection with a closed lid and headset inputs
        func mic(_ uid: String, _ name: String, isDefault: Bool = false,
                 isBuiltIn: Bool = false, isBluetooth: Bool = false) -> AudioDeviceInfo {
            AudioDeviceInfo(uid: uid, name: name, deviceID: 1,
                            isDefault: isDefault, isBuiltIn: isBuiltIn, isBluetooth: isBluetooth)
        }
        let builtInMic = mic("BuiltInMicrophoneDevice", "MacBook Pro Microphone", isBuiltIn: true)
        let bluetoothMic = mic("jbl", "JBL Tune 770NC", isDefault: true, isBluetooth: true)
        let wiredMic = mic("wired", "External Microphone", isDefault: true)
        let lidOpenBluetoothDefault = AudioDevices.planMicrophone(
            savedUID: nil, devices: [bluetoothMic, builtInMic], builtInDisplayOnline: true)
        check(lidOpenBluetoothDefault.uid == builtInMic.uid && lidOpenBluetoothDefault.preferredBuiltInOverBluetooth,
              "Bluetooth default keeps built-in preference while the lid is open")
        let lidClosedBluetoothDefault = AudioDevices.planMicrophone(
            savedUID: nil, devices: [bluetoothMic, builtInMic], builtInDisplayOnline: false)
        check(lidClosedBluetoothDefault.uid == bluetoothMic.uid && !lidClosedBluetoothDefault.preferredBuiltInOverBluetooth,
              "Closed lid uses the default Bluetooth microphone")
        let savedBuiltInClosed = AudioDevices.planMicrophone(
            savedUID: builtInMic.uid, devices: [bluetoothMic, builtInMic], builtInDisplayOnline: false)
        check(savedBuiltInClosed.uid == bluetoothMic.uid && savedBuiltInClosed.switchedFromUnavailableBuiltIn,
              "Saved built-in mic falls back to a headset when the lid is closed")
        let wiredClosed = AudioDevices.planMicrophone(
            savedUID: nil, devices: [wiredMic, builtInMic], builtInDisplayOnline: false)
        check(wiredClosed.uid == wiredMic.uid, "Wired microphone is used with the lid closed")
        let noMic = AudioDevices.planMicrophone(
            savedUID: builtInMic.uid, devices: [builtInMic], builtInDisplayOnline: false)
        check(!noMic.hasUsableMic, "Closed lid with only the built-in mic reports no usable microphone")

        // Hold keys
        check(HoldKey.fn.keyCodes == [63] && HoldKey.option.keyCodes == [58, 61],
              "Both physical Option keys are the Option hold key")
        check(HoldKey.allCases.allSatisfy { !$0.glyph.isEmpty && !$0.releaseHint.isEmpty }, "Every hold key has HUD copy")

        let hotkey = HotkeyMonitor()
        hotkey.configure(key: .option)
        var hotkeyEvents: [HotkeyMonitor.Event] = []
        hotkey.onEvent = { hotkeyEvents.append($0) }
        func sendHotkey(_ type: CGEventType, _ keyCode: CGKeyCode, _ flags: CGEventFlags) -> Bool {
            let event = makeHotkeyEvent(type: type, keyCode: keyCode, flags: flags)
            let result = hotkey.handle(type: type, event: event)
            return result?.takeUnretainedValue() === event
        }

        check(sendHotkey(.flagsChanged, 58, .maskAlternate) && hotkeyEvents == [.pressed],
              "Left Option press starts hold-to-talk")
        check(sendHotkey(.keyDown, 122, [.maskAlternate, .maskSecondaryFn])
              && hotkeyEvents == [.pressed, .cancelledByChord],
              "Option+F1 is passed through and cancels hold-to-talk")
        _ = sendHotkey(.flagsChanged, 58, [])
        check(hotkeyEvents == [.pressed, .cancelledByChord],
              "The cancelled hold does not finish at Option release")
        _ = sendHotkey(.flagsChanged, 61, .maskAlternate)
        check(hotkeyEvents.last == .pressed, "Right Option press starts hold-to-talk")
        _ = sendHotkey(.flagsChanged, 61, [])
        check(hotkeyEvents.last == .released, "Right Option release finishes hold-to-talk")

        hotkeyEvents.removeAll()
        _ = sendHotkey(.flagsChanged, 56, .maskShift)
        _ = sendHotkey(.flagsChanged, 58, [.maskAlternate, .maskShift])
        check(hotkeyEvents.isEmpty, "Option pressed while another modifier is held does not start dictation")
        _ = sendHotkey(.flagsChanged, 58, .maskShift)
        _ = sendHotkey(.flagsChanged, 56, [])
        check(hotkeyEvents.isEmpty, "A modifier-first Option chord stays silent through release")

        hotkeyEvents.removeAll()
        hotkey.configure(handsFree: .optionSpace)
        _ = sendHotkey(.flagsChanged, 58, .maskAlternate)
        let optionSpaceDown = makeHotkeyEvent(type: .keyDown, keyCode: 49, flags: .maskAlternate)
        let optionSpaceResult = hotkey.handle(type: .keyDown, event: optionSpaceDown)
        check(optionSpaceResult == nil && hotkeyEvents == [.pressed, .handsFreeToggle],
              "Option+Space is the hands-free toggle even while Option is the hold key")
        _ = sendHotkey(.keyUp, 49, .maskAlternate)
        _ = sendHotkey(.flagsChanged, 58, [])
        hotkeyEvents.removeAll()
        hotkey.configure(handsFree: .controlSpace)
        _ = sendHotkey(.flagsChanged, 59, .maskControl)
        _ = sendHotkey(.keyDown, 49, .maskControl)
        check(hotkeyEvents == [.handsFreeToggle],
              "Control+Space remains an optional hands-free chord without the hold path")
        _ = sendHotkey(.keyUp, 49, .maskControl)
        _ = sendHotkey(.flagsChanged, 59, [])
        hotkeyEvents.removeAll()
        hotkey.configure(handsFree: .controlShiftSpace)
        _ = sendHotkey(.flagsChanged, 59, .maskControl)
        _ = sendHotkey(.flagsChanged, 56, [.maskControl, .maskShift])
        _ = sendHotkey(.keyDown, 49, [.maskControl, .maskShift])
        check(hotkeyEvents == [.handsFreeToggle],
              "Control+Shift+Space is an independent hands-free chord")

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
              && firstLaunch.holdKey == .option
              && firstLaunch.handsFreeShortcut == .controlShiftSpace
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

private func makeHotkeyEvent(type: CGEventType, keyCode: CGKeyCode, flags: CGEventFlags) -> CGEvent {
    let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: type == .keyDown)!
    event.type = type
    event.flags = flags
    event.setIntegerValueField(.keyboardEventKeycode, value: Int64(keyCode))
    return event
}
