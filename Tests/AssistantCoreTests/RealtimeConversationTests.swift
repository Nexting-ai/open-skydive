import AssistantCore
import Foundation
import Testing

@MainActor private final class RecordedLink: RealtimeTransport {
    var sent = [String]()
    var opens = 0
    var closed = false
    var rejectCancel = false
    var emit: (@MainActor (RealtimeEvent) -> Void)?
    func open(onEvent: @escaping @MainActor (RealtimeEvent) -> Void,
              onFailure: @escaping @MainActor (String) -> Void) throws {
        opens += 1
        emit = onEvent
    }
    func send(_ line: String) throws {
        if rejectCancel && line.contains("response.cancel") { throw AssistantError("cancel refused") }
        sent.append(line)
    }
    func close() { closed = true }
    var turns: [String] {
        sent.compactMap { line in
            let e = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
            let response = e?["response"] as? [String: Any]
            return (response?["metadata"] as? [String: String])?["turn"]
        }
    }
}

@MainActor private final class RecordingDevice: LiveDevice {
    var actions = [Action]()
    func performLive(_ action: Action, on frame: Frame, validate: @escaping @MainActor () throws -> Void) async throws {
        try validate()
        actions.append(action)
    }
}

@MainActor struct RealtimeConversationTests {
    private let device = RecordingDevice()
    private let link = RecordedLink()
    private let loud = Data(repeating: 16, count: 960 * 3)

    private func frame(_ n: UInt8 = 1) throws -> LiveSample {
        let frame = Frame(jpeg: Data([n]), bounds: CGRect(x: 0, y: 0, width: 640, height: 480),
                          displayID: 1, targetPID: 100)
        return LiveSample(frame: frame, scene: try Scene(Array(repeating: n, count: Scene.width * Scene.height)))
    }

    private func start() throws -> RealtimeConversation {
        let loop = LiveLoop(device: device)
        loop.start(planner: nil, live: true)
        let session = RealtimeConversation(loop: loop, backend: .socket(link))
        loop.ingest(try frame())
        return session
    }

    @Test func separateMediaConsentAndShutdown() throws {
        let session = try start()
        session.observe()
        session.audio(loud)
        session.submit("do not send")
        #expect(link.opens == 0 && link.sent.isEmpty)
        session.consent(audio: false)
        #expect(link.sent.count == 1 && session.imageCount == 0)
        link.emit?(.ready)
        session.observe()
        session.audio(loud)
        #expect(session.imageCount == 1 && session.audioBytes == 0)
        session.enableAudio()
        session.audio(loud)
        #expect(session.speaking && session.audioBytes == loud.count)
        session.mute()
        session.audio(loud)
        link.emit?(.speechStarted)
        link.emit?(.speechCommitted("stale"))
        #expect(!session.speaking && link.turns.isEmpty && session.audioBytes == loud.count)
        session.loop.stop()
        let count = link.sent.count
        session.observe()
        session.enableAudio()
        session.audio(loud)
        session.submit("old")
        #expect(link.closed && session.state == .closed && link.sent.count == count)
    }

    @Test func speechOvertakesUnacknowledgedResponseAndKeepsReceipts() async throws {
        let session = try start()
        session.consent(audio: true)
        link.emit?(.ready)
        session.submit("old")
        let old = try #require(link.turns.first)
        session.audio(loud)
        #expect(session.loop.phase == .ready)
        link.emit?(.speechStarted)
        link.emit?(.speechCommitted("new"))
        link.emit?(.speechCommitted("new"))
        #expect(link.turns.count == 1)
        link.emit?(.created(id: "a", turn: old))
        #expect(link.sent.last?.contains("response.cancel") == true)
        link.emit?(.delta(id: "a", text: "stale"))
        #expect(session.loop.draft.isEmpty)
        link.emit?(.failed(id: "a", message: "cancelled"))
        #expect(link.turns.count == 2)
        link.emit?(.created(id: "b", turn: link.turns.last))
        link.emit?(.done(id: "a", text: #"{"action":"type","text":"old"}"#))
        link.emit?(.delta(id: "b", text: "new"))
        session.loop.approve()
        #expect(session.loop.draft == "new" && device.actions.isEmpty)
        link.emit?(.done(id: "b", text: #"{"action":"type","text":"new"}"#))
        #expect(session.loop.proposal == .type("new") && device.actions.isEmpty)
        session.loop.approve()
        let deadline = ContinuousClock.now + .seconds(1)
        while session.loop.phase == .executing && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(1))
        }
        session.loop.ingest(try frame(2))
        #expect(link.turns.count == 3)
        session.submit("change")
        #expect(session.loop.history == [.type("new")] && device.actions == [.type("new")])
        session.loop.stop()
    }

    @Test func coalescesScreenChangesEvenIfCaptureGoesIdle() async throws {
        let session = try start()
        session.consent(audio: false)
        link.emit?(.ready)
        for n: UInt8 in [80, 100, 200] {
            session.loop.ingest(try frame(n))
            session.observe()
        }
        #expect(session.imageCount == 1)
        let deadline = ContinuousClock.now + .seconds(2)
        while session.imageCount == 1 && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(session.imageCount == 2)
        #expect(link.sent.last?.contains(Data([200]).base64EncodedString()) == true)
        session.loop.stop()
    }

    @Test func cancelFailureCannotRestartStoppedLoop() throws {
        let session = try start()
        session.consent(audio: true)
        link.emit?(.ready)
        session.submit("old")
        link.emit?(.created(id: "r", turn: link.turns.first))
        link.rejectCancel = true
        session.audio(loud)
        #expect(link.closed && !session.loop.active && session.loop.latest == nil)
        #expect(device.actions.isEmpty)
    }
}
