import AssistantCore
import Foundation
import Testing

struct VoiceActivityTests {
    private func tone(_ frames: Int, peak: Double = 6_000) -> Data {
        var cycle = Data()
        for sample in 0..<480 {
            let value = Int16(peak * sin(Double(sample) * 2 * .pi * 600 / 24_000))
            let bits = UInt16(bitPattern: value)
            cycle.append(UInt8(truncatingIfNeeded: bits))
            cycle.append(UInt8(bits >> 8))
        }
        var data = Data()
        for _ in 0..<frames { data.append(cycle) }
        return data
    }

    private func silence(_ frames: Int) -> Data { Data(repeating: 0, count: 960 * frames) }

    private func ambient(_ frames: Int) -> Data {
        // Reproducible sign noise with 20 ms RMS levels near the measured
        // 448 / 600 / 1321 distribution plus occasional sharp transients.
        let levels: [Int16] = [448, 500, 550, 600, 648, 800, 1321, 600, 530, 725]
        var seed: UInt32 = 127
        var data = Data()
        for frame in 0..<frames {
            let amplitude: Int16 = frame % 15 == 8 ? 2400 : levels[frame % levels.count]
            for _ in 0..<480 {
                seed = seed &* 1664525 &+ 1013904223
                let bits = UInt16(bitPattern: seed >> 31 == 0 ? amplitude : -amplitude)
                data.append(UInt8(truncatingIfNeeded: bits))
                data.append(UInt8(bits >> 8))
            }
        }
        return data
    }

    @Test func adaptiveGateClosesAfterSpeechInPersistentNoise() throws {
        var vad = VoiceActivity(adaptive: true)
        let background = ambient(100)
        let command = tone(25)
        #expect(try vad.push(background).isEmpty)
        let start = try vad.push(command)
        try #require(start.count == 1)
        guard case .began = start[0] else { Issue.record("Missed command onset"); return }
        let end = try vad.push(background)
        try #require(end.count == 1)
        guard case .ended(let data) = end[0] else { Issue.record("Ambient noise held the gate open"); return }
        #expect(data == background.suffix(960 * 10) + command + background.prefix(960 * 18))
        vad.reset()
        #expect(try vad.push(background).isEmpty)
    }

    @Test func adaptiveGateFollowsQuietRoomWithoutLearningSpeech() throws {
        var vad = VoiceActivity(adaptive: true)
        #expect(try vad.push(silence(60)).isEmpty)
        let softVoice = tone(45, peak: 1400)
        let events = try vad.push(softVoice + silence(17))
        try #require(events.count == 2)
        guard case .ended(let data) = events[1] else { Issue.record("Expected speech end"); return }
        #expect(data == silence(10) + softVoice + silence(17))
    }

    @Test func onsetLookbackAndTrailingSilence() throws {
        var vad = VoiceActivity()
        #expect(try vad.push(silence(40) + tone(2)).isEmpty)
        let onset = try vad.push(tone(1))
        try #require(onset.count == 1)
        guard case .began = onset[0] else { Issue.record("Missing speech onset"); return }
        #expect(try vad.push(tone(4) + silence(16)).isEmpty)
        let end = try vad.push(silence(1))
        try #require(end.count == 1)
        guard case .ended(let data) = end[0] else { Issue.record("Missing speech end"); return }
        #expect(data == silence(10) + tone(7) + silence(17))
    }

    @Test func twoSentencesAcrossArbitrarySampleBoundaries() throws {
        let first = tone(12) + silence(17)
        let second = tone(8) + silence(17)
        let data = first + second
        for size in [data.count, 638] {
            var vad = VoiceActivity()
            var events: [VoiceActivity.Event] = []
            for start in stride(from: 0, to: data.count, by: size) {
                events += try vad.push(data[start..<min(data.count, start + size)])
            }
            try #require(events.count == 4)
            guard case .began = events[0], case .ended(let a) = events[1],
                  case .began = events[2], case .ended(let b) = events[3]
            else { Issue.record("Speech events out of order"); return }
            #expect(a == first)
            #expect(b == second)
        }
    }

    @Test func bufferedPauseFollowedBySpeechWaitsForTheNextPause() throws {
        var endpoint = VoiceActivity()
        #expect(try !endpoint.endsWithPause(tone(20) + silence(16)))
        // The gate flushes a held pause and the next attack together.
        #expect(try !endpoint.endsWithPause(silence(4) + tone(3)))
        #expect(try endpoint.endsWithPause(tone(12) + silence(17)))
        #expect(try !endpoint.endsWithPause(silence(10)))
        #expect(try endpoint.endsWithPause(tone(12) + silence(17)))
    }

    @Test func earlyCommandPauseNeverReplacesTheOrdinaryEndpoint() throws {
        var vad = VoiceActivity()
        #expect(try !vad.endsWithPause(tone(20) + silence(1)))
        #expect(vad.recognitionPause == nil)
        #expect(try !vad.endsWithPause(silence(1)))
        #expect(vad.recognitionPause == 20 * 480)
        #expect(vad.commandPause == nil)
        #expect(try !vad.endsWithPause(silence(1)))
        let pause = try #require(vad.commandPause)
        #expect(pause == 20 * 480)
        #expect(try !vad.endsWithPause(silence(13)))
        #expect(vad.commandPause == pause)
        #expect(try vad.endsWithPause(silence(1)))
        #expect(vad.commandPause == nil)
        #expect(try !vad.endsWithPause(tone(19) + silence(6)))
        #expect(vad.commandPause == nil)
        vad.reset()
        #expect(vad.commandPause == nil)
    }

    @Test func resumingInTheSafetyWindowCannotReleaseAnEarlyFinal() throws {
        var endpoint = VoiceActivity()
        _ = try endpoint.push(tone(25) + silence(2))
        let request = try #require(endpoint.recognitionPause)
        #expect(endpoint.commandPause == nil)
        _ = try endpoint.push(tone(1))
        #expect(endpoint.recognitionPause == nil)
        #expect(endpoint.commandPause == nil)
        _ = try endpoint.push(silence(3))
        #expect(endpoint.commandPause != request)
    }

    @Test func resumedSoundInvalidatesEvenAnUnreportedShortPause() throws {
        var vad = VoiceActivity()
        _ = try vad.push(tone(28) + silence(3) + tone(1))
        #expect(vad.commandPause == nil) // not safe even before attack
        _ = try vad.push(silence(3))
        let sample = try #require(vad.commandPause)
        #expect(sample == 32 * 480)
        _ = try vad.push(tone(1) + silence(4))
        #expect(vad.commandPause != sample)
    }

    @Test func correctionBrakesDuringNormalReleaseWithoutResettingTheClock() throws {
        var endpoint = VoiceActivity(), brake = VoiceActivity(adaptive: true)
        let first = silence(30) + tone(25) + silence(2)
        _ = try endpoint.push(first)
        #expect(try brake.push(first).count == 1)
        let sample = try #require(endpoint.recognitionPause)
        #expect(endpoint.commandPause == nil)
        #expect(brake.recognitionPause == nil)
        brake.rearmAfterPause(at: sample)
        #expect(try brake.push(silence(3) + tone(2)).isEmpty)
        let correction = try brake.push(tone(1))
        try #require(correction.count == 1)
        guard case .began = correction[0] else { Issue.record("Missed correction"); return }
        #expect(brake.latestOnset == 1.2)
        #expect(brake.supersedes(start: 0.6, end: 1.4, lastWordEnd: 1.1))
        #expect(brake.supersedes(start: 0.6, end: 1.4, lastWordEnd: nil))
        #expect(!brake.supersedes(start: 1.2, end: 1.8, lastWordEnd: 1.7))
    }

    @Test func oneFrameCanBrakeAReleasedCommandButCannotStartSpeech() throws {
        var endpoint = VoiceActivity(), voice = VoiceActivity(adaptive: true)
        var brake = VoiceActivity.CommandBrake()
        let first = silence(20) + tone(25) + silence(3)
        _ = try endpoint.push(first)
        _ = try voice.push(first)
        let pause = try #require(endpoint.commandPause)
        voice.rearmAfterPause(at: pause)
        brake.arm("勾选今日新闻")
        let quiet = silence(2)
        #expect(try !endpoint.endsWithPause(quiet))
        #expect(brake.update(endpoint, pause: pause, ended: false) == nil)
        #expect(try voice.push(quiet).isEmpty)
        let tap = tone(1)
        #expect(try !endpoint.endsWithPause(tap))
        #expect(try voice.push(tap).isEmpty)
        #expect(brake.update(endpoint, pause: pause, ended: false) == "勾选今日新闻")
        #expect(brake.update(endpoint, pause: pause, ended: false) == nil)
        #expect(try voice.push(tone(2)).count == 1)
        #expect(brake.take() == nil)
    }

    @Test func restOfOrdinarySilenceDisarmsWithoutCancelling() throws {
        var endpoint = VoiceActivity(), brake = VoiceActivity.CommandBrake()
        #expect(try !endpoint.endsWithPause(tone(25) + silence(3)))
        let pause = try #require(endpoint.commandPause)
        #expect(brake.take() == nil)
        brake.arm("check news")
        let ended = try endpoint.endsWithPause(silence(14))
        #expect(ended)
        #expect(brake.update(endpoint, pause: pause, ended: ended) == nil)
        #expect(brake.take() == nil)
        brake.arm("check weather")
        #expect(brake.take() == "check weather") // onset in one large buffer
        #expect(brake.take() == nil)
    }

    @Test func trailingPunctuationCannotCarryAnOldCommandIntoANewUtterance() throws {
        var vad = VoiceActivity(adaptive: true)
        _ = try vad.push(silence(51) + tone(48) + silence(19) + tone(8))
        #expect(vad.latestOnset == 2.36)
        // Actual timestamps from a Mandarin correction. The word “报” ends
        // before the next onset. Only the added full stop overlaps it.
        #expect(vad.supersedes(start: 0.9, end: 2.439, lastWordEnd: 1.98))
        #expect(vad.supersedes(start: 0.9, end: 2.439, lastWordEnd: nil))
        #expect(vad.supersedes(start: 0.9, end: 2.439, lastWordEnd: 7.0))
        #expect(!vad.supersedes(start: 2.439, end: 4.379, lastWordEnd: 3.999))
        #expect(!vad.supersedes(start: 2.439, end: 4.379, lastWordEnd: nil))
        // A single merged transcript that includes the spoken correction
        // remains usable, even if its start predates the second onset.
        #expect(!vad.supersedes(start: 0.9, end: 4.379, lastWordEnd: 3.999))
        vad.reset()
        #expect(!vad.supersedes(start: 0.9, end: 2.439, lastWordEnd: 1.98))
    }

    @Test func resetRejectsPartialSamplesAndIgnoresShortBursts() throws {
        var vad = VoiceActivity()
        #expect(try vad.push(tone(30, peak: 120) + tone(2) + silence(30)).isEmpty)
        _ = try vad.push(tone(5))
        vad.reset()
        #expect(try vad.push(silence(30)).isEmpty)
        _ = try vad.push(tone(5))
        #expect(throws: AssistantError.self) { try vad.push(Data([0xff])) }
        #expect(try vad.push(silence(30)).isEmpty)
    }

    @Test func hardwareHighPassRemovesDCWithoutDroppingSpeech() throws {
        var filter = MicrophoneFilter()
        var vad = VoiceActivity()
        var steady = Data(repeating: 2, count: 960 * 25)
        filter.process(&steady)
        #expect(try vad.push(steady).isEmpty)
        var voice = tone(8)
        filter.process(&voice)
        #expect(try vad.push(voice).count == 1)
        var noise = Data(repeating: 2, count: 960 * 25)
        filter.process(&noise)
        #expect(try vad.push(noise).count == 1)
    }

    @Test func sustainedSpeechHasABoundedSegmentAndNoGap() throws {
        var vad = VoiceActivity()
        let input = tone(756) + silence(17)
        let events = try vad.push(input)
        try #require(events.count == 4)
        guard case .ended(let first) = events[1], case .ended(let second) = events[3]
        else { Issue.record("Missing bounded segments"); return }
        #expect(first.count == 24_000 * 2 * 15)
        #expect(first + second == input)
    }
}

extension VoiceActivityTests {
    @Test func onlyPreparationStartsAtFirstQuietFrame() throws {
        var detector = VoiceActivity()
        _ = try detector.push(tone(21) + silence(1))
        let pause = try #require(detector.preparationPause)
        #expect(detector.recognitionPause == nil && detector.commandPause == nil)
        _ = try detector.push(silence(1))
        #expect(detector.recognitionPause == pause && detector.commandPause == nil)
        _ = try detector.push(silence(1))
        #expect(detector.commandPause == pause)
        _ = try detector.push(tone(1))
        #expect(detector.preparationPause == nil && detector.commandPause == nil)
        detector.reset()
        _ = try detector.push(tone(18) + silence(3))
        #expect(detector.preparationPause == nil)
    }
}
