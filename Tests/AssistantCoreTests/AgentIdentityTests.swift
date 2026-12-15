import Foundation
import Testing
@testable import AssistantCore

@Test func contextReplacesStaleValuesAndDistinguishesRouteFromUsage() {
    var profile = AgentIdentity()
    profile.update(["model": "Sonnet", "billing": "subscription", "inputTokens": 920, "outputTokens": 48])
    #expect(profile.usage == "968 tokens")
    let first = profile
    profile.update(["model": "Sonnet", "billing": "subscription", "effort": "high", "inputTokens": 1250])
    #expect(profile.effort == "high" && profile.output == nil && !profile.requiresRenewal(from: first))
    profile.update(["model": "Sonnet", "billing": "api"])
    #expect(profile.requiresRenewal(from: first))
    profile.update(["model": "Opus", "billing": "subscription"])
    #expect(profile.requiresRenewal(from: first))
    profile.update(["model": "bad\nname", "billing": "unverified", "inputTokens": true, "outputTokens": -1])
    #expect(profile.model == nil && profile.billing == .unknown && profile.input == nil && profile.output == nil)
}

@Test func tokenReportUsesLastTurnWithoutDoubleCountingCachedInput() {
    let sample = """
    {"type":"turn.completed","usage":{"input_tokens":5,"output_tokens":1}}
    {"type":"item.completed","item":{"type":"agent_message","text":"not usage"}}
    {"type":"turn.completed","usage":{"input_tokens":320,"cached_input_tokens":256,"output_tokens":14}}
    """
    #expect(CodexPlanner.tokens(Data(sample.utf8)) == 334)
    #expect(CodexPlanner.tokens(Data("{}".utf8)) == nil)
}

@Test func separateClickAndTypePermissions() throws {
    let click = Action.click(try Position(x: 0.2, y: 0.4))
    let text = Action.type("Sky42")
    let mouse = InputScope(type: false)
    let keyboard = InputScope(click: false)
    try mouse.validate(click)
    try keyboard.validate(text)
    #expect(throws: AssistantError.self) { try mouse.validate(text) }
    #expect(throws: AssistantError.self) { try keyboard.validate(click) }
    #expect(throws: AssistantError.self) { try InputScope(click: false, type: false).validate(click) }
}
