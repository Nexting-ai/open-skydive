import Foundation
import Testing
@testable import AssistantCore

private let address = "http://127.0.0.1:8000/v1/audio/transcriptions"
private let syntheticPCM = Data([0, 128, 255, 127, 0, 0, 42, 13])

@Test func speechEndpointValidation() throws {
    for url in [address, "https://example.invalid/custom/audio/transcriptions",
                "http://localhost:8010/transcribe", "http://[::1]:8010/transcribe"] {
        let client = try SpeechEndpoint(endpoint: url, model: " mock ")
        #expect(client.endpoint.absoluteString == url)
        #expect(client.model == "mock")
    }
    for url in ["http://example.invalid", "http://localhost.example.invalid",
                "http://127.0.0.1@example.invalid", "https://user@example.invalid",
                address + "?query=1", address + "#section", "http://localhost:65536",
                "https://example.invalid:0/", "file:///tmp/transcribe", "invalid"] {
        #expect(throws: AssistantError.self) { try SpeechEndpoint(endpoint: url, model: "mock") }
    }
    for model in ["  ", "one\r\ntwo", String(repeating: "x", count: 513)] {
        #expect(throws: AssistantError.self) { try SpeechEndpoint(endpoint: address, model: model) }
    }
    #expect(throws: AssistantError.self) { try SpeechEndpoint(endpoint: address, model: "mock", bearer: "\r\n") }
}

@Test func speechRequestCarriesOnlyWAVModelAndJSONFormat() throws {
    let client = try SpeechEndpoint(endpoint: address, model: "example-model")
    let request = try client.request(for: syntheticPCM)
    #expect(request.url == client.endpoint)
    #expect(request.httpMethod == "POST")
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
    let type = try #require(request.value(forHTTPHeaderField: "Content-Type"))
    let prefix = "multipart/form-data; boundary="
    try #require(type.hasPrefix(prefix))
    let boundary = String(type.dropFirst(prefix.count))
    #expect(!boundary.isEmpty)
    let body = try #require(request.httpBody)
    let multipart = String(decoding: body, as: UTF8.self)
    #expect(multipart.components(separatedBy: "--" + boundary).count == 5)
    #expect(multipart.contains("name=\"model\"\r\n\r\nexample-model\r\n"))
    #expect(multipart.contains("name=\"response_format\"\r\n\r\njson\r\n"))
    #expect(multipart.contains("name=\"file\"; filename=\"audio.wav\"\r\nContent-Type: audio/wav\r\n\r\nRIFF"))
    let tail = syntheticPCM + Data("\r\n--\(boundary)--\r\n".utf8)
    #expect(body.suffix(tail.count) == tail)
}

@Test func speechInputAndOutputBounds() throws {
    let client = try SpeechEndpoint(endpoint: address, model: "mock")
    for invalid in [Data(), Data([0]), Data(repeating: 0, count: 60 * 48_000 + 2)] {
        #expect(throws: AssistantError.self) { try client.request(for: invalid) }
    }
    let text = try SpeechEndpoint.response(Data(#"{"text":"  你好\n","usage":{}}"#.utf8))
    #expect(text == "你好")
    for raw in ["not JSON", "{}", #"{"text":null}"#, #"{"text":42}"#, #"{"text":"  \n"}"#,
                #"{"text":"x","error":{"message":"raw server details"}}"#] {
        #expect(throws: AssistantError.self) { try SpeechEndpoint.response(Data(raw.utf8)) }
    }
    let long = try JSONSerialization.data(withJSONObject: ["text": String(repeating: "x", count: 1001)])
    #expect(throws: AssistantError.self) { try SpeechEndpoint.response(long) }
    let padded = try JSONSerialization.data(withJSONObject: ["text": "x", "pad": String(repeating: " ", count: 65_536)])
    #expect(throws: AssistantError.self) { try SpeechEndpoint.response(padded) }
}

// Only Support/check-speech sets this port. No host override or real recording.
@Test(.enabled(if: ProcessInfo.processInfo.environment["OPENSKY_SPEECH_LOOPBACK"] != nil))
func speechLocalLoopback() async throws {
    let port = try #require(UInt16(ProcessInfo.processInfo.environment["OPENSKY_SPEECH_LOOPBACK"] ?? ""))
    let url = "http://127.0.0.1:\(port)/v1/audio/transcriptions"
    func send(_ model: String) async throws -> String {
        try await SpeechEndpoint(endpoint: url, model: model).transcribe(syntheticPCM)
    }

    let client = try SpeechEndpoint(endpoint: url, model: "fixture")
    for _ in 0..<2 {
        let result = try await client.transcribe(syntheticPCM)
        #expect(result == "模拟转写")
    }
    for (model, expected) in [("redirect", "307"), ("failed", "429"), ("oversized", "过大")] {
        do {
            _ = try await send(model)
            Issue.record("Expected rejection for \(model)")
        } catch let error as AssistantError {
            #expect(error.localizedDescription.contains(expected))
            #expect(!error.localizedDescription.contains("private"))
        }
    }
    let slow = try SpeechEndpoint(endpoint: url, model: "slow")
    let pending = Task { try await slow.transcribe(syntheticPCM) }
    defer { pending.cancel() }
    let started = try await send("waiting")
    try #require(started == "started")
    pending.cancel()
    await #expect(throws: CancellationError.self) { try await pending.value }
    let disconnected = try await send("check-cancelled")
    #expect(disconnected == "cancelled")
}
