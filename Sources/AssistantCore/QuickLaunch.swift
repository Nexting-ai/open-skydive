import Foundation

/// Only a complete, affirmative application name can reach Launch Services.
/// Never resolve arbitrary text as a URL, path, shell command, or app name.
public enum QuickLaunch: String, Sendable, CaseIterable {
    case browser, safari, chrome, edge, firefox, finder, notes, calendar, calculator, settings, wechat

    public var bundleID: String? {
        switch self {
        case .browser: nil
        case .safari: "com.apple.Safari"
        case .chrome: "com.google.Chrome"
        case .edge: "com.microsoft.edgemac"
        case .firefox: "org.mozilla.firefox"
        case .finder: "com.apple.finder"
        case .notes: "com.apple.Notes"
        case .calendar: "com.apple.iCal"
        case .calculator: "com.apple.calculator"
        case .settings: "com.apple.systempreferences"
        case .wechat: "com.tencent.xinWeChat"
        }
    }

    public static func parse(_ raw: String) -> Self? {
        var text = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines
            .union(CharacterSet(charactersIn: "，。！,.!")))
        for prefix in ["请帮我", "麻烦帮我", "帮我", "请你", "请", "给我", "please "] where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
            break
        }
        guard let verb = ["打开一下", "打开", "启动", "切换到", "切到", "open ", "launch ", "switch to "]
            .first(where: { text.hasPrefix($0) }) else { return nil }
        text = String(text.dropFirst(verb.count)).filter { !$0.isWhitespace }
        for prefix in ["我的", "用户的", "一下", "my", "theuser’s", "theuser's", "the"] where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
            break
        }
        switch text {
        case "浏览器", "默认浏览器", "browser", "defaultbrowser": return .browser
        case "safari", "safari浏览器", "苹果浏览器": return .safari
        case "chrome", "googlechrome", "谷歌浏览器", "chrome浏览器": return .chrome
        case "edge", "edge浏览器", "微软浏览器": return .edge
        case "firefox", "火狐", "火狐浏览器": return .firefox
        case "访达", "finder": return .finder
        case "备忘录", "notes": return .notes
        case "日历", "calendar": return .calendar
        case "计算器", "calculator": return .calculator
        case "系统设置", "systemsettings": return .settings
        case "微信", "wechat": return .wechat
        default: return nil
        }
    }
}
