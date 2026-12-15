import AssistantCore
import CoreGraphics
import Foundation
import Testing

@MainActor private final class MockTranscriber: SpeechTranscribing {
    var segments = [Data]()
    var result = "  the spoken task  "
    var failure: AssistantError?
    var holdFirst = false
    var pending: CheckedContinuation<Void, Never>?
    var observedCancellation = false

    func transcribe(_ pcm: Data) async throws -> String {
        segments.append(pcm)
        let reply = result
        if holdFirst && segments.count == 1 {
            await withCheckedContinuation { pending = $0 }
            observedCancellation = Task.isCancelled
            // Intentionally return the obsolete result despite cancellation.
        }
        if let failure { throw failure }
        return reply
    }

    func release() {
        pending?.resume()
        pending = nil
    }
}

@MainActor private final class TextOnlyModel: OmniInference {
    var texts: [String?] = []
    var frames = [Data]()
    var receivedPCM = false
    var first: Action = .done("ok")
    func reply(jpeg: Data, pcm: Data?, text: String?, history: [String],
               onDelta: @escaping @Sendable (String) async -> Void) async throws -> Action {
        if pcm != nil { receivedPCM = true }
        texts.append(text)
        frames.append(jpeg)
        return texts.count == 1 ? first : .done("complete")
    }
}

@MainActor private final class TextOnlySocket: RealtimeTransport {
    var events = [[String: Any]]()
    var emit: (@MainActor (RealtimeEvent) -> Void)?
    func open(onEvent: @escaping @MainActor (RealtimeEvent) -> Void,
              onFailure: @escaping @MainActor (String) -> Void) throws {
        emit = onEvent
    }
    func send(_ line: String) throws {
        let object = try JSONSerialization.jsonObject(with: Data(line.utf8))
        events.append(try #require(object as? [String: Any]))
    }
    func close() { emit = nil }
}

@MainActor private final class TranscriptionDevice: LiveDevice {
    var actions = [Action]()
    func performLive(_ action: Action, on frame: Frame,
                     validate: @escaping @MainActor () throws -> Void) async throws {
        try validate()
        actions.append(action)
    }
}

@MainActor struct TranscriptionSessionTests {
    private let transcriber = MockTranscriber()
    private let model = TextOnlyModel()
    private let device = TranscriptionDevice()
    private let voice = Data(repeating: 16, count: 960 * 8)
    private let silence = Data(repeating: 0, count: 960 * 17)

    private func frame(_ tag: UInt8) throws -> LiveSample {
        LiveSample(frame: Frame(jpeg: Data([tag]), bounds: CGRect(x: 0, y: 0, width: 800, height: 600),
                                displayID: 1, targetPID: 100),
                   scene: try Scene(Array(repeating: tag, count: Scene.width * Scene.height)))
    }

    private func start(socket: TextOnlySocket? = nil) throws -> RealtimeConversation {
        let loop = LiveLoop(device: device)
        loop.start(planner: nil, live: true, automatic: true)
        let backend: RealtimeConversation.Backend = socket.map { .socket($0) } ?? .local(model)
        let session = RealtimeConversation(loop: loop, backend: backend, transcriber: transcriber)
        loop.ingest(try frame(1))
        return session
    }

    private func waitFor(_ milestone: String, _ condition: @MainActor () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition() {
            guard ContinuousClock.now < deadline else { throw AssistantError("Timeout: " + milestone) }
            try await Task.sleep(for: .milliseconds(3))
        }
    }

    @Test func transcribesOnceAndUsesOnlyTextForAllInferenceSteps() async throws {
        let session = try start()
        defer { session.loop.stop() }
        session.audio(voice + silence)
        session.consent(audio: false)
        session.audio(voice + silence)
        #expect(transcriber.segments.isEmpty && session.audioBytes == 0)
        session.enableAudio()
        model.first = .click(try Position(x: 0.5, y: 0.5))
        session.audio(voice)
        #expect(session.speaking && transcriber.segments.isEmpty)
        session.audio(silence)
        try await waitFor("first action") { session.loop.phase == .observing }
        session.loop.ingest(try frame(100))
        try await waitFor("feedback") { session.loop.message.contains("complete") }
        #expect(transcriber.segments == [voice + silence])
        #expect(model.texts == ["the spoken task", "the spoken task"])
        #expect(model.frames == [Data([1]), Data([100])])
        #expect(!model.receivedPCM && device.actions == [model.first])
    }

    @Test func socketReceivesImagesAndTranscriptButNeverMicrophoneAudio() async throws {
        let socket = TextOnlySocket()
        let session = try start(socket: socket)
        defer { session.loop.stop() }
        session.consent(audio: true)
        socket.emit?(.ready)
        socket.emit?(.speechStarted)
        socket.emit?(.speechCommitted("unexpected"))
        #expect(!session.speaking && session.loop.phase == .ready)
        session.audio(voice + silence)
        try await waitFor("socket request") { socket.events.last?["type"] as? String == "response.create" }
        #expect(transcriber.segments == [voice + silence])
        #expect(socket.events.compactMap { $0["type"] as? String } ==
                ["session.update", "conversation.item.create", "conversation.item.create", "response.create"])
        let content = socket.events.compactMap { ($0["item"] as? [String: Any])?["content"] as? [[String: Any]] }
            .flatMap { $0 }
        #expect(content.compactMap { $0["type"] as? String } == ["input_image", "input_text"])
        #expect(content.last?["text"] as? String == "the spoken task")
    }

    @Test func supersedingSpeechCancelsOldTranscriptBeforeSendingTheNewOne() async throws {
        transcriber.holdFirst = true
        let session = try start()
        defer { transcriber.release(); session.loop.stop() }
        session.consent(audio: true)
        session.audio(voice + silence)
        try await waitFor("first transcription") { transcriber.pending != nil }
        session.audio(voice)
        transcriber.release()
        try await waitFor("cancellation") { transcriber.observedCancellation }
        #expect(model.texts.isEmpty && session.speaking)
        transcriber.result = "revised"
        session.audio(silence)
        try await waitFor("new instruction") { model.texts.count == 1 }
        #expect(model.texts == ["revised"] && !model.receivedPCM)
    }

    @Test(arguments: ["mute", "interrupt", "takeover", "stop", "typed"])
    func lateTranscriptCannotReviveAnInvalidatedSession(_ operation: String) async throws {
        transcriber.holdFirst = true
        let session = try start()
        defer { transcriber.release(); session.loop.stop() }
        session.consent(audio: true)
        session.audio(voice + silence)
        try await waitFor("pending transcript") { transcriber.pending != nil }
        switch operation {
        case "mute": session.mute(); session.enableAudio()
        case "interrupt": session.interrupt()
        case "takeover": session.userTookOver()
        case "stop": session.loop.stop()
        case "typed":
            session.submit("typed")
            try await waitFor("typed instruction") { model.texts.count == 1 }
        default: Issue.record("Unknown test case")
        }
        transcriber.release()
        try await waitFor("obsolete return") { transcriber.observedCancellation }
        #expect(model.texts == (operation == "typed" ? ["typed"] : []))
        #expect(session.imageCount == (operation == "typed" ? 1 : 0))
        #expect(device.actions.isEmpty)
    }

    @Test func takingControlDuringSpeechKeepsTheCurrentUtterance() async throws {
        let session = try start()
        defer { session.loop.stop() }
        session.consent(audio: true)
        session.audio(voice)
        session.userTookOver()
        #expect(session.audioEnabled && session.speaking && session.state == .connected)
        session.audio(silence)
        try await waitFor("spoken correction") { model.texts.count == 1 }
        #expect(transcriber.segments == [voice + silence])
        #expect(model.texts == ["the spoken task"])
    }

    @Test func failedTranscriptionNeverFallsBackToRawAudio() async throws {
        transcriber.failure = AssistantError("fixture failed")
        let session = try start()
        defer { session.loop.stop() }
        session.consent(audio: true)
        session.audio(voice + silence)
        try await waitFor("transcription error") { session.status.contains("fixture failed") }
        #expect(model.texts.isEmpty && session.state == .connected)
        transcriber.failure = nil
        transcriber.result = "停止。"
        session.audio(voice + silence)
        try await waitFor("spoken stop") { session.state == .closed }
        #expect(model.texts.isEmpty && device.actions.isEmpty)
    }
}
