import CoreGraphics
import Foundation
import Testing
@testable import AssistantCore

@Test func coordinatesUsePointsAndTopLeft() throws {
    // 2880 x 1800 Retina pixels, a 1440 x 900 point display.
    let display = CGRect(x: 0, y: 0, width: 1440, height: 900)
    #expect(try Position(x: 0.25, y: 0.7).point(in: display) == CGPoint(x: 360, y: 630))
    #expect(try Position(x: 1, y: 1).point(in: display) == CGPoint(x: 1439, y: 899))
    let offset = CGRect(x: -100, y: 20, width: 100, height: 80)
    #expect(try Position(x: 0, y: 0).point(in: offset) == CGPoint(x: -100, y: 20))
    #expect(throws: AssistantError.self) { try Position(x: .nan, y: 0) }
    #expect(throws: AssistantError.self) { try Position(x: 0, y: 0).point(in: .zero) }
}

@Test func onlyAcceptOneSafeAction() throws {
    #expect(try Action.parse(#"{"action":"type","text":"hello 你好"}"#) == .type("hello 你好"))
    #expect(try Action.parse(#"{"action":"done","text":"ok"}"#) == .done("ok"))
    let bad = [
        #"{"action":"click","x":-0.2,"y":0}"#,
        #"{"action":"click","x":0.2,"y":1.01}"#,
        #"{"action":"click","x":0.5}"#,
        #"{"action":"click","x":0.2,"y":0.1,"count":2}"#,
        #"{"action":"type","text":"test\n"}"#,
        #"{"action":"type","text":"test\u001b"}"#,
        #"{"action":"type","text":""}"#,
        #"{"action":"hotkey","text":"return"}"#,
        #"[{"action":"done","text":"ok"}]"#,
        "not JSON"
    ]
    for content in bad {
        #expect(throws: AssistantError.self) { try Action.parse(content) }
    }
    #expect(throws: AssistantError.self) { try Action.type(String(repeating: "a", count: 121)).validate() }
}

@Test func chatCompletionsCodecWithoutNetwork() throws {
    for endpoint in ["http://example.invalid/path", "https://example.invalid/?x=1", "bad", "file:///a", "http://localhost.example.invalid/"] {
        #expect(throws: AssistantError.self) { try ChatPlanner(endpoint: endpoint, model: "test") }
    }
    let local = try ChatPlanner(endpoint: "http://127.0.0.1:1234/v1/chat/completions", model: "vision")
    let observation = PlannerInput(goal: "试试", frame: Frame(jpeg: Data([1, 2, 3]), bounds: .zero), history: [.type("prior")])
    let request = try local.request(for: observation)
    #expect(request.httpMethod == "POST")
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    let body = try #require(request.httpBody)
    let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    #expect(json["model"] as? String == "vision")
    let messages = try #require(json["messages"] as? [[String: Any]])
    let content = try #require(messages.last?["content"] as? [[String: Any]])
    let image = try #require(content.last?["image_url"] as? [String: String])
    #expect(image["url"] == "data:image/jpeg;base64,AQID")
    #expect((content.first?["text"] as? String)?.contains("prior") == true)
    let reply = Data(#"{"choices":[{"message":{"content":"{\"action\":\"click\",\"x\":0.1,\"y\":0.75}"}}]}"#.utf8)
    #expect(try ChatPlanner.response(reply, status: 200) == .click(Position(x: 0.1, y: 0.75)))
    #expect(throws: AssistantError.self) { try ChatPlanner.response(reply, status: 307) }
    #expect(throws: AssistantError.self) { try ChatPlanner.response(Data(), status: 200) }
}
