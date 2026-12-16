import Foundation

/// Declarative action limits on the model's current observation. Never an
/// executable payload, desktop grant, or instruction to act on future speech.
public struct VoiceStrategy: Codable, Sendable, Equatable {
    public let check: [String]
    public let uncheck: [String]

    public init(check: [String], uncheck: [String]) {
        self.check = check
        self.uncheck = uncheck
    }

    public var ids: Set<String> { Set(check).union(uncheck) }

    public var valid: Bool {
        [check, uncheck].allSatisfy { list in
            list.count <= VoiceBindings.limit && Set(list).count == list.count &&
            list.allSatisfy { !$0.isEmpty && $0.utf8.count <= 64 }
        } && (1...VoiceBindings.limit).contains(ids.count)
    }

    public static func parse(_ value: Any) throws -> Self {
        guard let fields = value as? [String: Any], Set(fields.keys) == ["check", "uncheck"],
              let check = fields["check"] as? [String], let uncheck = fields["uncheck"] as? [String] else {
            throw AssistantError("Expected check and uncheck ID lists.")
        }
        let result = Self(check: check, uncheck: uncheck)
        guard result.valid else { throw AssistantError("Invalid voice strategy.") }
        return result
    }

    /// Hints for the speech endpoint only, sent over the private live socket.
    /// IDs, authorization and execution remain with the authenticated bridge.
    public struct Endpoint: Codable, Sendable {
        let check: Set<String>
        let uncheck: Set<String>

        public func matches(_ text: String) -> Bool {
            guard VoiceIntent(text) == .visual else { return false }
            for state in [true, false] {
                if let name = VoiceBindings.singleCommand(text, checked: state),
                   (state ? check : uncheck).contains(name) { return true }
            }
            return false
        }
    }
}
