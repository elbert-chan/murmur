import Foundation
import CoreAudio
import CoreGraphics

struct AudioDeviceInfo: Identifiable, Hashable {
    let uid: String
    let name: String
    let deviceID: AudioDeviceID
    let isDefault: Bool
    let isBuiltIn: Bool
    let isBluetooth: Bool
    var id: String { uid }
}

struct MicrophonePlan: Equatable {
    let uid: String?
    let preferredBuiltInOverBluetooth: Bool
    let switchedFromUnavailableBuiltIn: Bool
    let hasUsableMic: Bool
}

enum AudioDevices {
    static let builtInMicrophoneUID = "BuiltInMicrophoneDevice"

    /// The built-in microphone is physically disabled in clamshell mode. The
    /// CoreAudio device can still be listed, and AVFoundation can even start a
    /// capture session for it, but no sample buffers arrive — so check whether
    /// a built-in display is online before choosing it.
    static func hasOnlineBuiltInDisplay() -> Bool {
        // QA-only override so the closed-lid selection path can be exercised
        // without physically closing the MacBook lid.
        if ProcessInfo.processInfo.environment["MURMUR_QA_LID_CLOSED"] == "1" { return false }
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return false }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else { return false }
        return displays.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) != 0 }
    }

    /// Choose the input device for a new recording.
    ///
    /// - A saved choice is respected, except a saved built-in mic while the lid
    ///   is closed: it can only fail silently there, so use the system default
    ///   (or another connected headset mic).
    /// - Without a saved choice, keep the existing "built-in over Bluetooth"
    ///   preference only while the built-in display is online. With the lid
    ///   closed, use the system default headset mic.
    /// - For wired or USB microphones, resolve the CoreAudio default UID
    ///   explicitly instead of relying on AVFoundation's default device.
    static func planMicrophone(savedUID: String?,
                               devices: [AudioDeviceInfo],
                               builtInDisplayOnline: Bool) -> MicrophonePlan {
        let systemDefault = devices.first(where: { $0.isDefault })
        let internalMic = devices.first(where: { $0.uid == builtInMicrophoneUID })
        let otherHeadsetMic = devices.first(where: { $0.uid != builtInMicrophoneUID && $0.isBluetooth })

        func fallbackFromBuiltIn() -> MicrophonePlan {
            if let systemDefault, systemDefault.uid != builtInMicrophoneUID {
                return MicrophonePlan(uid: systemDefault.uid,
                                      preferredBuiltInOverBluetooth: false,
                                      switchedFromUnavailableBuiltIn: true,
                                      hasUsableMic: true)
            }
            if let otherHeadsetMic {
                return MicrophonePlan(uid: otherHeadsetMic.uid,
                                      preferredBuiltInOverBluetooth: false,
                                      switchedFromUnavailableBuiltIn: true,
                                      hasUsableMic: true)
            }
            return MicrophonePlan(uid: nil,
                                  preferredBuiltInOverBluetooth: false,
                                  switchedFromUnavailableBuiltIn: false,
                                  hasUsableMic: false)
        }

        if let savedUID, let selected = devices.first(where: { $0.uid == savedUID }) {
            if selected.uid == builtInMicrophoneUID, !builtInDisplayOnline {
                return fallbackFromBuiltIn()
            }
            return MicrophonePlan(uid: selected.uid,
                                  preferredBuiltInOverBluetooth: false,
                                  switchedFromUnavailableBuiltIn: false,
                                  hasUsableMic: true)
        }

        if let systemDefault {
            if systemDefault.uid == builtInMicrophoneUID, !builtInDisplayOnline {
                return fallbackFromBuiltIn()
            }
            if systemDefault.isBluetooth, builtInDisplayOnline, let internalMic {
                return MicrophonePlan(uid: internalMic.uid,
                                      preferredBuiltInOverBluetooth: true,
                                      switchedFromUnavailableBuiltIn: false,
                                      hasUsableMic: true)
            }
            return MicrophonePlan(uid: systemDefault.uid,
                                  preferredBuiltInOverBluetooth: false,
                                  switchedFromUnavailableBuiltIn: false,
                                  hasUsableMic: true)
        }

        if builtInDisplayOnline, let internalMic {
            return MicrophonePlan(uid: internalMic.uid,
                                  preferredBuiltInOverBluetooth: false,
                                  switchedFromUnavailableBuiltIn: false,
                                  hasUsableMic: true)
        }
        if let otherHeadsetMic {
            return MicrophonePlan(uid: otherHeadsetMic.uid,
                                  preferredBuiltInOverBluetooth: false,
                                  switchedFromUnavailableBuiltIn: false,
                                  hasUsableMic: true)
        }
        return MicrophonePlan(uid: nil,
                              preferredBuiltInOverBluetooth: false,
                              switchedFromUnavailableBuiltIn: false,
                              hasUsableMic: false)
    }

    static func inputDevices() -> [AudioDeviceInfo] {
        let defaultID = defaultInputDeviceID()
        let allIDs = allDeviceIDs()

        let devices: [AudioDeviceInfo] = allIDs.compactMap { deviceID in
            guard inputChannelCount(deviceID) > 0 else { return nil }
            let name = stringProperty(deviceID, selector: kAudioObjectPropertyName) ?? L("未命名麦克风")
            let uid = stringProperty(deviceID, selector: kAudioDevicePropertyDeviceUID) ?? "device-\(deviceID)"
            let transport = uint32Property(deviceID, selector: kAudioDevicePropertyTransportType)
            let bluetooth = transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
            return AudioDeviceInfo(
                uid: uid,
                name: name,
                deviceID: deviceID,
                isDefault: deviceID == defaultID,
                isBuiltIn: transport == kAudioDeviceTransportTypeBuiltIn,
                isBluetooth: bluetooth
            )
        }

        let sorted = devices.sorted { a, b in
            if a.isDefault != b.isDefault { return a.isDefault }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
        return sorted
    }

    private static func allDeviceIDs() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else {
            return []
        }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        guard count > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else {
            return []
        }
        return ids
    }

    private static func defaultInputDeviceID() -> AudioDeviceID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID) == noErr else {
            return 0
        }
        return deviceID
    }

    private static func inputChannelCount(_ deviceID: AudioDeviceID) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr, size > 0 else {
            return 0
        }
        let raw = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, raw) == noErr else {
            return 0
        }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func stringProperty(_ deviceID: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value)
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private static func uint32Property(_ deviceID: AudioDeviceID, selector: AudioObjectPropertySelector) -> UInt32 {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value)
        return status == noErr ? value : 0
    }
}
