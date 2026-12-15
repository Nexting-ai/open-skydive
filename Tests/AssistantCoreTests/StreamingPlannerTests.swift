import CoreGraphics
import Foundation
import Testing
@testable import AssistantCore

private actor Pieces {
    var values: [String] = []
    func append(_ piece: String) { values.append(piece) }
}

private func simulatedBytes(_ wire: String) -> AsyncStream<UInt8> {
    let (stream, writer) = AsyncStream<UInt8>.makeStream()
    for byte in wire.utf8 { writer.yield(byte) }
    writer.finish()
    return stream
}

private let complete = #"data: {"choices":[{"index":0,"delta":{"content":"{\"action\":\"type\",\"text\":\"sky\"}"}}]}"# + "\n\n"
private let stop = #"data: {"choices":[{"delta":{},"finish_reason":"stop"}]}"# + "\n\n"
private let done = "data: [DONE]\n\n"

@Test func streamingOptInAndStatus() throws {
    let planner = try ChatPlanner(endpoint: "https://example.invalid/v1/chat/completions", model: "mock")
    let input = PlannerInput(goal: "find", frame: Frame(jpeg: Data([1]), bounds: .zero), history: [])
    let request = try planner.request(for: input, stream: true)
    let data = try #require(request.httpBody)
    let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(body["stream"] as? Bool == true)
    #expect(request.value(forHTTPHeaderField: "Accept") == "text/event-stream")
    let plain = try planner.request(for: input)
    let plainData = try #require(plain.httpBody)
    let plainBody = try #require(JSONSerialization.jsonObject(with: plainData) as? [String: Any])
    #expect(plainBody["stream"] == nil)
    #expect(throws: AssistantError.self) { try ChatPlanner.checkStatus(307) }
    #expect(throws: AssistantError.self) { try ChatPlanner.checkStatus(500) }
}

@Test func incrementalUnicodeAndUsageEvents() async throws {
    let wire = [
        ": heartbeat", "",
        #"data: {"choices":[{"delta":{"role":"assistant","content":null}}]}"#, "",
        #"data: {"choices":["#,
        #"data: {"index":0,"delta":{"content":"{\"action\":\"type\","},"finish_reason":null}]}"#, "",
        #"data:{"choices":[{"delta":{"content":"\"text\":\"你好\"}"},"finish_reason":"stop"}]}"#, "",
        #"data: {"choices":[],"usage":{"completion_tokens":12}}"#, "",
        "data: [DONE]", "", ""
    ].joined(separator: "\r\n")
    let log = Pieces()
    let result = try await ChatPlanner.readStream(simulatedBytes(wire)) { await log.append($0) }
    #expect(result == .type("你好"))
    #expect(await log.values == [#"{"action":"type","#, #""text":"你好"}"#])
}

@Test func rejectTruncatedOrInvalidStreamEvenAfterCompleteJSON() async {
    let truncated = stop.replacingOccurrences(of: "stop", with: "length")
    let bad = [
        complete, complete + stop, complete + done, complete + truncated + done,
        complete + stop + "data: [DONE]\n",
        complete + stop + complete + done,
        complete + complete + stop + done,
        complete + #"data: {"error":{"message":"oops"}}"# + "\n\n" + stop + done,
        complete + "event: error\ndata: {}\n\n" + stop + done,
        complete.replacingOccurrences(of: "type", with: "unknown") + stop + done,
        complete + #"data: {"choices":[{"delta":{"tool_calls":[{}]}}]}"# + "\n\n" + stop + done
    ]
    for wire in bad {
        await #expect(throws: AssistantError.self) {
            try await ChatPlanner.readStream(simulatedBytes(wire)) { _ in }
        }
    }
}

@Test func cancellationDuringDeltaDiscardsValidAction() async throws {
    let task = Task {
        try await ChatPlanner.readStream(simulatedBytes(complete + stop + done)) { _ in
            withUnsafeCurrentTask { $0?.cancel() }
        }
    }
    await #expect(throws: CancellationError.self) { try await task.value }
}
