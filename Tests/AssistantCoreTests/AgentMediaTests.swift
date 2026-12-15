import Foundation
import Testing
@testable import AssistantCore

@MainActor struct AgentMediaTests {
    @Test func speechClipsCanOnlyExposeOneExactFinalRange() {
        let clips = SpeechClips()
        clips.append(Data(repeating: 1, count: 48000))
        clips.append(Data(repeating: 2, count: 48000))
        clips.append(Data(repeating: 3, count: 48000))
        clips.withFinal(start: 1, duration: 1) {
            #expect(clips.current == Data(repeating: 2, count: 48000))
        }
        #expect(clips.current == nil)
        clips.withFinal(start: 1, duration: 1) { #expect(clips.current == nil) }
        clips.withFinal(start: 2, duration: 2) { #expect(clips.current == nil) }
        clips.withFinal(start: .nan, duration: 1) { #expect(clips.current == nil) }
        clips.append(Data(repeating: 4, count: 17 * 48000))
        clips.withFinal(start: 2, duration: 1) { #expect(clips.current == nil) }
        clips.withFinal(start: 4, duration: 16) { #expect(clips.current == nil) }
        clips.withFinal(start: 19, duration: 0.5) {
            #expect(clips.current == Data(repeating: 4, count: 24000))
        }
    }

    @Test func bothTransportsNeedTheExactContract() {
        let stream = UUID()
        let offer = AgentMedia.offer(stream)
        #expect(AgentMedia.accepted(offer, stream: stream))
        #expect(!AgentMedia.accepted(offer, stream: UUID()))
        #expect(!AgentMedia.accepted(["promptCapabilities": ["audio": true]], stream: stream))
        #expect(!AgentMedia.accepted([AgentMedia.key: ["streamId": stream.uuidString]], stream: stream))
        #expect(AgentMedia.frameSubscription(["capabilities": ["experimental": offer]]) == stream)
        #expect(AgentMedia.frameSubscription(["capabilities": offer]) == nil)
    }

    @Test func slowReaderGetsBoundedAudioAndAnExplicitGap() throws {
        let audio = AgentAudioStream(stream: UUID(), session: "test")
        var events = [[String:Any]]()
        let bytes = Data(repeating: 17, count: 1920)
        audio.append(Data([1])) { _ in Issue.record("Partial sample") }
        for _ in 0..<10 { audio.append(bytes) { events.append($0) } }
        #expect(events.count == 4)
        #expect(audio.samples == 9600)
        audio.written()
        audio.append(Data([1,2])) { events.append($0) }
        let params = try #require(events.last?["params"] as? [String:Any])
        #expect(params["sessionId"] as? String == "test")
        #expect(params["sampleOffset"] as? Int == 9600)
        #expect(params["data"] as? String == "AQI=")
        #expect(audio.samples == 9601)
    }

    @Test func previewHasNoTicketAndNeverReplaysStaleFrames() throws {
        let stream = UUID(), grant = UUID()
        let preview = AgentFrameStream(stream: stream, grant: grant)
        let zero = ContinuousClock.now
        func frame(_ ms: Int) -> Frame {
            Frame(jpeg: Data([42]), bounds: .zero, capturedAt: zero + .milliseconds(ms))
        }
        #expect(preview.packet(frame(-400), now: zero) == nil)
        let first = try #require(preview.packet(frame(0), now: zero))
        let params = try #require(first["params"] as? [String:Any])
        #expect(params["frame_id"] == nil)
        #expect(params["grantId"] as? String == grant.uuidString)
        #expect(params["streamId"] as? String == stream.uuidString)
        #expect(preview.packet(frame(240), now: zero + .milliseconds(240)) == nil)
        preview.written()
        #expect(preview.packet(frame(100), now: zero + .milliseconds(250)) == nil)
        #expect(preview.packet(frame(280), now: zero + .milliseconds(280)) != nil)
    }
}
