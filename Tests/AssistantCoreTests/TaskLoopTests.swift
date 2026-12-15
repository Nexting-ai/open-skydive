import AssistantCore
import CoreGraphics
import Foundation
import Testing

@MainActor private final class MockDesktop: Desktop {
    var captures = 0
    var actions: [Action] = []
    var deny = false
    var slow = false
    var age: Duration = .zero
    var executing = false

    func capture() async throws -> Frame {
        captures += 1
        if deny { throw AssistantError("permission denied") }
        return Frame(jpeg: Data([UInt8(captures)]), bounds: CGRect(x: 0, y: 0, width: 100, height: 60),
                     capturedAt: .now - age)
    }

    func perform(_ action: Action, on frame: Frame) async throws {
        executing = true
        defer { executing = false }
        if slow { try await Task.sleep(for: .seconds(5)) }
        try Task.checkCancellation()
        actions.append(action)
    }
}

private actor MockPlanner: VisionPlanner {
    var inputs: [PlannerInput] = []
    let action: Action
    init(_ action: Action = .type("sample")) { self.action = action }
    func next(_ observation: PlannerInput) -> Action {
        inputs.append(observation)
        return action
    }
}

private actor LatePlanner: VisionPlanner {
    var continuation: CheckedContinuation<Action, Never>?
    func next(_ observation: PlannerInput) async -> Action {
        await withCheckedContinuation { continuation = $0 }
    }
    func respond() {
        continuation?.resume(returning: .type("late"))
        continuation = nil
    }
}

@MainActor private func waitUntil(_ ready: @MainActor () async -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(4)
    while !(await ready()) {
        if ContinuousClock.now > deadline { throw AssistantError("Timed out waiting for state") }
        try await Task.sleep(for: .milliseconds(5))
    }
}

@MainActor struct TaskLoopTests {
    @Test func offlineNoteNeverTouchesDesktop() async throws {
        let desktop = MockDesktop()
        let loop = TaskLoop(desktop: desktop)
        loop.startDemo("买牛奶")
        try await waitUntil { !loop.phase.running }
        #expect(loop.phase == .finished)
        #expect(try loop.history == [.click(Position(x: 0.5, y: 0.55)), .type("买牛奶")])
        #expect(desktop.captures == 0)
        #expect(desktop.actions.isEmpty)
    }

    @Test func localAndRemotePreview() async throws {
        let desktop = MockDesktop()
        let planner = MockPlanner()
        let loop = TaskLoop(desktop: desktop)
        loop.previewScreen()
        try await waitUntil { loop.phase == .finished }
        #expect(loop.frame?.jpeg == Data([1]))
        loop.startRemote("find", planner: planner, destination: "mock", live: false)
        try await waitUntil { loop.phase == .consent }
        loop.recapture()
        try await waitUntil { loop.phase == .consent }
        #expect(await planner.inputs.isEmpty)
        loop.consentToSend()
        loop.consentToSend()
        try await waitUntil { loop.phase == .finished }
        loop.approveAction()
        #expect(await planner.inputs.map { $0.frame.jpeg } == [Data([3])])
        #expect(loop.proposal == .type("sample"))
        #expect(desktop.actions.isEmpty)
    }

    @Test func eachStepNeedsTwoSeparateApprovals() async throws {
        let desktop = MockDesktop()
        let planner = MockPlanner(.click(try Position(x: 0.1, y: 0.8)))
        let loop = TaskLoop(desktop: desktop)
        loop.startRemote("find", planner: planner, destination: "mock", live: true)
        for i in 0..<TaskLoop.maxActions {
            try await waitUntil { loop.phase == .consent }
            loop.approveAction()
            #expect(await planner.inputs.count == i)
            loop.consentToSend()
            try await waitUntil { loop.phase == .approval }
            #expect(desktop.actions.count == i)
            #expect(await planner.inputs.last?.history == desktop.actions)
            loop.approveAction()
            loop.approveAction()
        }
        try await waitUntil { loop.phase == .finished }
        #expect(desktop.actions.count == TaskLoop.maxActions)
        #expect(desktop.captures == TaskLoop.maxActions)
    }

    @Test func stopWhileAwaitingConsent() async throws {
        let desktop = MockDesktop()
        let planner = MockPlanner()
        let loop = TaskLoop(desktop: desktop)
        loop.startRemote("find", planner: planner, destination: "mock", live: true)
        try await waitUntil { loop.phase == .consent }
        loop.stop()
        loop.consentToSend()
        loop.approveAction()
        #expect(loop.frame == nil)
        #expect(loop.phase == .stopped)
        #expect(await planner.inputs.isEmpty)
        #expect(desktop.actions.isEmpty)
    }

    @Test func staleReplyCannotAdvanceReplacementTask() async throws {
        let desktop = MockDesktop()
        let planner = LatePlanner()
        let loop = TaskLoop(desktop: desktop)
        loop.startRemote("first", planner: planner, destination: "mock", live: true)
        try await waitUntil { loop.phase == .consent }
        loop.consentToSend()
        try await waitUntil { await planner.continuation != nil }
        loop.stop()
        loop.startRemote("next", planner: MockPlanner(), destination: "mock", live: true)
        try await waitUntil { loop.phase == .consent }
        await planner.respond()
        try await Task.sleep(for: .milliseconds(50))
        loop.approveAction()
        #expect(loop.phase == .consent)
        #expect(loop.goal == "next")
        #expect(loop.proposal == nil)
        #expect(desktop.actions.isEmpty)
    }

    @Test func stopInFlightActionPreventsNextCapture() async throws {
        let desktop = MockDesktop()
        desktop.slow = true
        let loop = TaskLoop(desktop: desktop)
        loop.startRemote("type", planner: MockPlanner(), destination: "mock", live: true)
        try await waitUntil { loop.phase == .consent }
        loop.consentToSend()
        try await waitUntil { loop.phase == .approval }
        loop.approveAction()
        try await waitUntil { desktop.executing }
        loop.stop()
        try await waitUntil { !desktop.executing }
        #expect(loop.phase == .stopped)
        #expect(desktop.actions.isEmpty)
        #expect(desktop.captures == 1)
    }

    @Test func staleFrameIsNeverExecuted() async throws {
        let desktop = MockDesktop()
        desktop.age = .seconds(31)
        let loop = TaskLoop(desktop: desktop)
        loop.startRemote("find", planner: MockPlanner(), destination: "mock", live: true)
        try await waitUntil { loop.phase == .consent }
        loop.consentToSend()
        try await waitUntil { loop.phase == .approval }
        loop.approveAction()
        try await waitUntil { loop.phase == .failed }
        #expect(loop.message.contains("30"))
        #expect(desktop.actions.isEmpty)
    }

    @Test func newCaptureRevokesProposalAndRequiresFreshConsent() async throws {
        let desktop = MockDesktop()
        let planner = MockPlanner()
        let loop = TaskLoop(desktop: desktop)
        loop.startRemote("find", planner: planner, destination: "mock", live: true)
        try await waitUntil { loop.phase == .consent }
        loop.consentToSend()
        try await waitUntil { loop.phase == .approval }
        loop.recapture()
        try await waitUntil { loop.phase == .consent }
        loop.approveAction()
        #expect(loop.proposal == nil)
        #expect(await planner.inputs.count == 1)
        #expect(desktop.actions.isEmpty)
    }

    @Test func humanTakeoverCancelsTyping() async throws {
        let desktop = MockDesktop()
        desktop.slow = true
        let loop = TaskLoop(desktop: desktop)
        loop.startRemote("find", planner: MockPlanner(), destination: "mock", live: true)
        try await waitUntil { loop.phase == .consent }
        loop.consentToSend()
        try await waitUntil { loop.phase == .approval }
        loop.approveAction()
        try await waitUntil { desktop.executing }
        loop.userTookOver()
        try await waitUntil { !desktop.executing }
        #expect(loop.phase == .stopped)
        #expect(desktop.actions.isEmpty)
        #expect(desktop.captures == 1)
    }

    @Test func modelReportedDoneDoesNotProduceAnAction() async throws {
        let desktop = MockDesktop()
        let loop = TaskLoop(desktop: desktop)
        loop.startRemote("find", planner: MockPlanner(.done("ok")), destination: "mock", live: true)
        try await waitUntil { loop.phase == .consent }
        loop.consentToSend()
        try await waitUntil { loop.phase == .finished }
        #expect(loop.message.contains("ok"))
        #expect(loop.proposal == nil)
        #expect(desktop.actions.isEmpty)
    }

    @Test func deniedPermissionAndInvalidPluginOutputFailClosed() async throws {
        let desktop = MockDesktop()
        desktop.deny = true
        let planner = MockPlanner(.type("a\tb"))
        let loop = TaskLoop(desktop: desktop)
        loop.startRemote("find", planner: planner, destination: "mock", live: true)
        try await waitUntil { loop.phase == .failed }
        #expect(await planner.inputs.isEmpty)
        desktop.deny = false
        loop.startRemote("find", planner: planner, destination: "mock", live: true)
        try await waitUntil { loop.phase == .consent }
        loop.consentToSend()
        try await waitUntil { loop.phase == .failed }
        loop.approveAction()
        #expect(desktop.actions.isEmpty)
    }
}
