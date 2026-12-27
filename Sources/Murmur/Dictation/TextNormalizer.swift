import Foundation

/// Small, deliberately conservative cleanup for raw ASR output.
/// Dictation should sound like the speaker, so we never rewrite wording.
enum TextNormalizer {
    private static let specialTagPattern = try! NSRegularExpression(pattern: "<\\|[^|>]+\\|>|\\[\\[?[A-Z_]+\\]\\]?|\\[SPK_[^\\]]+\\]")
    private static let trailingSpaceBeforePunctuation = try! NSRegularExpression(pattern: "[ \\t]+([，。！？；：、,.!?;:])")
    private static let spacesBetweenCJK = try! NSRegularExpression(pattern: "(?<=[\\p{Han}])\\s+(?=[\\p{Han}])")
    private static let spacesAroundCJKPunctuation = try! NSRegularExpression(pattern: "\\s*([，。！？；：、])\\s*")

    static func clean(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }

        // Model control tokens must never reach the user's document.
        text = specialTagPattern.stringByReplacingMatches(in: text, range: nsRange(text), withTemplate: "")

        // Dictation is one flowing utterance. Normalize hard line breaks to spaces;
        // the model sometimes inserts them between chunks or segments.
        text = text.replacingOccurrences(of: "\r\n", with: "\n")
        text = text.replacingOccurrences(of: "\n+", with: " ", options: .regularExpression)

        // Collapse horizontal whitespace.
        text = text.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)

        // Chinese text should not have gaps between characters or around punctuation.
        text = spacesBetweenCJK.stringByReplacingMatches(in: text, range: nsRange(text), withTemplate: "")
        text = spacesAroundCJKPunctuation.stringByReplacingMatches(in: text, range: nsRange(text), withTemplate: "$1")
        text = trailingSpaceBeforePunctuation.stringByReplacingMatches(in: text, range: nsRange(text), withTemplate: "$1")

        text = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // Whitespace-only or punctuation-only output is not useful dictation.
        let meaningful = text.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
        if !meaningful { return "" }
        return text
    }

    /// Authoritative transcript cleanup for the finished utterance. When
    /// `normalizeNumbers` is on, spoken numerals become Arabic digits after the
    /// model finishes the complete clip; nothing is shown or inserted before
    /// this pass. Models that already applied their own ITN skip that pass.
    static func cleanFinal(_ raw: String, normalizeNumbers: Bool = true) -> String {
        let cleaned = clean(raw)
        guard !cleaned.isEmpty else { return "" }
        return normalizeNumbers ? NumberNormalizer.normalize(cleaned) : cleaned
    }

    private static func nsRange(_ string: String) -> NSRange {
        NSRange(string.startIndex..<string.endIndex, in: string)
    }
}
