import Foundation
import Testing
@testable import AssistantCore

@MainActor private final class FrameRecorder: LiveDevice, RealtimeFrameTransport {
    var canQueuePreview = true
    var sent = [String]()
    var images = [String]()
    var emit: (@MainActor (RealtimeEvent) -> Void)?
    var disconnect: (@MainActor (String) -> Void)?

    func performLive(_ action: Action, on frame: Frame, validate: @escaping @MainActor () throws -> Void) async throws {
        Issue.record("Frame delivery must not issue input")
    }

    func open(onEvent: @escaping @MainActor (RealtimeEvent) -> Void,
              onFailure: @escaping @MainActor (String) -> Void) throws {
        emit = onEvent
        disconnect = onFailure
    }
    func close() {}
    func send(_ line: String) throws { sent.append(line) }
    func sendFrame(_ line: String) throws {
        images.append(line)
        sent.append(line)
    }
}

@MainActor struct RealtimeFramesTests {
    private let recorder = FrameRecorder()

    private func push(_ value: UInt8, to session: RealtimeConversation, luminance: UInt8? = nil) throws {
        let frame = Frame(jpeg: Data([value]), bounds: CGRect(x: 0, y: 0, width: 640, height: 480),
                          displayID: 1, targetPID: 100)
        let scene = try Scene(Array(repeating: luminance ?? value, count: Scene.width * Scene.height))
        session.loop.ingest(LiveSample(frame: frame, scene: scene))
        session.observe()
    }

    private func start() throws -> RealtimeConversation {
        let loop = LiveLoop(device: recorder)
        loop.start(planner: nil, live: true)
        let session = RealtimeConversation(loop: loop, backend: .socket(recorder))
        try push(1, to: session)
        session.consent(audio: true)
        recorder.emit?(.ready)
        session.audio(Data(repeating: 1, count: 960))
        #expect(!session.speaking)
        return session
    }

    private func awaitLatest(_ value: UInt8) async throws {
        let deadline = ContinuousClock.now + .milliseconds(600)
        while recorder.images.count == 1 && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(recorder.images.count == 2)
        #expect(recorder.images.last?.contains(Data([value]).base64EncodedString()) == true)
    }

    @Test func openMicStaysIdleUntilSpeechAndRechecksPendingFrame() async throws {
        let session = try start()
        defer { session.loop.stop() }
        try push(100, to: session)
        try await Task.sleep(for: .milliseconds(190))
        #expect(session.imageCount == 1)
        recorder.emit?(.speechStarted)
        // No new screen callback: speaking must still accelerate the pending frame.
        try await awaitLatest(100)
        try push(100, to: session, luminance: 200)
        try await Task.sleep(for: .milliseconds(160))
        #expect(session.imageCount == 2)
    }

    @Test func smallChangesDuringRequestCoalesceWithoutStartingAnotherResponse() async throws {
        let session = try start()
        defer { session.loop.stop() }
        session.submit("task")
        // Subtle changes need not invalidate the original target.
        for value: UInt8 in [2, 3, 4] { try push(value, to: session) }
        #expect(recorder.images.count == 1)
        try await awaitLatest(4)
        #expect(recorder.sent.filter { $0.contains("response.create") }.count == 1)
    }

    @Test func busyTransportKeepsOnlyLatestAndDoesNotBlockAudio() async throws {
        let session = try start()
        defer { session.loop.stop() }
        recorder.emit?(.speechStarted)
        recorder.canQueuePreview = false
        try push(80, to: session)
        try await Task.sleep(for: .milliseconds(180))
        session.audio(Data(repeating: 16, count: 960))
        #expect(recorder.sent.last?.contains("input_audio_buffer.append") == true)
        try push(160, to: session)
        #expect(recorder.images.count == 1)
        recorder.canQueuePreview = true
        try await awaitLatest(160)
    }

    @Test func explicitRequestBypassesPreviewLimitsAndCancelsPendingFlush() async throws {
        let session = try start()
        defer { session.loop.stop() }
        recorder.canQueuePreview = false
        try push(80, to: session)
        try push(160, to: session)
        session.submit("task")
        let lastPair = Array(recorder.sent.suffix(2))
        try #require(lastPair.count == 2)
        #expect(lastPair[0].contains(Data([160]).base64EncodedString()))
        #expect(lastPair[1].contains("response.create"))
        recorder.canQueuePreview = true
        try await Task.sleep(for: .milliseconds(200))
        #expect(recorder.images.count == 2)
    }

    @Test(arguments: [false, true])
    func pendingPreviewCannotOutliveSession(disconnected: Bool) async throws {
        let session = try start()
        recorder.emit?(.speechStarted)
        try push(80, to: session)
        if disconnected { recorder.disconnect?("disconnected") }
        else { session.loop.stop() }
        try await Task.sleep(for: .milliseconds(200))
        #expect(session.state == .closed && recorder.images.count == 1)
    }
}
