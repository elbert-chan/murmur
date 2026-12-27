import Foundation

/// Curated subset of the pi-voice / transcribe.cpp catalog.
/// Every entry points at an exact, immutable Hugging Face revision and checksum.
struct CatalogModel: Identifiable, Hashable {
    let id: String
    let name: String
    let tagline: String
    let summary: String
    let badge: String?
    let filename: String
    let repository: String
    let revision: String
    let sha256: String
    let sizeBytes: Int64
    let family: String
    let parameters: String
    /// Whether transcribe.cpp exposes a runtime ITN (inverse text
    /// normalization) capability for this family.
    let supportsITN: Bool

    var sizeText: String { ModelCatalog.formatBytes(sizeBytes) }
}

enum ModelCatalog {
    static let defaultModelID = "qwen3-0.6b"
    static let englishDefaultModelID = "whisper-large-v3-turbo"

    /// The default final model follows the interface/system language on a
    /// fresh install. Existing users keep their saved active model.
    static func recommendedFinalModelID(for language: ResolvedAppLanguage) -> String {
        language.isChinese ? defaultModelID : englishDefaultModelID
    }

    /// Two suggested choices on the onboarding model step, in order.
    static func onboardingModelIDs(for language: ResolvedAppLanguage) -> [String] {
        language.isChinese
            ? ["qwen3-0.6b", "sensevoice-small"]
            : ["whisper-large-v3-turbo", "qwen3-0.6b"]
    }

    static var all: [CatalogModel] { [
        CatalogModel(
            id: "qwen3-0.6b",
            name: "Qwen3-ASR 0.6B",
            tagline: L("中文首选"),
            summary: L("普通话、粤语和中英夹用都拿手，速度和准确率平衡得最好。"),
            badge: L("中文推荐"),
            filename: "Qwen3-ASR-0.6B-Q8_0.gguf",
            repository: "handy-computer/Qwen3-ASR-0.6B-gguf",
            revision: "e4e16599b900eb0cb36e524514756bb92eb092b7",
            sha256: "f081b2d5e23bd669d92cc331d722a8a0681943b8e6f34b48996fd5c319b5acd8",
            sizeBytes: 850_423_456,
            family: "qwen3",
            parameters: "782M",
            supportsITN: false
        ),
        CatalogModel(
            id: "fun-asr-mlt-nano",
            name: "Fun-ASR-MLT-Nano",
            tagline: L("多语新选"),
            summary: L("覆盖 31 种语言；普通话、粤语、日语和韩语表现突出，适合需要多语切换时使用。"),
            badge: L("31 种语言"),
            filename: "Fun-ASR-MLT-Nano-2512-Q8_0.gguf",
            repository: "handy-computer/Fun-ASR-MLT-Nano-2512-gguf",
            revision: "08f28dadd984030331802b2f9fbd9ecac97bf834",
            sha256: "419d350b220d5a1d398740ec1511c8ea751517f2157043a73a399b76b60f21e4",
            sizeBytes: 891_271_392,
            family: "funasr",
            parameters: "830M",
            supportsITN: true
        ),
        CatalogModel(
            id: "sensevoice-small",
            name: "SenseVoice Small",
            tagline: L("极速省电"),
            summary: L("日常普通话、日语和韩语几乎即说即得，适合快速短句。"),
            badge: L("最快"),
            filename: "SenseVoiceSmall-Q8_0.gguf",
            repository: "handy-computer/SenseVoiceSmall-gguf",
            revision: "4a08b8e900b38a977e32eb08d5d0697d6e72ba04",
            sha256: "6c759ee4c9748c9b3f7a5a60ca74f0f7e685fb9d45d1378fce7cfd62f59adf29",
            sizeBytes: 252_684_608,
            family: "sensevoice",
            parameters: "234M",
            supportsITN: true
        ),
        CatalogModel(
            id: "whisper-large-v3-turbo",
            name: "Whisper Large v3 Turbo",
            tagline: L("多语言通才"),
            summary: L("覆盖近百种语言，适合需要频繁切换小语种时使用。"),
            badge: L("英语首选"),
            filename: "whisper-large-v3-turbo-Q8_0.gguf",
            repository: "handy-computer/whisper-large-v3-turbo-gguf",
            revision: "5eaf945c7978e564bae5b28a5b1639dd93c2bfb1",
            sha256: "b2e30cc286bc9f3aba4db9099fc7403543497c05ce7100d0d83091ddfd25a183",
            sizeBytes: 886_381_760,
            family: "whisper",
            parameters: "809M",
            supportsITN: false
        ),
    ]
    }

    static func model(for id: String) -> CatalogModel? {
        all.first(where: { $0.id == id })
    }

    static func downloadURL(for model: CatalogModel, mirror: Bool) -> URL {
        let host = mirror ? "https://hf-mirror.com" : "https://huggingface.co"
        let encodedRevision = model.revision
        let encodedFilename = model.filename.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model.filename
        return URL(string: "\(host)/\(model.repository)/resolve/\(encodedRevision)/\(encodedFilename)")!
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: bytes)
    }
}
