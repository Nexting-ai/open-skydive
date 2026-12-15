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
    private var waitingForUncheck: Task<Void, Never>?
    // Audio for only the second half would reverse the command's polarity.
    public var hasPendingPrefix: Bool { waitingForUncheck != nil }
    private var continued = false
    private var stopDeadline: ContinuousClock.Instant?

    // Some recognizers finalize “取消” during a pause before “勾选”.
    // Brake now. Allow only that exact continuation, never a standalone
    // positive check or an unrelated command after a cancellation.
    private func awaitUncheck(voiceResumed: Bool) {
        waitingForUncheck?.cancel()
        continued = voiceResumed
        let deadline = ContinuousClock.now + (voiceResumed ? .seconds(3) : .milliseconds(550))
        stopDeadline = deadline
        waitingForUncheck = Task { [weak self] in
            do { try await Task.sleep(until: deadline, clock: .continuous) }
            catch { return }
            guard !Task.isCancelled, self?.stopDeadline == deadline else { return }
            self?.finishPendingStop()
        }
    }

    public func finishPendingStop() {
        guard waitingForUncheck != nil else { return }
        cancel()
        onStop()
    }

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
        waitingForUncheck?.cancel()
        waitingForUncheck = nil
        stopDeadline = nil
        beginRecognition()
    }

    /// Legacy dictation can commit on a silence timer. Invalidate it as soon
    /// as another voice segment starts, before the recognizer catches up.
    public func speechActivity() {
        if let stopDeadline, .now >= stopDeadline { finishPendingStop(); return }
        if waitingForUncheck != nil && !continued { awaitUncheck(voiceResumed: true) }
        guard timer != nil else { return }
        clearPending()
        previous = ""
    }

    public func receive(_ transcript: String, final: Bool = false, newerActivity: Bool = false) {
        guard !closed else { return }
        var full = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if waitingForUncheck != nil {
            if Self.stopKind(full) == .immediate { finishPendingStop(); return }
            guard final else { return }
            guard let deadline = stopDeadline, .now < deadline, continued,
                  full.hasPrefix("勾选"), !newerActivity else { finishPendingStop(); return }
            waitingForUncheck?.cancel()
            waitingForUncheck = nil
            stopDeadline = nil
            full = "取消" + full
        }
        let phrase = Self.suffix(full, after: committed)
        let stop = Self.stopKind(phrase)
        // “取消” may grow into “取消勾选” and “停” into “停用”. Brake
        // immediately but keep listening until the recognizer disambiguates.
        // A final can repeat the last partial verbatim.
        if final, requireFinal, phrase.trimmingCharacters(in: Self.separators) == "取消" {
            clearPending()
            if !began { onSpeechBegan() }
            guard !closed else { return }
            awaitUncheck(voiceResumed: newerActivity)
            return
        }
        if stop == .immediate || (stop == .ambiguous && final) {
            cancel()
            onStop()
            return
        }
        if full != previous {
            clearPending()
            previous = full
            if !Self.isFiller(phrase) {
                if !began {
                    began = true
                    onSpeechBegan()
                    guard !closed else { return }
                }
                onChange(phrase)
                guard !closed, previous == full else { return }
                if stop == nil && !Self.isIncomplete(phrase) {
                    pending = phrase
                    if !final && !requireFinal && !newerActivity {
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
        // A consumer without a context-only channel must never receive an
        // earlier utterance as an executable command.
        if newerActivity { onEarlierFinal?(phrase) }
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

    private enum Stop { case ambiguous, immediate }

    private static func stopKind(_ phrase: String) -> Stop? {
        switch phrase.lowercased().trimmingCharacters(in: separators.union(CharacterSet(charactersIn: "?？"))) {
        case "停", "取消", "cancel": .ambiguous
        case "停止", "停下", "停止操作", "结束对话", "停止听写", "stop", "stop listening": .immediate
        default: nil
        }
    }

    private static func isIncomplete(_ phrase: String) -> Bool {
        let value = phrase.lowercased().trimmingCharacters(in: separators)
        if value.isEmpty { return true }
        if ["打开","点击","输入","查找","然后","不要","不对","改成","换成","接着","等等",
            "open","click","type","find","then","instead","change to","wait"].contains(value) { return true }
        return ["改成", "换成", "不对", "然后", " change to", " then"].contains { value.hasSuffix($0) }
    }
}
