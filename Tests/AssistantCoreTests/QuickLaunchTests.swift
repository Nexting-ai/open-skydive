import Testing
@testable import AssistantCore

@Test func launchesOnlyCompleteNamedAppRequests() {
    #expect(QuickLaunch.parse("帮我打开一下我的浏览器。") == .browser)
    #expect(QuickLaunch.parse("打开用户的浏览器") == .browser)
    #expect(QuickLaunch.parse("打开用户的默认浏览器。") == .browser)
    #expect(QuickLaunch.parse("Open the user's default browser") == .browser)
    #expect(QuickLaunch.parse("打开用户的浏览器并登录") == nil)
    #expect(QuickLaunch.parse("打开浏览器") == .browser)
    #expect(QuickLaunch.parse("请打开 Safari") == .safari)
    #expect(QuickLaunch.parse("Please open Google Chrome!") == .chrome)
    #expect(QuickLaunch.parse("切到备忘录") == .notes)
    #expect(QuickLaunch.parse("打开计算器") == .calculator)
    for phrase in ["打开", "别打开浏览器", "打开浏览器吗", "打开浏览器？", "打开浏览器搜索酒店",
                   "打开浏览器改成备忘录", "打开https://example.org", "open /tmp/Test.app", "打开终端", "输入打开浏览器"] {
        #expect(QuickLaunch.parse(phrase) == nil)
    }
}
