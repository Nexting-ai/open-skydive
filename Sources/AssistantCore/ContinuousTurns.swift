import Foundation

/// One microphone session can span many recognition tasks. Within a task,
/// Speech sends cumulative hypotheses, including revisions to earlier words.
/// The agent receives natural language, not a list of parsed desktop actions.
@MainActor public final class ContinuousTurns {
    public let requireFinal: Bool
    private let delay: Duration
    private let onSpeechBegan: @MainActor () -> Void
    private var began = false
    private let onChange: @MainActor (String) -> Void
    private let onStable: @MainActor (String) -> Void
    private let onEarlierFinal: (@MainActor (String) -> Void)?
    private let onStop: @MainActor () -> Void
    private var timer: Task<Void, Never>?
    private var previous = ""
    private var committed = ""
    private var pending: String?
    private var closed = false

    public init(delay: Duration = .milliseconds(420), requireFinal: Bool = false,
                onSpeechBegan: @escaping @MainActor () -> Void = {},
                onChange: @escaping @MainActor (String) -> Void,
                onEarlierFinal: (@MainActor (String) -> Void)? = nil,
                onStable: @escaping @MainActor (String) -> Void,
                onStop: @escaping @MainActor () -> Void) {
        self.requireFinal = requireFinal
        self.delay = delay
        self.onSpeechBegan = onSpeechBegan
        self.onChange = onChange
        self.onEarlierFinal = onEarlierFinal
        self.onStable = onStable
        self.onStop = onStop
    }

    /// Clear only the recognizer's prefix. A real repetition in the next
    /// recording is a new instruction. Late callbacks are filtered by Dictation.
    public func beginRecognition() {
        clearPending()
        began = false
        previous = ""
        committed = ""
    }

    public func cancel() {
        closed = true
        beginRecognition()
    }

    public func receive(_ transcript: String, final: Bool = false, newerActivity: Bool = false) {
        guard !closed else { return }
        let full = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if full != previous {
            clearPending()
            previous = full
            let phrase = Self.suffix(full, after: committed)
            if !Self.isFiller(phrase) {
                if Self.isStop(phrase) {
                    cancel()
                    onStop()
                    return
                }
                if !began {
                    began = true
                    onSpeechBegan()
                    guard !closed else { return }
                }
                onChange(phrase)
                guard !closed, previous == full else { return }
                if !Self.isIncomplete(phrase) {
                    pending = phrase
                    if !final && !requireFinal {
                        timer = Task { [weak self, delay] in
                            do { try await Task.sleep(for: delay) } catch { return }
                            guard !Task.isCancelled else { return }
                            self?.commit()
                        }
                    }
                }
            }
        }
        if final { commit(newerActivity: newerActivity) }
    }

    private func clearPending() {
        timer?.cancel()
        timer = nil
        pending = nil
    }

    private func commit(newerActivity: Bool = false) {
        guard !closed, let phrase = pending else { return }
        clearPending()
        began = false
        committed = previous
        if newerActivity, let onEarlierFinal { onEarlierFinal(phrase) }
        else { onStable(phrase) }
    }

    // Ignore formatting changes when locating already delivered speech, but
    // keep punctuation, qualifiers and multiple clauses in the outgoing text.
    private static let separators = CharacterSet.whitespacesAndNewlines
        .union(CharacterSet(charactersIn: ".,!;，。！；、"))
    private static func suffix(_ text: String, after committed: String) -> String {
        if committed.isEmpty { return text }
        var index = text.startIndex
        for character in committed where !isSeparator(character) {
            while index < text.endIndex, isSeparator(text[index]) { index = text.index(after: index) }
            guard index < text.endIndex else { return "" }
            guard character.lowercased() == text[index].lowercased() else {
                // A changed hypothesis, not an append. Do not strip the
                // changed command down to a context-free fragment.
                return text
            }
            index = text.index(after: index)
        }
        while index < text.endIndex, isSeparator(text[index]) { index = text.index(after: index) }
        return String(text[index...])
    }

    private static func isSeparator(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { separators.contains($0) }
    }

    private static func isFiller(_ phrase: String) -> Bool {
        let value = phrase.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return value.isEmpty || ["嗯", "呃", "啊", "额", "唔", "嗯嗯", "um", "uh", "hmm"].contains(value)
    }

    private static func isStop(_ phrase: String) -> Bool {
        let value = phrase.lowercased().trimmingCharacters(in: separators.union(CharacterSet(charactersIn: "?？")))
        return ["停", "停止", "停下", "停止操作", "取消", "结束对话", "停止听写", "stop", "cancel", "stop listening"].contains(value)
    }

    private static func isIncomplete(_ phrase: String) -> Bool {
        let value = phrase.lowercased().trimmingCharacters(in: separators)
        if value.isEmpty { return true }
        if ["打开","点击","输入","查找","然后","不要","不对","改成","换成","接着","等等",
            "open","click","type","find","then","instead","change to","wait"].contains(value) { return true }
        return ["改成", "换成", "不对", "然后", " change to", " then"].contains { value.hasSuffix($0) }
    }
}
