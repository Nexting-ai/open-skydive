import AssistantCore
import Foundation
import Testing

private struct UnusedLocalModel: OmniInference {
    func reply(jpeg: Data, pcm: Data?, text: String?, history: [String],
               onDelta: @escaping @Sendable (String) async -> Void) async throws -> Action {
        throw AssistantError("Continuous clicks should not start local inference")
    }
}

/// In-memory device and socket. Only the actual response.create turn can be answered.
@MainActor private final class ClickPeer: LiveDevice, RealtimeTransport {
    typealias Object = [String: Any]
    private var emit: (@MainActor (RealtimeEvent) -> Void)?
    private var answered = Set<String>()
    var sent = [Object]()
    var actions = [Action]()
    var clickPreparationTime: Duration = .zero
    var issued = [ContinuousClock.Instant]()
    var closed = false

    func open(onEvent: @escaping @MainActor (RealtimeEvent) -> Void,
              onFailure: @escaping @MainActor (String) -> Void) throws { emit = onEvent }
    func close() { closed = true }
    func send(_ line: String) throws {
        let event = try JSONSerialization.jsonObject(with: Data(line.utf8))
        sent.append(try #require(event as? Object))
    }

    func performLive(_ action: Action, on frame: Frame, validate: @escaping @MainActor () throws -> Void) async throws {
        if clickPreparationTime > .zero {
            try validate()
            try await Task.sleep(for: clickPreparationTime)
        }
        try validate()
        issued.append(.now)
        actions.append(action)
    }

    func receive(_ event: Object) throws {
        let json = try JSONSerialization.data(withJSONObject: event)
        let callback = try #require(emit)
        callback(try RealtimeWire.parse(String(decoding: json, as: UTF8.self)))
    }

    func reply(_ text: String, beforeDone: () throws -> Void = {}) throws {
        let request = try #require(sent.last)
        try #require(request["type"] as? String == "response.create")
        let response = try #require(request["response"] as? Object)
        let metadata = try #require(response["metadata"] as? [String: String])
        let turn = try #require(metadata["turn"])
        let inserted = answered.insert(turn).inserted
        try #require(inserted)
        let id = "resp_\(answered.count)"
        let created: Object = ["id": id, "metadata": metadata]
        try receive(["type": "response.created", "response": created])
        try receive(["type": "response.output_text.delta", "response_id": id, "delta": text])
        try beforeDone()
        let part: Object = ["type": "output_text", "text": text]
        let item: Object = ["type": "message", "role": "assistant", "content": [part]]
        let final: Object = ["id": id, "status": "completed", "output": [item]]
        try receive(["type": "response.done", "response": final])
    }
}

@MainActor struct RealtimeClicksTests {
    private let peer = ClickPeer()

    private func frame(_ id: UInt8, mark: Double? = nil, sidebar: Bool = false,
                       pid: Int32? = 42) throws -> LiveSample {
        var pixels = [UInt8](repeating: 255, count: Scene.width * Scene.height)
        if let mark {
            let center = Scene.width * (Scene.height / 2) + Int(mark * Double(Scene.width))
            for i in -3...3 { pixels[center + i] = 0 }
        }
        if sidebar {
            for y in 0..<Scene.height {
                for x in 0..<16 { pixels[y * Scene.width + x] = 0 }
            }
        }
        let frame = Frame(jpeg: Data([id]), bounds: CGRect(x: 0, y: 0, width: 640, height: 360),
                          displayID: 1, targetPID: pid)
        return LiveSample(frame: frame, scene: try Scene(pixels))
    }

    private func preview(automatic: Bool = true, pid: Int32? = 42, local: Bool = false) throws -> RealtimeConversation {
        let loop = LiveLoop(device: peer)
        loop.start(planner: nil, live: true, automatic: automatic)
        let session = RealtimeConversation(loop: loop, backend: local ? .local(UnusedLocalModel()) : .socket(peer))
        loop.ingest(try frame(1, mark: 0.25, pid: pid))
        return session
    }

    private func start(continuous: Bool = true) throws -> RealtimeConversation {
        let session = try preview()
        if continuous { session.consent(audio: false, continuousClicks: true) }
        else { session.consent(audio: false) }
        let update = try #require(peer.sent.first)
        try #require(update["type"] as? String == "session.update")
        let config = try #require(update["session"] as? ClickPeer.Object)
        try peer.receive(["type": "session.updated", "session": config])
        try #require(session.state == .connected)
        session.submit("Click the moving target")
        return session
    }

    private func click(_ x: Double) -> String {
        #"{"action":"click","x":\#(x),"y":0.5}"#
    }

    private func send(_ x: Double, in session: RealtimeConversation) async throws {
        let sent = peer.actions.count
        try peer.reply(click(x))
        let limit = ContinuousClock.now + .seconds(2)
        while peer.actions.count == sent && ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(2))
        }
        let expected = Action.click(try Position(x: x, y: 0.5))
        try #require(peer.actions.count == sent + 1)
        #expect(peer.actions.last == expected)
        #expect(session.loop.phase == .observing || session.state == .closed)
    }

    @Test(arguments: ["manual", "missingPID", "zeroPID", "local"])
    func continuousRequiresAutomaticSocketAndBoundTarget(_ condition: String) throws {
        let pid: Int32? = condition == "missingPID" ? nil : (condition == "zeroPID" ? 0 : 42)
        let session = try preview(automatic: condition != "manual", pid: pid, local: condition == "local")
        session.consent(audio: false, continuousClicks: true)
        #expect(session.state == .closed && !session.loop.active)
        #expect(!session.loop.continuousClicks && peer.sent.isEmpty && peer.actions.isEmpty)
    }

    @Test func defaultConsentStillEndsOnSixthClick() async throws {
        let session = try start(continuous: false)
        defer { session.loop.stop() }
        session.consent(audio: false, continuousClicks: true)
        #expect(!session.loop.continuousClicks && session.loop.remainingInputs == 6)
        for i in 0..<6 {
            try await send(0.1 + Double(i) / 10, in: session)
            if i < 5 { session.loop.ingest(try frame(UInt8(i + 2))) }
        }
        #expect(session.state == .closed && peer.closed && peer.actions.count == 6)
    }

    @Test func sevenClicksWithLocalChangesAndOneConsent() async throws {
        let session = try start()
        defer { session.loop.stop() }
        for i in 0..<7 {
            let x = i.isMultiple(of: 2) ? 0.25 : 0.75
            try await send(x, in: session)
            session.loop.ingest(try frame(UInt8(i + 2), mark: 1 - x))
        }
        #expect(session.loop.continuousClicks && session.state == .connected)
        #expect(session.loop.phase == .streaming && session.imageCount == 8)
        #expect(peer.actions.count == 7 && session.loop.remainingInputs == LiveLoop.continuousClickLimit - 7)
    }

    @Test func consecutiveClicksAreBlockedEvenWhenTheTargetChanges() async throws {
        let session = try start()
        defer { session.loop.stop() }
        try await send(0.25, in: session)
        session.loop.ingest(try frame(2, mark: 0.75))
        try peer.reply(click(0.25))
        #expect(session.loop.phase == .ready && session.loop.proposal == nil)
        #expect(peer.actions.count == 1)
    }

    @Test func animatedSidebarCannotAuthorizeReturnToUnchangedPoint() async throws {
        let session = try start()
        defer { session.loop.stop() }
        try await send(0.25, in: session)
        let second = try frame(2, mark: 0.75)
        session.loop.ingest(second)
        try await send(0.75, in: session)
        let third = try frame(3, mark: 0.75, sidebar: true)
        #expect(third.scene.differs(from: second.scene))
        session.loop.ingest(third)
        try peer.reply(click(0.25))
        #expect(session.loop.phase == .ready && session.loop.proposal == nil)
        #expect(peer.actions.count == 2)
    }

    @Test func adjacentAnimationIsNotAChangeAtTheTarget() async throws {
        let session = try start()
        defer { session.loop.stop() }
        try await send(0.25, in: session)
        session.loop.ingest(try frame(2))
        try await send(0.75, in: session)
        var pixels = [UInt8](repeating: 255, count: Scene.width * Scene.height)
        let neighbor = Scene.width * (Scene.height / 2 + 4) + Scene.width / 4
        for i in -2...2 { pixels[neighbor + i] = 0 }
        session.loop.ingest(try LiveSample(frame: frame(3).frame, scene: Scene(pixels)))
        try peer.reply(click(0.25))
        #expect(session.loop.phase == .ready && session.loop.proposal == nil)
        #expect(peer.actions.count == 2)
    }

    @Test func delayedFocusStillLeavesTimeToInterruptAndDoesNotDispatchEarly() async throws {
        peer.clickPreparationTime = .milliseconds(30)
        let session = try start()
        defer { session.loop.stop() }
        try await send(0.25, in: session)
        session.loop.ingest(try frame(2, mark: 0.75))
        try peer.reply(click(0.75))
        session.loop.approve() // even a stray call must respect the scheduled time
        // A busy test executor may resume this test after the window.
        // In either case the actual dispatch interval is checked below.
        if ContinuousClock.now - peer.issued[0] < .milliseconds(119) {
            #expect(session.loop.phase == .proposed)
        }
        let deadline = ContinuousClock.now + .seconds(2)
        while peer.issued.count < 2 && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(2))
        }
        try #require(peer.issued.count == 2)
        #expect(peer.issued[1] - peer.issued[0] >= .milliseconds(149))
    }

    @Test func oneFreshDecisionAfterSceneChangeAndNoRetryLoop() throws {
        let session = try start()
        defer { session.loop.stop() }
        try peer.reply(click(0.25)) { session.loop.ingest(try frame(2, sidebar: true)) }
        #expect(peer.actions.isEmpty && session.loop.phase == .streaming)
        #expect(session.loop.frozen?.frame.jpeg == Data([2]))
        try peer.reply(click(0.75)) { session.loop.ingest(try frame(3)) }
        #expect(session.loop.phase == .ready && peer.actions.isEmpty)
        #expect(peer.sent.filter { $0["type"] as? String == "response.create" }.count == 2)
    }

    @Test func takeoverDropsQueuedSceneRefresh() throws {
        let session = try start()
        defer { session.loop.stop() }
        try peer.reply(click(0.25)) {
            session.loop.ingest(try frame(2, sidebar: true))
            session.userTookOver()
        }
        #expect(peer.actions.isEmpty && session.loop.phase == .ready)
        #expect(peer.sent.filter { $0["type"] as? String == "response.create" }.count == 1)
    }

    @Test func typingClosesContinuousSessionWithoutInput() throws {
        let session = try start()
        try peer.reply(#"{"action":"type","text":"unexpected"}"#)
        #expect(session.state == .closed && peer.closed && peer.actions.isEmpty)
        #expect(!session.loop.continuousClicks)
    }

    @Test func changedPIDInvalidatesLateReply() throws {
        let session = try start()
        try peer.reply(click(0.25)) { session.loop.ingest(try frame(2, pid: 43)) }
        #expect(session.state == .closed && peer.closed && peer.actions.isEmpty)
    }

    @Test func interruptRejectsCompletedResponseAfterDelta() throws {
        let session = try start()
        defer { session.loop.stop() }
        try peer.reply(click(0.25)) {
            #expect(session.loop.phase == .streaming && peer.actions.isEmpty)
            session.interrupt()
        }
        #expect(peer.sent.contains { $0["type"] as? String == "response.cancel" })
        #expect(session.loop.phase == .ready && session.loop.proposal == nil && peer.actions.isEmpty)
    }

    @Test(arguments: ["interrupt", "takeover", "close"])
    func cancelScheduledClickBeforeItCanReachDevice(_ event: String) async throws {
        let session = try start()
        defer { session.loop.stop() }
        try await send(0.25, in: session)
        session.loop.ingest(try frame(2, mark: 0.75))
        try peer.reply(click(0.75))
        try #require(session.loop.proposal != nil)
        switch event {
        case "close": session.close()
        case "takeover": session.userTookOver()
        default: session.interrupt()
        }
        try await Task.sleep(for: .milliseconds(200))
        #expect(session.loop.proposal == nil && peer.actions.count == 1)
        if event == "close" {
            #expect(session.state == .closed && !session.loop.active && !session.loop.continuousClicks)
        } else {
            #expect(session.state == .connected && session.loop.phase == .ready)
        }
    }
}
