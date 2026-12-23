import Foundation
import CoreGraphics

enum AppPaths {
    static let appName = "Murmur"
    /// Version comes from the app bundle's Info.plist so packaging and UI
    /// cannot drift apart. The fallback is for running an unbundled binary.
    static let version: String = {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0.2.0"
    }()

    static let supportDirectory: URL = {
        if let override = ProcessInfo.processInfo.environment["MURMUR_SUPPORT_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Murmur", isDirectory: true)
    }()

    static let modelsDirectory: URL = supportDirectory.appendingPathComponent("Models", isDirectory: true)
    static let logsDirectory: URL = supportDirectory.appendingPathComponent("Logs", isDirectory: true)
    static let historyFile: URL = supportDirectory.appendingPathComponent("history.json")

    static let resourceDirectory: URL = Bundle.main.resourceURL ?? Bundle.main.bundleURL
    static let helperDirectory: URL = resourceDirectory.appendingPathComponent("Helper", isDirectory: true)
    static let helperScript: URL = helperDirectory.appendingPathComponent("helper.mjs")
    static let nodeBinary: URL = helperDirectory.appendingPathComponent("runtime/node")

    static func prepareDirectories() {
        let fm = FileManager.default
        for url in [supportDirectory, modelsDirectory, logsDirectory] {
            try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    static func modelURL(for model: CatalogModel) -> URL {
        modelsDirectory.appendingPathComponent(model.filename)
    }
}
