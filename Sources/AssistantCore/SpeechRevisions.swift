import Foundation

/// One microphone task, including speech that arrives before the client has a
/// turn ID. Only final transcripts enter the queue. A partial can only brake.
public struct SpeechRevisions: Sendable {
    public struct Update: Sendable, Equatable {
        public let id: UUID
        public let number: Int
        public let text: String

        public func message(desktop: Bool) -> String {
            let access = desktop
                ? "Old desktop grants and frames are closed. If this revised request needs the desktop, call opensky_start with speech_id=\(id.uuidString) and the current task. Use only the new frame."
                : "No desktop access."
            return """
            [OpenSkydive voice update \(number). Continue the same task. Combine additions and apply corrections in order. Keep unaffected choices. Never repeat completed actions. \(access)]
            \(text)
            """
        }
    }

    public init() {}
    public private(set) var listening = false
    public private(set) var revision = 0
    public private(set) var delivered: UUID?
    private var claimed: UUID?
    private var pending: [Update] = []
    public var first: Update? { pending.first }

    /// Returns true only once per utterance, even with repeated energy peaks.
    @discardableResult public mutating func began() -> Bool {
        guard !listening else { return false }
        listening = true
        return true
    }

    public mutating func append(_ text: String, newerActivity: Bool = false) throws {
        guard revision < 32, pending.count < 8, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.count <= 500,
              text.utf8.count <= 4096, text.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw AssistantError("Voice updates exceeded the current task limit.")
        }
        listening = newerActivity
        revision += 1
        pending.append(Update(id: UUID(), number: revision, text: text))
    }

    /// Called after handing the envelope to the client's ordered writer.
    /// The agent must echo its opaque ID on a subsequent desktop request.
    public mutating func sent(_ update: Update) {
        precondition(first == update)
        delivered = pending.removeFirst().id
    }

    public func allowsDesktop(_ id: UUID?) -> Bool {
        !listening && pending.isEmpty && id == delivered && (id == nil || claimed != id)
    }

    public mutating func claimDesktop(_ id: UUID) -> Bool {
        guard allowsDesktop(id) else { return false }
        claimed = id
        return true
    }

    /// If a turn finished while the client was starting, only *unsent*
    /// speech can join a new turn. Never replay an uncertain submission.
    public var unsent: String? {
        guard !pending.isEmpty else { return nil }
        return pending.map(\.text).joined(separator: "\n")
    }
}
