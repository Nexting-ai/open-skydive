import Foundation

/// An opt-in notification route. A successful write is not an acknowledgement
/// from the agent. Neither route grants access to the Mac or to microphone audio.
public enum AgentPush: String, Codable, Sendable {
    case openSkydive, claudeChannel

    public enum Kind: String, Sendable {
        case instruction, interrupt, stop
    }

    private static let capability = "org.openskydive/voice"

    /// Pass the params of initialize. Sampling is for nested model requests,
    /// not for appending a new user turn to a running conversation.
    public static func negotiate(initialize: [String: Any], claudeChannelEnabled: Bool = false) -> AgentPush? {
        let capabilities = initialize["capabilities"] as? [String: Any]
        let experimental = capabilities?["experimental"] as? [String: Any]
        if let offer = experimental?[capability] as? [String: Any],
           let version = offer["version"] as? NSNumber,
           CFGetTypeID(version) != CFBooleanGetTypeID(), version == 1 {
            return .openSkydive
        }
        // Claude channels are declared by the server. Ordinary Claude clients
        // don't affirm channel delivery. Only use this in a channel launch.
        if claudeChannelEnabled, let info = initialize["clientInfo"] as? [String: Any],
           let name = info["name"] as? String, ["claude-code", "claude"].contains(name.lowercased()) {
            return .claudeChannel
        }
        return nil
    }

    public var experimentalCapabilities: [String: Any] {
        switch self {
        case .openSkydive: [Self.capability: ["version": 1]]
        case .claudeChannel: ["claude/channel": [String: Any]()]
        }
    }

    public func event(text: String, sequence: Int, kind: Kind = .instruction) throws -> [String: Any] {
        guard sequence >= 0 else { throw AssistantError("无效语音序号。") }
        let body: String
        switch kind {
        case .instruction:
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  text.count <= 500, text.utf8.count <= 4096,
                  text.rangeOfCharacter(from: .controlCharacters) == nil else {
                throw AssistantError("语音指令应为 1 至 500 个字的单行文字。")
            }
            body = text
        case .interrupt: body = "Pause the current task. Wait for the user's corrected instruction."
        case .stop: body = "Stop the current task. Do not continue or retry."
        }
        let params: [String: Any]
        let method: String
        switch self {
        case .openSkydive:
            method = "notifications/" + Self.capability
            params = ["text": body, "sequence": sequence, "kind": kind.rawValue]
        case .claudeChannel:
            method = "notifications/claude/channel"
            params = ["content": body, "meta": ["sequence": String(sequence), "kind": kind.rawValue]]
        }
        return ["jsonrpc": "2.0", "method": method, "params": params]
    }
}
