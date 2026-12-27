import Foundation
import CryptoKit

/// Downloads catalog models with multi-connection HTTP Range requests, keeps
/// resumable part files, verifies the exact SHA-256, then atomically installs.
/// Models live in Application Support/Murmur/Models and are never uploaded.
@MainActor
final class ModelStore: ObservableObject {
    @Published private(set) var installedIDs: Set<String> = []
    @Published private(set) var states: [String: ModelDownloadState] = [:]
    @Published private(set) var activeDownloads: Set<String> = []

    var onModelInstalled: ((String) -> Void)?

    private var tasks: [String: Task<Void, Never>] = [:]
    private let fileManager = FileManager.default

    init() {
        refreshInstalled()
    }

    // MARK: Queries

    func isInstalled(_ id: String) -> Bool { installedIDs.contains(id) }

    func state(for id: String) -> ModelDownloadState {
        states[id] ?? .idle
    }

    func localURL(for model: CatalogModel) -> URL {
        AppPaths.modelURL(for: model)
    }

    func refreshInstalled() {
        var found = Set<String>()
        for model in ModelCatalog.all {
            guard Self.fileSize(at: AppPaths.modelURL(for: model)) == model.sizeBytes else { continue }
            found.insert(model.id)
        }
        if found != installedIDs { installedIDs = found }
    }

    func localPathIfInstalled(_ id: String) -> String? {
        guard let model = ModelCatalog.model(for: id), isInstalled(id) else { return nil }
        return AppPaths.modelURL(for: model).path
    }

    func allocatedStorageBytes() -> Int64 {
        var total: Int64 = 0
        for model in ModelCatalog.all where isInstalled(model.id) {
            total += model.sizeBytes
        }
        return total
    }

    /// The Nemotron live-draft model was removed in 0.2.0, and the 2.19 GB
    /// Qwen3-ASR 1.7B was removed when the catalog was capped at 2 GB. On
    /// upgrade, delete their leftover GGUFs, assembly files and partial
    /// downloads so retired models do not stay orphaned in Application Support.
    /// Returns bytes freed, or nil when there was nothing to clean.
    @discardableResult
    func removeRetiredModelArtifacts() -> Int64? {
        let retiredFilenames = [
            "nemotron-3.5-asr-streaming-0.6b-Q8_0.gguf",
            "Qwen3-ASR-1.7B-Q8_0.gguf",
        ]
        let base = AppPaths.modelsDirectory
        guard let items = try? fileManager.contentsOfDirectory(
            at: base,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return nil }
        var freed: Int64 = 0
        var removedAny = false
        for url in items {
            let name = url.lastPathComponent
            let isRetired = retiredFilenames.contains { filename in
                name == filename || name.hasPrefix(filename + ".")
            }
            guard isRetired else { continue }
            freed += Self.fileSize(at: url)
            try? fileManager.removeItem(at: url)
            removedAny = true
        }
        return removedAny ? freed : nil
    }

    // MARK: Download control

    func download(model: CatalogModel, preferMirror: Bool) {
        guard !isInstalled(model.id), tasks[model.id] == nil else { return }
        let primary = ModelCatalog.downloadURL(for: model, mirror: preferMirror)
        let fallback = ModelCatalog.downloadURL(for: model, mirror: !preferMirror)
        let urls = [primary, fallback]

        states[model.id] = .downloading(progress: 0, received: 0, total: model.sizeBytes)
        activeDownloads.insert(model.id)

        let task = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.performDownload(model: model, urls: urls)
                try Task.checkCancellation()
                await MainActor.run {
                    self.tasks[model.id] = nil
                    self.activeDownloads.remove(model.id)
                    self.states[model.id] = .idle
                    self.refreshInstalled()
                    if self.isInstalled(model.id) {
                        self.onModelInstalled?(model.id)
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.tasks[model.id] = nil
                    self.activeDownloads.remove(model.id)
                    self.states[model.id] = .idle
                }
            } catch {
                await MainActor.run {
                    self.tasks[model.id] = nil
                    self.activeDownloads.remove(model.id)
                    self.states[model.id] = .error(Self.describe(error))
                }
            }
        }
        tasks[model.id] = task
    }

    func cancelDownload(id: String) {
        tasks[id]?.cancel()
    }

    func retry(model: CatalogModel, preferMirror: Bool) {
        guard tasks[model.id] == nil else { return }
        states[model.id] = .idle
        download(model: model, preferMirror: preferMirror)
    }

    func clearError(id: String) {
        if case .error = states[id] { states[id] = .idle }
    }

    /// Removes an installed, inactive model. In-flight downloads cannot be removed.
    func remove(model: CatalogModel) {
        guard tasks[model.id] == nil else { return }
        let fm = fileManager
        let finalURL = AppPaths.modelURL(for: model)
        try? fm.removeItem(at: finalURL)
        Self.removeParts(for: model)
        states[model.id] = .idle
        installedIDs.remove(model.id)
        refreshInstalled()
    }

    // MARK: Implementation

    private func performDownload(model: CatalogModel, urls: [URL]) async throws {
        try fileManager.createDirectory(at: AppPaths.modelsDirectory, withIntermediateDirectories: true)
        let partCount = model.sizeBytes > 400_000_000 ? 6 : 4
        let parts = Self.partLayout(totalBytes: model.sizeBytes, count: partCount)
        let partURLs = (0..<partCount).map { Self.partURL(for: model, index: $0) }

        // Remove stale assembly fragments from an earlier interrupted attempt.
        let assemblingURL = AppPaths.modelURL(for: model).appendingPathExtension("assembling")
        try? fileManager.removeItem(at: assemblingURL)

        let progressTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let received = partURLs.reduce(Int64(0)) { sum, url in
                    sum + min(Self.fileSize(at: url), model.sizeBytes)
                }
                self?.states[model.id] = .downloading(
                    progress: min(1, Double(received) / Double(model.sizeBytes)),
                    received: min(received, model.sizeBytes),
                    total: model.sizeBytes
                )
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        }
        defer { progressTask.cancel() }

        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                for index in 0..<partCount {
                    let part = parts[index]
                    let partURL = partURLs[index]
                    group.addTask {
                        try await Self.downloadPart(
                            partURL: partURL,
                            originalStart: part.start,
                            length: part.length,
                            urls: urls
                        )
                    }
                }
                try await group.waitForAll()
            }
        } catch {
            progressTask.cancel()
            throw error
        }
        progressTask.cancel()
        try Task.checkCancellation()

        states[model.id] = .verifying(progress: 1.0)
        let finalURL = AppPaths.modelURL(for: model)
        try? fileManager.removeItem(at: assemblingURL)

        fileManager.createFile(atPath: assemblingURL.path, contents: nil)
        let output = try FileHandle(forWritingTo: assemblingURL)
        defer { try? output.close() }
        for partURL in partURLs {
            let input = try FileHandle(forReadingFrom: partURL)
            while true {
                try Task.checkCancellation()
                let data = try input.read(upToCount: 4 * 1024 * 1024) ?? Data()
                if data.isEmpty { break }
                try output.write(contentsOf: data)
            }
            try input.close()
        }
        try output.synchronize()
        try output.close()

        let digest = try Self.sha256(of: assemblingURL)
        guard digest == model.sha256 else {
            try? fileManager.removeItem(at: assemblingURL)
            for url in partURLs { try? fileManager.removeItem(at: url) }
            throw MurmurError.checksumMismatch
        }

        if fileManager.fileExists(atPath: finalURL.path) {
            try fileManager.removeItem(at: finalURL)
        }
        try fileManager.moveItem(at: assemblingURL, to: finalURL)
        for url in partURLs { try? fileManager.removeItem(at: url) }
    }

    private static func partLayout(totalBytes: Int64, count: Int) -> [(start: Int64, length: Int64)] {
        let base = totalBytes / Int64(count)
        let remainder = totalBytes % Int64(count)
        var start: Int64 = 0
        var layout: [(start: Int64, length: Int64)] = []
        for index in 0..<count {
            let length = base + (Int64(index) < remainder ? 1 : 0)
            layout.append((start, length))
            start += length
        }
        return layout
    }

    private static func partURL(for model: CatalogModel, index: Int) -> URL {
        AppPaths.modelURL(for: model).appendingPathExtension("part\(index)")
    }

    private static func removeParts(for model: CatalogModel) {
        let fm = FileManager.default
        for index in 0..<8 {
            try? fm.removeItem(at: partURL(for: model, index: index))
        }
        try? fm.removeItem(at: AppPaths.modelURL(for: model).appendingPathExtension("assembling"))
    }

    private nonisolated static func downloadPart(partURL: URL,
                                                 originalStart: Int64,
                                                 length: Int64,
                                                 urls: [URL]) async throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: partURL.path) {
            fm.createFile(atPath: partURL.path, contents: nil)
        }
        let file = try FileHandle(forWritingTo: partURL)
        defer { try? file.close() }
        try file.seekToEnd()
        var written = fileSize(at: partURL)
        if written >= length { return }

        let chunkSize: Int64 = 8 * 1024 * 1024
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        var failureCount = 0

        while written < length {
            try Task.checkCancellation()
            let remaining = length - written
            let requestLength = min(chunkSize, remaining)
            let rangeStart = originalStart + written
            let rangeEnd = rangeStart + requestLength - 1
            var succeeded = false
            var lastError: Error?

            for offset in 0..<urls.count {
                try Task.checkCancellation()
                let url = urls[(failureCount + offset) % urls.count]
                var request = URLRequest(url: url)
                request.cachePolicy = .reloadIgnoringLocalCacheData
                request.timeoutInterval = 75
                request.setValue("bytes=\(rangeStart)-\(rangeEnd)", forHTTPHeaderField: "Range")
                request.setValue("Murmur/1.0 macOS", forHTTPHeaderField: "User-Agent")
                do {
                    let (data, response) = try await session.data(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        throw URLError(.badServerResponse)
                    }
                    guard http.statusCode == 206 else {
                        throw URLError(.cannotParseResponse)
                    }
                    let expectedLength = Int(requestLength)
                    guard data.count == expectedLength else {
                        throw URLError(.networkConnectionLost)
                    }
                    try Task.checkCancellation()
                    try file.write(contentsOf: data)
                    written += Int64(data.count)
                    succeeded = true
                    break
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    lastError = error
                    if Task.isCancelled { throw CancellationError() }
                }
            }

            if !succeeded {
                failureCount += 1
                if failureCount > 6 {
                    throw lastError ?? URLError(.cannotConnectToHost)
                }
                try await Task.sleep(nanoseconds: UInt64(min(failureCount, 4)) * 700_000_000)
            }
        }
        try file.synchronize()
    }

    private nonisolated static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            try Task.checkCancellation()
            let data = try handle.read(upToCount: 4 * 1024 * 1024) ?? Data()
            if data.isEmpty { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private nonisolated static func fileSize(at url: URL) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    private static func describe(_ error: Error) -> String {
        if let murmur = error as? MurmurError {
            return murmur.localizedDescription
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .dataNotAllowed: return L("网络不可用，连接网络后重试。")
            case .timedOut: return L("下载超时，请重试（已下载的部分会保留）。")
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return L("连接不到模型下载源，请检查网络或切换下载源后重试。")
            default: break
            }
        }
        return L("下载中断：{message}", ["message": error.localizedDescription])
    }
}
