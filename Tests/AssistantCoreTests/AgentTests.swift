import Foundation
import Testing
@testable import AssistantCore

@MainActor private final class AgentDevice: LiveDevice {
    var issued: [Action] = []
    var onIssue: (() -> Void)?
    func performLive(_ action: Action, on frame: Frame, validate: @escaping @MainActor () throws -> Void) async throws {
        try validate()
        issued.append(action)
        onIssue?()
    }
}

@MainActor struct AgentTests {
    private let device = AgentDevice()
    private func sample(_ level: UInt8, old: Bool = false) throws -> LiveSample {
        let image = Frame(jpeg: Data([level]), bounds: CGRect(x: 0, y: 0, width: 500, height: 300),
                          targetPID: 77, capturedAt: old ? .now - .seconds(35) : .now)
        return LiveSample(frame: image, scene: try Scene(Array(repeating: level, count: Scene.width * Scene.height)))
    }
    private func setup(live: Bool = true) -> (LiveLoop, AgentAccess) {
        let loop = LiveLoop(device: device)
        loop.start(planner: nil, live: live, automatic: live)
        return (loop, AgentAccess(loop: loop))
    }

    @Test func livePreviewRespectsGrantAndKeepsObservationTicket() async throws {
        let (loop, bridge) = setup()
        loop.ingest(try sample(1))
        #expect(throws: AssistantError.self) { try bridge.previewFrames { _ in } }
        try bridge.grant()
        var previews = [Data]()
        try bridge.previewFrames { previews.append($0.jpeg) }
        let ticket = try bridge.observe()
        loop.ingest(try sample(1))
        let input = Task { try await bridge.perform(id: ticket.id, action: .type("one")) }
        for _ in 0..<100 where loop.phase != .observing { try await Task.sleep(for: .milliseconds(2)) }
        try #require(loop.phase == .observing)
        loop.ingest(try sample(222))
        _ = try await input.value
        #expect(device.issued == [.type("one")])
        #expect(previews == [Data([1]), Data([222])])
        loop.stop()
        loop.start(planner: nil, live: true, automatic: true)
        loop.ingest(try sample(9))
        #expect(previews.count == 2 && !bridge.authorized)
        loop.stop()
    }

    @Test func firstFrameWaitDoesNotGrantAccess() async throws {
        let (loop, bridge) = setup()
        try await loop.waitForFirstFrame(timeout: .milliseconds(1))
        #expect(loop.latest == nil && !bridge.authorized)
        let frame = try sample(3)
        let producer = Task { @MainActor in loop.ingest(frame) }
        try await loop.waitForFirstFrame(timeout: .seconds(1))
        await producer.value
        #expect(loop.latest?.frame.jpeg == frame.frame.jpeg && !bridge.authorized)
        #expect(throws: AssistantError.self) { try bridge.observe() }
        loop.stop()
    }

    @Test func firstFrameFromRestartCannotCompleteOldWait() async throws {
        let (loop, _) = setup()
        let frame = try sample(3)
        let restart = Task { @MainActor in
            loop.stop()
            loop.start(planner: nil, live: true, automatic: true)
            loop.ingest(frame)
        }
        await #expect(throws: CancellationError.self) {
            try await loop.waitForFirstFrame(timeout: .seconds(1))
        }
        await restart.value
        #expect(loop.active && loop.latest != nil)
        loop.stop()
    }

    @Test func feedbackInterruptedByTakeoverCannotReportSuccess() async throws {
        let (loop, bridge) = setup()
        loop.ingest(try sample(1))
        try bridge.grant()
        let frame = try bridge.observe()
        let input = Task { try await bridge.perform(id: frame.id, action: .type("one")) }
        for _ in 0..<100 where loop.phase != .observing { try await Task.sleep(for: .milliseconds(2)) }
        try #require(loop.phase == .observing)
        loop.userTookOver()
        loop.ingest(try sample(6))
        await #expect(throws: AssistantError.self) { try await input.value }
        #expect(device.issued == [.type("one")])
        #expect(loop.phase == .ready && bridge.authorized)
        loop.stop()
    }

    @Test func cancellingFeedbackReleasesWaitAndConsumesTicket() async throws {
        let (loop, bridge) = setup()
        loop.ingest(try sample(1))
        try bridge.grant()
        let frame = try bridge.observe()
        let input = Task { try await bridge.perform(id: frame.id, action: .type("one")) }
        for _ in 0..<100 where loop.phase != .observing { try await Task.sleep(for: .milliseconds(2)) }
        try #require(loop.phase == .observing)
        input.cancel()
        await #expect(throws: CancellationError.self) { try await input.value }
        #expect(loop.phase == .ready)
        await #expect(throws: AssistantError.self) { try await bridge.perform(id: frame.id, action: .type("replay")) }
        #expect(device.issued == [.type("one")])
        loop.stop()
    }

    @Test func correctionCanStopTheNextMovingTargetClick() async throws {
        let (loop, bridge) = setup()
        loop.followsMovingTarget = true
        loop.ingest(try sample(1))
        try bridge.grant()
        let first = try bridge.observe()
        let blue = Action.click(try Position(x: 0.1, y: 0.2))
        let next = Action.click(try Position(x: 0.8, y: 0.2))
        // Deliver a changed frame during the first click. Submit the repeat
        // in the same main-actor turn as feedback, before any scheduler delay.
        device.onIssue = { [weak loop] in
            do { loop?.ingest(try self.sample(2)) } catch { Issue.record(error) }
        }
        defer { device.onIssue = nil }
        var pending: LivePhase?
        loop.onFeedback = { [weak loop] _ in
            guard let loop, let latest = loop.latest else { return }
            let token = loop.beginModelTurn("repeat", frame: latest)
            do { try loop.modelResult(next, start: .now, token: token) }
            catch { Issue.record(error) }
            pending = loop.phase
            loop.stop()
        }
        await #expect(throws: AssistantError.self) { try await bridge.perform(id: first.id, action: blue) }
        #expect(pending == .proposed)
        try await Task.sleep(for: .milliseconds(90))
        #expect(device.issued == [blue])
    }

    @Test func noFrameBeforeApprovalAndNoControlInPreview() async throws {
        let (loop, bridge) = setup(live: false)
        #expect(throws: AssistantError.self) { try bridge.grant() }
        loop.ingest(try sample(1))
        #expect(throws: AssistantError.self) { try bridge.observe() }
        try bridge.grant()
        let shot = try bridge.observe()
        #expect(shot.jpeg == Data([1]))
        await #expect(throws: AssistantError.self) { try await bridge.perform(id: shot.id, action: .type("no")) }
        loop.stop()
        #expect(!bridge.authorized && device.issued.isEmpty)
        #expect(throws: AssistantError.self) { try bridge.observe() }
    }

    @Test func rejectStaleReplacedAndInterruptedFrames() async throws {
        let (loop, bridge) = setup()
        loop.ingest(try sample(0, old: true))
        try bridge.grant()
        #expect(throws: AssistantError.self) { try bridge.observe() }
        loop.ingest(try sample(1))
        let replaced = try bridge.observe()
        let latest = try bridge.observe()
        await #expect(throws: AssistantError.self) { try await bridge.perform(id: replaced.id, action: .type("no")) }
        loop.userTookOver()
        await #expect(throws: AssistantError.self) { try await bridge.perform(id: latest.id, action: .type("no")) }
        #expect(bridge.authorized && device.issued.isEmpty)
        loop.stop()
    }

    @Test func changedScreenCannotBeUsedForInput() async throws {
        let (loop, bridge) = setup()
        loop.ingest(try sample(1))
        try bridge.grant()
        let frame = try bridge.observe()
        loop.ingest(try sample(240))
        await #expect(throws: AssistantError.self) { try await bridge.perform(id: frame.id, action: .type("old")) }
        #expect(device.issued.isEmpty)
        loop.stop()
    }

    @Test func issueOnceWaitForFeedbackAndPreventReplay() async throws {
        let (loop, bridge) = setup()
        loop.ingest(try sample(1))
        try bridge.grant()
        let frame = try bridge.observe()
        let input = Task { try await bridge.perform(id: frame.id, action: .type("Sky42")) }
        for _ in 0..<50 where loop.phase != .observing { try await Task.sleep(for: .milliseconds(5)) }
        #expect(loop.phase == .observing)
        loop.ingest(try sample(10))
        _ = try await input.value
        await #expect(throws: AssistantError.self) { try await bridge.perform(id: frame.id, action: .type("Sky42")) }
        #expect(device.issued == [.type("Sky42")])
        let next = try bridge.observe()
        loop.stop()
        await #expect(throws: AssistantError.self) { try await bridge.perform(id: next.id, action: .type("late")) }
    }

    @Test func deniedActionConsumesTicketAndCannotIssueInput() async throws {
        let loop = LiveLoop(device: device)
        loop.start(planner: nil, live: true, automatic: true)
        let agent = AgentAccess(loop: loop, scope: InputScope(type: false))
        loop.ingest(try sample(1))
        try agent.grant()
        let shot = try agent.observe()
        await #expect(throws: AssistantError.self) { try await agent.perform(id: shot.id, action: .type("blocked")) }
        let click = Action.click(try Position(x: 0.2, y: 0.5))
        await #expect(throws: AssistantError.self) { try await agent.perform(id: shot.id, action: click) }
        #expect(device.issued.isEmpty && agent.authorized)
        loop.stop()
    }

    @Test func codexAcceptsOnlyValidModelIDsAndNoRawAudio() async throws {
        let file = URL(fileURLWithPath: "/not-a-cli")
        #expect(throws: AssistantError.self) { try CodexPlanner(executable: file, model: "--flag") }
        let planner = try CodexPlanner(executable: file, model: "test-1.2")
        await #expect(throws: AssistantError.self) {
            try await planner.reply(jpeg: Data([1]), pcm: Data([1]), text: "test", history: []) { _ in }
        }
    }

    @Test func aPlanConsumesOneTicketAndWaitsForEachScreenChange() async throws {
        let (loop, bridge) = setup()
        defer { loop.stop() }
        loop.ingest(try sample(1))
        try bridge.grant()
        let shot = try bridge.observe()
        let a = try Position(x: 0.2, y: 0.5), b = try Position(x: 0.7, y: 0.5)
        let plan = Task { try await bridge.perform(id: shot.id, action: .click(a), following: [b]) }
        for step in 1...2 {
            for _ in 0..<100 where loop.phase != .observing { try await Task.sleep(for: .milliseconds(2)) }
            try #require(loop.phase == .observing)
            #expect(device.issued.count == step)
            loop.ingest(try sample(UInt8(step+1)))
        }
        _ = try await plan.value
        #expect(device.issued == [.click(a), .click(b)])
        await #expect(throws: AssistantError.self) { try await bridge.perform(id: shot.id, action: .click(a)) }
    }

    @Test func changedTargetsRevocationAndTakeoverAbortRemainingClicks() async throws {
        let a = try Position(x: 0.2, y: 0.5), b = try Position(x: 0.7, y: 0.5)
        for cause in ["change","revoke","takeover","lostLease","cancel"] {
            device.issued.removeAll()
            let (loop, bridge) = setup()
            defer { loop.stop() }
            loop.ingest(try sample(1))
            try bridge.grant()
            let shot = try bridge.observe()
            let plan = Task { try await bridge.perform(id: shot.id, action: .click(a), following: [b]) {
                if cause == "lostLease" && !self.device.issued.isEmpty { throw CancellationError() }
            } }
            for _ in 0..<100 where loop.phase != .observing { try await Task.sleep(for: .milliseconds(2)) }
            try #require(loop.phase == .observing)
            switch cause {
            case "revoke": loop.stop()
            case "takeover": loop.userTookOver()
            case "cancel": plan.cancel()
            default: loop.ingest(try sample(cause == "change" ? 200 : 2))
            }
            await #expect(throws: (any Error).self) { try await plan.value }
            #expect(device.issued == [.click(a)])
        }
    }

    @Test func invalidPlansCannotEvenStart() async throws {
        let (loop, bridge) = setup()
        defer { loop.stop() }
        loop.ingest(try sample(1))
        try bridge.grant()
        let a = try Position(x: 0.2, y: 0.5), b = try Position(x: 0.7, y: 0.5)
        for (first, rest) in [(Action.click(a), [a]), (.type("test"), [b]), (.click(a), [b,b,b])] {
            let id = try bridge.observe().id
            await #expect(throws: AssistantError.self) { try await bridge.perform(id: id, action: first, following: rest) }
        }
        #expect(device.issued.isEmpty)
    }
}
