import AssistantCore
import Testing
import Foundation

@MainActor struct ContinuousTurnsTests {
    @MainActor private final class Events {
        var changes = [String]()
        var commands = [String]()
        var stops = 0
        func stream() -> ContinuousTurns {
            ContinuousTurns(delay: .milliseconds(15),
                            onChange: { self.changes.append($0) },
                            onStable: { self.commands.append($0) },
                            onStop: { self.stops += 1 })
        }
        func waitForTurn() async throws {
            let deadline = ContinuousClock.now + .seconds(1)
            while commands.isEmpty {
                if ContinuousClock.now >= deadline { throw AssistantError("No stable turn") }
                try await Task.sleep(for: .milliseconds(5))
            }
        }
    }

    @Test func completeMeaningWithCorrectionBeforeCommit() async throws {
        let log = Events(), stream = log.stream()
        stream.receive("打开备忘录")
        stream.receive("打开备忘录，然后")
        try await Task.sleep(for: .milliseconds(40))
        #expect(log.commands.isEmpty)
        let command = "打开备忘录，然后把时间改成下午三点，不要发送"
        stream.receive(command, final: true)
        #expect(log.commands == [command])
        #expect(log.changes.first == "打开备忘录")
    }

    @Test func punctuationRevisionsAndCumulativeSpeech() async throws {
        let log = Events(), stream = log.stream()
        stream.receive("打开 日历")
        try await log.waitForTurn()
        stream.receive("打开日历。")
        stream.receive("打开日历。改成打开便签")
        #expect(log.changes == ["打开 日历", "改成打开便签"])
        stream.receive("打开日历。改成打开便签", final: true)
        stream.receive("打开日历。改成打开便签。", final: true)
        #expect(log.commands == ["打开 日历", "改成打开便签"])
        stream.receive("打开日历。改成打开便签，停止。")
        #expect(log.stops == 1)
    }

    @Test func revisedWordsAfterCommitAreNotASecondCopyOfOriginal() async throws {
        let log = Events(), stream = log.stream()
        stream.receive("Click the blue button")
        try await log.waitForTurn()
        stream.receive("click the blue button.")
        stream.receive("click the red button", final: true)
        #expect(log.commands == ["Click the blue button", "click the red button"])
        #expect(log.changes == log.commands)
    }

    @Test func stopIsAnIndependentCommand() {
        let log = Events(), stream = log.stream()
        stream.receive("在备忘录输入停止", final: true)
        stream.beginRecognition()
        stream.receive("Don't stop", final: true)
        #expect(log.commands == ["在备忘录输入停止", "Don't stop"])
        #expect(log.stops == 0)
        stream.beginRecognition()
        stream.receive("STOP!")
        stream.receive("open notes", final: true)
        #expect(log.stops == 1)
        #expect(log.commands.count == 2)
    }

    @Test func partialCancelBrakesWithoutEndingACommand() async throws {
        for (partial, full) in [("取消", "取消勾选周报。"), ("停", "停用提醒"), ("Cancel", "Cancel the meeting")] {
            let log = Events()
            var brakes = 0
            let stream = ContinuousTurns(delay: .milliseconds(10), onSpeechBegan: { brakes += 1 },
                                         onChange: { log.changes.append($0) },
                                         onStable: { log.commands.append($0) }, onStop: { log.stops += 1 })
            stream.receive(partial)
            #expect(brakes == 1)
            try await Task.sleep(for: .milliseconds(35))
            #expect(log.commands.isEmpty && log.stops == 0)
            stream.receive(full, final: true)
            #expect(log.commands == [full] && log.stops == 0)
        }
    }

    @Test func ambiguousStopStillClosesOnUnchangedFinal() {
        for word in ["取消。", "停", "Cancel!"] {
            let log = Events(), stream = log.stream()
            stream.receive(word)
            #expect(log.stops == 0)
            stream.receive(word, final: true)
            stream.receive("打开浏览器", final: true)
            #expect(log.stops == 1 && log.commands.isEmpty)
        }
    }

    @Test func onlyAnImmediateCheckboxContinuationCanFollowFinalCancel() async throws {
        for continuation in ["勾选日报。", "打开浏览器", "停止", ""] {
            let log = Events()
            var brakes = 0
            let stream = ContinuousTurns(requireFinal: true, onSpeechBegan: { brakes += 1 },
                                         onChange: { _ in }, onStable: { log.commands.append($0) },
                                         onStop: { log.stops += 1 })
            stream.receive("取消。", final: true)
            stream.beginRecognition()
            #expect(brakes == 1 && log.stops == 0 && stream.hasPendingPrefix)
            if continuation.isEmpty {
                let deadline = ContinuousClock.now + .seconds(2)
                while log.stops == 0 && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
            } else {
                stream.speechActivity()
                stream.receive(continuation, final: true)
            }
            #expect(!stream.hasPendingPrefix)
            #expect(log.stops == (continuation == "勾选日报。" ? 0 : 1))
            #expect(log.commands == (continuation == "勾选日报。" ? ["取消勾选日报。"] : []))
            stream.cancel()
        }
    }

    @Test func speechOnsetCancelsLegacyTimerAndStaleFallback() async throws {
        let log = Events(), stream = log.stream()
        stream.receive("勾选日报")
        stream.speechActivity()
        stream.receive("勾选日报。", newerActivity: true)
        try await Task.sleep(for: .milliseconds(45))
        stream.receive("勾选日报。", final: true, newerActivity: true)
        #expect(log.commands.isEmpty)
        stream.beginRecognition()
        stream.receive("勾选月报", final: true)
        #expect(log.commands == ["勾选月报"])
    }

    @Test func rolloverWithdrawalAndCancelDiscardTimers() async throws {
        let log = Events(), stream = log.stream()
        stream.receive("打开日历", final: true)
        stream.beginRecognition()
        stream.receive("打开日历", final: true)
        stream.receive("打开日历，再点开提醒")
        stream.receive("")
        try await Task.sleep(for: .milliseconds(45))
        stream.receive("打开其他窗口")
        stream.beginRecognition()
        try await Task.sleep(for: .milliseconds(45))
        stream.receive("关闭窗口")
        stream.cancel()
        stream.receive("关闭窗口", final: true)
        try await Task.sleep(for: .milliseconds(45))
        #expect(log.commands == ["打开日历", "打开日历"])
    }
}

@MainActor struct NaturalSpeechTests {
    @Test func freeFormAndShortcutNeedNoAddressOrClick() {
        var sent = [String](), onsets = 0
        let turns = ContinuousTurns(requireFinal: true, onSpeechBegan: { onsets += 1 },
                                    onChange: { _ in }, onStable: { sent.append($0) }, onStop: {})
        for phrase in ["嗯。", "…", "uh", "打开浏览器", "这个方案为什么会慢？", "What did we decide?"] {
            turns.receive(phrase, final: true)
            turns.beginRecognition()
        }
        #expect(sent == ["打开浏览器", "这个方案为什么会慢？", "What did we decide?"])
        #expect(onsets == 3)
    }

    @Test func noEarlyLaunchOnRevisedOrWithdrawnSpeech() async throws {
        var sent = [String](), onsets = 0
        let turns = ContinuousTurns(delay: .milliseconds(5), requireFinal: true,
                                    onSpeechBegan: { onsets += 1 }, onChange: { _ in },
                                    onStable: { sent.append($0) }, onStop: {})
        turns.receive("打开浏览器")
        try await Task.sleep(for: .milliseconds(30))
        turns.receive("打开备忘录", final: true)
        #expect(onsets == 1 && sent == ["打开备忘录"])
        turns.beginRecognition()
        turns.receive("打开计算器")
        turns.receive("", final: true)
        #expect(sent.count == 1)
    }

    @Test func noFillerInterruptAndImmediateSpokenStop() {
        var stops = 0
        let turns = ContinuousTurns(requireFinal: true,
                                    onSpeechBegan: { Issue.record("Unexpected interruption") },
                                    onChange: { _ in Issue.record("Unexpected partial") },
                                    onStable: { _ in Issue.record("Unexpected send") }, onStop: { stops += 1 })
        turns.receive("呃。", final: true)
        turns.beginRecognition()
        turns.receive("停止。")
        turns.receive("打开浏览器", final: true)
        #expect(stops == 1)
    }
}

struct ForegroundAudioTests {
    private func frames(_ amplitude: Int16, _ count: Int) -> Data {
        [Int16](repeating: amplitude, count: 480 * count).withUnsafeBytes { Data($0) }
    }

    @Test func rejectsBackgroundAndShortClicksWithoutLosingFirstSyllable() throws {
        let background = frames(320, 40) + frames(8000, 2) + frames(320, 20)
        let speech = frames(3000, 16) + frames(100, 12) + frames(2600, 4)
        var gate = ForegroundAudio()
        let early = try gate.process(background)
        #expect(early.allSatisfy { $0 == 0 })
        let voiced = try gate.process(speech)
        #expect(voiced.suffix(speech.count) == speech)
        #expect(early.count + voiced.count == background.count + speech.count)
    }

    @Test func preserveCorrectionWindowBeforeReleasingQuietTail() throws {
        var gate = ForegroundAudio(), endpoint = VoiceActivity()
        let speech = frames(4200, 12) + frames(300, 1) + frames(30, 16)
        #expect(try !endpoint.endsWithPause(gate.process(speech)))
        #expect(try gate.process(frames(30, 8)).isEmpty)
        let next = try gate.process(frames(30, 1))
        #expect(next == frames(0, 1))
        #expect(try endpoint.endsWithPause(next))
        let syllable = frames(350, 1) + frames(25, 1)
        #expect(try gate.process(syllable).isEmpty)
        let strong = frames(3800, 3)
        let reopened = try gate.process(strong)
        #expect(reopened.suffix(syllable.count + strong.count) == syllable + strong)
        #expect(reopened.count == 13 * 960)
    }

    @Test func reopensAcrossBuffersAndResetsOnEnd() throws {
        let close = frames(6200, 20) + frames(0, 30)
        let far = frames(810, 22)
        let pcm = close + far + frames(0, 20) + frames(3000, 10) + frames(0, 1).prefix(114)
        var gate = ForegroundAudio(), result = Data()
        for i in stride(from: 0, to: pcm.count, by: 574) {
            result.append(try gate.process(pcm[i..<min(i + 574, pcm.count)]))
        }
        result.append(gate.finish())
        #expect(result.count == pcm.count)
        #expect(result[close.count..<(close.count + far.count)].allSatisfy { $0 == 0 })
        #expect(result.suffix(9600 + 114) == pcm.suffix(9600 + 114))
        #expect(throws: AssistantError.self) { try gate.process(Data([1])) }
    }
}

struct SpeechEvidenceTests {
    @Test func rejectsSilentResultsBeforeAndAfterAnUtterance() {
        var evidence = SpeechEvidence()
        let silence = Data(count: 48_000)
        evidence.append(silence)
        #expect(!evidence.overlaps(start: 0, duration: 1))
        evidence.append(Data(repeating: 1, count: 24_000))
        evidence.append(silence)
        #expect(evidence.overlaps(start: 1.1, duration: 0.2))
        #expect(!evidence.overlaps(start: 0.1, duration: 0.3))
        #expect(!evidence.overlaps(start: 2, duration: 0.3))
        #expect(!evidence.overlaps(start: .nan, duration: 1))
    }
}
