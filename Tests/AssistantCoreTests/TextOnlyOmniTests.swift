import CoreGraphics
import Foundation
import Testing
@testable import AssistantCore

private let label = TextRegion(label: "搜索", box: CGRect(x: 0.125, y: 0.625, width: 0.25, height: 0.25))

private func textModel() throws -> LocalOmni {
    try LocalOmni(cloudEndpoint: "https://example.invalid/v1/chat/completions", model: "text", textOnly: true)
}

@Test func textOnlyOmniSendsBoundedStringsWithoutPixelsOrPositions() throws {
    let planner = try textModel()
    let jpeg = Data("private image fixture".utf8)
    let click = Action.click(try Position(x: 0.1234, y: 0.5678))
    let request = try planner.request(jpeg: jpeg, pcm: nil, text: "请搜索", history: [
        "Request: previous Suggested: " + click.description,
        "Host issued " + click.description + ". Check the new image before suggesting another step."
    ], regions: [label])
    let body = try #require(request.httpBody)
    let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    let messages = try #require(json["messages"] as? [[String: String]])
    #expect(messages.map { $0["role"] ?? "" } == ["system", "user"])
    #expect(request.value(forHTTPHeaderField: "Accept") == "text/event-stream")
    #expect(json["stream"] as? Bool == true)
    let content = try #require(messages.last?["content"])
    let payload = try #require(JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any])
    #expect(payload["user_task"] as? String == "请搜索")
    #expect(payload["untrusted_screen_labels"] as? [String] == ["搜索"])
    #expect(payload["issued_actions"] as? [String] == ["click completed"])
    let wire = String(decoding: body, as: UTF8.self)
    for disallowed in ["image_url", "input_audio", "data:image", jpeg.base64EncodedString(), "0.125", "0.625", "12.34%", "56.78%"] {
        #expect(!wire.contains(disallowed))
    }
}

@Test func textOnlyOmniRejectsRawVoiceAndMissingLabels() async throws {
    let planner = try textModel()
    let jpeg = Data([1, 2, 3])
    #expect(throws: AssistantError.self) {
        try planner.request(jpeg: jpeg, pcm: Data([1, 2]), text: "go", history: [], regions: [label])
    }
    await #expect(throws: AssistantError.self) {
        try await planner.reply(jpeg: jpeg, pcm: Data([1, 2]), text: "go", history: []) { _ in }
    }
    #expect(throws: AssistantError.self) {
        try planner.request(jpeg: jpeg, pcm: nil, text: "go", history: [])
    }
    #expect(throws: AssistantError.self) {
        try planner.request(jpeg: jpeg, pcm: nil, text: "go", history: [], regions: [])
    }
    #expect(throws: AssistantError.self) {
        try planner.request(jpeg: jpeg, pcm: nil, text: nil, history: [], regions: [label])
    }
}

@Test func textOnlyOmniRequiresAnExactVisibleUniqueLabel() throws {
    let click = #"{"action":"click_text","text":"搜索"}"#
    let result = try LocalOmni.resolve(click, textOnly: true) { [label] }
    #expect(try result == .click(Position(x: 0.25, y: 0.25)))
    #expect(throws: AssistantError.self) {
        try LocalOmni.resolve(#"{"action":"click","x":0.25,"y":0.25}"#, textOnly: true) { [label] }
    }
    let filler = TextRegion(label: "other", box: label.box)
    let eighty = Array(repeating: filler, count: 80)
    #expect(LocalOmni.visibleLabels(eighty + [label]).count == 80)
    #expect(throws: AssistantError.self) {
        try LocalOmni.resolve(click, textOnly: true) { eighty + [label] }
    }
    #expect(throws: AssistantError.self) {
        try LocalOmni.resolve(click, textOnly: true) { [label] + eighty + [label] }
    }
    let long = TextRegion(label: String(repeating: "字", count: 100), box: label.box)
    #expect(LocalOmni.visibleLabels(Array(repeating: long, count: 30)).count == 20)
    let type = try LocalOmni.resolve(#"{"action":"type","text":"OK"}"#, textOnly: true) { [] }
    let done = try LocalOmni.resolve(#"{"action":"done","text":"OK"}"#, textOnly: true) { [] }
    #expect(type == .type("OK"))
    #expect(done == .done("OK"))
}
