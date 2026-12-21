import AppKit
import ApplicationServices

/// Writes and corrects live dictation text at the caret.
/// Updates replace only the divergent suffix; the clipboard is snapshotted
/// once per session and restored when the target still contains our last
/// paste. Focus leaving the target stops the writer and lets the caller copy
/// the final text instead.
@MainActor
final class LiveTextWriter {
    private var originalClipboard: TextInserter.ClipboardSnapshot?
    private var didTakeSnapshot = false
    private var lastClipboardChangeCount = -1
    private var restoreDelay: TimeInterval = 0.5
    private(set) var insertedText = ""
    private(set) var abandoned = false

    var hasInsertedText: Bool { !insertedText.isEmpty }

    func beginSession() {
        insertedText = ""
        abandoned = false
        didTakeSnapshot = false
        originalClipboard = nil
        lastClipboardChangeCount = -1
        restoreDelay = 0.5
    }

    func markAbandoned() {
        abandoned = true
    }

    /// True when the same app still has focus and the focused control does not
    /// look like a button, row or menu.
    func canContinue(targetPID: pid_t?) -> Bool {
        guard let targetPID else { return false }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard AXIsProcessTrusted(),
              targetPID != ownPID,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID else {
            return false
        }
        return !TextInserter.focusedElementIsClearlyNonText(pid: targetPID)
    }

    /// Replace what we previously inserted with `newText`.
    /// Returns false if the destination changed or writing was not possible.
    @discardableResult
    func replace(with newText: String, targetPID: pid_t?) -> Bool {
        guard !abandoned, canContinue(targetPID: targetPID) else {
            abandoned = true
            return false
        }
        guard newText != insertedText else { return true }

        let old = Array(insertedText)
        let new = Array(newText)
        var common = 0
        while common < old.count, common < new.count, old[common] == new[common] {
            common += 1
        }

        let deleteCount = old.count - common
        if deleteCount > 0 {
            postBackspaces(deleteCount)
        }

        let suffix = String(new[common...])
        restoreDelay = TextInserter.clipboardRestoreDelay(
            backspaces: deleteCount,
            pastedCharacters: suffix.count
        )
        if !suffix.isEmpty {
            guard writeClipboard(suffix) else {
                abandoned = true
                return false
            }
            postPasteKeystroke()
        }
        if deleteCount >= 40 {
            NSLog("Murmur: live final correction backspaces=\(deleteCount) suffix=\(suffix.count) restoreDelay=\(String(format: "%.2f", restoreDelay))s")
        }
        insertedText = newText
        return true
    }

    /// Remove the live text we wrote. Used when the user presses Esc or when
    /// the take fails before a final transcript exists.
    @discardableResult
    func removeInsertedText(targetPID: pid_t?) -> Bool {
        guard !insertedText.isEmpty else { return true }
        guard !abandoned, canContinue(targetPID: targetPID) else {
            abandoned = true
            insertedText = ""
            return false
        }
        let count = insertedText.count
        postBackspaces(count)
        restoreDelay = TextInserter.clipboardRestoreDelay(backspaces: count, pastedCharacters: 0)
        insertedText = ""
        return true
    }

    /// Finish the session and asynchronously restore the user's clipboard if it
    /// still contains what we last put there. Pass false when the caller has
    /// deliberately copied the final transcript to the clipboard.
    func endSession(restoreClipboard: Bool) {
        guard didTakeSnapshot, let original = originalClipboard else {
            didTakeSnapshot = false
            originalClipboard = nil
            lastClipboardChangeCount = -1
            return
        }
        let changeCount = lastClipboardChangeCount
        if restoreClipboard, changeCount >= 0 {
            let delay = restoreDelay
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                if NSPasteboard.general.changeCount == changeCount {
                    TextInserter.restoreClipboard(original)
                }
            }
        }
        didTakeSnapshot = false
        originalClipboard = nil
        lastClipboardChangeCount = -1
    }

    // MARK: - Clipboard and key events

    private func takeSnapshotIfNeeded() {
        guard !didTakeSnapshot else { return }
        originalClipboard = TextInserter.snapshotClipboard()
        didTakeSnapshot = true
    }

    private func writeClipboard(_ text: String) -> Bool {
        takeSnapshotIfNeeded()
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let wrote = pasteboard.setString(text, forType: .string)
        if wrote { lastClipboardChangeCount = pasteboard.changeCount }
        return wrote
    }

    private func postBackspaces(_ count: Int) {
        guard count > 0, let source = CGEventSource(stateID: .combinedSessionState) else { return }
        for _ in 0..<count {
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: 51, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: 51, keyDown: false) else { break }
            // A previous Cmd+V can leave Command in the combined source's
            // modifier flags. Without clearing it here, Backspace becomes
            // Cmd+Backspace and deletes the whole line.
            down.flags = []
            up.flags = []
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
    }

    private func postPasteKeystroke() {
        guard let source = CGEventSource(stateID: .combinedSessionState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false) else { return }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) {
            up.post(tap: .cghidEventTap)
        }
    }
}
