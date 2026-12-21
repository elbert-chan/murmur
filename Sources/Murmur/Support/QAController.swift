import AppKit
import SwiftUI
import Combine

/// A deliberately opt-in QA bridge used by the build's automated verification.
/// It only listens when the app is launched with MURMUR_QA=1, and QA runs are
/// normally isolated with MURMUR_SUPPORT_DIR + MURMUR_DEFAULTS_SUITE.
@MainActor
final class QAController {
    private let state: AppState
    private let coordinator: WindowCoordinator
    private var observer: NSObjectProtocol?
    private let session: String?
    private static let notificationName = Notification.Name("com.cyy.murmur.qa")

    init(state: AppState, coordinator: WindowCoordinator) {
        self.state = state
        self.coordinator = coordinator
        self.session = ProcessInfo.processInfo.environment["MURMUR_QA_SESSION"]
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Self.notificationName,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let info = notification.userInfo ?? [:]
            Task { @MainActor in self?.handle(info) }
        }
    }

    deinit {
        if let observer { DistributedNotificationCenter.default().removeObserver(observer) }
    }

    private func string(_ info: [AnyHashable: Any], _ key: String, default fallback: String = "") -> String {
        if let value = info[key] as? String { return value }
        if let value = info[key] as? NSString { return value as String }
        return fallback
    }

    private func handle(_ info: [AnyHashable: Any]) {
        if let session, string(info, "session") != session { return }
        let action = string(info, "action")
        switch action {
        case "openOnboarding":
            let step = Int(string(info, "step", default: "0")) ?? 0
            coordinator.showOnboarding(step: max(0, min(3, step)))
        case "setStep":
            state.onboardingStep = max(0, min(3, Int(string(info, "step", default: "0")) ?? 0))
        case "finishOnboarding":
            state.finishOnboarding()
        case "openMain":
            coordinator.showMain(tab: tab(string(info, "tab", default: "overview")))
        case "setTab":
            let target = tab(string(info, "tab", default: "overview"))
            state.selectedTab = target
            if coordinator.currentMainWindow == nil { coordinator.showMain(tab: target) }
        case "setUILanguage":
            if let language = AppLanguage(rawValue: string(info, "value", default: "system")) {
                state.settings.uiLanguage = language
            }
        case "setMicrophone":
            let uid = string(info, "value")
            state.settings.microphoneUID = uid.isEmpty ? nil : uid
            state.refreshMicrophones()
        case "closeMain":
            coordinator.closeMain()
        case "hud":
            hud(string(info, "value", default: "hide"), info: info)
        case "toast":
            state.showToast(string(info, "text", default: L("测试通知")), style: .info)
        case "snapshot":
            saveSnapshot(target: string(info, "target", default: "main"),
                         path: string(info, "path"))
        case "dumpState":
            dumpState(path: string(info, "path"))
        case "reloadModel":
            state.reloadActiveModel()
        case "downloadModel":
            if let id = string(info, "id") as String?, let model = ModelCatalog.model(for: id) {
                state.downloadModel(model)
            }
        case "selectModel":
            if let id = string(info, "id") as String?, let model = ModelCatalog.model(for: id) {
                state.selectModel(model)
            }
        case "pickOnboardingModel":
            let id = string(info, "id")
            if ModelCatalog.model(for: id) != nil { state.onboardingSelectedModelID = id }
        case "transcribeFixture":
            transcribeFixture(path: string(info, "path"),
                              language: string(info, "language", default: "zh"),
                              output: string(info, "output"))
        case "insertText":
            insertTextFixture(text: string(info, "text"),
                              output: string(info, "output"))
        case "liveTypeFixture":
            liveTypeFixture(path: string(info, "path"),
                            language: string(info, "language", default: "zh"),
                            output: string(info, "output"))
        case "quit":
            NSApp.terminate(nil)
        default:
            NSLog("Murmur QA: unknown action \(action)")
        }
    }

    private func tab(_ name: String) -> MainTab {
        switch name {
        case "models": return .models
        case "history": return .history
        case "preferences": return .preferences
        default: return .overview
        }
    }

    private func hud(_ value: String, info: [AnyHashable: Any]) {
        switch value {
        case "listening":
            state.elapsed = 7.3
            state.levels = [
                0.10, 0.22, 0.34, 0.46, 0.38, 0.55, 0.68, 0.52, 0.40, 0.50,
                0.63, 0.78, 0.92, 0.71, 0.49, 0.60, 0.74, 0.88, 0.66, 0.43,
                0.56, 0.76, 0.94, 0.72, 0.51, 0.41, 0.30, 0.20
            ]
            state.hudPhase = .listening
        case "transcribing":
            state.elapsed = 6.7
            state.levels = Array(repeating: 0, count: 28)
            state.hudPhase = .transcribing
        case "success":
            state.elapsed = 6.7
            state.levels = Array(repeating: 0, count: 28)
            state.hudPhase = .settled
        case "copied":
            state.showHUDResult(HUDResult(
                style: .info,
                title: string(info, "title", default: L("文字已复制到剪贴板")),
                detail: L("没有检测到可输入的位置 · 按 ⌘V 粘贴")
            ), dismissAfter: 600)
        case "failure":
            state.showHUDResult(HUDResult(
                style: .failure,
                title: L("这次没有转写成功"),
                detail: string(info, "detail", default: L("本地转写引擎意外退出了，请再试一次。"))
            ), dismissAfter: 600)
        case "info":
            let handsFree = state.settings.handsFreeShortcut == .off ? nil : state.settings.handsFreeShortcut.title
            state.showHUDHint(holdKey: state.currentKeyGlyph, handsFreeKey: handsFree, dismissAfter: 600)
        default:
            state.hudPhase = .hidden
        }
    }

    // MARK: Snapshots

    private func saveSnapshot(target: String, path: String) {
        guard !path.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self else { return }
            let window: NSWindow?
            switch target {
            case "onboarding":
                window = self.coordinator.currentOnboardingWindow
            case "hud":
                window = NSApp.windows.compactMap { $0 as? HUDPanel }.first
            default:
                window = self.coordinator.currentMainWindow
            }
            guard let window, let view = window.contentView else {
                NSLog("Murmur QA: snapshot target \(target) is not available")
                return
            }
            guard let data = Self.snapshotPNG(of: view) else {
                NSLog("Murmur QA: could not render snapshot")
                return
            }
            do {
                try data.write(to: URL(fileURLWithPath: path), options: .atomic)
                NSLog("Murmur QA: wrote snapshot \(path) (\(data.count) bytes)")
            } catch {
                NSLog("Murmur QA: snapshot write failed: \(error.localizedDescription)")
            }
        }
    }

    private static func snapshotPNG(of view: NSView) -> Data? {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0,
              let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        view.cacheDisplay(in: bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }

    // MARK: State dump

    private func dumpState(path: String) {
        guard !path.isEmpty else { return }
        let engineText: String
        switch state.engineState {
        case .stopped: engineText = "stopped"
        case .loading(let id): engineText = "loading:\(id)"
        case .ready(let id, let backend, let device): engineText = "ready:\(id):\(backend ?? ""):\(device ?? "")"
        case .failed(let message): engineText = "failed:\(message)"
        }
        let activityText: String
        switch state.activity {
        case .idle: activityText = "idle"
        case .recording: activityText = "recording"
        case .transcribing: activityText = "transcribing"
        }
        let payload: [String: Any] = [
            "engine": engineText,
            "activity": activityText,
            "onboardingStep": state.onboardingStep,
            "onboardingComplete": state.settings.hasCompletedOnboarding,
            "onboardingModelID": state.onboardingSelectedModelID,
            "activeModelID": state.settings.activeModelID,
            "holdKey": state.settings.holdKey.rawValue,
            "language": state.settings.languageCode,
            "installedModels": Array(state.models.installedIDs).sorted(),
            "historyCount": state.history.count,
            "micPermission": state.permissions.microphone.rawValue,
            "accessibilityPermission": state.permissions.accessibility.rawValue,
            "hotkeyRunning": state.hotkeys.isRunning,
            "hudVisible": NSApp.windows.compactMap { $0 as? HUDPanel }.first?.isVisible ?? false,
            "mainWindowVisible": coordinator.currentMainWindow?.isVisible ?? false,
            "onboardingWindowVisible": coordinator.currentOnboardingWindow?.isVisible ?? false,
            "modelDownloads": state.models.activeDownloads.sorted()
        ]
        do {
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        } catch {
            NSLog("Murmur QA: dump state failed: \(error.localizedDescription)")
        }
    }

    // MARK: Real engine through the app's helper

    private func transcribeFixture(path: String, language: String, output: String) {
        guard !path.isEmpty else { return }
        Task {
            var payload: [String: Any] = ["ok": false]
            do {
                if !state.activeModelInstalled { throw MurmurError.noModelInstalled }
                await state.loadActiveModelIfNeeded()
                let data = try Data(contentsOf: URL(fileURLWithPath: path))
                let count = data.count / MemoryLayout<Float>.size
                var samples = [Float](repeating: 0, count: count)
                _ = samples.withUnsafeMutableBytes { data.copyBytes(to: $0) }
                let started = Date()
                let message = try await state.transcriber.transcribe(samples: samples, language: language)
                let text = TextNormalizer.clean(message.text ?? "")
                payload = [
                    "ok": true,
                    "text": text,
                    "rawText": message.rawText ?? "",
                    "language": message.language ?? "",
                    "elapsedMs": Int(Date().timeIntervalSince(started) * 1000),
                    "engine": "ready",
                    "model": state.modelDisplayName
                ]
            } catch {
                payload = ["ok": false, "error": error.localizedDescription]
            }
            if !output.isEmpty,
               let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: URL(fileURLWithPath: output), options: .atomic)
            }
        }
    }

    // MARK: Real text-insertion check

    private func insertTextFixture(text: String, output: String) {
        guard !text.isEmpty else { return }
        let front = NSWorkspace.shared.frontmostApplication
        let method = TextInserter.insert(
            text: text,
            autoPaste: true,
            restoreClipboard: false,
            targetPID: front?.processIdentifier
        )
        let methodName: String
        switch method {
        case .insertedIntoApp: methodName = "insertedIntoApp"
        case .copiedForManualPaste: methodName = "copiedForManualPaste"
        case .copiedOnly: methodName = "copiedOnly"
        }
        let payload: [String: Any] = [
            "method": methodName,
            "frontmostApp": front?.localizedName ?? "",
            "frontmostPID": front?.processIdentifier ?? 0
        ]
        if !output.isEmpty,
           let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: URL(fileURLWithPath: output), options: .atomic)
        }
    }

    // MARK: Live incremental typing check

    private func liveTypeFixture(path: String, language: String, output: String) {
        guard !path.isEmpty else { return }
        Task {
            var payload: [String: Any] = ["ok": false]
            do {
                if !state.activeModelInstalled { throw MurmurError.noModelInstalled }
                await state.loadActiveModelIfNeeded()
                guard case .ready = state.engineState else {
                    throw MurmurError.helperFailed(state.engineState.failureMessage ?? "model not ready")
                }
                let data = try Data(contentsOf: URL(fileURLWithPath: path))
                var samples = [Float](repeating: 0, count: data.count / MemoryLayout<Float>.size)
                _ = samples.withUnsafeMutableBytes { data.copyBytes(to: $0) }
                guard let front = NSWorkspace.shared.frontmostApplication else {
                    throw MurmurError.invalidAudio
                }
                let target = front.processIdentifier
                let writer = LiveTextWriter()
                writer.beginSession()

                var steps: [[String: Any]] = []
                let step = 16_000 * 2
                var end = step
                while end < samples.count + step {
                    let prefix = Array(samples.prefix(min(end, samples.count)))
                    let message = try await state.transcriber.transcribe(samples: prefix, language: language)
                    let text = TextNormalizer.clean(message.text ?? "")
                    if !text.isEmpty {
                        let accepted = writer.replace(with: text, targetPID: target)
                        steps.append(["text": text, "accepted": accepted])
                        if !accepted { break }
                    }
                    end += step
                    try? await Task.sleep(nanoseconds: 80_000_000)
                }

                let finalMessage = try await state.transcriber.transcribe(samples: samples, language: language)
                let finalText = TextNormalizer.clean(finalMessage.text ?? "")
                let finalAccepted = writer.replace(with: finalText, targetPID: target)
                writer.endSession(restoreClipboard: true)
                payload = [
                    "ok": true,
                    "steps": steps,
                    "final": finalText,
                    "finalAccepted": finalAccepted
                ]
            } catch {
                payload = ["ok": false, "error": error.localizedDescription]
            }
            if !output.isEmpty,
               let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: URL(fileURLWithPath: output), options: .atomic)
            }
        }
    }
}
