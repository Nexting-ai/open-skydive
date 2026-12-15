import AssistantCore
import Testing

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
