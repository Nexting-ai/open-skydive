import AssistantCore
import Testing

struct CommandDraftTests {
    @Test func neverSendAnEditMadeWhileConnecting() {
        var draft = CommandDraft()
        draft.edit("click")
        draft.queue()
        draft.edit("wait")
        draft.edit("click")
        #expect(draft.take() == nil)
        #expect(draft.text == "click")
        draft.queue()
        #expect(draft.take() == "click")
        #expect(draft.take() == nil)
    }

    @Test func stoppedAndRecalledCommandsDoNotReplay() {
        var draft = CommandDraft()
        draft.edit("Look")
        draft.queue()
        #expect(draft.take() == "Look")
        draft.edit("Never send this")
        draft.queue()
        draft.cancel()
        #expect(draft.take() == nil)
        draft.edit("  scratch\nline 2  ")
        draft.queue()
        #expect(draft.recall(older: true) == true)
        #expect(draft.text == "Look")
        #expect(draft.take() == nil)
        #expect(draft.recall(older: true) == false)
        #expect(draft.recall(older: false) == true)
        #expect(draft.text == "  scratch\nline 2  ")
        #expect(draft.take() == nil)
        #expect(draft.recall(older: false) == false)
    }

    @Test func recallHasLimitsAndEditingExitsIt() {
        var draft = CommandDraft()
        for i in 0...24 {
            draft.edit(String(i))
            draft.queue()
            _ = draft.take()
        }
        for _ in 0..<20 { #expect(draft.recall(older: true) == true) }
        #expect(draft.recall(older: true) == false)
        #expect(draft.text == "5")
        draft.edit("a replacement")
        #expect(draft.recall(older: false) == false)
        #expect(draft.text == "a replacement")
        draft = CommandDraft()
        #expect(draft.recall(older: true) == false)
        #expect(draft.text.isEmpty)
    }

    @Test func connectedAndWaitingDoNotMeanWorking() {
        for phase in [LivePhase.ready, .off, .consent, .proposed] { #expect(!phase.working) }
        for phase in [LivePhase.streaming, .executing, .observing] { #expect(phase.working) }
    }
}
