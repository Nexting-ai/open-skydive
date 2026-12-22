import Foundation

/// One executor per authorized voice turn. The host supplies the already
/// bound screen stream and keeps its exclusive input lease until stop().
@MainActor public final class SessionExecutor {
    /// A temporary chat has no history row. Its authority still belongs to
    /// exactly one client and one microphone generation.
    public enum Destination: Equatable, Sendable {
        case resumed(LocalSession)
        case temporary(LocalSession.Engine, owner: UUID)
    }
    public let destination: Destination
    private let loop: LiveLoop
    private let pid: Int32
    private let access: AgentAccess
    private var started = false
    public private(set) var issued = 0

    public convenience init(session: LocalSession, loop: LiveLoop, pid: Int32) {
        self.init(destination: .resumed(session), loop: loop, pid: pid)
    }

    public init(destination: Destination, loop: LiveLoop, pid: Int32) {
        self.destination = destination
        self.loop = loop
        self.pid = pid
        access = AgentAccess(loop: loop)
    }

    public func stop() { loop.stop() }

    private func check() throws {
        try Task.checkCancellation()
        guard loop.active, loop.automatic, loop.live, pid > 0, loop.targetAvailable?() == true else {
            throw AssistantError(loop.active ? L("Display or target app changed. Stopped.") : loop.message)
        }
    }

    public func execute(_ command: SessionAction, in selected: LocalSession) async throws -> Int {
        try await execute(command, in: .resumed(selected))
    }

    public func execute(_ command: SessionAction, in selected: Destination,
                        navigation: AgentAccess.KeySender? = nil) async throws -> Int {
        guard !started, selected == destination else { throw AssistantError(L("Display or target app changed. Stopped.")) }
        started = true
        try check()
        let deadline = ContinuousClock.now + .seconds(3)
        while loop.latest == nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
            try check()
        }
        guard loop.latest?.frame.targetPID == pid else { throw AssistantError(L("Display or target app changed. Stopped.")) }
        try access.grant()
        if case .navigation(let plan) = command {
            guard let navigation else { throw AssistantError(L("Desktop control is off.")) }
            issued = try await access.navigate(id: access.observe().id, plan: plan, validate: { [self] in
                try check()
            }, send: navigation)
            return issued
        }
        loop.followsMovingTarget = command.repeats
        var visited: [Position] = []
        repeat {
            try check()
            guard let sample = loop.latest, sample.frame.targetPID == pid else {
                throw AssistantError(L("Display or target app changed. Stopped."))
            }
            let ticket = try access.observe()
            let action = try await Task.detached(priority: .userInitiated) {
                try command.resolve(ticket.jpeg)
            }.value
            try check()
            if case .click(let point) = action {
                if visited.contains(where: {
                    hypot((point.x-$0.x)*sample.frame.bounds.width, (point.y-$0.y)*sample.frame.bounds.height) < 10
                }) { break }
                visited.append(point)
            }
            _ = try await access.perform(id: ticket.id, action: action)
            issued += 1
            // Require a new observation before following a moving target.
            guard let next = loop.latest, next.frame.capturedAt > sample.frame.capturedAt,
                  next.frame.jpeg != sample.frame.jpeg else { break }
        } while command.repeats && issued < TaskLoop.maxActions - 1
        return issued
    }
}
