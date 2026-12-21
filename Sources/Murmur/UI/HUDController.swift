import AppKit
import SwiftUI
import Combine

final class HUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// A click-through, non-activating floating panel that never takes focus away
/// from the app the user is dictating into.
@MainActor
final class HUDController {
    private let state: AppState
    private let panel: HUDPanel
    private var phaseSubscription: AnyCancellable?
    private var hideWorkItem: DispatchWorkItem?

    init(state: AppState) {
        self.state = state

        let size = NSSize(width: 620, height: 170)
        let panel = HUDPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.setAccessibilityRole(.group)
        panel.title = L("Murmur 听写状态")

        let hosting = NSHostingView(rootView: HUDView().environmentObject(state))
        hosting.frame = NSRect(origin: .zero, size: size)
        panel.contentView = hosting
        panel.setContentSize(size)
        self.panel = panel

        phaseSubscription = state.$hudPhase
            .receive(on: RunLoop.main)
            .sink { [weak self] phase in
                self?.update(phase)
            }
    }

    private func update(_ phase: HUDPhase) {
        if phase == .hidden {
            scheduleHide()
            return
        }

        hideWorkItem?.cancel()
        hideWorkItem = nil

        if !panel.isVisible {
            placeOnActiveScreen()
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.16
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }
        } else {
            panel.alphaValue = 1
        }
    }

    private func scheduleHide() {
        hideWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.state.hudPhase == .hidden else { return }
            self.panel.orderOut(nil)
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: work)
    }

    /// Anchor to the screen that currently contains the mouse pointer, near the
    /// bottom of the usable area (above the Dock).
    private func placeOnActiveScreen() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen else { return }
        let visible = screen.visibleFrame
        let size = panel.frame.size
        let origin = NSPoint(
            x: visible.midX - size.width / 2,
            y: visible.minY - 8
        )
        panel.setFrameOrigin(origin)
    }
}
