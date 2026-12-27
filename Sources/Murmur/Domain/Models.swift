import Foundation
import CoreGraphics

// MARK: - Hold key

enum HoldKey: String, Codable, CaseIterable, Identifiable {
    case fn = "fn"
    /// Either Option key. The raw value is the legacy `right_option` spelling
    /// so settings saved by earlier builds keep decoding to this option.
    case option = "right_option"
    case rightCommand = "right_command"
    case f5 = "f5"

    var id: String { rawValue }

    /// A compact glyph shown on keycaps and in the HUD.
    var glyph: String {
        switch self {
        case .fn: return "fn"
        case .option: return "⌥"
        case .rightCommand: return "⌘"
        case .f5: return "F5"
        }
    }

    var title: String {
        switch self {
        case .fn: return L("Fn 键")
        case .option: return L("左 / 右 Option")
        case .rightCommand: return L("右侧 Command")
        case .f5: return L("F5")
        }
    }

    var subtitle: String {
        switch self {
        case .fn: return L("左下角，带地球图标")
        case .option: return L("左右两侧都可以")
        case .rightCommand: return L("空格键右边")
        case .f5: return L("键盘功能键区")
        }
    }

    /// Virtual key codes that identify this hold key in a CGEventTap.
    var keyCodes: Set<CGKeyCode> {
        switch self {
        case .fn: return [63]
        case .option: return [58, 61]
        case .rightCommand: return [54]
        case .f5: return [96]
        }
    }

    var isModifier: Bool { self != .f5 }

    /// A short phrase used in the HUD, e.g. "松开 fn 完成".
    var releaseHint: String { L("松开 {key} 完成", ["key": glyph]) }
}

enum HandsFreeShortcut: String, Codable, CaseIterable, Identifiable {
    case optionSpace = "option_space"
    case controlSpace = "control_space"
    case controlShiftSpace = "control_shift_space"
    case off = "off"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .optionSpace: return "⌥ Space"
        case .controlSpace: return "⌃ Space"
        case .controlShiftSpace: return "⌃⇧ Space"
        case .off: return L("不使用")
        }
    }

    var hint: String? { self == .off ? nil : title }
}

enum NumberNormalizationMode: String, Codable, CaseIterable, Identifiable {
    case automatic = "automatic"
    case alwaysOn = "always_on"
    case alwaysOff = "always_off"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: return L("自动")
        case .alwaysOn: return L("始终补偿（推荐）")
        case .alwaysOff: return L("不补偿")
        }
    }
}

// MARK: - Languages

struct LanguageOption: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String

    static var all: [LanguageOption] {
        [
            .init(id: "auto", title: L("自动识别"), detail: L("让模型判断你正在说的语言")),
            .init(id: "zh", title: L("中文"), detail: L("普通话，也会保留中英夹用")),
            .init(id: "en", title: "English", detail: L("英语")),
            .init(id: "yue", title: L("粤语"), detail: L("广东话")),
            .init(id: "ja", title: L("日本語"), detail: L("日语")),
            .init(id: "ko", title: L("한국어"), detail: L("韩语"))
        ]
    }

    static func option(for code: String) -> LanguageOption {
        all.first(where: { $0.id == code }) ?? all[0]
    }
}

// MARK: - Settings

struct AppSettings: Codable, Equatable {
    /// Fresh-install defaults. Saved settings always take precedence.
    static let defaultHoldKey: HoldKey = .option
    static let defaultHandsFreeShortcut: HandsFreeShortcut = .controlShiftSpace

    var hasCompletedOnboarding = false
    var uiLanguage: AppLanguage = .system
    var holdKey: HoldKey = AppSettings.defaultHoldKey
    var handsFreeShortcut: HandsFreeShortcut = AppSettings.defaultHandsFreeShortcut
    var languageCode = "auto"
    var microphoneUID: String? = nil
    var activeModelID = ModelCatalog.defaultModelID
    var autoPaste = true
    var restoreClipboard = true
    var soundFeedback = false
    var launchAtLogin = false
    var preloadModel = true
    var preferMirror = true
    var useModelITN = true
    var numberNormalizationMode: NumberNormalizationMode = .alwaysOn
    /// Hidden settings-file revision. Bumped when a previously-defaulted value
    /// changes so saved installs follow the new default once.
    var settingsSchemaVersion = 2

    enum CodingKeys: String, CodingKey {
        case hasCompletedOnboarding, uiLanguage, holdKey, handsFreeShortcut, languageCode, microphoneUID, activeModelID
        case autoPaste, restoreClipboard, soundFeedback, launchAtLogin, preloadModel, preferMirror
        case useModelITN, numberNormalizationMode, settingsSchemaVersion
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hasCompletedOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        uiLanguage = try c.decodeIfPresent(AppLanguage.self, forKey: .uiLanguage) ?? .system
        holdKey = try c.decodeIfPresent(HoldKey.self, forKey: .holdKey) ?? Self.defaultHoldKey
        handsFreeShortcut = try c.decodeIfPresent(HandsFreeShortcut.self, forKey: .handsFreeShortcut) ?? Self.defaultHandsFreeShortcut
        languageCode = try c.decodeIfPresent(String.self, forKey: .languageCode) ?? "auto"
        microphoneUID = try c.decodeIfPresent(String.self, forKey: .microphoneUID)
        activeModelID = try c.decodeIfPresent(String.self, forKey: .activeModelID) ?? ModelCatalog.defaultModelID
        autoPaste = try c.decodeIfPresent(Bool.self, forKey: .autoPaste) ?? true
        restoreClipboard = try c.decodeIfPresent(Bool.self, forKey: .restoreClipboard) ?? true
        soundFeedback = try c.decodeIfPresent(Bool.self, forKey: .soundFeedback) ?? false
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        preloadModel = try c.decodeIfPresent(Bool.self, forKey: .preloadModel) ?? true
        preferMirror = try c.decodeIfPresent(Bool.self, forKey: .preferMirror) ?? true
        useModelITN = try c.decodeIfPresent(Bool.self, forKey: .useModelITN) ?? true
        numberNormalizationMode = try c.decodeIfPresent(NumberNormalizationMode.self, forKey: .numberNormalizationMode) ?? .alwaysOn
        let savedSchemaVersion = try c.decodeIfPresent(Int.self, forKey: .settingsSchemaVersion) ?? 1
        settingsSchemaVersion = savedSchemaVersion
        if savedSchemaVersion < 2 {
            // Up to schema 1 the default was "automatic", which left numbers
            // that the model's ITN missed untouched. Existing automatic choices
            // move to the new always-on default once.
            if numberNormalizationMode == .automatic {
                numberNormalizationMode = .alwaysOn
            }
            settingsSchemaVersion = 2
        }
        if ModelCatalog.model(for: activeModelID) == nil {
            activeModelID = ModelCatalog.recommendedFinalModelID(for: AppLanguage.resolved(uiLanguage))
        }
    }

    /// First-launch defaults: English systems start with Whisper and the
    /// Hugging Face origin; Chinese systems start with Qwen3 and the mirror.
    static func firstLaunch() -> AppSettings {
        var settings = AppSettings()
        switch AppLanguage.resolved(.system) {
        case .simplifiedChinese:
            settings.activeModelID = "qwen3-0.6b"
            settings.preferMirror = true
        case .english:
            settings.activeModelID = "whisper-large-v3-turbo"
            settings.preferMirror = false
        }
        return settings
    }

    func effectiveModelITN(for model: CatalogModel) -> Bool {
        model.supportsITN && useModelITN
    }

    /// The explicit `itn` value sent to a capable model. Models without an ITN
    /// capability get no parameter, so the engine's own default applies.
    func itnParameter(for model: CatalogModel) -> String? {
        guard model.supportsITN else { return nil }
        return useModelITN ? "on" : "off"
    }

    func shouldUseLocalNumberNormalizer(for model: CatalogModel) -> Bool {
        switch numberNormalizationMode {
        case .automatic: return !effectiveModelITN(for: model)
        case .alwaysOn: return true
        case .alwaysOff: return false
        }
    }
}

final class SettingsStore {
    static let shared = SettingsStore()
    private let key = "murmur.settings.v1"

    private var defaults: UserDefaults {
        if let suite = ProcessInfo.processInfo.environment["MURMUR_DEFAULTS_SUITE"],
           let isolated = UserDefaults(suiteName: suite) {
            return isolated
        }
        return .standard
    }

    func load() -> AppSettings {
        guard let data = defaults.data(forKey: key),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings.firstLaunch()
        }
        if let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           (raw["settingsSchemaVersion"] as? Int ?? 1) < 2 {
            // Persist one-time migrations so an explicit later choice survives.
            save(settings)
        }
        return settings
    }

    func save(_ settings: AppSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: key)
    }
}

// MARK: - Transcript lifecycle

enum TranscriptInsertMethod: Equatable {
    case insertedIntoApp
    case copiedForManualPaste
    case copiedOnly
}

struct HUDResult: Equatable {
    enum Style: Equatable { case success, failure, info }
    let style: Style
    let title: String
    let detail: String
}

enum HUDPhase: Equatable {
    case hidden
    case listening
    case transcribing
    case settled
    case hint(holdKey: String, handsFreeKey: String?)
    case message(HUDResult)
}

enum DictationActivity: Equatable {
    case idle
    case recording
    case transcribing
}

enum MainTab: String, CaseIterable, Identifiable {
    case overview
    case models
    case history
    case preferences

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return L("总览")
        case .models: return L("模型")
        case .history: return L("历史")
        case .preferences: return L("设置")
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "waveform"
        case .models: return "square.stack.3d.up"
        case .history: return "clock.arrow.circlepath"
        case .preferences: return "slider.horizontal.3"
        }
    }
}

enum ToastStyle: Equatable {
    case info
    case success
    case error
}

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let style: ToastStyle
}

// MARK: - Engine state

enum EngineState: Equatable {
    case stopped
    case loading(String)
    case ready(modelID: String, backend: String?, device: String?)
    case failed(String)

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    func isReady(for modelID: String) -> Bool {
        if case .ready(let loadedID, _, _) = self { return loadedID == modelID }
        return false
    }

    var loadingModelID: String? {
        if case .loading(let id) = self { return id }
        return nil
    }

    var failureMessage: String? {
        if case .failed(let message) = self { return message }
        return nil
    }

    var backendLabel: String? {
        guard case .ready(_, let backend, _) = self else { return nil }
        if let backend, !backend.isEmpty { return backend.uppercased() }
        return nil
    }

    var deviceLabel: String? {
        guard case .ready(_, _, let device) = self else { return nil }
        return device
    }
}

enum ModelDownloadState: Equatable {
    case idle
    case downloading(progress: Double, received: Int64, total: Int64)
    case verifying(progress: Double)
    case error(String)

    var isDownloading: Bool {
        switch self {
        case .downloading, .verifying: return true
        default: return false
        }
    }
}

// MARK: - History

struct HistoryEntry: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var text: String
    var date: Date = Date()
    var duration: TimeInterval = 0
    var modelID: String
    var language: String = ""
    var insertMethod: String = "insertedIntoApp"
}

// MARK: - Errors

enum MurmurError: LocalizedError {
    case noModelInstalled
    case modelFileMissing
    case microphoneDenied
    case microphoneUnavailable(String)
    case recordingTooShort
    case recordingSilent
    case noAudioCaptured
    case helperUnavailable
    case helperFailed(String)
    case helperTimeout
    case cancelled
    case invalidAudio
    case downloadFailed(String)
    case checksumMismatch

    var errorDescription: String? {
        switch self {
        case .noModelInstalled: return L("还没有可用的本地模型，请先在「模型」里下载一个。")
        case .modelFileMissing: return L("模型文件不完整，请在「模型」里重新下载。")
        case .microphoneDenied: return L("Murmur 还没有麦克风权限，请先在「总览」里完成授权。")
        case .microphoneUnavailable(let reason): return L("无法启动麦克风：{reason}", ["reason": reason])
        case .recordingTooShort: return L("说话时间太短，再按住多说一会儿。")
        case .recordingSilent: return L("没有听到清楚的语音，再试一次。")
        case .noAudioCaptured: return L("没有录到音频，请检查麦克风。")
        case .helperUnavailable: return L("本地转写引擎没有启动，请重试或重新打开 Murmur。")
        case .helperFailed(let message): return message
        case .helperTimeout: return L("本地转写超时了，请再试一次。")
        case .cancelled: return L("已取消这次听写。")
        case .invalidAudio: return L("这段音频无法转写，请再试一次。")
        case .downloadFailed(let message): return L("模型下载失败：{message}", ["message": message])
        case .checksumMismatch: return L("模型校验失败，文件可能下载不完整，请重试。")
        }
    }
}
