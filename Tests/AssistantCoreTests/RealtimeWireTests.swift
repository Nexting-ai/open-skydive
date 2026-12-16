import Foundation
import Testing
@testable import AssistantCore

private typealias JSONObject = [String: Any]

private func decodeEvent(_ raw: String) throws -> JSONObject {
    let value = try JSONSerialization.jsonObject(with: Data(raw.utf8))
    return try #require(value as? JSONObject)
}

@Test func realtimeUsesManualResponsesWithServerVAD() throws {
    let event = try decodeEvent(RealtimeWire.configure())
    #expect(event["type"] as? String == "session.update")
    let session = try #require(event["session"] as? JSONObject)
    #expect(session["type"] as? String == "realtime")
    #expect(session["output_modalities"] as? [String] == ["text"])
    #expect((session["tools"] as? [JSONObject])?.isEmpty == true)
    let audio = try #require(session["audio"] as? JSONObject)
    let input = try #require(audio["input"] as? JSONObject)
    let format = try #require(input["format"] as? JSONObject)
    #expect(format["type"] as? String == "audio/pcm")
    #expect(format["rate"] as? Int == 24_000)
    let vad = try #require(input["turn_detection"] as? JSONObject)
    #expect(vad["type"] as? String == "server_vad")
    #expect(vad["silence_duration_ms"] as? Int == 200)
    #expect(vad["create_response"] as? Bool == false)
    #expect(vad["interrupt_response"] as? Bool == false)
}

@Test func realtimeRequiresEffectiveManualSessionBeforeSharing() throws {
    let request = try RealtimeWire.configure()
    let applied = request.replacingOccurrences(of: "session.update", with: "session.updated")
    #expect(try RealtimeWire.parse(applied) == .ready)
    for mismatch in [
        #"{"type":"session.updated"}"#,
        applied.replacingOccurrences(of: "false", with: "true"),
        applied.replacingOccurrences(of: "24000", with: "16000"),
        applied.replacingOccurrences(of: "server_vad", with: "semantic_vad"),
        applied.replacingOccurrences(of: #""output_modalities":["text"]"#, with: #""output_modalities":["audio"]"#)
    ] {
        guard case .failed(nil, _) = try RealtimeWire.parse(mismatch) else {
            Issue.record("Incompatible session was treated as ready")
            continue
        }
    }
}

@Test func realtimeCancelAfterCompletionDoesNotEndReplacementTurn() throws {
    let cancel = try decodeEvent(RealtimeWire.cancel("old"))
    let eventID = try #require(cancel["event_id"] as? String)
    let error = #"{"type":"error","error":{"code":"response_cancel_not_active","event_id":"\#(eventID)"}}"#
    #expect(try RealtimeWire.parse(error) == .ignored)
    let unrelated = error.replacingOccurrences(of: eventID, with: "other")
    guard case .failed(nil, _) = try RealtimeWire.parse(unrelated) else {
        Issue.record("Unrelated server error should terminate the session")
        return
    }
}

@Test func realtimeInputAndCancellationAreSeparateMessages() throws {
    let audio = try decodeEvent(RealtimeWire.audio(Data([0, 1, 2, 3])))
    #expect(audio["type"] as? String == "input_audio_buffer.append")
    #expect(audio["audio"] as? String == "AAECAw==")
    let clear = try decodeEvent(RealtimeWire.clearAudio())
    #expect(clear["type"] as? String == "input_audio_buffer.clear")
    #expect(throws: AssistantError.self) { try RealtimeWire.audio(Data([1])) }
    #expect(throws: AssistantError.self) { try RealtimeWire.image(Data()) }

    let text = "点击“查找”\n按钮"
    let examples = [
        (try RealtimeWire.image(Data([1, 2, 3])), "input_image", "image_url", "data:image/jpeg;base64,AQID"),
        (try RealtimeWire.text(text), "input_text", "text", text)
    ]
    for (raw, kind, key, value) in examples {
        let event = try decodeEvent(raw)
        #expect(event["type"] as? String == "conversation.item.create")
        let item = try #require(event["item"] as? JSONObject)
        #expect(item["role"] as? String == "user")
        #expect(item["type"] as? String == "message")
        let content = try #require(item["content"] as? [JSONObject])
        #expect(content.count == 1)
        #expect(content.first?["type"] as? String == kind)
        #expect(content.first?[key] as? String == value)
    }
    let request = try decodeEvent(RealtimeWire.respond("turn-2"))
    #expect(request["type"] as? String == "response.create")
    let response = try #require(request["response"] as? JSONObject)
    #expect(response["metadata"] as? [String: String] == ["turn": "turn-2"])
    let cancel = try decodeEvent(RealtimeWire.cancel("resp-2"))
    #expect(cancel["type"] as? String == "response.cancel")
    #expect(cancel["response_id"] as? String == "resp-2")
    #expect(throws: AssistantError.self) { try RealtimeWire.cancel("") }
}

@Test func realtimeSpeechTurnAndResponseIdentifiers() throws {
    let examples: [(String, RealtimeEvent)] = [
        (#"{"type":"session.created"}"#, .ignored),
        (#"{"type":"input_audio_buffer.speech_started","item_id":"i"}"#, .speechStartedItem("i")),
        (#"{"type":"input_audio_buffer.speech_started"}"#, .speechStarted),
        (#"{"type":"input_audio_buffer.cleared"}"#, .audioCleared),
        (#"{"type":"input_audio_buffer.speech_stopped","item_id":"i"}"#, .ignored),
        (#"{"type":"input_audio_buffer.committed","item_id":"i"}"#, .speechCommitted("i")),
        (#"{"type":"response.created","response":{"id":"r","metadata":{"turn":"t"}}}"#, .created(id: "r", turn: "t")),
        (#"{"type":"response.created","response":{"id":"r","metadata":null}}"#, .created(id: "r", turn: nil)),
        (#"{"type":"response.output_text.delta","response_id":"r","delta":"你"}"#, .delta(id: "r", text: "你")),
        (#"{"type":"response.output_text.done","response_id":"r","text":"partial"}"#, .ignored)
    ]
    for (raw, expected) in examples {
        #expect(try RealtimeWire.parse(raw) == expected)
    }
    #expect(throws: AssistantError.self) { try RealtimeWire.parse(#"{"type":"input_audio_buffer.speech_started","item_id":""}"#) }
    #expect(throws: AssistantError.self) { try RealtimeWire.parse("not JSON") }
    #expect(throws: AssistantError.self) { try RealtimeWire.parse(#"{"type":"response.created","response":{}}"#) }
}

@Test func realtimeOnlyACompletedSingleActionIsEligible() throws {
    let text = #"{"action":"click","x":0.4,"y":0.7}"#
    let part: JSONObject = ["type": "output_text", "text": text]
    let message: JSONObject = ["type": "message", "role": "assistant", "status": "completed", "content": [part]]
    func result(_ status: String, _ output: [JSONObject]) throws -> RealtimeEvent {
        let response: JSONObject = ["id": "r", "status": status, "status_details": NSNull(), "output": output]
        let event: JSONObject = ["type": "response.done", "response": response]
        let raw = try JSONSerialization.data(withJSONObject: event)
        return try RealtimeWire.parse(String(decoding: raw, as: UTF8.self))
    }
    #expect(try result("completed", [message]) == .done(id: "r", text: text))
    let tool: JSONObject = ["type": "function_call", "arguments": text]
    var incomplete = message
    incomplete["status"] = "incomplete"
    var brokenJSON = message
    brokenJSON["content"] = [["type": "output_text", "text": String(text.dropLast())]]
    var multiple = message
    multiple["content"] = [part, part]
    let failures = try [
        result("cancelled", [message]), result("incomplete", [message]), result("failed", [message]),
        result("completed", [tool]), result("completed", [message, tool]), result("completed", [multiple]),
        result("completed", [incomplete]), result("completed", [brokenJSON]), result("completed", [])
    ]
    for event in failures {
        guard case .failed(let id, _) = event else {
            Issue.record("Unexpectedly accepted invalid response")
            continue
        }
        #expect(id == "r")
    }
}

@Test func realtimeErrorDoesNotEchoSubmittedContent() throws {
    let raw = #"{"type":"error","error":{"type":"invalid_request_error","message":"private user content"}}"#
    guard case .failed(let id, let message) = try RealtimeWire.parse(raw) else {
        Issue.record("Expected a failed event")
        return
    }
    #expect(id == nil)
    #expect(!message.contains("private user content"))
}
