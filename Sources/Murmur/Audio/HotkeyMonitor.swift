import Foundation
import CoreGraphics
import ApplicationServices

/// A session-level CGEventTap that watches one physical hold key and Escape.
/// Creating the tap requires the app to be trusted for Accessibility.
final class HotkeyMonitor {
    enum Event {
        case pressed
        case released
        case escape
        case handsFreeToggle
        case cancelledByChord
    }

    var onEvent: ((Event) -> Void)?
    var captureEscape = false

    private(set) var key: HoldKey = AppSettings.defaultHoldKey
    private(set) var handsFreeShortcut: HandsFreeShortcut = AppSettings.defaultHandsFreeShortcut
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var keyIsDown = false
    private var chordLatched = false
    private var consumedSpaceChord = false

    var isRunning: Bool { eventTap != nil }

    func configure(key: HoldKey) {
        if key != self.key {
            keyIsDown = false
            chordLatched = false
            self.key = key
        }
    }

    func configure(handsFree shortcut: HandsFreeShortcut) {
        if shortcut != handsFreeShortcut {
            consumedSpaceChord = false
            handsFreeShortcut = shortcut
        }
    }

    @discardableResult
    func start() -> Bool {
        if eventTap != nil { return true }
        guard AXIsProcessTrusted() else { return false }

        let mask: CGEventMask =
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.tapDisabledByTimeout.rawValue) |
            (1 << CGEventType.tapDisabledByUserInput.rawValue)

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: murmurHotkeyCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return false
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            return false
        }

        eventTap = tap
        runLoopSource = source
        keyIsDown = false
        chordLatched = false
        consumedSpaceChord = false
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        runLoopSource = nil
        eventTap = nil
        keyIsDown = false
        chordLatched = false
        consumedSpaceChord = false
    }

    // Internal so `--self-test` can drive the state machine without a tap.
    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let passThrough = Unmanaged.passUnretained(event)
        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            consumedSpaceChord = false
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return passThrough
        }

        switch type {
        case .flagsChanged:
            if key == .option {
                if key.keyCodes.contains(keyCode) {
                    let down = event.flags.contains(.maskAlternate)
                    if down != keyIsDown {
                        keyIsDown = down
                        if down {
                            if hasOtherHeldModifiers(event.flags) {
                                chordLatched = true
                            } else {
                                chordLatched = false
                                onEvent?(.pressed)
                            }
                        } else {
                            let wasChord = chordLatched
                            chordLatched = false
                            if !wasChord { onEvent?(.released) }
                        }
                    }
                    return passThrough
                }

                // Any other modifier while an Option key is held makes this
                // a system shortcut. Pass it through and abandon the hold.
                if keyIsDown && !chordLatched {
                    chordLatched = true
                    onEvent?(.cancelledByChord)
                }
                return passThrough
            }

            guard key.isModifier, key.keyCodes.contains(keyCode) else { return passThrough }
            let down = modifierIsPressed(event.flags)
            if down != keyIsDown {
                keyIsDown = down
                onEvent?(down ? .pressed : .released)
            }
            return passThrough

        case .keyDown:
            if keyCode == 49, isHandsFreeChord(event.flags) || consumedSpaceChord {
                if !consumedSpaceChord {
                    consumedSpaceChord = true
                    let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                    if !isRepeat { onEvent?(.handsFreeToggle) }
                }
                // Swallow both the chord and its Space auto-repeats; otherwise
                // Option+Space would also insert a non-breaking space.
                return nil
            }
            if key == .option, keyIsDown {
                if !chordLatched {
                    chordLatched = true
                    onEvent?(.cancelledByChord)
                }
                // Let the shortcut reach its system or app target unchanged.
                return passThrough
            }

            if keyCode == 53, captureEscape {
                let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                if !isRepeat { onEvent?(.escape) }
                return nil
            }
            if !key.isModifier, key.keyCodes.contains(keyCode) {
                let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                if !isRepeat, !keyIsDown {
                    keyIsDown = true
                    onEvent?(.pressed)
                }
                // Swallow the configured function key so it does not trigger the
                // system action (e.g. Dictation or media keys) while dictating.
                return nil
            }
            return passThrough

        case .keyUp:
            if keyCode == 49, consumedSpaceChord {
                consumedSpaceChord = false
                return nil
            }
            if !key.isModifier, key.keyCodes.contains(keyCode) {
                if keyIsDown {
                    keyIsDown = false
                    onEvent?(.released)
                }
                return nil
            }
            return passThrough

        default:
            return passThrough
        }
    }

    private func modifierIsPressed(_ flags: CGEventFlags) -> Bool {
        switch key {
        case .fn:
            return flags.contains(.maskSecondaryFn)
        case .option:
            return flags.contains(.maskAlternate)
        case .rightCommand:
            return flags.contains(.maskCommand)
        case .f5:
            return false
        }
    }

    private func hasOtherHeldModifiers(_ flags: CGEventFlags) -> Bool {
        let chordModifiers: CGEventFlags = [
            .maskShift, .maskControl, .maskCommand, .maskSecondaryFn
        ]
        return !flags.intersection(chordModifiers).isEmpty
    }

    private func isHandsFreeChord(_ flags: CGEventFlags) -> Bool {
        let relevant = flags.intersection([.maskAlternate, .maskControl, .maskCommand, .maskShift])
        switch handsFreeShortcut {
        case .optionSpace: return relevant == .maskAlternate
        case .controlSpace: return relevant == .maskControl
        case .controlShiftSpace: return relevant == [.maskControl, .maskShift]
        case .off: return false
        }
    }
}

private func murmurHotkeyCallback(proxy: CGEventTapProxy,
                                  type: CGEventType,
                                  event: CGEvent,
                                  refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let monitor = Unmanaged<HotkeyMonitor>.fromOpaque(refcon).takeUnretainedValue()
    return monitor.handle(type: type, event: event)
}
