import Foundation
import AppKit
import AVFoundation
import ServiceManagement
import Combine

@MainActor
protocol WindowCoordinating: AnyObject {
    func showOnboarding(step: Int)
    func closeOnboarding()
    func showMain(tab: MainTab)
    func closeMain()
}

/// AppState is the single place that coordinates recording, transcription,
/// text insertion, history, model downloads and persisted preferences.
@MainActor
final class AppState: ObservableObject {
    // MARK: Dependencies

    let permissions = PermissionManager()
    let models = ModelStore()
    let historyStore = HistoryStore()
    let recorder = AudioRecorder()
    let transcriber = TranscriptionClient()
    let hotkeys = HotkeyMonitor()
    private let settingsStore = SettingsStore.shared
    weak var windowCoordinator: WindowCoordinating?

    // MARK: Published state

    @Published var settings: AppSettings {
        didSet {
            guard isInitialized, settings != oldValue else { return }
            settingsStore.save(settings)
            handleSettingsChange(from: oldValue)
        }
    }

    @Published private(set) var engineState: EngineState = .stopped
    @Published private(set) var history: [HistoryEntry] = []
    @Published private(set) var activity: DictationActivity = .idle
    @Published var hudPhase: HUDPhase = .hidden
    @Published var levels: [CGFloat] = Array(repeating: 0, count: 28)
    private(set) var previousLevels: [CGFloat] = Array(repeating: 0, count: 28)
    private(set) var levelEpoch: TimeInterval = 0
    @Published var elapsed: TimeInterval = 0
    @Published var currentKeyGlyph: String = "fn"
    @Published var toast: ToastMessage?
    @Published var selectedTab: MainTab = .overview
    @Published var onboardingStep = 0
    @Published var onboardingSelectedModelID = ModelCatalog.defaultModelID
    @Published var microphoneDevices: [AudioDeviceInfo] = []
    @Published var onboardingDownloading = false

    // MARK: Internal state

    private struct ActiveRecording {
        let token: UUID
        let targetPID: pid_t?
        let startedAt: Date
        let manual: Bool
    }

    private struct PendingTranscription {
        let token: UUID
        let targetPID: pid_t?
    }

    private var isInitialized = false
    private var hasStarted = false
    private var activeRecording: ActiveRecording?
    private var pendingTranscription: PendingTranscription?
    private let liveText = LiveTextWriter()
    private var livePolicy = LiveCanonicalPolicy()
    private var liveTranscriptionTask: Task<Void, Never>?
    private var liveTranscriptionToken: UUID?
    private var captureWatchdogTask: Task<Void, Never>?
    private var streamLiveTask: Task<Void, Never>?
    private var streamLiveToken: UUID?
    private var streamFedSamples = 0
    private var streamIsActive = false
    private var streamCommitted = ""
    private var streamPreviousFull = ""
    private var streamFinalDraft = ""
    private var didExplainBluetoothPreference = false
    private var lastExternalPID: pid_t?
    private var elapsedTimer: Timer?
    private var hudHideWorkItem: DispatchWorkItem?
    private var hudToken = UUID()
    private var toastHideWorkItem: DispatchWorkItem?
    private var loadSequence = 0
    private var cancellables = Set<AnyCancellable>()
    private var workspaceObserver: NSObjectProtocol?

    // MARK: Init

    init() {
        let loaded = settingsStore.load()
        L10n.apply(loaded.uiLanguage)
        self.settings = loaded
        self.history = historyStore.entries
        self.currentKeyGlyph = loaded.holdKey.glyph
        self.onboardingSelectedModelID = loaded.activeModelID

        transcriber.onUnexpectedExit = { [weak self] message in
            Task { @MainActor in self?.helperExited(message) }
        }
        hotkeys.onEvent = { [weak self] event in
            Task { @MainActor in self?.handleHotkey(event) }
        }
        models.onModelInstalled = { [weak self] id in
            Task { @MainActor in self?.handleModelInstalled(id) }
        }

        permissions.$accessibility
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor in self?.configureHotkey() }
            }
            .store(in: &cancellables)

        // Views observe only AppState; forward child store changes so model
        // download progress and permission updates redraw the UI immediately.
        permissions.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        models.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let pid = app.processIdentifier
            guard pid != ProcessInfo.processInfo.processIdentifier else { return }
            Task { @MainActor in self?.lastExternalPID = pid }
        }

        microphoneDevices = AudioDevices.inputDevices()
        isInitialized = true
    }

    // MARK: Startup and shutdown

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        refreshMicrophones()
        configureHotkey()
        reconcileLaunchAtLogin()

        if settings.preloadModel, activeModelInstalled {
            Task { await loadActiveModelIfNeeded() }
        }
        if settings.hasCompletedOnboarding {
            prepareLiveDraftModelIfNeeded()
        }

        if !settings.hasCompletedOnboarding {
            windowCoordinator?.showOnboarding(step: 0)
        } else {
            // Permissions can be missing after an app update (ad-hoc builds get
            // a new code hash) or if the user skipped them earlier. Never sit
            // silently in the menu bar with a hold key that cannot work.
            if !permissions.allGranted {
                windowCoordinator?.showMain(tab: .overview)
                showToast(L("还需要开启麦克风和辅助功能权限，按住 {key} 才会生效。", ["key": settings.holdKey.glyph]), style: .info)
            } else if !activeModelInstalled {
                windowCoordinator?.showMain(tab: .models)
                showToast(L("当前模型文件不在了，请重新下载一个。"), style: .error)
            }
        }
    }

    func shutdown() {
        elapsedTimer?.invalidate()
        hudHideWorkItem?.cancel()
        toastHideWorkItem?.cancel()
        captureWatchdogTask?.cancel()
        captureWatchdogTask = nil
        liveTranscriptionTask?.cancel()
        liveTranscriptionTask = nil
        streamLiveTask?.cancel()
        streamLiveTask = nil
        recorder.cancel()
        transcriber.stop()
        hotkeys.stop()
        if let observer = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    // MARK: Computed helpers

    var activeModel: CatalogModel? { ModelCatalog.model(for: settings.activeModelID) }

    var activeModelInstalled: Bool { models.isInstalled(settings.activeModelID) }

    var isDictationBusy: Bool { activity != .idle }

    var isManualRecording: Bool { activeRecording?.manual == true && activity == .recording }

    var modelDisplayName: String { activeModel?.name ?? L("未选择模型") }

    var isEngineBusyLoading: Bool {
        if case .loading = engineState { return true }
        return false
    }

    // MARK: Settings side effects

    private func handleSettingsChange(from old: AppSettings) {
        if settings.uiLanguage != old.uiLanguage {
            L10n.apply(settings.uiLanguage)
        }
        if settings.holdKey != old.holdKey {
            configureHotkey()
        }
        if settings.handsFreeShortcut != old.handsFreeShortcut {
            configureHotkey()
        }
        if settings.activeModelID != old.activeModelID {
            if activity == .idle {
                Task { await loadActiveModelIfNeeded() }
            } else {
                // Never swap a model out from under a live dictation. The new
                // selection is loaded once the current take has finished.
                showToast(L("正在听写，结束后再切换模型。"), style: .info)
            }
        }
        if settings.preloadModel && !old.preloadModel && activeModelInstalled && !isEngineBusyLoading {
            Task { await loadActiveModelIfNeeded() }
        }
        if (settings.liveTyping && !old.liveTyping) || (settings.autoPaste && !old.autoPaste) {
            prepareLiveDraftModelIfNeeded()
        }
        if settings.holdKey != old.holdKey && activity == .recording {
            cancelDictation()
        }
    }

    func refreshMicrophones() {
        microphoneDevices = AudioDevices.inputDevices()
    }

    func configureHotkey() {
        hotkeys.configure(key: settings.holdKey)
        hotkeys.configure(handsFree: settings.handsFreeShortcut)
        currentKeyGlyph = settings.holdKey.glyph
        if permissions.accessibility == .granted {
            if !hotkeys.isRunning { _ = hotkeys.start() }
        } else if hotkeys.isRunning {
            hotkeys.stop()
        }
    }

    /// Presents the system Accessibility prompt (first time) or opens the pane.
    func requestAccessibilityPermission() {
        if permissions.accessibility == .granted { return }
        permissions.promptAccessibility()
        // macOS may only show the alert once; the pane is where the user toggles it.
        if permissions.accessibility != .granted {
            permissions.openAccessibilitySettings()
        }
    }

    func requestMicrophonePermission() {
        switch permissions.microphone {
        case .notDetermined:
            Task {
                let granted = await permissions.requestMicrophone()
                if !granted { permissions.openMicrophoneSettings() }
            }
        case .denied:
            permissions.openMicrophoneSettings()
        default:
            break
        }
    }

    // MARK: Models

    func selectModel(_ model: CatalogModel) {
        guard models.isInstalled(model.id) else {
            showToast(L("这个模型还没有下载。"), style: .info)
            return
        }
        guard activity == .idle else {
            showToast(L("正在听写，结束后再切换模型。"), style: .info)
            return
        }
        if settings.activeModelID == model.id {
            Task { await loadActiveModelIfNeeded(force: true) }
            return
        }
        settings.activeModelID = model.id
    }

    func downloadModel(_ model: CatalogModel) {
        guard activity == .idle else {
            showToast(L("正在听写，结束后再下载模型。"), style: .info)
            return
        }
        models.download(model: model, preferMirror: settings.preferMirror)
    }

    func retryDownload(_ model: CatalogModel) {
        guard activity == .idle else { return }
        models.retry(model: model, preferMirror: settings.preferMirror)
    }

    func cancelDownload(_ model: CatalogModel) {
        models.cancelDownload(id: model.id)
    }

    func dismissModelError(_ model: CatalogModel) {
        models.clearError(id: model.id)
    }

    func removeModel(_ model: CatalogModel) {
        guard activity == .idle else {
            showToast(L("正在听写，结束后再管理模型。"), style: .info)
            return
        }
        guard model.id != settings.activeModelID else {
            showToast(L("正在使用这个模型。请先切换到其他模型，再删除它。"), style: .info)
            return
        }
        models.remove(model: model)
        showToast(L("已删除 {name}。", ["name": model.name]), style: .info)
    }

    private func handleModelInstalled(_ id: String) {
        guard let model = ModelCatalog.model(for: id) else { return }
        if model.isLiveDraftOnly {
            showToast(L("{name} 已下载完成，下一条听写会使用流式草稿。", ["name": model.name]), style: .success)
            return
        }
        guard activity == .idle else {
            showToast(L("{name} 已下载完成，听写结束后可以切换。", ["name": model.name]), style: .success)
            return
        }
        if settings.activeModelID != id {
            settings.activeModelID = id
        } else {
            Task { await loadActiveModelIfNeeded(force: true) }
        }
        showToast(L("{name} 已下载完成，正在加载。", ["name": model.name]), style: .success)
    }

    /// Brings in the small streaming draft model when the user has live typing
    /// on but the model is not present yet. Failure is retried from the models
    /// page, not silently in a loop.
    private func prepareLiveDraftModelIfNeeded() {
        guard settings.liveTyping, settings.autoPaste,
              let draft = ModelCatalog.liveDraftModel,
              !models.isInstalled(draft.id) else { return }
        let state = models.state(for: draft.id)
        if state.isDownloading { return }
        if case .error = state { return }
        models.download(model: draft, preferMirror: settings.preferMirror)
        showToast(L("正在下载实时草稿模型（约 {size}）；完成后边说边写会使用流式草稿。", ["size": draft.sizeText]), style: .info)
    }

    func reloadActiveModel() {
        guard activity == .idle else {
            showToast(L("正在听写，结束后再重新加载模型。"), style: .info)
            return
        }
        guard activeModelInstalled else {
            showToast(L("还没有可用的模型。"), style: .info)
            return
        }
        Task { await loadActiveModelIfNeeded(force: true) }
    }

    /// Loads the selected model into the warm helper. No-op when already ready.
    func loadActiveModelIfNeeded(force: Bool = false) async {
        guard let model = activeModel else {
            engineState = .stopped
            return
        }
        guard models.isInstalled(model.id) else {
            engineState = .stopped
            return
        }
        if !force, engineState.isReady(for: model.id), transcriber.isRunning {
            return
        }

        loadSequence += 1
        let sequence = loadSequence
        let path = models.localURL(for: model).path
        engineState = .loading(model.id)

        do {
            let message = try await transcriber.loadModel(atPath: path)
            guard sequence == loadSequence else { return }
            engineState = .ready(
                modelID: model.id,
                backend: message.backend,
                device: message.device
            )
        } catch {
            guard sequence == loadSequence else { return }
            if let murmur = error as? MurmurError, case .cancelled = murmur {
                engineState = .stopped
                return
            }
            engineState = .failed(Self.describe(error))
        }
    }

    private func helperExited(_ message: String) {
        engineState = .stopped
        if activity == .transcribing {
            // The pending request reports the same failure; avoid duplicate HUDs.
            return
        }
        if !isDictationBusy {
            showToast(message, style: .error)
        }
    }

    // MARK: Global hold key / manual mode

    private func handleHotkey(_ event: HotkeyMonitor.Event) {
        switch event {
        case .pressed:
            guard activity == .idle else { return }
            beginRecording(manual: false)
        case .released:
            if activity == .recording, activeRecording?.manual == false {
                finishRecording()
            }
        case .escape:
            cancelDictation()
        case .handsFreeToggle:
            switch activity {
            case .idle:
                beginRecording(manual: true)
            case .recording:
                if activeRecording?.manual == true {
                    finishRecording()
                }
            case .transcribing:
                // Wait for the final pass; Esc is the explicit cancel gesture.
                break
            }
        }
    }

    /// Invoked by the status menu item or the “试说一句” button.
    func toggleManualDictation() {
        switch activity {
        case .idle:
            beginRecording(manual: true)
        case .recording:
            if activeRecording?.manual == true {
                finishRecording()
            }
        case .transcribing:
            cancelDictation()
        }
    }

    @discardableResult
    func beginRecording(manual: Bool) -> Bool {
        guard activity == .idle else { return false }

        guard permissions.microphone == .granted else {
            showHUDResult(HUDResult(style: .failure, title: L("先允许使用麦克风"), detail: L("在「总览」里开启权限，然后再试一次。")), dismissAfter: 3.4)
            if !settings.hasCompletedOnboarding {
                windowCoordinator?.showOnboarding(step: 1)
            } else {
                windowCoordinator?.showMain(tab: .overview)
            }
            return false
        }

        guard let model = activeModel, models.isInstalled(model.id) else {
            showHUDResult(HUDResult(style: .failure, title: L("还没有可用的本地模型"), detail: L("先在「模型」里下载一个，再按住说话键。")), dismissAfter: 3.4)
            if !settings.hasCompletedOnboarding {
                windowCoordinator?.showOnboarding(step: 2)
            } else {
                windowCoordinator?.showMain(tab: .models)
            }
            return false
        }

        refreshMicrophones()
        let configuredUID = settings.microphoneUID.flatMap { uid in
            microphoneDevices.contains(where: { $0.uid == uid }) ? uid : nil
        }
        // The system default on this Mac is a Bluetooth headset whose input
        // sometimes starts without delivering buffers. When the user has not
        // explicitly chosen a device, prefer the built-in microphone. Anything
        // explicitly saved in Settings is always respected.
        var requestedUID = configuredUID
        var preferredBuiltInOverBluetooth = false
        if requestedUID == nil,
           let systemDefault = microphoneDevices.first(where: { $0.isDefault }),
           systemDefault.isBluetooth,
           let builtIn = microphoneDevices.first(where: { $0.isBuiltIn }) {
            requestedUID = builtIn.uid
            preferredBuiltInOverBluetooth = true
        }

        let levelHandler: (Double) -> Void = { [weak self] level in
            self?.appendLevel(level)
        }
        let limitHandler: () -> Void = { [weak self] in
            Task { @MainActor in self?.finishRecording(reachedLimit: true) }
        }

        var usedFallbackMic = false
        do {
            do {
                try recorder.start(deviceUID: requestedUID, levelHandler: levelHandler, limitHandler: limitHandler)
            } catch {
                if requestedUID != nil {
                    try recorder.start(deviceUID: nil, levelHandler: levelHandler, limitHandler: limitHandler)
                    usedFallbackMic = true
                } else {
                    throw error
                }
            }
        } catch {
            let detail = (error as? MurmurError)?.errorDescription ?? error.localizedDescription
            showHUDResult(HUDResult(style: .failure, title: L("无法开始录音"), detail: detail), dismissAfter: 3.4)
            return false
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let targetPID = (frontPID != nil && frontPID != ownPID) ? frontPID : lastExternalPID

        let recordingToken = UUID()
        activeRecording = ActiveRecording(
            token: recordingToken,
            targetPID: targetPID,
            startedAt: Date(),
            manual: manual
        )
        liveText.beginSession()
        livePolicy.reset()
        captureWatchdogTask?.cancel()
        captureWatchdogTask = nil
        liveTranscriptionTask?.cancel()
        liveTranscriptionTask = nil
        liveTranscriptionToken = nil
        streamLiveTask?.cancel()
        streamLiveTask = nil
        streamLiveToken = nil
        streamFedSamples = 0
        streamIsActive = false
        streamCommitted = ""
        streamPreviousFull = ""
        streamFinalDraft = ""

        activity = .recording
        levels = Array(repeating: 0, count: 28)
        previousLevels = levels
        levelEpoch = 0
        elapsed = 0
        currentKeyGlyph = settings.holdKey.glyph
        hotkeys.captureEscape = true
        hudHideWorkItem?.cancel()
        hudToken = UUID()
        hudPhase = .listening
        startElapsedTimer()
        captureWatchdogTask = Task {
            await self.watchCapture(token: recordingToken)
        }

        if settings.soundFeedback { NSSound(named: "Pop")?.play() }
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)

        if usedFallbackMic {
            showToast(L("选中的麦克风不可用，已改用系统默认麦克风。"), style: .info)
        }
        if preferredBuiltInOverBluetooth && !didExplainBluetoothPreference {
            didExplainBluetoothPreference = true
            showToast(L("蓝牙麦克风容易掉采，先用内置麦克风；可在设置 → 麦克风里改回。"), style: .info)
        }

        if !engineState.isReady(for: model.id) {
            Task { await loadActiveModelIfNeeded() }
        }

        // Live dictation. Preferred path: a real streaming draft model appends
        // committed words to the input; at release Qwen3 does the authoritative
        // full-clip pass and adds punctuation. If the small streaming model is
        // not installed yet, fall back to the Qwen3 pseudo-stream.
        if settings.autoPaste && settings.liveTyping {
            if let draft = ModelCatalog.liveDraftModel, models.isInstalled(draft.id) {
                let draftPath = models.localURL(for: draft).path
                let language = settings.languageCode
                streamLiveToken = recordingToken
                streamLiveTask = Task {
                    await self.runStreamingDraft(token: recordingToken, modelPath: draftPath, language: language)
                }
            } else {
                liveTranscriptionToken = recordingToken
                liveTranscriptionTask = Task { await self.runLiveTranscription(token: recordingToken) }
            }
        }
        return true
    }

    // MARK: Real streaming draft (Nemotron 3.5 Streaming via transcribe-cpp)

    private func runStreamingDraft(token: UUID, modelPath: String, language: String) async {
        do {
            _ = try await transcriber.startDraftStream(modelPath: modelPath, language: language)
            streamIsActive = true
        } catch {
            // The draft model failed to load. Keep the take usable by falling
            // back to Qwen3 pseudo-live if the user is still speaking.
            NSLog("Murmur: streaming draft failed to start: \(error.localizedDescription)")
            streamLiveToken = nil
            if activeRecording?.token == token, activity == .recording {
                liveTranscriptionToken = token
                liveTranscriptionTask = Task { await self.runLiveTranscription(token: token) }
            }
            return
        }

        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 180_000_000)
            if Task.isCancelled { break }
            guard let active = activeRecording, active.token == token, activity == .recording else { break }
            do {
                try await feedPendingStreamSamples(token: token, targetPID: active.targetPID, whileRecordingOnly: true)
            } catch {
                NSLog("Murmur: streaming draft feed stopped: \(error.localizedDescription)")
                break
            }
        }
    }

    /// Feed newly captured 16 kHz PCM to the draft stream in 0.2 s slices.
    /// `streamFedSamples` tracks exactly what was sent.
    private func feedPendingStreamSamples(token: UUID, targetPID: pid_t?, whileRecordingOnly: Bool) async throws {
        let all = recorder.snapshotSamples()
        var position = streamFedSamples
        while position < all.count {
            if whileRecordingOnly {
                guard activeRecording?.token == token, activity == .recording else { break }
            }
            let end = min(position + 3_200, all.count) // 200 ms
            let piece = Array(all[position..<end])
            let message = try await transcriber.feedDraftStream(samples: piece)
            position = end
            streamFedSamples = position
            if message.committed != nil || message.full != nil {
                applyStreamingUpdate(full: message.full, committed: message.committed, targetPID: targetPID)
            }
        }
    }

    /// transcribe.cpp's `committed` prefix can stop advancing on a long
    /// utterance even while `full` keeps growing. In that case append only
    /// characters that also appeared in the previous full hypothesis. This
    /// keeps the input moving without ever erasing or rewriting what is shown.
    private func applyStreamingUpdate(full rawFull: String?, committed rawCommitted: String?, targetPID: pid_t?) {
        let full = TextNormalizer.clean(rawFull ?? "")
        let committed = TextNormalizer.clean(rawCommitted ?? "")
        let stableFull = TextNormalizer.commonPrefix(streamPreviousFull, full)
        if !full.isEmpty { streamPreviousFull = full }

        let current = liveText.insertedText
        var candidate = current
        if !committed.isEmpty, committed.hasPrefix(candidate), committed.count > candidate.count {
            candidate = committed
        }
        if !stableFull.isEmpty, stableFull.hasPrefix(candidate), stableFull.count > candidate.count {
            candidate = stableFull
        }
        guard candidate != current, candidate.count >= streamCommitted.count, candidate.hasPrefix(streamCommitted) else { return }
        streamCommitted = candidate
        if !liveText.replace(with: candidate, targetPID: targetPID) {
            NSLog("Murmur: live draft could not write (focus changed?)")
        }
    }

    /// Feed the tail that was captured before the stop, finalize the draft
    /// stream, and return the streaming model's final text as a fallback in
    /// case the Qwen3 final pass fails.
    private func finishStreamingDraft(token: UUID, targetPID: pid_t?) async -> String {
        guard streamIsActive, streamLiveToken == token else {
            streamIsActive = false
            return ""
        }
        do {
            try await feedPendingStreamSamples(token: token, targetPID: targetPID, whileRecordingOnly: false)
            let message = try await transcriber.finishDraftStream()
            let finalText = TextNormalizer.clean(message.text ?? "")
            streamIsActive = false
            streamLiveToken = nil
            streamFedSamples = 0
            streamCommitted = ""
        streamPreviousFull = ""
            return finalText
        } catch {
            streamIsActive = false
            streamLiveToken = nil
            streamFedSamples = 0
            streamCommitted = ""
        streamPreviousFull = ""
            return ""
        }
    }

    /// Every ~1 second, turn the growing audio buffer into text and update the
    /// focused input in place. Uses the same offline model as the final pass,
    /// so no streaming model download is needed.
    private func runLiveTranscription(token: UUID) async {
        var firstPass = true
        while !Task.isCancelled {
            let delay: UInt64 = firstPass ? 800_000_000 : 300_000_000
            firstPass = false
            try? await Task.sleep(nanoseconds: delay)
            if Task.isCancelled { return }
            guard let active = activeRecording, active.token == token, activity == .recording else { return }
            guard let model = activeModel else { return }

            if !engineState.isReady(for: model.id) || !transcriber.isRunning {
                await loadActiveModelIfNeeded()
                guard let stillActive = activeRecording, stillActive.token == token, activity == .recording else { return }
                guard engineState.isReady(for: model.id) else { return }
            }

            let samples = recorder.snapshotSamples()
            guard samples.count >= 9_600 else { continue } // at least 0.6 s of audio
            guard !liveText.abandoned, liveText.canContinue(targetPID: active.targetPID) else {
                liveText.markAbandoned()
                return
            }

            let language = settings.languageCode
            do {
                let message = try await transcriber.transcribe(samples: samples, language: language)
                guard let current = activeRecording, current.token == token, activity == .recording else { return }
                let text = TextNormalizer.clean(message.text ?? "")
                guard !text.isEmpty else { continue }
                // Commit only text that survived two consecutive hypotheses,
                // with punctuation stripped. The field grows monotonically
                // while speaking; the final pass adds punctuation and wording
                // corrections once, at key-up (or second shortcut press).
                if let stable = livePolicy.proposal(currentCommitted: liveText.insertedText, rawHypothesis: text),
                   !stable.isEmpty {
                    if !liveText.replace(with: stable, targetPID: current.targetPID) { return }
                }
            } catch {
                if let murmur = error as? MurmurError, case .cancelled = murmur { return }
                // A transient live-pass failure is not fatal. The full pass at
                // key-up will try again and remains authoritative.
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }
    }

    /// Stops the live pipeline and removes any live text we wrote.
    private func abortLiveSession(targetPID: pid_t?) {
        streamLiveTask?.cancel()
        streamLiveTask = nil
        streamLiveToken = nil
        streamIsActive = false
        streamFedSamples = 0
        streamCommitted = ""
        streamPreviousFull = ""
        streamFinalDraft = ""
        liveTranscriptionTask?.cancel()
        liveTranscriptionTask = nil
        liveTranscriptionToken = nil
        transcriber.cancelDraftStream()
        transcriber.cancelTranscription()
        _ = liveText.removeInsertedText(targetPID: targetPID)
        liveText.endSession(restoreClipboard: true)
    }

    /// Warn once if the selected input still delivers no audio. Never restart
    /// capture from here: tearing down a capture session inside an audio
    /// callback can deadlock the main thread.
    private func watchCapture(token: UUID) async {
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        if Task.isCancelled { return }
        guard let active = activeRecording, active.token == token, activity == .recording else { return }
        guard recorder.snapshotSamples().count < 1_600 else { return }
        showToast(L("还没有收到麦克风声音。如果一直这样，请在设置 → 麦克风里换一个输入设备。"), style: .info)
    }

    func appendLevel(_ level: Double) {
        guard activity == .recording else { return }
        previousLevels = levels
        levelEpoch = Date().timeIntervalSinceReferenceDate
        var updated = levels
        updated.removeFirst()
        updated.append(CGFloat(max(0, min(1, level))))
        levels = updated
    }

    /// Ends capture and starts local transcription. Safe to call from any state.
    func finishRecording(reachedLimit: Bool = false) {
        guard activity == .recording, let active = activeRecording else { return }
        captureWatchdogTask?.cancel()
        captureWatchdogTask = nil
        stopElapsedTimer()
        let samples = recorder.stop()
        activeRecording = nil
        levels = Array(repeating: 0, count: 28)
        previousLevels = levels
        levelEpoch = 0
        let duration = Double(samples.count) / AudioRecorder.sampleRate
        elapsed = duration

        guard !samples.isEmpty else {
            abortLiveSession(targetPID: active.targetPID)
            activity = .idle
            hotkeys.captureEscape = false
            showHUDResult(
                HUDResult(style: .failure, title: L("没有收到麦克风声音"), detail: L("请检查输入设备，或在设置里换一个麦克风。")),
                dismissAfter: 3.4
            )
            return
        }
        guard duration >= 0.22 else {
            abortLiveSession(targetPID: active.targetPID)
            activity = .idle
            hotkeys.captureEscape = false
            showHUDResult(HUDResult(style: .failure, title: L("说话时间太短"), detail: L("按住说话键，说完再松开。")), dismissAfter: 2.8)
            return
        }
        guard AudioRecorder.rms(of: samples) >= 0.0012 else {
            abortLiveSession(targetPID: active.targetPID)
            activity = .idle
            hotkeys.captureEscape = false
            showHUDResult(HUDResult(style: .failure, title: L("没有听到清楚的声音"), detail: L("检查麦克风是否被静音，或者换一个输入设备。")), dismissAfter: 3.0)
            return
        }

        activity = .transcribing
        hudPhase = .transcribing
        // Stop the in-flight live pass so the full-clip pass can start promptly.
        // With the streaming draft, keep the helper stream alive until
        // performTranscription feeds the final tail and finalizes it.
        if streamLiveToken == active.token {
            streamLiveTask?.cancel()
        } else {
            liveTranscriptionTask?.cancel()
            transcriber.cancelTranscription()
        }
        if settings.soundFeedback { NSSound(named: "Tink")?.play() }
        if reachedLimit {
            showToast(L("单次听写最长 3 分钟，已自动结束录音。"), style: .info)
        }

        let token = UUID()
        pendingTranscription = PendingTranscription(token: token, targetPID: active.targetPID)
        Task { await self.performTranscription(samples: samples, duration: duration, token: token) }
    }

    private func performTranscription(samples: [Float], duration: TimeInterval, token: UUID) async {
        if liveTranscriptionToken == token, let liveTask = liveTranscriptionTask {
            await liveTask.value
            if liveTranscriptionToken == token {
                liveTranscriptionTask = nil
                liveTranscriptionToken = nil
            }
        }
        if let streamTask = streamLiveTask {
            await streamTask.value
            streamLiveTask = nil
        }
        guard let pending = pendingTranscription, pending.token == token, let model = activeModel else { return }
        if streamIsActive, streamLiveToken == token {
            streamFinalDraft = await finishStreamingDraft(token: token, targetPID: pending.targetPID)
            guard pendingTranscription?.token == token else { return }
        }

        do {
            if !engineState.isReady(for: model.id) || !transcriber.isRunning {
                await loadActiveModelIfNeeded()
            }
            guard pendingTranscription?.token == token else { return }

            guard engineState.isReady(for: model.id) else {
                throw MurmurError.helperFailed(engineState.failureMessage ?? L("模型没有准备好，请再试一次。"))
            }

            let message = try await transcriber.transcribe(
                samples: samples,
                language: settings.languageCode
            )
            guard pendingTranscription?.token == token else { return }

            let text = TextNormalizer.clean(message.text ?? "")
            guard !text.isEmpty else {
                if liveText.hasInsertedText {
                    // The live draft is still useful; keep it and finish normally.
                    deliverTranscript(text: liveText.insertedText, duration: duration, pending: pending, detectedLanguage: message.language ?? "")
                    return
                }
                if !streamFinalDraft.isEmpty {
                    deliverTranscript(text: streamFinalDraft, duration: duration, pending: pending, detectedLanguage: message.language ?? "")
                    return
                }
                abortLiveSession(targetPID: pending.targetPID)
                completeFailure(
                    token: token,
                    title: L("没有听清"),
                    detail: L("再说一次试试，记得靠近麦克风。")
                )
                return
            }

            deliverTranscript(text: text, duration: duration, pending: pending, detectedLanguage: message.language ?? "")

        } catch {
            guard pendingTranscription?.token == token else { return }
            if let murmur = error as? MurmurError, case .cancelled = murmur { return }
            if liveText.hasInsertedText {
                // Never throw away words the user already saw in their field.
                showToast(L("最终校对没有完成，已保留实时转写。"), style: .info)
                let fallback = streamFinalDraft.isEmpty ? liveText.insertedText : streamFinalDraft
                deliverTranscript(text: fallback, duration: duration, pending: pending, detectedLanguage: "")
                return
            }
            if !streamFinalDraft.isEmpty {
                showToast(L("最终校对没有完成，已保留实时转写。"), style: .info)
                deliverTranscript(text: streamFinalDraft, duration: duration, pending: pending, detectedLanguage: "")
                return
            }
            abortLiveSession(targetPID: pending.targetPID)
            completeFailure(
                token: token,
                title: L("这次没有转写成功"),
                detail: Self.describe(error)
            )
        }
    }

    private func deliverTranscript(text: String,
                                   duration: TimeInterval,
                                   pending: PendingTranscription,
                                   detectedLanguage: String) {
        let method: TranscriptInsertMethod
        if liveText.hasInsertedText, settings.autoPaste {
            // Live updates already wrote the earlier draft at the caret. Replace
            // only the changed suffix with the authoritative final transcript.
            if liveText.replace(with: text, targetPID: pending.targetPID) {
                method = .insertedIntoApp
                liveText.endSession(restoreClipboard: settings.restoreClipboard)
            } else {
                // Focus moved away while we were capturing: do not delete or
                // type into the wrong place. Leave the final text on the clipboard.
                TextInserter.copyToClipboard(text)
                method = .copiedForManualPaste
                liveText.endSession(restoreClipboard: false)
            }
        } else {
            if liveText.hasInsertedText {
                // Auto-paste was turned off mid-take; undo the live draft.
                _ = liveText.removeInsertedText(targetPID: pending.targetPID)
                liveText.endSession(restoreClipboard: true)
                TextInserter.copyToClipboard(text)
                method = .copiedOnly
            } else {
                liveText.endSession(restoreClipboard: true)
                method = TextInserter.insert(
                    text: text,
                    autoPaste: settings.autoPaste,
                    restoreClipboard: settings.restoreClipboard,
                    targetPID: pending.targetPID
                )
            }
        }

        let entry = HistoryEntry(
            text: text,
            date: Date(),
            duration: duration,
            modelID: settings.activeModelID,
            language: detectedLanguage,
            insertMethod: Self.historyMethod(for: method)
        )
        historyStore.add(entry)
        history = historyStore.entries

        pendingTranscription = nil
        activity = .idle
        hotkeys.captureEscape = false

        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        if method == .insertedIntoApp {
            // Completion stays inside the hairline strip; see HUDView.FullStopMark.
            showHUDSettled(dismissAfter: 1.95)
        } else {
            showHUDResult(
                HUDResult(style: .info, title: L("文字已复制到剪贴板"), detail: L("按 ⌘V 粘贴到当前输入框")),
                dismissAfter: 2.8
            )
        }
    }

    private func completeFailure(token: UUID, title: String, detail: String) {
        guard pendingTranscription?.token == token else { return }
        let targetPID = pendingTranscription?.targetPID
        pendingTranscription = nil
        liveTranscriptionTask?.cancel()
        liveTranscriptionTask = nil
        liveTranscriptionToken = nil
        streamLiveTask?.cancel()
        streamLiveTask = nil
        streamLiveToken = nil
        streamIsActive = false
        streamFedSamples = 0
        streamCommitted = ""
        streamPreviousFull = ""
        streamFinalDraft = ""
        _ = liveText.removeInsertedText(targetPID: targetPID)
        liveText.endSession(restoreClipboard: true)
        activity = .idle
        hotkeys.captureEscape = false
        showHUDResult(HUDResult(style: .failure, title: title, detail: detail), dismissAfter: 3.2)
    }

    /// Cancels either live capture or an in-flight transcription. Esc maps here.
    func cancelDictation() {
        switch activity {
        case .idle:
            break
        case .recording:
            let targetPID = activeRecording?.targetPID
            captureWatchdogTask?.cancel()
            captureWatchdogTask = nil
            stopElapsedTimer()
            recorder.cancel()
            activeRecording = nil
            abortLiveSession(targetPID: targetPID)
            transcriber.cancelTranscription()
            hotkeys.captureEscape = false
            levels = Array(repeating: 0, count: 28)
        previousLevels = levels
        levelEpoch = 0
            activity = .idle
            hideHUDNow()
        case .transcribing:
            let targetPID = pendingTranscription?.targetPID
            pendingTranscription = nil
            abortLiveSession(targetPID: targetPID)
            transcriber.cancelTranscription()
            hotkeys.captureEscape = false
            activity = .idle
            hideHUDNow()
        }
    }

    private func startElapsedTimer() {
        elapsedTimer?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.activity == .recording, let active = self.activeRecording else { return }
                self.elapsed = Date().timeIntervalSince(active.startedAt)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        elapsedTimer = timer
    }

    private func stopElapsedTimer() {
        elapsedTimer?.invalidate()
        elapsedTimer = nil
    }

    // MARK: HUD

    func showHUDResult(_ result: HUDResult, dismissAfter: TimeInterval) {
        hudHideWorkItem?.cancel()
        hudToken = UUID()
        let token = hudToken
        hudPhase = .message(result)

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.activity == .idle, self.hudToken == token else { return }
            self.hudPhase = .hidden
        }
        hudHideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + dismissAfter, execute: work)
    }

    private func hideHUDNow() {
        hudHideWorkItem?.cancel()
        hudHideWorkItem = nil
        hudToken = UUID()
        hudPhase = .hidden
    }

    /// Success feedback that stays inside the 260×30 hairline strip.
    private func showHUDSettled(dismissAfter: TimeInterval) {
        hudHideWorkItem?.cancel()
        hudToken = UUID()
        let token = hudToken
        hudPhase = .settled
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.activity == .idle, self.hudToken == token else { return }
            self.hudPhase = .hidden
        }
        hudHideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + dismissAfter, execute: work)
    }

    /// A single-line reminder after onboarding: just the hold key and the action.
    func showHUDHint(holdKey: String, handsFreeKey: String?, dismissAfter: TimeInterval) {
        hudHideWorkItem?.cancel()
        hudToken = UUID()
        let token = hudToken
        hudPhase = .hint(holdKey: holdKey, handsFreeKey: handsFreeKey)
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.activity == .idle, self.hudToken == token else { return }
            self.hudPhase = .hidden
        }
        hudHideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + dismissAfter, execute: work)
    }

    // MARK: Toast

    func showToast(_ text: String, style: ToastStyle = .info) {
        let toast = ToastMessage(text: text, style: style)
        self.toast = toast
        toastHideWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            if self?.toast?.id == toast.id { self?.toast = nil }
        }
        toastHideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: work)
    }

    func dismissToast() {
        toastHideWorkItem?.cancel()
        toast = nil
    }

    // MARK: History

    func copyHistoryEntry(_ entry: HistoryEntry) {
        TextInserter.copyToClipboard(entry.text)
        showToast(L("已复制到剪贴板"), style: .success)
    }

    func deleteHistoryEntry(_ entry: HistoryEntry) {
        historyStore.delete(id: entry.id)
        history = historyStore.entries
    }

    func clearHistory() {
        historyStore.clear()
        history = []
        showToast(L("历史记录已清空，本机不再保留这些文字。"), style: .info)
    }

    /// Re-reads the history file after an out-of-band import (used by the
    /// isolated QA channel and useful after restoring a backup).
    func reloadHistoryFromStore() {
        history = historyStore.entries
    }

    // MARK: Onboarding / windows

    func openMainWindow(tab: MainTab? = nil) {
        if let tab { selectedTab = tab }
        windowCoordinator?.showMain(tab: tab ?? selectedTab)
    }

    func beginOnboarding(step: Int = 0) {
        onboardingStep = step
        if let model = activeModel, models.isInstalled(model.id) {
            onboardingSelectedModelID = model.id
        } else {
            onboardingSelectedModelID = settings.activeModelID
        }
        windowCoordinator?.showOnboarding(step: step)
    }

    func finishOnboarding() {
        settings.hasCompletedOnboarding = true
        prepareLiveDraftModelIfNeeded()
        windowCoordinator?.closeOnboarding()
        onboardingStep = 0
        if permissions.allGranted && activeModelInstalled {
            if permissions.accessibility == .granted { configureHotkey() }
            let handsFree = settings.handsFreeShortcut == .off ? nil : settings.handsFreeShortcut.title
            showHUDHint(holdKey: settings.holdKey.glyph, handsFreeKey: handsFree, dismissAfter: 2.8)
        }
    }

    // MARK: Preferences helpers

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
                settings.launchAtLogin = true
                if SMAppService.mainApp.status == .requiresApproval {
                    SMAppService.openSystemSettingsLoginItems()
                    showToast(L("请在“系统设置 → 通用 → 登录项”中允许 Murmur。"), style: .info)
                } else {
                    showToast(L("登录时将自动启动 Murmur。"), style: .success)
                }
            } else {
                try SMAppService.mainApp.unregister()
                settings.launchAtLogin = false
                showToast(L("已关闭登录时自动启动。"), style: .info)
            }
        } catch {
            settings.launchAtLogin = SMAppService.mainApp.status == .enabled
            showToast(L("无法更新登录项：{message}", ["message": error.localizedDescription]), style: .error)
        }
    }

    private func reconcileLaunchAtLogin() {
        let status = SMAppService.mainApp.status
        if status == .enabled, !settings.launchAtLogin {
            settings.launchAtLogin = true
        } else if status == .notRegistered, settings.launchAtLogin {
            settings.launchAtLogin = false
        }
    }

    func revealModelsInFinder() {
        AppPaths.prepareDirectories()
        NSWorkspace.shared.activateFileViewerSelecting([AppPaths.modelsDirectory])
    }

    func revealSupportInFinder() {
        AppPaths.prepareDirectories()
        NSWorkspace.shared.open(AppPaths.supportDirectory)
    }

    func openLogsInFinder() {
        AppPaths.prepareDirectories()
        NSWorkspace.shared.open(AppPaths.logsDirectory)
    }

    // MARK: Descriptions

    private static func describe(_ error: Error) -> String {
        if let murmur = error as? MurmurError {
            return murmur.errorDescription ?? L("这次没有转写成功。")
        }
        return error.localizedDescription
    }

    private static func historyMethod(for method: TranscriptInsertMethod) -> String {
        switch method {
        case .insertedIntoApp: return "inserted"
        case .copiedForManualPaste: return "copiedForManualPaste"
        case .copiedOnly: return "copied"
        }
    }
}
