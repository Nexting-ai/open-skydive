import Foundation

/// A single decision about one foreground browser page. Never a keycode,
/// a modifier string, a general shortcut, or a script from the client.
public struct NavigationPlan: Equatable, Sendable {
    public enum Key: String, Sendable, CaseIterable {
        case left, right, up, down
        case pageUp = "page_up", pageDown = "page_down"
        case address, find, enter
        public var arrow: Bool {
            switch self { case .left, .right, .up, .down: true; default: false }
        }
    }
    public let keys: [Key]

    /// Only explicit requests for an arrow or a page key can skip a model
    /// turn. A bare direction, a question or a correction must not match.
    static func spoken(_ phrase: String) -> Self? {
        let compact = phrase.filter { !$0.isWhitespace }
        let directions = ["左": "left", "右": "right", "上": "up", "下": "down"]
        var names: [String] = []
        if compact == "向下翻页" || compact == "向下翻頁" || phrase == "press page down" {
            names = ["page_down"]
        } else if compact == "向上翻页" || compact == "向上翻頁" || phrase == "press page up" {
            names = ["page_up"]
        } else if let direction = directions.first(where: { character, value in
            compact == "按" + character + "方向键" || compact == "按" + character + "方向鍵" ||
                compact == "按向" + character + "键" || compact == "按向" + character + "鍵" ||
                phrase == "press " + value + " arrow"
        }) {
            names = [direction.value]
        } else if compact.hasPrefix("按方向键") || compact.hasPrefix("按方向鍵") {
            let list = compact.dropFirst(4).split(omittingEmptySubsequences: false) { "，,、".contains($0) }
            for token in list {
                guard let direction = directions[String(token)] else { return nil }
                names.append(direction)
            }
        } else { return nil }
        return try? NavigationPlan(["action": "navigate", "keys": names])
    }

    public init(_ fields: [String: Any]) throws {
        guard fields.count == 2, fields["action"] as? String == "navigate",
              let values = fields["keys"] as? [String],
              (1...TaskLoop.maxActions).contains(values.count) else {
            throw AssistantError("Expected navigate and one to six browser keys.")
        }
        let parsed = values.compactMap(Key.init(rawValue:))
        guard parsed.count == values.count, parsed.count == 1 || parsed.allSatisfy(\.arrow) else {
            throw AssistantError("Only arrows can be grouped. Use a separate observation for other keys.")
        }
        keys = parsed
    }
}

extension AgentAccess {
    /// The real desktop and isolated browser use the same cancellation,
    /// frame renewal and action budget. The device must call check just
    /// before posting each indivisible key pair.
    public typealias KeySender = @MainActor (NavigationPlan.Key, Frame, @escaping @MainActor () throws -> Void) async throws -> ContinuousClock.Instant
}

/// The location shortcut must never become a general command or form submit.
public enum BrowserAddress {
    public static func matches(_ page: String, expected: String) -> Bool {
        guard valid(expected), valid(page),
              var lhs = URLComponents(string: page), var rhs = URLComponents(string: expected) else { return false }
        if lhs.path.isEmpty { lhs.path = "/" }
        if rhs.path.isEmpty { rhs.path = "/" }
        return lhs == rhs
    }

    public static func valid(_ text: String) -> Bool {
        guard text.hasPrefix("https://"), (try? Action.type(text).validate()) != nil,
              !text.contains("\\"), text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let url = URLComponents(string: text), url.scheme == "https", url.host?.isEmpty == false,
              url.user == nil, url.password == nil, url.url != nil else { return false }
        return true
    }
}
