import Foundation

/// Append-only fallback for the offline Qwen3 pseudo-stream.
/// It commits the punctuation-free common prefix of two consecutive
/// hypotheses, waits for a confirmed replacement when text is contradicted,
/// and resumes afterwards. Used only when the streaming draft model is absent.
struct LiveCanonicalPolicy {
    private(set) var previousCanonical = ""
    private(set) var locked = false
    private var pendingRecovery: String?

    mutating func reset() {
        previousCanonical = ""
        locked = false
        pendingRecovery = nil
    }

    /// Returns the stable prefix that should be in the field after this
    /// hypothesis, or nil when there is nothing safe to add.
    mutating func proposal(currentCommitted: String, rawHypothesis: String) -> String? {
        let canonical = TextNormalizer.liveCanonical(rawHypothesis)
        let stable = TextNormalizer.commonPrefix(previousCanonical, canonical)
        previousCanonical = canonical

        if locked {
            if let pending = pendingRecovery, stable.hasPrefix(pending) {
                // Two consecutive hypotheses agree on the replacement prefix;
                // apply it once (a short backspace + paste in LiveTextWriter)
                // and continue live updates from the corrected text.
                locked = false
                pendingRecovery = nil
                return stable != currentCommitted ? stable : nil
            }
            pendingRecovery = stable
            return nil
        }
        if !currentCommitted.isEmpty, !stable.hasPrefix(currentCommitted) {
            // A committed word was revised by the model. Confirm the new prefix
            // on the next hypothesis before touching the field.
            locked = true
            pendingRecovery = stable
            return nil
        }
        if stable.count > currentCommitted.count {
            return stable
        }
        return nil
    }
}
