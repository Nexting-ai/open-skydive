import Foundation

/// One stdio client owns one permission grant. Each observation is an
/// expiring, single-use reference to the exact frame shown to that client.
@MainActor public final class AgentAccess {
    private let loop: LiveLoop
    private let scope: InputScope
    public private(set) var authorized = false
    private var ticket: (id: String, sample: LiveSample)?
    public init(loop: LiveLoop, scope: InputScope = InputScope()) {
        self.scope = scope
        self.loop = loop
        loop.useContinuousModel()
        loop.onInvalidate = { [weak self] in self?.ticket = nil }
        loop.onDisconnect = { [weak self] in self?.revoke() }
        loop.onFeedback = { _ in } // wait for an explicit new observation
    }

    private func revoke() {
        authorized = false
        ticket = nil
    }

    /// Only the local, user-operated panel calls this. No RPC grants consent.
    public func grant() throws {
        guard loop.active, !authorized, loop.latest != nil, !loop.live || loop.automatic else {
            throw AssistantError("当前无法授权。")
        }
        loop.continuousReady("已授权，等待 Agent 调用。")
        authorized = true
    }

    /// Subscribe only inside the current grant. The server also checks the
    /// live host and frontmost target at delivery time.
    public func previewFrames(_ send: @escaping @MainActor (Frame) -> Void) throws {
        guard authorized, loop.active, let pid = loop.latest?.frame.targetPID else {
            throw AssistantError("尚未授权或已停止。")
        }
        loop.onSample = { [weak self] frame in
            guard let self, self.authorized, self.loop.active, frame.targetPID == pid else { return }
            send(frame)
        }
    }

    public func observe() throws -> (id: String, jpeg: Data) {
        guard authorized, loop.phase == .ready, let sample = loop.latest else {
            throw AssistantError("尚未授权、已停止或正在执行。")
        }
        try sample.frame.requireFresh()
        let id = UUID().uuidString
        ticket = (id, sample)
        return (id, sample.frame.jpeg)
    }

    public func perform(id: String, action: Action) async throws -> String {
        guard authorized, loop.live, loop.automatic, loop.phase == .ready,
              let current = ticket, id == current.id else {
            throw AssistantError("需要本轮控制授权和最新的未使用画面编号。")
        }
        ticket = nil
        if case .done = action { throw AssistantError("仅支持单击或单行输入。") }
        try action.validate()
        try scope.validate(action)
        try current.sample.frame.requireFresh()
        try Task.checkCancellation()
        let count = loop.history.count
        let token = loop.beginModelTurn("Agent", frame: current.sample)
        try loop.modelResult(action, start: .now, token: token)
        try await loop.waitForAction(token)
        try Task.checkCancellation()
        guard loop.completedAction(token), authorized, loop.history.count == count + 1 else {
            throw AssistantError(loop.message + " 请重新检查实际结果，勿自动重试。")
        }
        return "系统已发出输入。请用新画面检查结果。"
    }
}
