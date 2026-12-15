import AssistantCore
import CoreGraphics
import Foundation
import Testing

@MainActor private final class ScriptedOmni: OmniInference {
    struct Request {
        let jpeg: Data
        let pcm: Data?
        let text: String?
        let history: [String]
    }

    var script: [Action] = []
    var holdFirst = false
    var requests: [Request] = []
    var returned = 0
    var pending: CheckedContinuation<Void, Never>?

    func reply(jpeg: Data, pcm: Data?, text: String?, history: [String],
               onDelta: @escaping @Sendable (String) async -> Void) async throws -> Action {
        let index = requests.count
        requests.append(Request(jpeg: jpeg, pcm: pcm, text: text, history: history))
        guard script.indices.contains(index) else {
            Issue.record("Unexpected extra inference request")
            throw AssistantError("No scripted reply")
        }
        if holdFirst && index == 0 {
            // Model ignores cancellation and can still produce late deltas and a valid result.
            await withCheckedContinuation { pending = $0 }
            await onDelta("obsolete")
        }
        returned += 1
        return script[index]
    }

    func release() {
        pending?.resume()
        pending = nil
    }
}

@MainActor private final class AutomaticDevice: LiveDevice {
    var completed: [Action] = []
    var typed = ""
    var pauseAfterFirstCharacter = false
    var pending: CheckedContinuation<Void, Never>?
    var interrupted = false

    func performLive(_ action: Action, on frame: Frame,
                     validate: @escaping @MainActor () throws -> Void) async throws {
        try validate()
        if case .type(let text) = action {
            for character in text {
                do { try validate() }
                catch { interrupted = true; throw error }
                typed.append(character)
                if pauseAfterFirstCharacter && typed.count == 1 {
                    await withCheckedContinuation { pending = $0 }
                }
            }
        }
        completed.append(action)
    }

    func resumeTyping() {
        pending?.resume()
        pending = nil
    }
}

@MainActor struct AutomaticSessionTests {
    private let device = AutomaticDevice()
    private let model = ScriptedOmni()
    private let voiced = Data(repeating: 16, count: 960 * 6)
    private let silence = Data(repeating: 0, count: 960 * 17)

    private func sample(_ id: UInt8, target: Int32? = 123) throws -> LiveSample {
        let frame = Frame(jpeg: Data([id]), bounds: CGRect(x: 0, y: 0, width: 800, height: 600),
                          displayID: 1, targetPID: target)
        return LiveSample(frame: frame, scene: try Scene(Array(repeating: id, count: Scene.width * Scene.height)))
    }

    private func start(_ script: [Action], live: Bool = true, target: Int32? = 123) throws -> RealtimeConversation {
        model.script = script
        let loop = LiveLoop(device: device)
        loop.start(planner: nil, live: live, automatic: true)
        let session = RealtimeConversation(loop: loop, backend: .local(model))
        loop.ingest(try sample(1, target: target))
        return session
    }

    private func waitFor(_ milestone: String, _ ready: @MainActor () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while !ready() {
            guard ContinuousClock.now < deadline else { throw AssistantError("Timeout at " + milestone) }
            try await Task.sleep(for: .milliseconds(3))
        }
    }

    @Test func spokenGoalDrivesClickTypeAndDoneAcrossFreshFrames() async throws {
        let click = Action.click(try Position(x: 0.4, y: 0.25))
        let session = try start([click, .type("hello"), .done("complete")])
        let loop = session.loop
        defer { loop.stop() }
        session.consent(audio: true)
        session.audio(voiced)
        #expect(session.speaking && model.requests.isEmpty)
        session.audio(silence)
        try await waitFor("click") { loop.phase == .observing }
        #expect(device.completed == [click])
        loop.ingest(try sample(1))
        #expect(session.imageCount == 1)
        loop.ingest(try sample(80))
        try await waitFor("typing") { loop.phase == .observing && device.completed.count == 2 }
        #expect(device.typed == "hello")
        loop.ingest(try sample(160))
        try await waitFor("done") { loop.phase == .ready && loop.message.contains("complete") }
        #expect(loop.history == [click, .type("hello")])
        #expect(device.completed == loop.history)
        #expect(model.requests.map(\.jpeg) == [Data([1]), Data([80]), Data([160])])
        #expect(model.requests.allSatisfy { $0.pcm == voiced + silence && $0.text == nil })
        let last = try #require(model.requests.last)
        #expect(last.history.contains { $0.contains("hello") })
        #expect(last.history.contains { $0.contains(click.description) })
        loop.ingest(try sample(200))
        #expect(session.imageCount == 3)
    }

    @Test func nearbyRepeatIsSuppressedUntilANewInstruction() async throws {
        let first = Action.click(try Position(x: 0.5, y: 0.5))
        let nearby = Action.click(try Position(x: 0.505, y: 0.5))
        let session = try start([first, nearby, first])
        defer { session.loop.stop() }
        session.consent(audio: false)
        session.submit("click once")
        try await waitFor("first click") { session.loop.phase == .observing }
        session.loop.ingest(try sample(90))
        try await waitFor("repeat rejected") { model.returned == 2 && session.loop.phase == .ready }
        #expect(device.completed == [first])
        #expect(session.loop.proposal == nil)
        session.submit("click again")
        try await waitFor("new instruction") { device.completed.count == 2 }
        #expect(device.completed == [first, first])
    }

    @Test func repeatedTypingIsNotReplayed() async throws {
        let session = try start([.type("hello"), .type("hello")])
        defer { session.loop.stop() }
        session.consent(audio: false)
        session.submit("enter text")
        try await waitFor("first text") { session.loop.phase == .observing }
        session.loop.ingest(try sample(80))
        try await waitFor("repeat blocked") { model.returned == 2 && session.loop.phase == .ready }
        #expect(device.typed == "hello")
        #expect(device.completed == [.type("hello")])
    }

    @Test func previewAndMissingConsentCannotEnableInput() async throws {
        let session = try start([.type("preview")], live: false)
        defer { session.loop.stop() }
        session.submit("before consent")
        session.audio(voiced + silence)
        session.observe()
        #expect(session.state == .preview && session.imageCount == 0 && session.audioBytes == 0)
        #expect(!session.loop.automatic && model.requests.isEmpty)
        session.consent(audio: false)
        session.audio(voiced + silence)
        session.submit("preview")
        try await waitFor("preview") { session.loop.phase == .proposed }
        #expect(session.loop.proposal == .type("preview"))
        #expect(model.requests.count == 1 && session.audioBytes == 0)
        #expect(device.typed.isEmpty && device.completed.isEmpty)
    }

    @Test func armedWithoutConsentCannotSendOrAct() throws {
        let session = try start([])
        defer { session.loop.stop() }
        #expect(session.loop.automatic)
        session.enableAudio()
        session.audio(voiced + silence)
        session.submit("unapproved")
        session.loop.ingest(try sample(80))
        session.observe()
        #expect(session.state == .preview && session.imageCount == 0 && session.audioBytes == 0)
        #expect(session.loop.phase == .ready && device.completed.isEmpty && model.requests.isEmpty)
    }

    @Test func unboundTargetCannotReceiveAutomaticInput() async throws {
        let session = try start([.type("blocked")], target: nil)
        session.consent(audio: false)
        session.submit("write")
        try await waitFor("missing target") { session.state == .closed }
        #expect(!session.loop.active && !session.loop.automatic)
        #expect(device.typed.isEmpty && device.completed.isEmpty)
    }

    @Test func lateReplyCannotOverrideReplacement() async throws {
        model.holdFirst = true
        let session = try start([.type("obsolete"), .type("new")])
        defer { model.release(); session.loop.stop() }
        session.consent(audio: false)
        session.submit("old")
        try await waitFor("held reply") { model.pending != nil }
        session.submit("replacement")
        try await waitFor("replacement") { session.loop.phase == .observing }
        model.release()
        try await waitFor("old completion") { model.returned == 2 }
        #expect(session.loop.phase == .observing && session.loop.draft.isEmpty)
        #expect(device.typed == "new" && device.completed == [.type("new")])
    }

    @Test func speechStopsTypingBeforeItsSecondCharacter() async throws {
        device.pauseAfterFirstCharacter = true
        let session = try start([.type("abcd"), .done("replacement")])
        defer { device.resumeTyping(); session.loop.stop() }
        session.consent(audio: true)
        session.submit("write")
        try await waitFor("first character") { device.pending != nil }
        session.audio(voiced)
        #expect(session.speaking && session.loop.phase == .ready)
        device.resumeTyping()
        try await waitFor("cancelled input") { device.interrupted }
        session.audio(silence)
        try await waitFor("spoken revision") { session.loop.message.contains("replacement") }
        #expect(model.requests.last?.pcm == voiced + silence)
        #expect(device.typed == "a" && device.completed.isEmpty && session.loop.history.isEmpty)
    }

    @Test func manualControlPreservesCurrentSpeechAndDoesNotResumeAnOldAction() async throws {
        model.holdFirst = true
        let session = try start([.type("obsolete"), .type("corrected"), .done("correction finished")])
        defer { model.release(); session.loop.stop() }
        session.consent(audio: true)
        session.submit("old")
        try await waitFor("pending") { model.pending != nil }
        session.userTookOver()
        model.release()
        try await waitFor("discard") { model.returned == 1 }
        #expect(session.state == .connected && session.audioEnabled && device.completed.isEmpty)
        session.audio(voiced)
        session.userTookOver()
        #expect(session.speaking && session.audioEnabled)
        session.audio(silence)
        try await waitFor("hands busy") { session.loop.phase == .proposed }
        #expect(device.completed.isEmpty)
        try await waitFor("idle") { device.completed == [.type("corrected")] }
        #expect(model.requests.last?.pcm == voiced + silence)
        session.loop.ingest(try sample(90))
        try await waitFor("feedback after handover delay") { session.loop.message.contains("correction finished") }
        #expect(model.requests.count == 3 && model.requests.last?.pcm == voiced + silence)
    }

    @Test func takingOverWhileTypingCancelsSuffixButKeepsListening() async throws {
        device.pauseAfterFirstCharacter = true
        let session = try start([.type("typing"), .done("new request")])
        defer { device.resumeTyping(); session.loop.stop() }
        session.consent(audio: true)
        session.submit("type")
        try await waitFor("prefix") { device.pending != nil }
        session.userTookOver()
        device.resumeTyping()
        try await waitFor("typing interrupted") { device.interrupted }
        #expect(device.typed == "t" && session.state == .connected && session.audioEnabled)
        session.audio(voiced + silence)
        try await waitFor("new request") { session.loop.message.contains("new request") }
        #expect(device.typed == "t")
    }

    @Test func backgroundTargetRequiresNewInstructionButNotReauthorization() async throws {
        let session = try start([.type("wrong"), .type("safe")])
        defer { session.loop.stop() }
        session.loop.targetAvailable = { false }
        session.consent(audio: true)
        session.submit("first")
        try await waitFor("background") { session.loop.message.contains("后台") }
        #expect(session.state == .connected && device.completed.isEmpty)
        session.loop.targetAvailable = { true }
        session.loop.ingest(try sample(80))
        #expect(device.completed.isEmpty)
        session.submit("second")
        try await waitFor("foreground") { device.completed == [.type("safe")] }
    }

    @Test func stopInvalidatesPendingReplyAndAllFutureMedia() async throws {
        model.holdFirst = true
        let session = try start([.type("after stop")])
        defer { model.release(); session.loop.stop() }
        session.consent(audio: true)
        session.submit("write")
        try await waitFor("in-flight inference") { model.pending != nil }
        session.loop.stop()
        model.release()
        session.loop.ingest(try sample(80))
        session.submit("ignored")
        session.audio(voiced + silence)
        session.observe()
        try await waitFor("late result after stop") { model.returned == 1 }
        #expect(session.state == .closed && session.loop.latest == nil)
        #expect(session.imageCount == 1 && session.audioBytes == 0)
        #expect(device.typed.isEmpty && device.completed.isEmpty)
    }
}
