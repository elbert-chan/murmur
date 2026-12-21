import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var state: AppState!
    private var coordinator: WindowCoordinator!
    private var hud: HUDController!
    private var statusItem: NSStatusItem!
    private var statusMenu = NSMenu()
    private var statusMenuUILanguage: AppLanguage?
    private var cancellables = Set<AnyCancellable>()
    private var qaController: QAController?

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        AppPaths.prepareDirectories()

        state = AppState()
        coordinator = WindowCoordinator(state: state)
        state.windowCoordinator = coordinator
        hud = HUDController(state: state)

        setUpStatusItem()
        observeStatus()

        state.start()

        if ProcessInfo.processInfo.environment["MURMUR_QA"] == "1" {
            qaController = QAController(state: state, coordinator: coordinator)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        state?.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        state?.openMainWindow(tab: .overview)
        return false
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    // MARK: Status item

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = menuBarIcon(active: false)
            button.imagePosition = .imageOnly
            button.toolTip = L("Murmur · 按住 {key} 说话", ["key": state.currentKeyGlyph])
            button.setAccessibilityLabel(L("Murmur 本地语音输入"))
        }
        statusMenu.autoenablesItems = false
        statusMenu.delegate = self
        item.menu = statusMenu
        statusItem = item
        statusMenuUILanguage = state.settings.uiLanguage
    }

    private func observeStatus() {
        Publishers.CombineLatest3(
            state.$activity,
            state.$settings.map(\.holdKey).removeDuplicates(),
            state.$settings.map(\.uiLanguage).removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] activity, holdKey, uiLanguage in
            guard let self else { return }
            self.refreshStatusButton(activity: activity, holdKey: holdKey)
            self.refreshMenuForUILanguage(uiLanguage)
        }
        .store(in: &cancellables)

        state.$engineState
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                // The tooltip and accessibility label carry engine failures so
                // the user does not have to open the menu to notice a problem.
                guard let self else { return }
                self.refreshStatusButton(activity: self.state.activity, holdKey: self.state.settings.holdKey)
            }
            .store(in: &cancellables)
    }

    /// AppKit chrome does not re-render by itself when the UI language changes.
    /// The settings publisher refreshes the status button's tooltip and
    /// accessibility label; the status menu is rebuilt here and on every open.
    private func refreshMenuForUILanguage(_ uiLanguage: AppLanguage) {
        guard statusMenuUILanguage != uiLanguage else { return }
        rebuildMenu()
    }

    private func refreshStatusButton(activity: DictationActivity, holdKey: HoldKey) {
        guard let button = statusItem?.button else { return }
        let active = activity == .recording
        button.image = menuBarIcon(active: active)
        let tip: String
        switch activity {
        case .idle:
            tip = L("Murmur · 按住 {key} 说话", ["key": holdKey.glyph])
        case .recording:
            tip = L("Murmur · 正在听写，松开 {key} 结束", ["key": holdKey.glyph])
        case .transcribing:
            tip = L("Murmur · 正在本地转写…")
        }
        button.toolTip = tip
        button.setAccessibilityLabel(tip)
    }

    /// A tiny five-bar waveform in the menu bar; template-drawn so it follows
    /// light/dark menu bar appearance automatically.
    private func menuBarIcon(active: Bool) -> NSImage {
        let heights: [CGFloat] = active ? [5, 11, 15, 9, 4] : [4, 9, 13, 7, 4]
        let size = NSSize(width: 18, height: 16)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setFill()
            let barWidth: CGFloat = 2.3
            let gap: CGFloat = 1.65
            let totalWidth = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * gap
            let startX = (size.width - totalWidth) / 2
            for (index, height) in heights.enumerated() {
                let x = startX + CGFloat(index) * (barWidth + gap)
                let rect = NSRect(x: x, y: (size.height - height) / 2, width: barWidth, height: height)
                NSBezierPath(roundedRect: rect, xRadius: barWidth / 2, yRadius: barWidth / 2).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Murmur"
        return image
    }

    // MARK: Menu

    func menuWillOpen(_ menu: NSMenu) {
        rebuildMenu()
    }

    private func rebuildMenu() {
        let menu = statusMenu
        statusMenuUILanguage = state.settings.uiLanguage
        menu.removeAllItems()

        // Context line
        let summary = NSMenuItem(title: menuSummary(), action: nil, keyEquivalent: "")
        summary.isEnabled = false
        summary.attributedTitle = NSAttributedString(
            string: menuSummary(),
            attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]
        )
        menu.addItem(summary)
        menu.addItem(.separator())

        switch state.activity {
        case .idle:
            addItem(L("开始听写"), #selector(toggleManualDictation), symbol: "mic.fill")
        case .recording:
            addItem(L("结束并转写"), #selector(finishFromMenu), symbol: "checkmark.circle")
            addItem(L("取消这次听写"), #selector(cancelFromMenu), symbol: "xmark.circle")
        case .transcribing:
            addItem(L("取消转写"), #selector(cancelFromMenu), symbol: "xmark.circle")
        }

        addItem(L("打开 Murmur…"), #selector(openMain), key: ",", symbol: "macwindow")
        addItem(L("历史记录"), #selector(openHistory), symbol: "clock.arrow.circlepath")
        addItem(L("设置…"), #selector(openPreferences), symbol: "slider.horizontal.3")

        menu.addItem(.separator())

        let engine = NSMenuItem(title: engineLine(), action: nil, keyEquivalent: "")
        engine.isEnabled = false
        engine.image = menuIcon("cpu")
        menu.addItem(engine)

        if state.activeModelInstalled {
            addItem(L("重新加载模型"), #selector(reloadModel), symbol: "arrow.clockwise", enabled: state.activity == .idle && !state.isEngineBusyLoading)
        }
        addItem(L("设置向导…"), #selector(openGuide), symbol: "questionmark.circle")

        menu.addItem(.separator())
        addItem(L("退出 Murmur"), #selector(quit), key: "q", symbol: "power")
    }

    private func menuSummary() -> String {
        switch state.activity {
        case .idle:
            return L("Murmur · 按住 {key} 说话", ["key": state.currentKeyGlyph])
        case .recording:
            return state.isManualRecording
                ? L("Murmur · 正在听写")
                : L("Murmur · 正在听写 · {time}", ["time": formatClock(state.elapsed)])
        case .transcribing:
            return L("Murmur · 正在本地转写…")
        }
    }

    private func engineLine() -> String {
        switch state.engineState {
        case .ready: return L("本地引擎：已就绪 · {model}", ["model": state.modelDisplayName])
        case .loading: return L("本地引擎：正在载入模型…")
        case .failed: return L("本地引擎：模型加载失败")
        case .stopped:
            return state.activeModelInstalled ? L("本地引擎：等待首次使用") : L("本地引擎：还没有模型")
        }
    }

    private func menuIcon(_ symbol: String) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        return NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
    }

    private func addItem(_ title: String,
                         _ action: Selector,
                         key: String = "",
                         symbol: String? = nil,
                         enabled: Bool = true) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.isEnabled = enabled
        if !key.isEmpty {
            item.keyEquivalentModifierMask = [.command]
        }
        if let symbol {
            item.image = menuIcon(symbol)
        }
        statusMenu.addItem(item)
    }

    // MARK: Menu actions

    @objc private func toggleManualDictation() {
        state.toggleManualDictation()
    }

    @objc private func finishFromMenu() {
        state.finishRecording()
    }

    @objc private func cancelFromMenu() {
        state.cancelDictation()
    }

    @objc private func openMain() {
        coordinator.showMain(tab: .overview)
    }

    @objc private func openHistory() {
        coordinator.showMain(tab: .history)
    }

    @objc private func openPreferences() {
        coordinator.showMain(tab: .preferences)
    }

    @objc private func openGuide() {
        state.beginOnboarding(step: 0)
    }

    @objc private func reloadModel() {
        state.reloadActiveModel()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
