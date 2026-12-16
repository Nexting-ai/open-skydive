import Foundation
import Testing
@testable import AssistantCore

@MainActor private final class NavigationDevice: LiveDevice {
    func performLive(_ action: Action, on frame: Frame, validate: @escaping @MainActor () throws -> Void) async throws {
        Issue.record("Navigation must never fall back to arbitrary desktop input")
        throw CancellationError()
    }
}

@MainActor struct NavigationPlanTests {
    private func plan(_ keys: [String]) throws -> NavigationPlan {
        try NavigationPlan(["action": "navigate", "keys": keys])
    }

    @Test func strictKeysAndAddress() throws {
        for key in NavigationPlan.Key.allCases {
            #expect(try plan([key.rawValue]).keys == [key])
        }
        for values in [[], ["return"], ["cmd+l"], ["down", "enter"], ["page_up", "left"],
                       ["address", "address"], Array(repeating: "down", count: 7)] {
            #expect(throws: AssistantError.self) { try plan(values) }
        }
        #expect(throws: AssistantError.self) {
            try NavigationPlan(["action": "navigate", "keys": ["left"], "modifiers": ["command"]] as [String: Any])
        }
        #expect(BrowserAddress.valid("https://example.org/a?b=1"))
        #expect(BrowserAddress.matches("https://example.org/", expected: "https://example.org"))
        #expect(!BrowserAddress.matches("https://example.org/fake", expected: "https://example.org"))
        #expect(!BrowserAddress.matches("https://other.example.org/", expected: "https://example.org"))
        #expect(!BrowserAddress.matches("http://example.org", expected: "https://example.org"))
        for address in ["", "https://", "file:///a", "javascript:void(0)", "https://a@b", "https://a b",
                        "https://a\n", "https://a\\b", "https://a:p@b"] {
            #expect(!BrowserAddress.valid(address))
        }
    }

    private func frame(_ byte: UInt8 = 0, pid: Int32 = 42) throws -> LiveSample {
        let frame = Frame(jpeg: Data([byte]), bounds: CGRect(x: 0, y: 0, width: 320, height: 240), targetPID: pid)
        return LiveSample(frame: frame, scene: try Scene(Array(repeating: byte, count: Scene.width * Scene.height)))
    }

    private func start(typing: Bool = true) throws -> (LiveLoop, AgentAccess, String) {
        let loop = LiveLoop(device: NavigationDevice())
        let access = AgentAccess(loop: loop, scope: InputScope(type: typing))
        loop.start(planner: nil, live: true, automatic: true)
        loop.targetAvailable = { true }
        loop.ingest(try frame())
        try access.grant()
        return (loop, access, try access.observe().id)
    }

    @Test func oneTicketAndOneSharedBudget() async throws {
        let (loop, access, ticket) = try start()
        var sent: [NavigationPlan.Key] = []
        let dispatch: AgentAccess.KeySender = { key, _, check in
            try check()
            let time = ContinuousClock.now
            sent.append(key)
            loop.ingest(try frame())
            return time
        }
        let first = try plan(["left", "right", "up", "down", "left"])
        let count = try await access.navigate(id: ticket, plan: first, validate: {}, send: dispatch)
        #expect(count == 5 && sent == first.keys && loop.remainingInputs == 1)
        await #expect(throws: AssistantError.self) {
            try await access.navigate(id: ticket, plan: plan(["left"]), validate: {}, send: dispatch)
        }
        let tooMany = try access.observe().id
        await #expect(throws: AssistantError.self) {
            try await access.navigate(id: tooMany, plan: plan(["up", "down"]), validate: {}, send: dispatch)
        }
        #expect(loop.remainingInputs == 1)
        _ = try await access.navigate(id: access.observe().id, plan: plan(["page_down"]), validate: {}, send: dispatch)
        #expect(sent == first.keys + [.pageDown] && loop.remainingInputs == 0)
        await #expect(throws: AssistantError.self) {
            try await access.navigate(id: access.observe().id, plan: plan(["down"]), validate: {}, send: dispatch)
        }
        await #expect(throws: AssistantError.self) {
            try await access.perform(id: access.observe().id, action: .type("must not be sent"))
        }
        #expect(sent.count == 6 && loop.phase == .ready)
    }

    @Test(arguments: ["takeover", "voice", "focus", "target", "disconnect", "missing-frame"])
    func stopDuringBurst(reason: String) async throws {
        let (loop, access, ticket) = try start()
        var sent = 0
        let dispatch: AgentAccess.KeySender = { _, _, check in
            try check()
            let time = ContinuousClock.now
            sent += 1
            if reason != "missing-frame" { loop.ingest(try frame()) }
            switch reason {
            case "takeover": loop.userTookOver()
            case "voice": loop.hearing("等等，改成向右")
            case "focus": loop.targetAvailable = { false }
            case "target": loop.ingest(try frame(pid: 99))
            case "disconnect": loop.stop()
            default: break
            }
            return time
        }
        await #expect(throws: AssistantError.self) {
            try await access.navigate(id: ticket, plan: plan(["up", "left", "down"]), validate: {}, send: dispatch)
        }
        #expect(sent == 1)
        #expect(loop.phase != .executing)
    }

    @Test(arguments: ["permission", "scene", "between-checks"])
    func rejectBeforeDelivery(reason: String) async throws {
        let (loop, access, ticket) = try start(typing: reason != "permission")
        if reason == "scene" { loop.ingest(try frame(255)) }
        let dispatch: AgentAccess.KeySender = { _, _, check in
            if reason == "between-checks" { loop.interrupt() }
            try check()
            Issue.record("Dispatched to an invalid target")
            return .now
        }
        await #expect(throws: AssistantError.self) {
            try await access.navigate(id: ticket, plan: plan(["left"]), validate: {}, send: dispatch)
        }
    }
}

extension NavigationPlanTests {
    @Test func onlyUnambiguousSpokenDirections() throws {
        #expect(try SessionAction("按左方向键。") == .navigation(plan(["left"])))
        #expect(try SessionAction("按方向键左、下、右") == .navigation(plan(["left", "down", "right"])))
        #expect(try SessionAction("Press up arrow") == .navigation(plan(["up"])))
        #expect(try SessionAction("向下翻页") == .navigation(plan(["page_down"])))
        for phrase in ["按方向键", "左", "按方向键右上", "按左方向键吗？", "不要按左方向键",
                       "按方向键左，不对，右", "按方向键左、下、下、上、左、右、下", "press enter", "在地址栏回车"] {
            #expect(SessionAction(phrase) == nil)
        }
        #expect(VoiceIntent("玩一下 2048，连续走六步") == .visual)
        #expect(VoiceIntent("玩一下 2048连续走六步 ，尽量合并数字。") == .visual)
        #expect(VoiceIntent("玩一下这个游戏。") == .visual)
        #expect(VoiceIntent("玩一下 1 分钟") == .ordinary)
        #expect(VoiceIntent("玩一下这个游戏是什么意思") == .textOnly)
        #expect(VoiceIntent("玩一下这个游戏的想法") == .ordinary)
    }

    @Test(arguments: [LocalSession.Engine.cc, .codex])
    func temporaryVoiceChatCanDirectBrowserKeys(engine: LocalSession.Engine) async throws {
        let loop = LiveLoop(device: NavigationDevice())
        let selected = SessionExecutor.Destination.temporary(engine, owner: UUID())
        let runner = SessionExecutor(destination: selected, loop: loop, pid: 42)
        loop.start(planner: nil, live: true, automatic: true)
        loop.targetAvailable = { true }
        loop.ingest(try frame())
        let command = try #require(SessionAction("按方向键左、下、右"))
        var received: [NavigationPlan.Key] = []
        let n = try await runner.execute(command, in: selected, navigation: { key, _, check in
            try check()
            let tick = ContinuousClock.now
            received.append(key)
            loop.ingest(try frame())
            return tick
        })
        #expect(n == 3 && received == [.left, .down, .right])
        runner.stop()
    }
}
