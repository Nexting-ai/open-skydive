import Foundation
import Testing
@testable import AssistantCore

@Suite struct LocalSessionTests {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let key = UUID()
    var catalog: SessionCatalog { SessionCatalog(codex: root, claude: root) }
    var codex: URL { root.appendingPathComponent("sessions/2026/12/15/rollout-day-\(key).jsonl") }
    var cc: URL { root.appendingPathComponent("projects/test/\(key).jsonl") }
    var meta: String { #"{"type":"session_meta","payload":{"id":"\#(key)","cwd":"\#(root.path)"}}"# }
    func write(_ file: URL, _ lines: [String]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: file)
    }

    @Test func nativeIDIsScopedByEngineAndStaleSelectionFails() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write(codex, [meta, #"{"type":"event_msg","payload":{"type":"user_message","message":"same name"}}"#])
        try write(cc, [
            #"{"type":"user","sessionId":"\#(key)","cwd":"\#(root.path)","message":{"content":[{"type":"text","text":"same name"}]}}"#,
            #"{"type":"assistant","sessionId":"\#(key)","message":{"stop_reason":"end_turn"}}"#
        ])
        let first = try #require(catalog.recent(.codex).first)
        let second = try #require(catalog.recent(.cc).first)
        #expect(first.title == "same name")
        #expect(second.title == first.title && second.id != first.id)
        try first.validate(for: "codex", catalog: catalog)
        try second.validate(for: "claude", catalog: catalog)
        #expect(throws: AssistantError.self) { try first.validate(for: "claude", catalog: catalog) }
        try write(codex, [meta])
        #expect(throws: AssistantError.self) { try first.validate(for: "codex", catalog: catalog) }
        #expect(try catalog.recent(.cc, matching: UUID()).isEmpty)
    }

    @Test func onlyExistingRolloutsMayUseRenamedTitles() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write(codex, [meta])
        try write(root.appendingPathComponent("session_index.jsonl"), [
            #"{"id":"\#(key)","thread_name":"original"}"#,
            #"{"id":"\#(key)","thread_name":"renamed"}"#,
            #"{"id":"\#(UUID())","thread_name":"unrelated"}"#
        ])
        let rows = try catalog.recent(.codex)
        #expect(rows.map(\.title) == ["renamed"])
    }

    @Test func nextingRowMustBelongToThisComputer() throws {
        let row = Data(#"{"engine":"cc","sourceDeviceId":"mac-a","sessionId":"\#(key)"}"#.utf8)
        let choice = try NextingSelection(localDeviceID: "mac-a", row: row)
        #expect(choice.engine == .cc && choice.sessionID == key)
        #expect(throws: AssistantError.self) { try NextingSelection(localDeviceID: "mac-b", row: row) }
        for invalid in ["{}", #"{"engine":"cc","sourceDeviceId":"mac-a","sessionId":"latest"}"#,
                        #"{"engine":"unknown","sourceDeviceId":"mac-a","sessionId":"\#(key)"}"#] {
            #expect(throws: AssistantError.self) { try NextingSelection(localDeviceID: "mac-a", row: Data(invalid.utf8)) }
        }
    }

    @Test func excludesAmbiguousActiveChildAndWrongID() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write(codex,[meta, #"{"type":"event_msg","payload":{"type":"task_started"}}"#])
        #expect(try catalog.recent(.codex).isEmpty)
        try write(codex,[meta.replacingOccurrences(of: key.uuidString, with: UUID().uuidString)])
        #expect(try catalog.recent(.codex).isEmpty)
        try write(codex,[meta])
        let other = root.appendingPathComponent("sessions/2026/12/14/rollout-day-\(key).jsonl")
        try write(other,[meta])
        #expect(try catalog.recent(.codex).isEmpty)
        try write(root.appendingPathComponent("projects/test/id/subagents/\(key).jsonl"),[meta])
        try FileManager.default.createSymbolicLink(at: cc, withDestinationURL: codex)
        #expect(try catalog.recent(.cc).isEmpty)
    }
}
