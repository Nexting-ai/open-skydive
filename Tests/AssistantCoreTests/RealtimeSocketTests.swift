import CoreGraphics
import Foundation
import Testing
@testable import AssistantCore

@Test func realtimeSocketAddressValidation() throws {
    for endpoint in ["wss://example.invalid/v1/realtime", "ws://127.0.0.1:9000", "ws://localhost", "ws://[::1]"] {
        let url = try RealtimeSocket.url(endpoint: endpoint, model: "a+b & c")
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.queryItems == [URLQueryItem(name: "model", value: "a+b & c")])
        #expect(url.absoluteString.contains("%2B"))
    }
    for endpoint in ["ws://example.invalid", "http://127.0.0.1/", "ws://localhost.example.invalid/",
                     "ws://127.0.0.1@example.invalid", "wss://example.invalid?model=mock",
                     "wss://example.invalid#", "wss://user@example.invalid", "wss://", "ws://127.0.0.1:65536"] {
        #expect(throws: AssistantError.self) { try RealtimeSocket.url(endpoint: endpoint, model: "mock") }
    }
    #expect(throws: AssistantError.self) { try RealtimeSocket.url(endpoint: "ws://localhost", model: " ") }
}

@MainActor @Test func realtimeSocketClosedRejectsSend() throws {
    let socket = try RealtimeSocket(endpoint: "ws://127.0.0.1:18765/v1/realtime", model: "mock")
    #expect(socket.destination == "ws://127.0.0.1:18765/v1/realtime?model=mock")
    socket.close()
    #expect(throws: AssistantError.self) { try socket.send("unused") }
}

// Support/check-realtime provides an isolated loopback port.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENSKY_REALTIME_LOOPBACK"] != nil))
func realtimeLocalLoopback() async throws {
    let port = try #require(UInt16(ProcessInfo.processInfo.environment["OPENSKY_REALTIME_LOOPBACK"] ?? ""))
    let socket = try RealtimeSocket(endpoint: "ws://127.0.0.1:\(port)/v1/realtime", model: "mock")
    defer { socket.close() }
    var events: [RealtimeEvent] = []
    var failure: String?
    try socket.open(onEvent: { event in
        if event != .ignored { events.append(event) }
    }, onFailure: { failure = $0 })
    func waitFor(_ expected: RealtimeEvent) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !events.contains(expected) {
            if let failure { throw AssistantError(failure) }
            guard ContinuousClock.now < deadline else { throw AssistantError("Loopback event timeout") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
    try socket.send(RealtimeWire.configure())
    try await waitFor(.ready)
    let text = #"{"action":"done","text":"ok"}"#
    for i in 1...2 {
        events.removeAll()
        try socket.send(RealtimeWire.audio(Data([0, 0])))
        try socket.send(RealtimeWire.image(Data([1, 2, 3])))
        try socket.send(RealtimeWire.text("test"))
        try socket.send(RealtimeWire.respond("t\(i)"))
        let id = "r\(i)"
        try await waitFor(.done(id: id, text: text))
        let expected: [RealtimeEvent] = [
            .speechStartedItem("a1"), .speechCommitted("a1"), .created(id: id, turn: "t\(i)"),
            .delta(id: id, text: #"{"action":"done","#), .delta(id: id, text: #""text":"ok"}"#),
            .done(id: id, text: text)
        ]
        #expect(events == expected)
    }
    socket.close()
    try await Task.sleep(for: .milliseconds(20))
    #expect(failure == nil)
}

@MainActor private final class LoopbackDevice: LiveDevice {
    private(set) var actions = [Action]()

    func performLive(_ action: Action, on frame: Frame,
                     validate: @escaping @MainActor () throws -> Void) async throws {
        try validate()
        actions.append(action)
    }
}

/// Exercises the production socket, session and automatic action controller.
/// The microphone, display, model and input device are all synthetic.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENSKY_REALTIME_LOOPBACK"] != nil))
func realtimeLocalLoopbackConversation() async throws {
    let port = try #require(UInt16(ProcessInfo.processInfo.environment["OPENSKY_REALTIME_LOOPBACK"] ?? ""))
    let socket = try RealtimeSocket(endpoint: "ws://127.0.0.1:\(port)/v1/realtime", model: "mock-session")
    let device = LoopbackDevice()
    let loop = LiveLoop(device: device)
    loop.start(planner: nil, live: true, automatic: true)
    let session = RealtimeConversation(loop: loop, backend: .socket(socket))
    defer { session.close() }

    func sample(_ n: UInt8) throws -> LiveSample {
        let frame = Frame(jpeg: Data([n]), bounds: CGRect(x: 0, y: 0, width: 640, height: 480),
                          displayID: 1, targetPID: 123)
        let scene = try Scene(Array(repeating: n * 100, count: Scene.width * Scene.height))
        return LiveSample(frame: frame, scene: scene)
    }

    func waitFor(_ milestone: String, _ ready: @MainActor () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !ready() {
            guard loop.active, ContinuousClock.now < deadline else {
                throw AssistantError("Loopback failed at \(milestone): \(loop.message)")
            }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    loop.ingest(try sample(1))
    session.observe()
    #expect(session.imageCount == 0)
    session.consent(audio: true)
    try await waitFor("session.updated") { session.state == .connected }
    #expect(session.imageCount == 1)

    let pcm = Data(repeating: 16, count: 2880)
    session.audio(pcm)
    try await waitFor("voice response") { loop.draft == "partial" }
    #expect(session.audioBytes == pcm.count)
    #expect(device.actions.isEmpty)

    // A late, valid type action crosses the cancellation. Only the replacement
    // click may reach the device, without a call to approve() from the test.
    session.submit("replace")
    try await waitFor("replacement click") { loop.phase == .observing }
    let expected: [Action] = [.click(try Position(x: 0.5, y: 0.5))]
    #expect(device.actions == expected)

    loop.ingest(try sample(2))
    session.observe()
    try await waitFor("action feedback") { loop.phase == .ready && loop.message.contains("feedback-ok") }
    #expect(session.imageCount == 2)
    #expect(device.actions == expected)
    #expect(loop.history == expected)
    loop.stop()
    #expect(session.state == .closed)
    #expect(throws: AssistantError.self) { try socket.send("closed") }
}
