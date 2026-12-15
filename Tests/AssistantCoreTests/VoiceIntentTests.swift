import Foundation
import Testing
@testable import AssistantCore

struct VoiceIntentTests {
    @Test func generalQueriesCannotStartScreenSharingOrControl() {
        for text in ["点击率下降的原因", "选择题怎么做", "select count(*) from users", "Select a from b",
                     "Check the weather", "check my code", "Please check the test results",
                     "勾选是什么意思", "勾选日报吗？", "请把这个单词翻译成英语", "Edit this sentence",
                     "Please click this?", "取消勾选怎么读"] {
            #expect(VoiceIntent(text) == .textOnly)
            #expect(!VoiceIntent(text).allowsDesktopTool)
        }
        for text in ["Check Daily and Weekly", "Please check the Daily, Weekly and Monthly"] {
            #expect(VoiceIntent(text) == .indexedOnly)
            #expect(!VoiceIntent(text).allowsDesktopTool)
        }
        for text in ["请帮我点击右侧", "Check the checkbox Weekly", "check checkboxes Daily and Weekly",
                     "把当前窗口放大", "取消勾选月报", "look at the screen"] {
            #expect(VoiceIntent(text) == .visual)
        }
    }

    @Test func onlyOneFinalCorrectionAndTwoKnownNamesCanChangeOneTarget() throws {
        func item(_ name: String) -> WindowItem {
            WindowItem(id: name, role: "checkbox", label: name, checked: false, enabled: true, bounds: .zero)
        }
        let rows = ["日报", "月报", "周报"].map(item)
        let group = try #require(VoiceBindings(ids: ["日报", "月报"], items: rows))
        for text in ["勾选日报不对改成月报。", "勾选日报，不对，改成月报", "取消勾选日报。不对，改成月报。"] {
            let plan = try #require(try group.resolve(text, items: rows))
            guard case .setChecked(let ids, let state) = plan else {
                Issue.record("Expected just the revised selection")
                continue
            }
            #expect(ids == ["月报"] && state == !text.hasPrefix("取消"))
            #expect(VoiceBindings.spokenTargets(text, checked: state) == ["月报"])
            #expect(throws: AssistantError.self) { try group.resolve(text, items: Array(rows.dropFirst())) }
        }
        for text in ["勾选日报不对改成周报", "勾选周报不对改成月报", "勾选日报不对改成月报吗",
                     "勾选日报不对改成月报不对改成日报", "勾选日报改成月报", "勾选日报不对改成月报和周报"] {
            #expect(!group.recognizes(text))
        }
        for label in ["日报和月报。", "日报与月报", "日报＆月报"] {
            let changed = rows + [item(label)]
            #expect(throws: AssistantError.self) { try group.resolve("勾选日报和月报", items: changed) }
            #expect(VoiceBindings(ids: ["日报", "月报"], items: changed)?.recognizes("勾选日报和月报") == false)
        }
    }

    @Test func receiptsStayOrderedBoundedAndAreConsumedOnlyOnce() throws {
        var history = LocalActionHistory()
        let now = ContinuousClock.now
        try history.record(phrase: "勾选旧目标", before: [false], checked: true, now: now)
        for i in 1...4 {
            try history.record(phrase: "勾选目标\(i)", before: [false], checked: true, now: now)
        }
        try history.record(phrase: "取消勾选甲和乙", before: [true, false], checked: false, now: now)
        let prompt = history.consume(now: now)
        #expect(!prompt.contains("旧目标"))
        #expect(!prompt.contains("取消勾选"))
        let rows = try #require(try JSONSerialization.jsonObject(with: Data(prompt.split(separator: "\n")[1].utf8)) as? [[String:Any]])
        #expect(rows.count == 5)
        #expect(rows.first?["targets"] as? [String] == ["目标1"])
        #expect(rows.last?["targets"] as? [String] == ["甲", "乙"])
        #expect(rows.last?["observedBefore"] as? [Bool] == [true, false])
        #expect(rows.last?["verifiedAfter"] as? Bool == false)
        #expect(history.consume(now: now).isEmpty)
        #expect(throws: AssistantError.self) { try history.record(phrase: "勾选甲", before: [], checked: true) }
        #expect(throws: AssistantError.self) { try history.record(phrase: "勾选甲", before: [true], checked: false) }
        history.issued(typing: true, count: 1, now: now)
        history.uncertain(now: now)
        #expect(history.consume(now: now + VoiceBindings.lifetime).isEmpty)
    }
}
