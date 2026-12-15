import Foundation
import Testing
@testable import AssistantCore

@Suite struct SpeechRevisionsTests {
    @Test func partialBrakesAndFinalsStayInOrder() throws {
        var speech = SpeechRevisions()
        #expect(speech.allowsDesktop(nil))
        let initialBrake = speech.began()
        #expect(initialBrake)
        let duplicateBrake = speech.began()
        #expect(!duplicateBrake)
        #expect(!speech.allowsDesktop(nil))
        #expect(speech.first == nil)
        try speech.append("再加上天气预报")
        let addition = try #require(speech.first)
        #expect(addition.number == 1)
        #expect(addition.message(desktop: false).hasSuffix("再加上天气预报"))
        #expect(!addition.message(desktop: false).contains("speech_id"))
        let secondBrake = speech.began()
        #expect(secondBrake)
        try speech.append("不对，把天气预报换成电影推荐")
        #expect(speech.unsent == "再加上天气预报\n不对，把天气预报换成电影推荐")
        speech.sent(addition)
        #expect(!speech.allowsDesktop(addition.id))
        let correction = try #require(speech.first)
        #expect(correction.number == 2)
        #expect(speech.unsent == correction.text)
        let message = correction.message(desktop: true)
        #expect(message.contains("speech_id=" + correction.id.uuidString))
        #expect(message.hasSuffix(correction.text))
        speech.sent(correction)
        #expect(speech.unsent == nil)
        #expect(!speech.allowsDesktop(nil))
        #expect(!speech.allowsDesktop(addition.id))
        #expect(speech.allowsDesktop(correction.id))
        let stale = speech.claimDesktop(addition.id)
        #expect(!stale)
        let fresh = speech.claimDesktop(correction.id)
        #expect(fresh)
        let replayed = speech.claimDesktop(correction.id)
        #expect(!replayed)
        speech.began()
        #expect(!speech.allowsDesktop(correction.id))
        #expect(!SpeechRevisions().allowsDesktop(correction.id))
    }

    @Test func lateReceiptNeverReopensWhileListening() throws {
        var speech = SpeechRevisions()
        try speech.append("也勾选订阅")
        let sent = try #require(speech.first)
        speech.began()
        speech.sent(sent)
        #expect(!speech.allowsDesktop(sent.id))
        #expect(speech.unsent == nil)
    }

    @Test func failClosedWithoutDroppingRequests() throws {
        var speech = SpeechRevisions()
        for invalid in ["", "x\nx", String(repeating: "a", count: 501)] {
            #expect(throws: AssistantError.self) { try speech.append(invalid) }
        }
        for i in 1...8 { try speech.append(String(i)) }
        #expect(throws: AssistantError.self) { try speech.append("9") }
        #expect(speech.first?.text == "1")
        #expect(speech.unsent?.split(separator: "\n").count == 8)
        while let update = speech.first { speech.sent(update) }
        for _ in 9...32 {
            try speech.append("more")
            let update = try #require(speech.first)
            speech.sent(update)
        }
        speech.began()
        #expect(throws: AssistantError.self) { try speech.append("again") }
        #expect(!speech.allowsDesktop(speech.delivered))
    }

    @Test @MainActor func delayedFinalDoesNotAuthorizeDuringCorrection() throws {
        var gate = VoiceActivity(adaptive: true)
        let loud = Data(repeating: 32, count: 960 * 5)
        _ = try gate.push(loud + Data(repeating: 0, count: 960 * 20) + loud)
        let onset = try #require(gate.latestOnset)
        #expect(onset == 0.5)
        var speech = SpeechRevisions()
        var stopped = false
        let turns = ContinuousTurns(requireFinal: true, onSpeechBegan: { speech.began() },
            onChange: { _ in }, onEarlierFinal: { try! speech.append($0, newerActivity: true) },
            onStable: { try! speech.append($0) }, onStop: { stopped = true })
        turns.receive("追加周报", final: true, newerActivity: 0.25 < onset)
        #expect(speech.first == nil)
        #expect(speech.listening)
        #expect(!speech.allowsDesktop(nil))
        #expect(speech.unsent == "追加周报")
        turns.beginRecognition()
        turns.receive("改成月报", final: true, newerActivity: 0.65 < onset)
        let fresh = try #require(speech.first)
        speech.sent(fresh)
        #expect(fresh.text == "改成月报")
        let message = fresh.message(desktop: true)
        #expect(message.contains("Earlier speech for context only"))
        #expect(message.contains("追加周报") && message.hasSuffix("改成月报"))
        #expect(speech.first == nil && speech.unsent == nil)
        #expect(!speech.allowsDesktop(nil))
        #expect(speech.allowsDesktop(fresh.id))
        turns.beginRecognition()
        turns.receive("停止", final: true, newerActivity: true)
        #expect(stopped)
        #expect(speech.first == nil)
        gate.reset()
        #expect(gate.latestOnset == nil)
    }
}
