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
    let isLiveDraftOnly: Bool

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
            isLiveDraftOnly: false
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
            isLiveDraftOnly: false
        ),
        CatalogModel(
            id: "qwen3-1.7b",
            name: "Qwen3-ASR 1.7B",
            tagline: L("高精度之选"),
            summary: L("更擅长长句、口音和复杂术语。需要更多内存，转写稍慢一点。"),
            badge: nil,
            filename: "Qwen3-ASR-1.7B-Q8_0.gguf",
            repository: "handy-computer/Qwen3-ASR-1.7B-gguf",
            revision: "92282af1610a2db19d66f2bef1e260f5deca782d",
            sha256: "9a0d81792dfea2d5f278b8a63deb3ea6e02139ce42c2301f32ea19c4f77526b7",
            sizeBytes: 2_185_030_624,
            family: "qwen3",
            parameters: "2.0B",
            isLiveDraftOnly: false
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
            isLiveDraftOnly: false
        ),
        CatalogModel(
            id: "nemotron-3.5-streaming-0.6b",
            name: "Nemotron 3.5 Streaming 0.6B",
            tagline: L("实时草稿"),
            summary: L("边说边写的专用流式引擎：只追加已确认的词，标点和最终用词由主模型停下后校正。"),
            badge: L("流式"),
            filename: "nemotron-3.5-asr-streaming-0.6b-Q8_0.gguf",
            repository: "handy-computer/nemotron-3.5-asr-streaming-0.6b-gguf",
            revision: "6d44e540bc31b0de1dbe174a3cea87f53a7f22fb",
            sha256: "b94545b313b3223fda7b2857a52681da813935c2127643d1e9ff0c23d988089c",
            sizeBytes: 751_094_240,
            family: "nemotron",
            parameters: "0.6B",
            isLiveDraftOnly: true
        )
    ]
    }

    /// Models that can be chosen as the final (authoritative) transcriber.
    static var finalModels: [CatalogModel] { all.filter { !$0.isLiveDraftOnly } }

    /// The small streaming model used only for live draft text.
    static var liveDraftModel: CatalogModel? { all.first(where: { $0.isLiveDraftOnly }) }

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
