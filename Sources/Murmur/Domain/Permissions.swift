import Foundation
import AVFoundation
import ApplicationServices
import AppKit
import Combine

enum PermissionState: String {
    case granted
    case denied
    case notDetermined
    case unknown
}

final class PermissionManager: ObservableObject {
    @Published private(set) var microphone: PermissionState = .unknown
    @Published private(set) var accessibility: PermissionState = .unknown

    private var timer: Timer?
    private var lastSnapshot: (PermissionState, PermissionState) = (.unknown, .unknown)
    private var tick = 0

    var allGranted: Bool { microphone == .granted && accessibility == .granted }

    init() {
        refresh()
        startMonitoring()
    }

    deinit {
        timer?.invalidate()
    }

    func startMonitoring() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.refresh(force: false)
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func refresh() {
        refresh(force: true)
    }

    private func refresh(force: Bool) {
        tick += 1
        // TCC status checks are synchronous XPC calls. Once a permission is
        // granted, re-check it only every ~12 seconds instead of on every tick.
        let newMic: PermissionState
        if force || microphone != .granted || tick % 8 == 0 {
            newMic = Self.currentMicrophoneState()
        } else {
            newMic = microphone
        }
        let newAX: PermissionState = AXIsProcessTrusted() ? .granted : .notDetermined
        if lastSnapshot.0 != newMic { microphone = newMic }
        if lastSnapshot.1 != newAX { accessibility = newAX }
        lastSnapshot = (newMic, newAX)
    }

    private static func currentMicrophoneState() -> PermissionState {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .granted
        case .denied, .restricted: return .denied
        case .notDetermined: return .notDetermined
        @unknown default: return .unknown
        }
    }

    /// Triggers the macOS microphone prompt when the app has not asked yet.
    func requestMicrophone() async -> Bool {
        let current = AVCaptureDevice.authorizationStatus(for: .audio)
        if current == .authorized {
            refresh()
            return true
        }
        if current == .notDetermined {
            let granted = await AVCaptureDevice.requestAccess(for: .audio)
            await MainActor.run { self.refresh() }
            return granted
        }
        refresh()
        return false
    }

    /// Shows the system Accessibility consent prompt. The user must approve it
    /// in System Settings; the app can only ask the OS to present it.
    func promptAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refresh()
    }

    func openMicrophoneSettings() {
        let raw = "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        if let url = URL(string: raw) { NSWorkspace.shared.open(url) }
    }

    func openAccessibilitySettings() {
        let raw = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        if let url = URL(string: raw) { NSWorkspace.shared.open(url) }
    }

    func openInputMonitoringSettings() {
        let raw = "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        if let url = URL(string: raw) { NSWorkspace.shared.open(url) }
    }
}
