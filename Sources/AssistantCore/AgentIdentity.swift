import Foundation

/// Optional, client-reported metadata. Never used to authorize a request.
public struct AgentIdentity: Codable, Equatable, Sendable {
    public enum Billing: String, Codable, Sendable {
        case subscription, api, local, unknown
        public var label: String {
            switch self {
            case .subscription: "订阅额度"
            case .api: "API 计费"
            case .local: "本机推理"
            case .unknown: "计费未报告"
            }
        }
    }
    public private(set) var model: String?
    public private(set) var effort: String?
    public func requiresRenewal(from other: AgentIdentity) -> Bool {
        model != other.model || billing != other.billing
    }
    public private(set) var billing: Billing = .unknown
    public private(set) var input: Int?
    public private(set) var output: Int?
    public init() {}
    public mutating func update(_ info: [String: Any]) {
        // Treat each report as a snapshot. Missing fields must not leave the
        // previous model's totals or billing visible after a model switch.
        self = Self()
        if let name = info["model"] as? String, (1...64).contains(name.count),
           name.allSatisfy({ $0.isLetter || $0.isNumber || " _./:-".contains($0) }) {
            model = name
        }
        if let value = info["effort"] as? String, ["minimal", "low", "medium", "high", "xhigh", "max"].contains(value) {
            effort = value
        }
        billing = Billing(rawValue: info["billing"] as? String ?? "") ?? .unknown
        func tokens(_ value: Any?) -> Int? {
            guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
                  let count = value as? Int, (0...1_000_000_000).contains(count) else { return nil }
            return count
        }
        input = tokens(info["inputTokens"])
        output = tokens(info["outputTokens"])
    }
    public var usage: String {
        guard let input, let output else { return "用量未报告" }
        return "\(input + output) tokens"
    }
}

public struct InputScope: Equatable, Sendable {
    public let click: Bool
    public let type: Bool
    public init(click: Bool = true, type: Bool = true) {
        self.click = click
        self.type = type
    }
    public var label: String {
        switch (click, type) {
        case (true,true): "点击和打字"
        case (true,false): "仅点击"
        case (false,true): "仅打字"
        default: "禁止输入"
        }
    }
    public func validate(_ action: Action) throws {
        switch action {
        case .click where !click: throw AssistantError("本次未授权点击。")
        case .type where !type: throw AssistantError("本次未授权打字。")
        default: return
        }
    }
}
