import Foundation

/// Keyboard input belongs to one floating bar and one destination. There is
/// no persistence. A pending send is valid only until the next edit or recall.
public struct CommandDraft: Sendable {
    public private(set) var text = ""
    private var pending: String?
    private var history = [String]()
    private var cursor: Int?
    private var scratch = ""

    public init() {}

    public mutating func edit(_ value: String) {
        guard value != text else { return }
        cancel()
        text = value
    }

    public mutating func queue() {
        let task = text.trimmingCharacters(in: .whitespacesAndNewlines)
        pending = task.isEmpty ? nil : task
    }

    /// Called only after sharing is authorized and the destination is connected.
    public mutating func take() -> String? {
        guard let task = pending else { return nil }
        cancel()
        if task.utf16.count <= 1000 {
            if history.last != task { history.append(task) }
            if history.count > 20 { history.removeFirst() }
            text = ""
        }
        return task
    }

    public mutating func cancel() {
        pending = nil
        cursor = nil
        scratch = ""
    }

    /// Recall is a local preview, never an instruction. Down past the latest
    /// item restores the exact keyboard draft, including any pasted newlines.
    public mutating func recall(older: Bool) -> Bool {
        let next = (cursor ?? history.count) + (older ? -1 : 1)
        guard (0...history.count).contains(next) else { return false }
        pending = nil
        if cursor == nil { scratch = text }
        if next == history.count {
            text = scratch
            cancel()
        } else {
            cursor = next
            text = history[next]
        }
        return true
    }
}

extension LivePhase {
    /// The connection can stay open between commands. Stop remains available
    /// even when no decision or input is in progress.
    public var working: Bool {
        switch self {
        case .streaming, .executing, .observing: true
        case .off, .ready, .consent, .proposed: false
        }
    }
}
