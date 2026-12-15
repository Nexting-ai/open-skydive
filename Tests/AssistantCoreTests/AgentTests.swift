import Foundation
import Testing
@testable import AssistantCore

@MainActor private final class AgentDevice: LiveDevice {
    var issued: [Action] = []
    func performLive(_ action: Action, on frame: Frame, validate: @escaping @MainActor () throws -> Void) async throws {
        try validate()
        issued.append(action)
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
}
