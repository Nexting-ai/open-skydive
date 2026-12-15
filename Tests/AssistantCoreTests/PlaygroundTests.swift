import AssistantCore
import Testing

@MainActor struct PlaygroundTests {
    private func wait(for condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition() {
            if ContinuousClock.now >= deadline { throw AssistantError("Virtual action timed out") }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test func pointingAndScrollingNeverClick() {
        let lab = Playground()
        lab.submit("指向待办")
        #expect(lab.pointer == .todo)
        #expect(lab.scrollIndex == 1)
        lab.submit("scroll down")
        lab.submit("向下滚动")
        #expect(lab.scrollIndex == 2)
        #expect(lab.pointer == .focus)
        lab.submit("向上滚动")
        #expect(lab.scrollIndex == 1)
        lab.submit("Point to Note")
        #expect(lab.pointer == .note)
        #expect(lab.scrollIndex == 0)
        #expect(lab.selected == nil)
        #expect(!lab.todoDone && !lab.focusOn)
    }

    @Test func clickChangesOnlyTheNamedControl() async throws {
        let lab = Playground()
        lab.submit("点击待办。")
        #expect(lab.pointer == .todo)
        #expect(lab.selected == nil)
        try await wait { !lab.running }
        #expect(lab.selected == .todo)
        #expect(lab.todoDone)
        #expect(!lab.focusOn)
        lab.submit("click todo")
        try await wait { !lab.running }
        #expect(!lab.todoDone)
    }

    @Test func replacementSupersedesClickAndPreservesTextCase() async throws {
        let lab = Playground()
        lab.submit("点击专注")
        lab.submit("Type Hello, 海边!")
        try await wait { !lab.running }
        #expect(!lab.focusOn)
        #expect(lab.selected == .note)
        #expect(lab.note == "Hello, 海边!")
        lab.submit("输入 点击待办")
        try await wait { !lab.running }
        #expect(lab.note == "点击待办")
        #expect(!lab.todoDone)
    }

    @Test func interruptionKeepsOnlyTheAlreadyWrittenPrefix() async throws {
        let lab = Playground()
        let target = String(repeating: "海", count: 40)
        lab.submit("输入 " + target)
        try await wait { !lab.note.isEmpty }
        lab.submit("停止")
        let prefix = lab.note
        #expect(!lab.running)
        #expect(target.hasPrefix(prefix) && prefix.count < target.count)
        lab.submit("click focus")
        try await wait { !lab.running }
        #expect(lab.note == prefix)
        #expect(lab.focusOn)
        #expect(lab.selected == .focus)
    }

    @Test func invalidCommandsAndResetCancelPendingActions() async throws {
        let lab = Playground()
        lab.submit("click focus")
        lab.submit("click focus and todo")
        #expect(!lab.running)
        lab.submit("type a\nb")
        #expect(!lab.running)
        lab.submit("点击待办")
        lab.reset()
        try await Task.sleep(for: .milliseconds(250))
        #expect(!lab.running && !lab.todoDone && !lab.focusOn)
        #expect(lab.pointer == nil && lab.selected == nil)
        #expect(lab.note.isEmpty)
    }
}
