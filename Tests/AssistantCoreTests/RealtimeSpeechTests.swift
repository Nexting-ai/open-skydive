import AssistantCore
import Foundation
import Testing

@MainActor private final class SpeechLink: RealtimeTransport {
    var events = [String]()
    var turns = [String]()
    var emit: (@MainActor (RealtimeEvent) -> Void)?

    func open(onEvent: @escaping @MainActor (RealtimeEvent) -> Void,
              onFailure: @escaping @MainActor (String) -> Void) throws {
        emit = onEvent
    }

    func send(_ line: String) throws {
        let event = try #require(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        events.append(try #require(event["type"] as? String))
        if let response = event["response"] as? [String: Any], let metadata = response["metadata"] as? [String: String] {
            turns.append(try #require(metadata["turn"]))
        }
    }

    func close() {}
}

@MainActor private final class SpeechDevice: LiveDevice {
    var issued = [Action]()
    func performLive(_ action: Action, on frame: Frame, validate: @escaping @MainActor () throws -> Void) async throws {
        try validate()
        issued.append(action)
    }
}

@MainActor struct RealtimeSpeechTests {
    private let device = SpeechDevice()
    private let link = SpeechLink()
    private let onset = Data(repeating: 16, count: 960)
    private let soft = Data(repeating: 2, count: 960)
    private let gap = Data(count: 960 * 10)

    private func connect() throws -> RealtimeConversation {
        let loop = LiveLoop(device: device)
        loop.start(planner: nil, live: true, automatic: true)
        let session = RealtimeConversation(loop: loop, backend: .socket(link))
        let image = Frame(jpeg: Data([1]), bounds: CGRect(x: 0, y: 0, width: 100, height: 100),
                          displayID: 1, targetPID: 42)
        loop.ingest(LiveSample(frame: image, scene: try Scene(Array(repeating: 0, count: Scene.width * Scene.height))))
        session.consent(audio: true)
        link.emit?(.ready)
        session.calibrateMicrophone()
        return session
    }

    @Test(arguments: [false, true])
    func serverCannotStartSpeechBeforeFirstAudio(anonymous: Bool) throws {
        let session = try connect()
        defer { session.loop.stop() }
        link.emit?(anonymous ? .speechStarted : .speechStartedItem("early"))
        #expect(!session.speaking && session.audioBytes == 0)
        link.emit?(.speechCommitted("early"))
        #expect(link.turns.isEmpty && device.issued.isEmpty)

        session.audio(soft)
        #expect(!session.speaking && link.events.last == "input_audio_buffer.append")
        link.emit?(anonymous ? .speechStarted : .speechStartedItem("real"))
        #expect(session.speaking)
        link.emit?(.speechCommitted("real"))
        #expect(link.turns.count == 1 && !session.speaking)
    }

    @Test func localOnsetRetiresOlderCommitBeforeRemoteStart() throws {
        let session = try connect()
        defer { session.loop.stop() }
        session.audio(onset)
        link.emit?(.speechStartedItem("first"))
        session.audio(gap + onset)
        link.emit?(.speechCommitted("first"))
        #expect(link.turns.isEmpty && session.speaking)
        link.emit?(.speechStartedItem("new"))
        link.emit?(.speechStartedItem("first"))
        link.emit?(.speechCommitted("first"))
        #expect(link.turns.isEmpty)
        link.emit?(.speechCommitted("new"))
        link.emit?(.speechCommitted("new"))
        #expect(link.turns.count == 1 && !session.speaking)
    }

    @Test func supersededRemoteStartCannotCommitEvenIfNewStartArrivedFirst() throws {
        let session = try connect()
        defer { session.loop.stop() }
        session.audio(onset)
        link.emit?(.speechStartedItem("old"))
        link.emit?(.speechStartedItem("new"))
        link.emit?(.speechCommitted("old"))
        #expect(link.turns.isEmpty && session.speaking)
        link.emit?(.speechCommitted("new"))
        #expect(link.turns.count == 1)
    }

    @Test func earlyBrakeDuringPendingResponseDropsQueuedSpeech() throws {
        let session = try connect()
        defer { session.loop.stop() }
        session.submit("original")
        let original = try #require(link.turns.first)
        link.emit?(.created(id: "old", turn: original))
        session.audio(onset.prefix(500))
        #expect(!link.events.contains("response.cancel"))
        session.audio(onset.dropFirst(500))
        #expect(link.events.contains("response.cancel"))
        link.emit?(.speechStarted)
        link.emit?(.speechCommitted("queued"))
        session.audio(gap + onset)
        link.emit?(.done(id: "old", text: #"{"action":"type","text":"obsolete"}"#))
        #expect(session.loop.phase == .ready && device.issued.isEmpty && link.turns.count == 1)
        link.emit?(.speechStartedItem("replacement"))
        link.emit?(.speechCommitted("replacement"))
        #expect(link.turns.count == 2)
    }

    @Test(arguments: ["takeover", "interrupt", "mute"])
    func explicitBrakeFencesOldAudio(_ kind: String) throws {
        let session = try connect()
        defer { session.loop.stop() }
        session.audio(onset)
        link.emit?(.speechStartedItem("old"))
        switch kind {
        case "mute":
            session.mute()
            session.audio(onset)
            #expect(session.audioBytes == onset.count)
            session.enableAudio()
        case "interrupt": session.interrupt()
        default: session.userTookOver()
        }
        #expect(link.events.last == "input_audio_buffer.clear" && !session.speaking)
        link.emit?(.speechStartedItem("late"))
        link.emit?(.speechCommitted("late"))
        session.audio(onset)
        link.emit?(.audioCleared)
        link.emit?(.speechStartedItem("fresh"))
        link.emit?(.speechCommitted("old"))
        #expect(link.turns.isEmpty)
        link.emit?(.speechCommitted("fresh"))
        #expect(link.turns.count == 1 && session.state == .connected)
    }

    @Test func falseLocalOnsetDoesNotConsumeNextRealUtterance() throws {
        let session = try connect()
        defer { session.loop.stop() }
        session.audio(onset + gap)
        #expect(!session.speaking && link.turns.isEmpty)
        session.audio(onset)
        #expect(link.events.suffix(2) == ["input_audio_buffer.clear", "input_audio_buffer.append"])
        // The earlier onset might have been real, with both events still in flight.
        link.emit?(.speechStarted)
        link.emit?(.speechCommitted("late"))
        #expect(link.turns.isEmpty)
        link.emit?(.audioCleared)
        link.emit?(.speechStarted)
        link.emit?(.speechCommitted("fresh"))
        #expect(link.turns.count == 1)
    }

    @Test(arguments: [0, 9])
    func softOnsetIdentifiedByServerBeforeLocalThreshold(quietFrames: Int) throws {
        let session = try connect()
        defer { session.loop.stop() }
        session.audio(soft)
        #expect(!session.speaking)
        link.emit?(.speechStartedItem("soft"))
        #expect(session.speaking)
        session.audio(Data(count: 960 * quietFrames) + onset)
        #expect(session.speaking && link.turns.isEmpty)
        session.audio(gap)
        #expect(!session.speaking)
        link.emit?(.speechCommitted("other"))
        #expect(link.turns.isEmpty)
        link.emit?(.speechCommitted("soft"))
        link.emit?(.speechCommitted("soft"))
        #expect(link.turns.count == 1)
        #expect(!link.events.contains("input_audio_buffer.clear"))
    }

    @Test func serverOnlyFalseStartRearmsAfterSilence() throws {
        let session = try connect()
        defer { session.loop.stop() }
        session.audio(soft)
        link.emit?(.speechStartedItem("noise"))
        session.audio(gap)
        #expect(!session.speaking && link.turns.isEmpty)
        session.audio(onset)
        link.emit?(.speechCommitted("noise"))
        #expect(link.turns.isEmpty)
        link.emit?(.speechStartedItem("voice"))
        link.emit?(.speechCommitted("voice"))
        #expect(link.turns.count == 1)
    }

    @Test func ambiguousLegacyCommitsCannotStartAnAction() throws {
        let session = try connect()
        defer { session.loop.stop() }
        session.audio(soft)
        link.emit?(.speechStarted)
        session.audio(onset)
        link.emit?(.speechStarted)
        link.emit?(.speechCommitted("old"))
        link.emit?(.speechCommitted("ambiguous"))
        #expect(link.turns.isEmpty)
        link.emit?(.speechStartedItem("identified"))
        link.emit?(.speechCommitted("identified"))
        #expect(link.turns.count == 1)
    }

    @Test func freshAudioAndEveryClearReceiptRequiredAfterRepeatedPauses() throws {
        let session = try connect()
        defer { session.loop.stop() }
        session.audio(onset)
        session.interrupt()
        session.audio(onset)
        session.interrupt()
        link.emit?(.audioCleared)
        link.emit?(.speechStartedItem("stale"))
        link.emit?(.speechCommitted("stale"))
        link.emit?(.audioCleared)
        link.emit?(.speechStarted)
        link.emit?(.speechCommitted("no samples yet"))
        #expect(link.turns.isEmpty)
        session.audio(onset)
        link.emit?(.speechStartedItem("fresh"))
        link.emit?(.speechCommitted("fresh"))
        #expect(link.turns.count == 1)
    }
}
