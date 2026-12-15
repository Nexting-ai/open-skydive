import Foundation

/// One writer per desktop grant. The caller validates the grant and frame before
/// each input, and returns a result only after verifying the changed controls.
@MainActor public final class DesktopJobs {
    public enum State: String, Sendable { case pending, verified, cancelled, failed }
    public struct Receipt: Sendable {
        public let state: State
        public let detail: String
    }

    // Reject new jobs at capacity rather than evict a consumed frame and permit replay.
    private static let capacity = 64
    private var records: [UUID: (frame: String, receipt: Receipt)] = [:]
    private var running: (id: UUID, task: Task<Void, Never>)?
    private var waiters: [UUID: AsyncStream<Void>.Continuation] = [:]
    private static let cancelled = Receipt(state: .cancelled,
        detail: "Cancelled. Input already sent cannot be undone. Check the current state before continuing.")

    public init() {}
    deinit { running?.task.cancel() }

    /// Cancellation is visible immediately but the next writer must wait for exit.
    public var busy: Bool { running != nil }

    public func start(frame: String, work: @escaping @MainActor () async throws -> String) throws -> UUID {
        try Task.checkCancellation()
        guard !busy else { throw AssistantError("Desktop job still running.") }
        guard !frame.isEmpty, frame.utf8.count <= 128,
              frame.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil else {
            throw AssistantError("Invalid frame.")
        }
        let key = UUID(uuidString: frame)?.uuidString ?? frame
        guard !records.values.contains(where: { $0.frame == key }) else {
            throw AssistantError("Invalid or consumed frame. Do not retry.")
        }
        guard records.count < Self.capacity else { throw AssistantError("Desktop job limit reached for this grant.") }
        let id = UUID()
        records[id] = (key, Receipt(state: .pending, detail: "Awaiting verification."))
        let task = Task { @MainActor [weak self] in
            let outcome: Receipt
            do {
                try Task.checkCancellation()
                let result = try await work()
                try Task.checkCancellation()
                outcome = Receipt(state: .verified, detail: result)
            } catch is CancellationError {
                outcome = Self.cancelled
            } catch {
                outcome = Receipt(state: .failed, detail: "Verification failed. Input may have been sent. Do not retry.")
            }
            guard let self, self.running?.id == id else { return }
            self.running = nil
            self.finish(id, outcome)
        }
        running = (id, task)
        return id
    }

    private func finish(_ id: UUID, _ outcome: Receipt) {
        guard records[id]?.receipt.state == .pending else { return }
        records[id]?.receipt = outcome
        for waiter in waiters.values { waiter.finish() }
        waiters.removeAll()
    }

    public func cancel() {
        guard let running else { return }
        running.task.cancel()
        finish(running.id, Self.cancelled)
    }

    public func invalidate() {
        cancel()
        records.removeAll()
    }

    public func receipt(_ id: UUID) -> Receipt? { records[id]?.receipt }

    /// Timing out or cancelling a reader never retries or cancels the writer.
    public func wait(_ id: UUID, timeout: Duration) async throws -> Receipt {
        try Task.checkCancellation()
        guard let entry = receipt(id) else { throw AssistantError("Unknown desktop job.") }
        guard entry.state == .pending else { return entry }
        guard timeout > .zero else { throw AssistantError("Desktop job still pending.") }
        let key = UUID()
        let (events, signal) = AsyncStream<Void>.makeStream()
        waiters[key] = signal
        let timer = Task {
            do { try await Task.sleep(for: timeout) } catch { return }
            signal.finish()
        }
        defer {
            timer.cancel()
            waiters[key] = nil
        }
        for await _ in events {}
        try Task.checkCancellation()
        guard let entry = receipt(id) else { throw CancellationError() }
        guard entry.state != .pending else { throw AssistantError("Desktop job still pending.") }
        return entry
    }
}
