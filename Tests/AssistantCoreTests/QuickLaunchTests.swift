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

@Test func recognizesSpokenChromeNamesAndWordOrder() {
    for phrase in ["打开 Chrome", "帮我把 Chrome 打开。", "你帮我打开一下谷歌 Chrome 浏览器",
                   "请帮我，打开一个 Google Chrome 浏览器吧。", "切换到谷歌浏览器", "麻烦你打开下我的 Chrome",
                   "打开，Chrome。", "把谷歌浏览器启动", "Open the Google Chrome browser!"] {
        #expect(QuickLaunch.spoken(phrase) == .chrome, "\(phrase)")
    }
    #expect(QuickLaunch.chrome.bundleID == "com.google.Chrome")
    #expect(QuickLaunch.spoken("打开浏览器") == .browser)
}

@Test func speechNeverExtractsAnAppFromAQuestionOrCompoundRequest() {
    for phrase in ["为什么打不开 Chrome？", "你不要打开 Chrome", "先别打开 Chrome", "打开 Chrome 吗",
                   "把 Chrome 打开？", "帮我把 Chrome 打开再登录", "打开 Chrome，然后打开微信",
                   "帮我打开 Chrome 不对换成备忘录", "打开 chrome://settings", "把 /tmp/Chrome.app 打开",
                   "输入打开 Chrome", "打开 Chrome 并搜索天气", "打开 Chrome 的设置", "等"] {
        #expect(QuickLaunch.spoken(phrase) == nil, "\(phrase)")
    }
}
