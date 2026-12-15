import Foundation

public protocol StreamingPlanner: VisionPlanner {
    /// Deltas are untrusted display text. Only the final return value is a proposal.
    func stream(_ input: PlannerInput,
                onDelta: @escaping @Sendable (String) async -> Void) async throws -> Action
}

extension ChatPlanner {
    static func readStream<Bytes: AsyncSequence>(
        _ bytes: Bytes, onDelta: @escaping @Sendable (String) async -> Void
    ) async throws -> Action where Bytes.Element == UInt8 {
        let text = try await readContent(bytes, onDelta: onDelta)
        return try Action.parse(text)
    }

    /// Return completed content only after both a normal stop and [DONE].
    static func readContent<Bytes: AsyncSequence>(
        _ bytes: Bytes, onDelta: @escaping @Sendable (String) async -> Void
    ) async throws -> String where Bytes.Element == UInt8 {
        var events = EventReader()
        var text = ""
        var stopped = false
        for try await byte in bytes {
            try Task.checkCancellation()
            guard let data = try events.push(byte) else { continue }
            if data == "[DONE]" {
                guard stopped else { throw AssistantError(L("Incomplete response. Action rejected.")) }
                return text
            }

            guard let chunk = try? JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: Any],
                  chunk["error"] == nil,
                  let choices = chunk["choices"] as? [[String: Any]] else {
                throw AssistantError(L("Invalid stream chunk or model error."))
            }
            // Some providers include a final usage-only chunk before [DONE].
            if choices.isEmpty, chunk["usage"] is [String: Any] { continue }
            guard !stopped, choices.count == 1, let choice = choices.first,
                  (choice["index"] == nil || choice["index"] as? Int == 0),
                  let delta = choice["delta"] as? [String: Any],
                  ["tool_calls", "function_call", "refusal"].allSatisfy({ delta[$0] == nil || delta[$0] is NSNull }) else {
                throw AssistantError(L("Stream contains multiple actions, tool calls or unsupported content."))
            }
            if let reason = choice["finish_reason"], !(reason is NSNull) {
                guard reason as? String == "stop" else {
                    throw AssistantError(L("Response truncated or interrupted. Action rejected."))
                }
                stopped = true
            }
            if let content = delta["content"], !(content is NSNull) {
                guard let piece = content as? String, text.utf8.count + piece.utf8.count <= 16_384 else {
                    throw AssistantError(L("Invalid or oversized model output."))
                }
                if !piece.isEmpty {
                    text += piece
                    await onDelta(piece)
                    try Task.checkCancellation()
                }
            }
        }
        try Task.checkCancellation()
        throw AssistantError(L("Connection closed before [DONE]."))
    }
}

/// Decode the SSE wire format incrementally, including split UTF-8 scalars,
/// CR/LF/CRLF, comment heartbeats and multiple data lines within one event.
private struct EventReader {
    private var line: [UInt8] = []
    private var fields: [String] = []
    private var afterCR = false
    private var received = 0

    mutating func push(_ byte: UInt8) throws -> String? {
        received += 1
        guard received <= 1_048_576, line.count <= 65_536 else {
            throw AssistantError(L("Stream size limit exceeded."))
        }
        let skip = afterCR && byte == 10
        afterCR = byte == 13
        if skip { return nil }
        guard byte == 10 || byte == 13 else {
            line.append(byte)
            return nil
        }
        if line.isEmpty {
            guard !fields.isEmpty else { return nil }
            defer { fields.removeAll(keepingCapacity: true) }
            return fields.joined(separator: "\n")
        }
        if received == line.count + 1, line.starts(with: [0xef, 0xbb, 0xbf]) {
            line.removeFirst(3)
        }
        guard let string = String(bytes: line, encoding: .utf8) else {
            throw AssistantError(L("Invalid UTF-8 stream."))
        }
        line.removeAll(keepingCapacity: true)
        if string.isEmpty { return nil }
        let parts = string.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let value = parts.count == 2 ? parts[1] : ""
        let payload = value.first == " " ? value.dropFirst() : value
        switch parts[0] {
        case "data": fields.append(String(payload))
        case "event" where payload == "error": throw AssistantError(L("Model service returned an error event."))
        default: break
        }
        return nil
    }
}
