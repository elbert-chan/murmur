import AppKit
import SwiftUI

/// Owns the onboarding and main windows. Murmur is a menu-bar app at heart, so
/// it only becomes a regular (Dock-visible) app while one of its windows is open.
@MainActor
final class WindowCoordinator: NSObject, WindowCoordinating, NSWindowDelegate {
    private let state: AppState
    private var onboardingWindow: NSWindow?
    private var mainWindow: NSWindow?

    var currentOnboardingWindow: NSWindow? { onboardingWindow }
    var currentMainWindow: NSWindow? { mainWindow }

    init(state: AppState) {
        self.state = state
        super.init()
    }

    // MARK: WindowCoordinating

    func showOnboarding(step: Int) {
        state.onboardingStep = step
        state.refreshMicrophones()

        if mainWindow?.isVisible == true {
            mainWindow?.close()
            mainWindow = nil
        }

        if onboardingWindow == nil {
            onboardingWindow = makeOnboardingWindow()
        }
        guard let window = onboardingWindow else { return }
        present(window)
    }

    func closeOnboarding() {
        onboardingWindow?.orderOut(nil)
        onboardingWindow?.close()
        onboardingWindow = nil
        if mainWindow?.isVisible != true {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func showMain(tab: MainTab) {
        state.selectedTab = tab

        // While the first-run guide is open, keep its context instead of
        // stacking a second big window on top of it.
        if let onboarding = onboardingWindow, onboarding.isVisible {
            present(onboarding)
            return
        }

        if mainWindow == nil {
            mainWindow = makeMainWindow()
        }
        guard let window = mainWindow else { return }
        state.refreshMicrophones()
        present(window)
    }

    func closeMain() {
        mainWindow?.orderOut(nil)
        mainWindow?.close()
        mainWindow = nil
        if onboardingWindow?.isVisible != true {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    // MARK: NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if let onboardingWindow, window === onboardingWindow {
            self.onboardingWindow = nil
        }
        if let mainWindow, window === mainWindow {
            self.mainWindow = nil
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.onboardingWindow?.isVisible != true, self.mainWindow?.isVisible != true {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }

    // MARK: Construction

    private func present(_ window: NSWindow) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func makeOnboardingWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 620),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = L("欢迎使用 Murmur")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.backgroundColor = NSColor(hex: "#F1F1EA")
        window.hasShadow = true
        window.tabbingMode = .disallowed
        window.delegate = self
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.setAccessibilityTitle(L("欢迎使用 Murmur"))
        window.contentView = NSHostingView(rootView: OnboardingView().environmentObject(state))
        window.setContentSize(NSSize(width: 900, height: 620))
        window.center()
        return window
    }

    private func makeMainWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 740),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Murmur"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.backgroundColor = NSColor(hex: "#F1F1EA")
        window.minSize = NSSize(width: 1000, height: 680)
        window.tabbingMode = .disallowed
        window.delegate = self
        window.setAccessibilityTitle("Murmur")
        window.contentView = NSHostingView(rootView: MainRootView().environmentObject(state))

        let restored = window.setFrameAutosaveName("MurmurMainWindow")
        if !restored {
            window.center()
        }
        return window
    }
}
