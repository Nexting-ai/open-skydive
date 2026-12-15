import Foundation

/// The wake phrase addresses a command. It does not prove who spoke.
public enum VoiceInputMode: String, CaseIterable, Sendable {
    case wake = "每句唤醒"
    case review = "逐句确认"
    case direct = "直接发送"

    public var prompt: String {
        switch self {
        case .wake: "每句先说「小助手」"
        case .review: "确认后才会执行"
        case .direct: "说话即发送"
        }
    }

    fileprivate func command(_ text: String) -> String? {
        guard self == .wake else { return text }
        let separators = CharacterSet.whitespacesAndNewlines
            .union(CharacterSet(charactersIn: "，,。.!！:：、"))
        let phrase = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Require the address at the start of this utterance. Never arm a
        // later utterance after hearing only the wake phrase.
        guard let match = phrase.range(of: #"^(?:小\s*助\s*手|hey\s+sky(?=[\s,.:!，。！：]))"#,
                                       options: [.regularExpression, .caseInsensitive]) else { return nil }
        let body = String(phrase[match.upperBound...]).drop(while: { c in
            c.unicodeScalars.allSatisfy { separators.contains($0) }
        })
        return body.isEmpty ? nil : String(body)
    }
}

/// One microphone session can span many recognition tasks. Within a task,
/// Speech sends cumulative hypotheses, including revisions to earlier words.
/// The agent receives natural language, not a list of parsed desktop actions.
@MainActor public final class ContinuousTurns {
    private let mode: VoiceInputMode
    private let requireFinal: Bool
    private let onReview: @MainActor (String) -> Void
    private let delay: Duration
    private let onChange: @MainActor (String) -> Void
    private let onStable: @MainActor (String) -> Void
    private let onStop: @MainActor () -> Void
    private var timer: Task<Void, Never>?
    private var previous = ""
    private var committed = ""
    private var pending: String?
    private var closed = false

    public init(delay: Duration = .milliseconds(420),
                mode: VoiceInputMode = .direct, requireFinal: Bool = false,
                onReview: @escaping @MainActor (String) -> Void = { _ in },
                onChange: @escaping @MainActor (String) -> Void,
                onStable: @escaping @MainActor (String) -> Void,
                onStop: @escaping @MainActor () -> Void) {
        self.mode = mode
        self.requireFinal = requireFinal
        self.onReview = onReview
        self.delay = delay
        self.onChange = onChange
        self.onStable = onStable
        self.onStop = onStop
    }

    /// Clear only the recognizer's prefix. A real repetition in the next
    /// recording is a new instruction. Late callbacks are filtered by Dictation.
    public func beginRecognition() {
        clearPending()
        previous = ""
        committed = ""
    }

    public func cancel() {
        closed = true
        beginRecognition()
    }

    public func receive(_ transcript: String, final: Bool = false) {
        guard !closed else { return }
        let full = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if full != previous {
            clearPending()
            previous = full
            let suffix = Self.suffix(full, after: committed)
            if !suffix.isEmpty {
                let addressed = mode.command(suffix)
                // A standalone emergency stop remains local in every mode.
                if Self.isStop(suffix) || addressed.map({ Self.isStop($0) }) == true {
                    cancel()
                    onStop()
                    return
                }
                guard let phrase = addressed else { return }
                if mode != .review { onChange(phrase) }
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
        if final { commit() }
    }

    private func clearPending() {
        timer?.cancel()
        timer = nil
        pending = nil
    }

    private func commit() {
        guard !closed, let phrase = pending else { return }
        clearPending()
        committed = previous
        if mode == .review { onReview(phrase) }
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
