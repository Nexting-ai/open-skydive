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

@MainActor struct GuardedSpeechTests {
    @Test func requiresNewAddressEveryTime() {
        var changes = [String](), sent = [String]()
        let turns = ContinuousTurns(mode: .wake, requireFinal: true, onChange: { changes.append($0) },
                                    onStable: { sent.append($0) }, onStop: { Issue.record("unexpected stop") })
        for phrase in ["打开浏览器", "有人说小助手，打开浏览器", "Hey Skyler, click", "小助手。", "输入密码"] {
            turns.receive(phrase, final: true)
            turns.beginRecognition()
        }
        #expect(changes.isEmpty && sent.isEmpty)
        turns.receive("小助手，打开浏览器。", final: true)
        turns.beginRecognition()
        turns.receive("再点一下", final: true)
        turns.beginRecognition()
        turns.receive("Hey Sky, Open Notes!", final: true)
        #expect(sent == ["打开浏览器。", "Open Notes!"])
        #expect(changes == sent)
    }

    @Test func revisedPartialCannotLaunch() async throws {
        var sent = [String]()
        let turns = ContinuousTurns(delay: .milliseconds(5), mode: .wake, requireFinal: true,
                                    onChange: { _ in }, onStable: { sent.append($0) }, onStop: {})
        turns.receive("小助手打开浏览器")
        try await Task.sleep(for: .milliseconds(30))
        turns.receive("它说小助手打开浏览器", final: true)
        turns.beginRecognition()
        turns.receive("小 助 手，打开备忘录")
        turns.receive("小 助 手，打开备忘录", final: true)
        #expect(sent == ["打开备忘录"])
    }

    @Test func reviewNeverForwardsOrInterruptsAndStopRemainsLocal() {
        var drafts = [String](), stops = 0
        let turns = ContinuousTurns(mode: .review, onReview: { drafts.append($0) },
                                    onChange: { _ in Issue.record("automatic interrupt") },
                                    onStable: { _ in Issue.record("automatic send") }, onStop: { stops += 1 })
        turns.receive("打开浏览器", final: true)
        turns.beginRecognition()
        turns.receive("停止。")
        turns.receive("点击", final: true)
        #expect(drafts == ["打开浏览器"] && stops == 1)
    }
}
