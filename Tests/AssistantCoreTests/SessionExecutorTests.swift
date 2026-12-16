import Foundation
import CoreGraphics
import Testing
@testable import AssistantCore

@MainActor private final class SessionDevice: LiveDevice {
    var actions: [Action] = []
    var hold = false
    var entered = false
    func performLive(_ action: Action, on frame: Frame, validate: @escaping @MainActor () throws -> Void) async throws {
        entered = true
        while hold { try await Task.sleep(for: .milliseconds(2)) }
        try validate()
        actions.append(action)
    }
}

@MainActor struct SessionExecutorTests {
    private let fixtures = LocalSessionTests()
    private let device = SessionDevice()

    private func prepare(_ engine: LocalSession.Engine) throws -> LocalSession {
        let id = fixtures.key
        try fixtures.write(fixtures.codex, [fixtures.meta])
        try fixtures.write(fixtures.cc, [
            #"{"type":"assistant","sessionId":"\#(id)","cwd":"\#(fixtures.root.path)","message":{"stop_reason":"end_turn"}}"#
        ])
        return try #require(fixtures.catalog.recent(engine).first)
    }

    private func frame(_ value: UInt8 = 0) throws -> LiveSample {
        let frame = Frame(jpeg: Data([value]), bounds: CGRect(x: 0, y: 0, width: 320, height: 240), targetPID: 90)
        return LiveSample(frame: frame, scene: try Scene(Array(repeating: value, count: Scene.width*Scene.height)))
    }

    private func setup(_ row: LocalSession, pid: Int32 = 90, live: Bool = true) throws -> SessionExecutor {
        let loop = LiveLoop(device: device)
        loop.start(planner: nil, live: live, automatic: live)
        loop.ingest(try frame())
        loop.targetAvailable = { true }
        loop.refreshAfterInput = { [weak loop] in loop?.ingest(try frame(230)) }
        return SessionExecutor(session: row, loop: loop, pid: pid)
    }

    @Test func strictGrammar() throws {
        #expect(SessionAction("点击蓝色方块。") == .square(.blue, repeatOnChange: false))
        #expect(SessionAction("Keep clicking the green square") == .square(.green, repeatOnChange: true))
        #expect(SessionAction("点击文字帮助") == .label("帮助"))
        #expect(SessionAction("Type text Case Matters") == .type("Case Matters"))
        #expect(SessionAction("輸入文字你好") == .type("你好"))
        for phrase in ["不要点击红块", "点击蓝色方块然后点击红色方块", "输入文字", "type text Hi\nNext", "输入文字星期五，不对，星期三", "点击蓝块？"] {
            #expect(SessionAction(phrase) == nil)
        }
    }

    @Test(arguments: [LocalSession.Engine.cc, .codex])
    func oneValidatedTurnPerExecutor(_ engine: LocalSession.Engine) async throws {
        defer { try? FileManager.default.removeItem(at: fixtures.root) }
        let row = try prepare(engine)
        let runner = try setup(row)
        let n = try await runner.execute(.type("A"), in: row)
        #expect(n == 1 && device.actions == [.type("A")])
        await #expect(throws: AssistantError.self) { try await runner.execute(.type("B"), in: row) }
        runner.stop()
    }

    @Test(arguments: [LocalSession.Engine.cc, .codex])
    func temporaryChatBoundToClientAndMicGeneration(_ engine: LocalSession.Engine) async throws {
        let owner = UUID()
        let loop = LiveLoop(device: device)
        loop.start(planner: nil, live: true, automatic: true)
        loop.ingest(try frame())
        loop.targetAvailable = { true }
        loop.refreshAfterInput = { [weak loop] in loop?.ingest(try frame(230)) }
        let destination = SessionExecutor.Destination.temporary(engine, owner: owner)
        let runner = SessionExecutor(destination: destination, loop: loop, pid: 90)
        defer { runner.stop() }
        let stale: [SessionExecutor.Destination] = [
            .temporary(engine, owner: UUID()),
            .temporary(engine == .cc ? .codex : .cc, owner: owner)
        ]
        for invalid in stale {
            await #expect(throws: AssistantError.self) { try await runner.execute(.type("stale"), in: invalid) }
        }
        #expect(device.actions.isEmpty)
        let count = try await runner.execute(.type("current"), in: destination)
        #expect(count == 1 && device.actions == [.type("current")])
        await #expect(throws: AssistantError.self) { try await runner.execute(.type("again"), in: destination) }
    }

    @Test func rejectsDifferentClientEvenWhenIDsMatchAndRejectsLostAuthority() async throws {
        defer { try? FileManager.default.removeItem(at: fixtures.root) }
        let row = try prepare(.cc)
        let other = try #require(fixtures.catalog.recent(.codex).first)
        let runner = try setup(row)
        await #expect(throws: AssistantError.self) { try await runner.execute(.type("wrong"), in: other) }
        runner.stop()
        for invalid in [try setup(row, pid: 91), try setup(row, live: false), runner] {
            await #expect(throws: AssistantError.self) { try await invalid.execute(.type("no"), in: row) }
            invalid.stop()
        }
        #expect(device.actions.isEmpty)
    }

    @Test func stopBeforeFirstEventCancelsPendingInput() async throws {
        defer { try? FileManager.default.removeItem(at: fixtures.root) }
        let row = try prepare(.codex)
        let runner = try setup(row)
        device.hold = true
        let task = Task { try await runner.execute(.type("stale"), in: row) }
        for _ in 0..<100 where !device.entered { try await Task.sleep(for: .milliseconds(4)) }
        #expect(device.entered)
        runner.stop()
        device.hold = false
        await #expect(throws: AssistantError.self) { try await task.value }
        #expect(device.actions.isEmpty)
    }

    @Test func ambiguousSquaresNeverProduceMidpointClick() throws {
        let ctx = try #require(CGContext(data:nil, width:100, height:100, bitsPerComponent:8,
                                       bytesPerRow:400, space:CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(red:0, green:0.3, blue:1, alpha:1)
        ctx.fill(CGRect(x:5,y:75,width:20,height:20))
        let first = try #require(ctx.makeImage())
        let point = try SessionAction.squareCenter(first, color: .blue)
        #expect(point.x < 0.25 && point.y < 0.25)
        ctx.fill(CGRect(x:70,y:20,width:20,height:20))
        let two = try #require(ctx.makeImage())
        #expect(throws: AssistantError.self) { try SessionAction.squareCenter(two, color:.blue) }
        #expect(throws: AssistantError.self) { try SessionAction.squareCenter(two, color:.red) }
    }
}
