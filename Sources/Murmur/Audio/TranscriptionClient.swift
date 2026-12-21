import Foundation

struct HelperMessage: Decodable {
    let id: String?
    let type: String?
    let ok: Bool?
    let error: String?
    let text: String?
    let rawText: String?
    let language: String?
    let backend: String?
    let device: String?
    let elapsedMs: Double?
    let modelPath: String?
    let committed: String?
    let tentative: String?
    let full: String?

    var isSuccess: Bool {
        ok ?? (type == "result" || type == "loaded" || type == "pong" ||
               type == "streamStarted" || type == "streamUpdate" || type == "streamFinal" || type == "streamCancelled")
    }
}

/// Long-lived bridge to the bundled Node/transcribe.cpp helper. Audio is sent
/// as 16 kHz mono Float32 PCM and transcribed entirely on this machine.
final class TranscriptionClient {
    var onUnexpectedExit: ((String) -> Void)?

    private var process: Process?
    private var stdinHandle: FileHandle?
    private var stdoutPipe: Pipe?
    private var stderrPipe: Pipe?
    private var readBuffer = Data()
    private var pending: [String: CheckedContinuation<HelperMessage, Error>] = [:]
    private var timeouts: [String: DispatchWorkItem] = [:]
    private var nextID = 0
    private var activeTranscriptionID: String?
    private var logHandle: FileHandle?
    private var stderrRemainder = Data()

    var isRunning: Bool { process?.isRunning == true }

    // MARK: Lifecycle

    func ensureStarted() throws {
        if let process, process.isRunning { return }
        guard FileManager.default.isExecutableFile(atPath: AppPaths.nodeBinary.path),
              FileManager.default.fileExists(atPath: AppPaths.helperScript.path) else {
            throw MurmurError.helperUnavailable
        }

        AppPaths.prepareDirectories()
        openLogHandle()

        let process = Process()
        process.executableURL = AppPaths.nodeBinary
        process.arguments = [AppPaths.helperScript.path]
        process.currentDirectoryURL = AppPaths.helperDirectory
        var environment = ProcessInfo.processInfo.environment
        environment["NODE_NO_WARNINGS"] = "1"
        environment["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment = environment

        let inputPipe = Pipe()
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        outputPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            DispatchQueue.main.async { self?.consumeStdout(data) }
        }
        errorPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            DispatchQueue.main.async { self?.appendLog(data) }
        }
        process.terminationHandler = { [weak self] finished in
            let status = finished.terminationStatus
            DispatchQueue.main.async { self?.processDidExit(status: status) }
        }

        readBuffer.removeAll(keepingCapacity: true)
        do {
            try process.run()
        } catch {
            throw MurmurError.helperUnavailable
        }

        self.process = process
        stdinHandle = inputPipe.fileHandleForWriting
        stdoutPipe = outputPipe
        stderrPipe = errorPipe
    }

    func stop() {
        for (id, continuation) in pending {
            timeouts.removeValue(forKey: id)?.cancel()
            continuation.resume(throwing: MurmurError.cancelled)
        }
        pending.removeAll()
        timeouts.removeAll()
        activeTranscriptionID = nil

        stdoutPipe?.fileHandleForReading.readabilityHandler = nil
        stderrPipe?.fileHandleForReading.readabilityHandler = nil
        if let process, process.isRunning {
            process.terminationHandler = nil
            try? stdinHandle?.write(contentsOf: Data("{\"cmd\":\"shutdown\"}\n".utf8))
            process.terminate()
        }
        process = nil
        stdinHandle = nil
        stdoutPipe = nil
        stderrPipe = nil
    }

    // MARK: Commands

    func loadModel(atPath path: String) async throws -> HelperMessage {
        try ensureStarted()
        let message = try await request(
            payload: ["cmd": "load", "modelPath": path],
            timeout: 180
        )
        guard message.isSuccess else {
            throw MurmurError.helperFailed(Self.friendlyError(message.error))
        }
        return message
    }

    func transcribe(samples: [Float], language: String) async throws -> HelperMessage {
        try ensureStarted()

        let pcmData = samples.withUnsafeBufferPointer { buffer in
            Data(buffer: buffer)
        }
        let base64 = pcmData.base64EncodedString()
        let id = makeID()
        activeTranscriptionID = id
        defer {
            if activeTranscriptionID == id { activeTranscriptionID = nil }
        }

        let message = try await request(
            payload: ["cmd": "transcribe", "pcm": base64, "language": language],
            timeout: 150,
            explicitID: id
        )
        guard message.isSuccess else {
            throw MurmurError.helperFailed(Self.friendlyError(message.error))
        }
        return message
    }

    /// Ask the helper to abort whatever transcription is in flight. The pending
    /// async call resumes with an aborted error which callers can ignore.
    func cancelTranscription() {
        try? stdinHandle?.write(contentsOf: Data("{\"cmd\":\"cancel\"}\n".utf8))
    }

    // MARK: Live draft stream

    func startDraftStream(modelPath: String, language: String) async throws -> HelperMessage {
        try ensureStarted()
        let message = try await request(
            payload: ["cmd": "streamStart", "modelPath": modelPath, "language": language],
            timeout: 180
        )
        guard message.isSuccess else {
            throw MurmurError.helperFailed(Self.friendlyError(message.error))
        }
        return message
    }

    func feedDraftStream(samples: [Float]) async throws -> HelperMessage {
        try ensureStarted()
        let pcmData = samples.withUnsafeBufferPointer { Data(buffer: $0) }
        let message = try await request(
            payload: ["cmd": "streamAudio", "pcm": pcmData.base64EncodedString()],
            timeout: 30
        )
        guard message.isSuccess else {
            throw MurmurError.helperFailed(Self.friendlyError(message.error))
        }
        return message
    }

    func finishDraftStream() async throws -> HelperMessage {
        try ensureStarted()
        let message = try await request(payload: ["cmd": "streamFinish"], timeout: 30)
        guard message.isSuccess else {
            throw MurmurError.helperFailed(Self.friendlyError(message.error))
        }
        return message
    }

    /// Queued cancel for a draft stream. Does not abort the final Qwen request.
    func cancelDraftStream() {
        try? stdinHandle?.write(contentsOf: Data("{\"cmd\":\"streamCancel\"}\n".utf8))
    }

    // MARK: Request plumbing

    private func makeID() -> String {
        nextID += 1
        return "r\(nextID)"
    }

    private func request(payload: [String: Any],
                         timeout: TimeInterval,
                         explicitID: String? = nil) async throws -> HelperMessage {
        let id = explicitID ?? makeID()
        var body = payload
        body["id"] = id
        guard JSONSerialization.isValidJSONObject(body),
              let data = try? JSONSerialization.data(withJSONObject: body) else {
            throw MurmurError.helperUnavailable
        }
        var line = data
        line.append(0x0A)

        return try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            let work = DispatchWorkItem { [weak self] in
                self?.finish(id: id, with: .failure(MurmurError.helperTimeout))
            }
            timeouts[id] = work
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)

            guard let stdinHandle else {
                finish(id: id, with: .failure(MurmurError.helperUnavailable))
                return
            }
            do {
                try stdinHandle.write(contentsOf: line)
            } catch {
                finish(id: id, with: .failure(MurmurError.helperUnavailable))
            }
        }
    }

    private func finish(id: String, with result: Result<HelperMessage, Error>) {
        guard let continuation = pending.removeValue(forKey: id) else { return }
        timeouts.removeValue(forKey: id)?.cancel()
        switch result {
        case .success(let message):
            continuation.resume(returning: message)
        case .failure(let error):
            continuation.resume(throwing: error)
        }
    }

    private func consumeStdout(_ data: Data) {
        if data.isEmpty {
            stdoutPipe?.fileHandleForReading.readabilityHandler = nil
            return
        }
        readBuffer.append(data)
        while let newline = readBuffer.firstIndex(of: 0x0A) {
            let lineData = readBuffer.subdata(in: readBuffer.startIndex..<newline)
            readBuffer.removeSubrange(readBuffer.startIndex...newline)
            guard !lineData.isEmpty else { continue }
            guard let message = try? JSONDecoder().decode(HelperMessage.self, from: lineData) else {
                appendLog(Data("[unparsed helper output] ".utf8) + lineData + Data("\n".utf8))
                continue
            }
            guard let id = message.id else {
                if message.type == "error" {
                    appendLog(Data("[helper error] ".utf8) + lineData + Data("\n".utf8))
                }
                continue
            }
            if message.isSuccess {
                finish(id: id, with: .success(message))
            } else {
                finish(id: id, with: .failure(MurmurError.helperFailed(Self.friendlyError(message.error))))
            }
        }
    }

    private func processDidExit(status: Int32) {
        guard process != nil else { return }
        stdoutPipe?.fileHandleForReading.readabilityHandler = nil
        stderrPipe?.fileHandleForReading.readabilityHandler = nil
        stderrPipe = nil
        stdoutPipe = nil
        stdinHandle = nil
        process = nil
        activeTranscriptionID = nil

        for (id, continuation) in pending {
            timeouts.removeValue(forKey: id)?.cancel()
            continuation.resume(throwing: MurmurError.helperUnavailable)
        }
        pending.removeAll()
        timeouts.removeAll()
        appendLog(Data("[helper exited with status \(status)]\n".utf8))
        onUnexpectedExit?(L("本地转写引擎意外退出了，请再试一次。"))
    }

    private func openLogHandle() {
        guard logHandle == nil else { return }
        let url = AppPaths.logsDirectory.appendingPathComponent("helper.log")
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(atPath: url.path, contents: nil)
        }
        if let handle = try? FileHandle(forWritingTo: url) {
            _ = try? handle.seekToEnd()
            logHandle = handle
            if let attributes = try? fm.attributesOfItem(atPath: url.path),
               let size = attributes[.size] as? NSNumber, size.intValue > 4_000_000 {
                try? handle.truncate(atOffset: 0)
            }
        }
    }

    private func appendLog(_ data: Data) {
        guard !data.isEmpty else { return }
        if logHandle == nil { openLogHandle() }
        guard let logHandle else { return }
        stderrRemainder.append(data)
        // Keep the file readable and bounded; append raw data as it arrives.
        try? logHandle.write(contentsOf: data)
        if stderrRemainder.count > 256 * 1024 {
            stderrRemainder.removeAll(keepingCapacity: true)
        }
    }

    static func friendlyError(_ raw: String?) -> String {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return L("本地转写引擎返回了未知错误。")
        }
        let lower = raw.lowercased()
        if lower.contains("abort") { return L("已取消这次听写。") }
        if lower.contains("no model is loaded") { return L("模型还没有准备好，请稍等片刻再试。") }
        if lower.contains("no such file") || lower.contains("model file") || lower.contains("failed to load") {
            return L("模型文件无法读取，请在「模型」里重新下载。")
        }
        if lower.contains("out of memory") || lower.contains("alloc") {
            return L("内存不足，无法加载这个模型。可以换一个更小的模型。")
        }
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.count > 220 ? String(cleaned.prefix(220)) + "…" : cleaned
    }
}
