import AssistantCore
import Testing

@MainActor struct VoiceTurnsTests {
    @MainActor private final class Log {
        var changes: [String] = []
        var commands: [String] = []
        var stops = 0

        func listen() -> VoiceTurns {
            VoiceTurns(delay: .milliseconds(20),
                       onChange: { self.changes.append($0) },
                       onStable: { self.commands.append($0) },
                       onStop: { self.stops += 1 })
        }

        func waitForCommand() async throws {
            let deadline = ContinuousClock.now + .seconds(1)
            while commands.isEmpty {
                if ContinuousClock.now >= deadline { throw AssistantError("Voice turn did not settle") }
                try await Task.sleep(for: .milliseconds(5))
            }
        }
    }

    @Test func stableBeforeFinalAndNoDuplicateOnFinal() async throws {
        let log = Log()
        let voice = log.listen()
        voice.receive("点击")
        voice.receive("点击待办")
        voice.receive("点击待办")
        #expect(log.changes == ["点击", "点击待办"])
        #expect(log.commands.isEmpty)
        try await log.waitForCommand()
        voice.receive("点击待办。", final: true)
        voice.receive("点击专注")
        #expect(log.commands == ["点击待办"])
        #expect(log.changes.count == 2)
    }

    @Test func latestCorrectionWinsBeforeCommit() async throws {
        let log = Log()
        let voice = log.listen()
        voice.receive("指向便签")
        voice.receive("指向便签，改成")
        try await Task.sleep(for: .milliseconds(55))
        #expect(log.commands.isEmpty)
        voice.receive("指向便签，改成点击待办")
        voice.receive("指向便签，改成点击待办，换成点击专注", final: true)
        #expect(log.changes == ["指向便签", "改成", "点击待办", "点击专注"])
        #expect(log.commands == ["点击专注"])
    }

    @Test func continuedSpeechEmitsOnlyNewCommand() async throws {
        let log = Log()
        let voice = log.listen()
        voice.receive("Click todo")
        try await log.waitForCommand()
        voice.receive("Click todo then point to")
        voice.receive("Click todo then point to Note.", final: true)
        #expect(log.commands == ["Click todo", "point to Note"])
        #expect(log.changes.last == "point to Note")
    }

    @Test func noConfirmationInferredFromQualifiedText() {
        for line in ["输入然后执行这一步", "换成执行这一步", "执行这一步？", "不要执行这一步"] {
            let log = Log()
            let voice = log.listen()
            voice.receive(line, final: true)
            #expect(log.changes == [line])
            #expect(log.commands == [line])
        }
    }

    @Test func stopIsImmediateAndCancelsEarlierTimer() async throws {
        for stop in ["停止", "点击待办停止", "STOP!", "click todo then cancel"] {
            let log = Log()
            let voice = log.listen()
            voice.receive("点击待办")
            voice.receive(stop)
            #expect(log.stops == 1)
            voice.receive("click focus", final: true)
            try await Task.sleep(for: .milliseconds(45))
            #expect(log.commands.isEmpty)
            #expect(log.stops == 1)
        }
    }

    @Test func cancellationAndRecognitionWithdrawalDiscardPendingText() async throws {
        let log = Log()
        let voice = log.listen()
        voice.receive("输入 Hello")
        voice.receive("")
        try await Task.sleep(for: .milliseconds(45))
        #expect(log.commands.isEmpty)
        voice.receive("输入 World")
        voice.cancel()
        voice.receive("输入 World", final: true)
        try await Task.sleep(for: .milliseconds(45))
        #expect(log.commands.isEmpty)
        #expect(log.stops == 0)
    }
}
