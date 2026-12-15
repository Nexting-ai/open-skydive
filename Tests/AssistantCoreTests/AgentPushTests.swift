import Foundation
import Testing
@testable import AssistantCore

@Suite struct AgentPushTests {
    @Test func noUnsolicitedTurns() {
        let claude = ["clientInfo": ["name": "claude-code"], "capabilities": ["sampling": [:]]] as [String: Any]
        #expect(AgentPush.negotiate(initialize: claude) == nil)
        #expect(AgentPush.negotiate(initialize: claude, claudeChannelEnabled: true) == .claudeChannel)
        #expect(AgentPush.negotiate(initialize: ["clientInfo": ["name": "codex-cli"]], claudeChannelEnabled: true) == nil)
        for version: Any in [false, true, "1", 2, 1.1] {
            let params = ["capabilities": ["experimental": ["org.openskydive/voice": ["version": version]]]]
            #expect(AgentPush.negotiate(initialize: params) == nil)
        }
    }

    @Test func channelPayload() throws {
        let route = AgentPush.claudeChannel
        #expect(route.experimentalCapabilities.keys.sorted() == ["claude/channel"])
        let instruction = "改成输入「hello」"
        let event = try route.event(text: instruction, sequence: 42)
        #expect(event["id"] == nil)
        #expect(event["method"] as? String == "notifications/claude/channel")
        let params = try #require(event["params"] as? [String: Any])
        #expect(params["content"] as? String == instruction)
        #expect(params["meta"] as? [String: String] == ["sequence": "42", "kind": "instruction"])
        #expect(JSONSerialization.isValidJSONObject(event))
    }

    @Test func customOptIn() throws {
        let payload = #"{"capabilities":{"experimental":{"org.openskydive/voice":{"version":1}}}}"#
        let input = try #require(try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any])
        let route = try #require(AgentPush.negotiate(initialize: input))
        #expect(route == .openSkydive)
        let event = try route.event(text: "do not leak this", sequence: 2, kind: .interrupt)
        #expect(event["method"] as? String == "notifications/org.openskydive/voice")
        let params = try #require(event["params"] as? [String: Any])
        #expect(params["kind"] as? String == "interrupt")
        #expect(params["sequence"] as? Int == 2)
        #expect(params["text"] as? String != "do not leak this")
        #expect(throws: AssistantError.self) { try route.event(text: "truncated\ninput", sequence: 0) }
        #expect(throws: AssistantError.self) { try route.event(text: "", sequence: 1) }
    }
}
