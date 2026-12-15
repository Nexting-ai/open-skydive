import Foundation

/// Turns cumulative speech hypotheses into text. Only the caller decides what to
/// do with a phrase. In particular this class never grants any permissions.
@MainActor public final class VoiceTurns {
    private let delay: Duration
    private let onChange: @MainActor (String) -> Void
    private let onStable: @MainActor (String) -> Void
    private let onStop: @MainActor () -> Void
    private var timer: Task<Void, Never>?
    private var previous = ""
    private var committed = ""
    private var pending: String?
    private var closed = false

    public init(delay: Duration = .milliseconds(350),
                onChange: @escaping @MainActor (String) -> Void,
                onStable: @escaping @MainActor (String) -> Void,
                onStop: @escaping @MainActor () -> Void) {
        self.delay = delay
        self.onChange = onChange
        self.onStable = onStable
        self.onStop = onStop
    }

    public func cancel() {
        closed = true
        timer?.cancel()
        timer = nil
        pending = nil
    }

    public func receive(_ transcript: String, final: Bool = false) {
        guard !closed else { return }
        let full = Self.clean(transcript)
        if full != previous {
            timer?.cancel()
            timer = nil
            pending = nil
            previous = full
            if !full.isEmpty && full != committed {
                let phrase = Self.latest(full, after: committed)
                if Self.isStop(phrase) {
                    cancel()
                    onStop()
                    return
                }
                onChange(phrase)
                guard !closed, previous == full else { return }
                let compact = phrase.filter { !$0.isWhitespace }
                let partialConfirmation = compact != "执行这一步" && "执行这一步".hasPrefix(compact)
                if !partialConfirmation && !Self.incomplete.contains(phrase.lowercased()) {
                    pending = phrase
                    if !final {
                        timer = Task { [weak self, delay] in
                            do { try await Task.sleep(for: delay) } catch { return }
                            guard !Task.isCancelled else { return }
                            self?.timer = nil
                            self?.commit()
                        }
                    }
                }
            }
        }
        if final {
            commit()
            cancel()
        }
    }

    private func commit() {
        guard !closed, let pending else { return }
        self.pending = nil
        committed = previous
        timer?.cancel()
        timer = nil
        onStable(pending)
    }

    private static let incomplete: Set<String> = [
        "改成", "换成", "然后", "接着", "点", "点击", "输入", "指向", "定位", "查找", "打开",
        "then", "change to", "instead", "click", "type", "point to", "find", "open"
    ]

    private static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "，,。.!！；;")))
    }

    private static func latest(_ full: String, after committed: String) -> String {
        // Apple normally appends to the entire utterance, but may also rewrite it.
        var part = full
        if !committed.isEmpty && full.hasPrefix(committed) {
            let suffix = clean(String(full.dropFirst(committed.count)))
            if !suffix.isEmpty { part = suffix }
        }
        // Do not strip qualifying words from a phrase that might be used as
        // confirmation by the host. "输入然后执行这一步" must remain literal text.
        if part.filter({ !$0.isWhitespace }).contains("执行这一步") { return part }
        // Corrections can arrive before the original instruction stabilises.
        let separators = ["改成", "换成", "然后", "接着", "。", "；", ";", ". ", " then ", " change to ", " instead "]
        if let boundary = separators.compactMap({
            part.range(of: $0, options: [.backwards, .caseInsensitive])
        }).max(by: { $0.lowerBound < $1.lowerBound }) {
            let suffix = clean(String(part[boundary.upperBound...]))
            if !suffix.isEmpty { return suffix }
            let marker = clean(String(part[boundary]))
            if !marker.isEmpty { return marker }
        }
        for prefix in ["then ", "change to ", "instead "] where part.lowercased().hasPrefix(prefix) {
            return clean(String(part.dropFirst(prefix.count)))
        }
        return part
    }

    private static func isStop(_ phrase: String) -> Bool {
        let value = phrase.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "?？"))
        if ["停", "停止", "停下", "取消", "stop", "cancel"].contains(value) { return true }
        // Do not wait for a pause or for the previous turn to be committed.
        return ["停止", "停下", "取消", " stop", " cancel", ",stop", ",cancel"].contains { value.hasSuffix($0) }
    }
}
