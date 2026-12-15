import CoreGraphics
import Foundation
import Testing
@testable import AssistantCore

private let localAddress = "http://127.0.0.1:8080/v1/chat/completions"

@Test func localOmniOnlyAcceptsTheLoopbackAPI() throws {
    _ = try LocalOmni(endpoint: localAddress, model: "test")
    _ = try LocalOmni(endpoint: "http://127.0.0.1/chat/completions", model: "test")
    for address in [
        "https://127.0.0.1/v1/chat/completions", "http://localhost:8080/v1/chat/completions",
        "http://127.0.0.1.example.invalid/chat/completions", "http://[::1]/chat/completions",
        "http://127.0.0.1@external.invalid/chat/completions", "http://127.0.0.1:70000/chat/completions",
        "http://127.0.0.1:0/chat/completions", "http://127.0.0.1/v1", localAddress + "?q=1", localAddress + "#foo"
    ] {
        #expect(throws: AssistantError.self) { try LocalOmni(endpoint: address, model: "test") }
    }
    #expect(throws: AssistantError.self) { try LocalOmni(endpoint: localAddress, model: "  ") }
}

@Test func localOmniCombinesAudioImageAndContext() throws {
    let planner = try LocalOmni(endpoint: localAddress, model: "test")
    let pcm = Data([0, 128, 255, 127])
    let request = try planner.request(jpeg: Data([1, 2, 3]), pcm: pcm, text: "选择", history: ["previous step"])
    #expect(request.httpMethod == "POST")
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    #expect(request.value(forHTTPHeaderField: "Accept") == "text/event-stream")
    let data = try #require(request.httpBody)
    let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(body["model"] as? String == "test")
    #expect(body["stream"] as? Bool == true)
    #expect(body["temperature"] as? Int == 0)
    #expect(body["max_tokens"] as? Int == 256)
    #expect((body["chat_template_kwargs"] as? [String: Bool])?["enable_thinking"] == false)
    let messages = try #require(body["messages"] as? [[String: Any]])
    #expect(messages.compactMap { $0["role"] as? String } == ["system", "user"])
    let content = try #require(messages.last?["content"] as? [[String: Any]])
    #expect(content.compactMap { $0["type"] as? String } == ["image_url", "input_audio", "text"])
    let image = try #require(content.first?["image_url"] as? [String: String])
    #expect(image["url"] == "data:image/jpeg;base64,AQID")
    let message = try #require(content.last?["text"] as? String)
    #expect(message.contains("previous step"))
    #expect(message.contains("选择"))
    let audio = try #require(content.compactMap { $0["input_audio"] as? [String: String] }.first)
    #expect(audio["format"] == "wav")
    let encoded = try #require(audio["data"])
    let wav = try #require(Data(base64Encoded: encoded))
    let header: [UInt8] = [
        82, 73, 70, 70, 40, 0, 0, 0, 87, 65, 86, 69, 102, 109, 116, 32,
        16, 0, 0, 0, 1, 0, 1, 0, 192, 93, 0, 0, 128, 187, 0, 0,
        2, 0, 16, 0, 100, 97, 116, 97, 4, 0, 0, 0
    ]
    #expect(wav == Data(header) + pcm)
}

@Test func localOmniValidatesMissingOrIncompleteInput() throws {
    let planner = try LocalOmni(endpoint: localAddress, model: "test")
    _ = try planner.request(jpeg: Data([1]), pcm: Data([0, 0]), text: nil, history: [])
    let request = try planner.request(jpeg: Data([1]), pcm: nil, text: "help", history: [])
    let data = try #require(request.httpBody)
    #expect(!String(decoding: data, as: UTF8.self).contains("input_audio"))
    #expect(throws: AssistantError.self) {
        try planner.request(jpeg: Data(), pcm: nil, text: "help", history: [])
    }
    #expect(throws: AssistantError.self) {
        try planner.request(jpeg: Data([1]), pcm: nil, text: nil, history: [])
    }
    for raw in [Data(), Data([1])] {
        #expect(throws: AssistantError.self) { try LocalOmni.wave(raw) }
    }
}

@Test func localOmniClickTextNeedsOneExactMatch() throws {
    let directive = #"{"action":"click_text","text":"New File"}"#
    let region = TextRegion(label: "New File", box: CGRect(x: 0.125, y: 0.625, width: 0.25, height: 0.25))
    let click = try LocalOmni.resolve(directive) { [region] }
    #expect(try click == .click(Position(x: 0.25, y: 0.25)))
    let partial = TextRegion(label: "New File Group", box: region.box)
    for hits in [[], [region, region], [partial]] {
        #expect(throws: AssistantError.self) { try LocalOmni.resolve(directive) { hits } }
    }
    for bad in [
        #"{"action":"click_text","text":"New File","x":0}"#,
        #"{"action":"click_text","text":""}"#,
        #"{"action":"click_text","text":"New File\n"}"#,
        #"{"action":"click","x":2,"y":1}"#,
        #"{"action":"type","text":"bad\n"}"#
    ] {
        #expect(throws: AssistantError.self) { try LocalOmni.resolve(bad) { [region] } }
    }
    let normal = try LocalOmni.resolve(#"{"action":"type","text":"hello"}"#) {
        throw AssistantError("Unexpected OCR")
    }
    #expect(normal == .type("hello"))
    #expect(throws: AssistantError.self) { try Action.parse(directive) }
}

@Test func localOmniCannotActOnIncompleteStream() async throws {
    let message = #"data: {"choices":[{"delta":{"content":"{\"action\":\"click_text\",\"text\":\"Open\"}"},"finish_reason":"stop"}]}"# + "\n\n"
    func input(_ text: String) -> AsyncStream<UInt8> {
        AsyncStream { continuation in
            for byte in text.utf8 { continuation.yield(byte) }
            continuation.finish()
        }
    }
    await #expect(throws: AssistantError.self) { try await ChatPlanner.readContent(input(message)) { _ in } }
    let result = try await ChatPlanner.readContent(input(message + "data: [DONE]\n\n")) { _ in }
    #expect(result == #"{"action":"click_text","text":"Open"}"#)
}

@Test func cloudRequestsNeedExplicitDestinationAndKeepCredentialsOutOfPayload() throws {
    for address in ["http://example.invalid/v1/chat/completions","https://example.invalid/v1",
                    "https://user@example.invalid/chat/completions","https://example.invalid/chat/completions?x=y"] {
        #expect(throws: AssistantError.self) { try LocalOmni(cloudEndpoint: address, model: "fixture") }
    }
    let model = try LocalOmni(cloudEndpoint: "https://example.invalid/v1/chat/completions", model: "omni", bearer: "test-placeholder")
    let request = try model.request(jpeg: Data([1]), pcm: Data([0,0]), text: nil, history: [])
    #expect(model.cloud)
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-placeholder")
    let body = String(decoding: try #require(request.httpBody), as: UTF8.self)
    #expect(!body.contains("test-placeholder"))
    #expect(!body.contains("chat_template_kwargs"))
    #expect(body.contains("input_audio") && body.contains("image_url"))
}
