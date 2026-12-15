import CoreGraphics
import Foundation

public struct AssistantError: LocalizedError, Sendable {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}

/// Quartz uses global display points with the origin at the top left of the main screen.
public struct Position: Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) throws {
        guard (0...1).contains(x), (0...1).contains(y) else {
            throw AssistantError("点击坐标超出图片范围。")
        }
        self.x = x
        self.y = y
    }

    public func point(in display: CGRect) throws -> CGPoint {
        guard !display.isInfinite, !display.isNull, display.width >= 1, display.height >= 1,
              display.origin.x.isFinite, display.origin.y.isFinite else {
            throw AssistantError("显示器尺寸无效，请重新截图。")
        }
        return CGPoint(x: display.minX + min(floor(display.width * x), display.width - 1),
                       y: display.minY + min(floor(display.height * y), display.height - 1))
    }
}

public enum Action: Equatable, Sendable {
    case click(Position)
    case type(String)
    case done(String)

    public func validate() throws {
        if case .type(let value) = self {
            let forbidden = CharacterSet.controlCharacters.union(.newlines).union(.illegalCharacters)
            guard !value.isEmpty, value.utf16.count <= 120,
                  value.rangeOfCharacter(from: forbidden) == nil,
                  value.allSatisfy({ $0.utf16.count <= 20 }) else {
                throw AssistantError("只允许输入 1–120 个 UTF-16 单元的单行文本，不能包含控制字符或超长组合字符。")
            }
        }
    }

    public static func parse(_ content: String) throws -> Action {
        struct Reply: Decodable {
            let action: String
            let x, y: Double?
            let text: String?
        }
        let data = Data(content.utf8)
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AssistantError("模型未返回单个 JSON 动作。请检查模型是否支持视觉和结构化输出。")
        }
        let keys = Set(object.keys)
        let result: Action
        switch reply.action {
        case "click" where keys == ["action", "x", "y"]:
            guard let x = reply.x, let y = reply.y else { throw AssistantError("缺少点击坐标。") }
            result = .click(try Position(x: x, y: y))
        case "type" where keys == ["action", "text"]:
            result = .type(reply.text ?? "")
        case "done" where keys == ["action", "text"]:
            guard let text = reply.text, !text.isEmpty, text.count <= 400 else {
                throw AssistantError("模型的结束说明无效。")
            }
            result = .done(text)
        default:
            throw AssistantError("不支持的动作或字段。仅接受 click、type 和 done。")
        }
        try result.validate()
        return result
    }

    public var description: String {
        switch self {
        case .click(let position):
            return String(format: "点击图片位置 (%.2f%%, %.2f%%)", position.x * 100, position.y * 100)
        case .type(let text): return "输入「\(text)」"
        case .done(let text): return text
        }
    }
}

public struct Frame: Sendable {
    public let capturedAt: ContinuousClock.Instant
    public let jpeg: Data
    public let bounds: CGRect
    public let displayID: UInt32
    public let targetPID: Int32?
    public let targetName: String

    public func requireFresh(at now: ContinuousClock.Instant = .now) throws {
        guard now >= capturedAt, now - capturedAt < .seconds(30) else {
            throw AssistantError("截图已超过 30 秒，已取消动作。请重新截图。")
        }
    }

    public init(jpeg: Data, bounds: CGRect, displayID: UInt32 = 0,
                targetPID: Int32? = nil, targetName: String = "",
                capturedAt: ContinuousClock.Instant = .now) {
        self.capturedAt = capturedAt
        self.jpeg = jpeg
        self.bounds = bounds
        self.displayID = displayID
        self.targetPID = targetPID
        self.targetName = targetName
    }
}

public struct PlannerInput: Sendable {
    public let goal: String
    public let frame: Frame
    public let history: [Action]
    public init(goal: String, frame: Frame, history: [Action]) {
        self.goal = goal
        self.frame = frame
        self.history = history
    }
}

public protocol VisionPlanner: Sendable {
    func next(_ observation: PlannerInput) async throws -> Action
}

public struct DemoPlanner: VisionPlanner {
    public init() {}
    public func next(_ observation: PlannerInput) async throws -> Action {
        try await Task.sleep(for: .milliseconds(550))
        switch observation.history.count {
        case 0: return .click(try Position(x: 0.5, y: 0.55))
        case 1: return .type(observation.goal)
        default: return .done("文字已写入虚拟便签。没有操作你的电脑。")
        }
    }
}
