import AppKit
import ApplicationServices

/// Inserts text into whatever app is frontmost.
///
/// The automatic path is clipboard + ⌘V, which web/Electron/AppKit text controls
/// all handle through their normal paste event. Accessibility is used only to
/// check what currently has focus: if it is clearly a non-text control, we copy
/// the transcript instead of sending ⌘V into the wrong place.
enum TextInserter {
    struct ClipboardSnapshot {
        let items: [[NSPasteboard.PasteboardType: Data]]
    }

    static func snapshotClipboard() -> ClipboardSnapshot {
        let pasteboard = NSPasteboard.general
        var captured: [[NSPasteboard.PasteboardType: Data]] = []
        for item in pasteboard.pasteboardItems ?? [] {
            var values: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    values[type] = data
                }
            }
            if !values.isEmpty { captured.append(values) }
        }
        return ClipboardSnapshot(items: captured)
    }

    static func restoreClipboard(_ snapshot: ClipboardSnapshot) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard !snapshot.items.isEmpty else { return }
        let items: [NSPasteboardItem] = snapshot.items.map { values in
            let item = NSPasteboardItem()
            for (type, data) in values {
                item.setData(data, forType: type)
            }
            return item
        }
        pasteboard.writeObjects(items)
    }

    /// Returns what happened. The transcript text is never shown in the HUD by
    /// the caller: it belongs in the input field (or the clipboard).
    /// - Parameter targetPID: frontmost app when recording started.
    static func insert(text: String,
                       autoPaste: Bool,
                       restoreClipboard: Bool,
                       targetPID: pid_t?) -> TranscriptInsertMethod {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let sameTarget = targetPID != nil && frontPID == targetPID && frontPID != ownPID

        guard autoPaste, AXIsProcessTrusted(), sameTarget, let frontPID else {
            copyToClipboard(text)
            return autoPaste ? .copiedForManualPaste : .copiedOnly
        }

        // Only block the paste when Accessibility clearly shows a non-text
        // control (button, row, menu, etc.). If focus cannot be inspected, or
        // its role is ambiguous, let ⌘V try — that keeps custom web editors
        // working, which was the failure mode of writing AXSelectedText directly.
        if let focused = focusedElement(pid: frontPID), isClearlyNonTextElement(focused) {
            copyToClipboard(text)
            return .copiedForManualPaste
        }

        return pasteUsingClipboard(text: text, restoreClipboard: restoreClipboard)
    }

    static func copyToClipboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// If a large final correction sends hundreds of Backspaces before Cmd+V,
    /// the target editor can still be draining that key queue when a fixed
    /// 0.5 s clipboard-restore timer fires. It would then restore the old
    /// clipboard before Cmd+V is handled, so the paste uses stale contents.
    /// Keep our suffix on the pasteboard long enough for the burst to drain.
    static func clipboardRestoreDelay(backspaces: Int, pastedCharacters: Int) -> TimeInterval {
        min(4.5, 0.6 + Double(backspaces) * 0.012 + Double(pastedCharacters) * 0.003)
    }

    /// Used by live insertion to decide whether continuing to type at the caret
    /// is safe. Unknown/ambiguous controls return false so normal paste can
    /// still work in custom editors.
    static func focusedElementIsClearlyNonText(pid: pid_t) -> Bool {
        guard let focused = focusedElement(pid: pid) else { return false }
        return isClearlyNonTextElement(focused)
    }

    // MARK: - Focus inspection

    private static func focusedElement(pid: pid_t) -> AXUIElement? {
        // System-wide focus is not populated by every app (WKWebView/Electron
        // often return nil), so fall back to the application-level attribute.
        let systemWide = AXUIElementCreateSystemWide()
        if let focused = copyElement(systemWide, kAXFocusedUIElementAttribute as CFString) {
            return focused
        }
        let appElement = AXUIElementCreateApplication(pid)
        return copyElement(appElement, kAXFocusedUIElementAttribute as CFString)
    }

    private static func copyElement(_ element: AXUIElement, _ attribute: CFString) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let value else { return nil }
        return (value as! AXUIElement)
    }

    private static func stringAttribute(_ element: AXUIElement, _ attribute: CFString) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let value else { return nil }
        return value as? String
    }

    private static func isClearlyNonTextElement(_ element: AXUIElement) -> Bool {
        let role = stringAttribute(element, kAXRoleAttribute as CFString) ?? ""
        if role.isEmpty { return false }
        let nonTextRoles: Set<String> = [
            "AXButton", "AXCheckBox", "AXRadioButton", "AXSlider", "AXMenuItem", "AXMenu",
            "AXMenuBar", "AXMenuButton", "AXRow", "AXOutline", "AXTable", "AXScrollBar",
            "AXTabGroup", "AXToolbar", "AXWindow", "AXDockItem", "AXLink", "AXImage",
            "AXStaticText", "AXDisclosureTriangle", "AXPopUpButton"
        ]
        return nonTextRoles.contains(role)
    }

    // MARK: - Paste

    private static func pasteUsingClipboard(text: String,
                                            restoreClipboard: Bool) -> TranscriptInsertMethod {
        let pasteboard = NSPasteboard.general
        let previous = restoreClipboard ? snapshotClipboard() : nil

        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else { return .copiedOnly }
        let ourChangeCount = pasteboard.changeCount

        guard let source = CGEventSource(stateID: .combinedSessionState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false) else {
            return .copiedForManualPaste
        }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) {
            keyUp.post(tap: .cghidEventTap)
        }

        if let previous {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                // Restore only if our transcript is still what we put there.
                if NSPasteboard.general.changeCount == ourChangeCount {
                    Self.restoreClipboard(previous)
                }
            }
        }
        return .insertedIntoApp
    }
}
