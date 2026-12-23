import Foundation
import AVFoundation
import CoreMedia
import AudioToolbox

/// Input-only microphone capture (AVCaptureSession) → 16 kHz mono Float32 PCM
/// in memory. Unlike AVAudioEngine it has no implicit output/aggregate device,
/// which avoids silent failures when the system output is a Bluetooth headset.
final class AudioRecorder: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let lock = NSLock()
    private var samples: [Float] = []
    private var levelHandler: ((Double) -> Void)?
    private var limitHandler: (() -> Void)?
    private var lastLevelAt: CFTimeInterval = 0
    private var lastLevelComputeAt: CFTimeInterval = 0
    private var smoothedLevel: Double = 0
    private var reachedLimit = false
    private let maxSamples = 16_000 * 180
    private var session: AVCaptureSession?
    private var output: AVCaptureAudioDataOutput?
    private(set) var isRecording = false

    static let sampleRate: Double = 16_000
    /// One fresh level bar every 80 ms gives a ~2.24 s sweep across 28 bars.
    static let levelEmissionInterval: CFTimeInterval = 0.08

    /// Start capturing. `deviceUID == nil` uses the system default input.
    func start(deviceUID: String?,
               levelHandler: @escaping (Double) -> Void,
               limitHandler: @escaping () -> Void) throws {
        guard !isRecording else { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw MurmurError.microphoneDenied
        }

        let devices = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external],
            mediaType: .audio,
            position: .unspecified
        ).devices
        var device: AVCaptureDevice?
        if let deviceUID {
            device = devices.first(where: { $0.uniqueID == deviceUID })
        }
        if device == nil {
            device = AVCaptureDevice.default(for: .audio) ?? devices.first(where: { $0.isConnected })
        }
        guard let device else {
            throw MurmurError.microphoneUnavailable(L("没有可用的音频输入设备"))
        }

        let session = AVCaptureSession()
        session.beginConfiguration()
        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: device)
        } catch {
            throw MurmurError.microphoneUnavailable(error.localizedDescription)
        }
        guard session.canAddInput(input) else {
            throw MurmurError.microphoneUnavailable(L("无法接入“{name}”", ["name": device.localizedName]))
        }
        session.addInput(input)

        let output = AVCaptureAudioDataOutput()
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: Self.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false
        ]
        let captureQueue = DispatchQueue(label: "com.cyy.murmur.capture", qos: .userInteractive)
        output.setSampleBufferDelegate(self, queue: captureQueue)
        guard session.canAddOutput(output) else {
            throw MurmurError.microphoneUnavailable(L("无法接入音频输出采集"))
        }
        session.addOutput(output)
        session.commitConfiguration()

        lock.lock()
        samples.removeAll(keepingCapacity: true)
        self.levelHandler = levelHandler
        self.limitHandler = limitHandler
        lastLevelAt = 0
        lastLevelComputeAt = 0
        smoothedLevel = 0
        reachedLimit = false
        lock.unlock()

        self.session = session
        self.output = output
        session.startRunning()
        guard session.isRunning else {
            self.session = nil
            self.output = nil
            throw MurmurError.microphoneUnavailable(L("麦克风没有启动成功，请再试一次。"))
        }
        isRecording = true
    }

    /// Stops capture and returns all 16 kHz mono Float32 samples.
    func stop() -> [Float] {
        guard isRecording else { return [] }
        isRecording = false
        output?.setSampleBufferDelegate(nil, queue: nil)
        session?.stopRunning()
        session = nil
        output = nil

        lock.lock()
        let captured = samples
        samples.removeAll(keepingCapacity: false)
        levelHandler = nil
        limitHandler = nil
        lock.unlock()
        return captured
    }

    func cancel() {
        _ = stop()
    }

    /// Copy of the audio captured so far, safe to read while recording.
    /// Used by the capture watchdog to tell whether input buffers are arriving.
    func snapshotSamples() -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        return samples
    }

    // MARK: AVCaptureAudioDataOutputSampleBufferDelegate

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard CMSampleBufferGetNumSamples(sampleBuffer) > 0, CMSampleBufferDataIsReady(sampleBuffer) else { return }
        var block: CMBlockBuffer?
        var list = AudioBufferList()
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: &list,
            bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &block
        )
        guard status == noErr, list.mNumberBuffers >= 1 else { return }
        let first = list.mBuffers
        guard let raw = first.mData else { return }
        let frameCount = Int(first.mDataByteSize) / MemoryLayout<Float>.size
        guard frameCount > 0 else { return }
        let pointer = raw.assumingMemoryBound(to: Float.self)

        var sumSquares = 0.0
        for index in 0..<frameCount {
            let value = Double(pointer[index])
            sumSquares += value * value
        }
        let rms = sqrt(sumSquares / Double(frameCount))
        let dB = 20 * log10(max(rms, 0.00001))
        // Leave headroom above ordinary speech: the old -55…-20 dB mapping
        // saturated on loud syllables, flattening the listening waveform.
        let rawLevel = min(1.0, max(0.0, (dB + 55.0) / 43.0))

        let now = CFAbsoluteTimeGetCurrent()
        var shouldEmitLevel = false
        var shouldNotifyLimit = false
        var handler: ((Double) -> Void)?
        var emittedLevel = 0.0

        lock.lock()
        let dt = lastLevelComputeAt == 0 ? 0.02 : min(0.2, max(0.001, now - lastLevelComputeAt))
        lastLevelComputeAt = now
        // Fast attack, gentler release so the strip breathes instead of
        // jumping between RMS buckets.
        let tau = rawLevel > smoothedLevel ? 0.045 : 0.13
        smoothedLevel += (rawLevel - smoothedLevel) * (1 - exp(-dt / tau))
        emittedLevel = smoothedLevel
        if !reachedLimit {
            samples.append(contentsOf: UnsafeBufferPointer(start: pointer, count: frameCount))
            if samples.count >= maxSamples {
                reachedLimit = true
                shouldNotifyLimit = true
            }
        }
        if now - lastLevelAt >= Self.levelEmissionInterval {
            lastLevelAt = now
            shouldEmitLevel = true
            handler = levelHandler
        }
        let limitHandler = self.limitHandler
        lock.unlock()

        if shouldNotifyLimit, let limitHandler {
            DispatchQueue.main.async { limitHandler() }
        }
        if shouldEmitLevel, let handler {
            DispatchQueue.main.async { handler(emittedLevel) }
        }
    }

    /// Root-mean-square amplitude of a clip, used to reject accidental taps.
    static func rms(of samples: [Float]) -> Double {
        guard !samples.isEmpty else { return 0 }
        var sum = 0.0
        for sample in samples { sum += Double(sample) * Double(sample) }
        return sqrt(sum / Double(samples.count))
    }
}
