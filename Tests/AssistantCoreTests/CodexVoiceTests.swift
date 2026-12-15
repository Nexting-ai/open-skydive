import Foundation
import Testing
@testable import AssistantCore

@Suite struct CodexVoiceTests {
    private typealias Object = [String: Any]
    private let owner = UUID()
    private let executable = "/fixture/Open Sky.app/Contents/MacOS/OpenSkydive"
    private let allowed = ["opensky_start","opensky_observe","opensky_act","opensky_stop","opensky_status","opensky_demo"]

    private func reply(_ codec: CodexVoice, _ request: Object, _ result: Object = [:]) throws -> Object {
        let id = try #require(request["id"] as? Int)
        return codec.receive(["id": id, "result": result])
    }

    private func outbound(_ event: Object, _ method: String) throws -> Object {
        let list = try #require(event["send"] as? [Object])
        let msg = try #require(list.last)
        #expect(JSONSerialization.isValidJSONObject(msg))
        #expect(msg["method"] as? String == method)
        return msg
    }

    @Test func resumeRequiresExactIdleThreadAndVerifiedToolSet() throws {
        let selected = UUID()
        for (returned, status) in [(UUID(), "idle"), (selected, "active"), (selected, "idle")] {
            let codec = CodexVoice(directory: "/fixture", executable: executable, owner: owner, resumeID: selected)
            let config = try outbound(reply(codec, codec.start()), "config/read")
            let resume = try outbound(reply(codec, config, ["config": Object()]), "thread/resume")
            let params = try #require(resume["params"] as? Object)
            #expect(params["threadId"] as? String == selected.uuidString.lowercased())
            #expect(params["cwd"] == nil && params["ephemeral"] == nil)
            let thread: Object = ["id": returned.uuidString, "status": ["type": status]]
            let response = try reply(codec, resume, ["thread": thread, "approvalPolicy": "never",
                "sandbox": ["type": "readOnly", "networkAccess": false] as Object])
            #expect(codec.submit("early").isEmpty)
            if returned != selected || status != "idle" {
                #expect(response["error"] != nil && response["send"] == nil)
                continue
            }
            let check = try outbound(response, "mcpServerStatus/list")
            let server = "osv_" + owner.uuidString.prefix(8).lowercased()
            let app: Object = ["name":server,"runtimeStatus":"connected",
                               "tools":Dictionary(uniqueKeysWithValues: allowed.map { ($0, Object()) })]
            let ready = try reply(codec, check, ["data": [app]])
            #expect(ready["ready"] as? Bool == true)
            #expect((codec.submit("go")["params"] as? Object)?["threadId"] as? String == returned.uuidString)
        }
    }

    private func started(extra: Bool = false, extraTool: Bool = false) throws -> CodexVoice {
        let codec = CodexVoice(directory: "/fixture", executable: executable, owner: owner)
        #expect(codec.arguments.contains("stdio://"))
        #expect(codec.arguments.contains("shell_tool"))
        #expect(codec.arguments.contains("view_image"))
        #expect(codec.arguments.contains("goals"))
        #expect(codec.submit("not yet").isEmpty)
        let first = codec.start()
        #expect(first["method"] as? String == "initialize")
        let response = try reply(codec, first)
        #expect((response["send"] as? [Object])?.first?["method"] as? String == "initialized")
        let config = try outbound(response, "config/read")
        let previous: Object = ["unrelated": ["command": "nope", "enabled": true, "env": ["private":"not retained"]] as Object]
        let start = try outbound(reply(codec, config, ["config": ["mcp_servers": previous]]), "thread/start")
        let p = try #require(start["params"] as? Object)
        #expect(p["sandbox"] as? String == "read-only")
        #expect(p["ephemeral"] as? Bool == true)
        let c = try #require(p["config"] as? Object)
        let servers = try #require(c["mcp_servers"] as? Object)
        #expect(servers["unrelated"] as? [String: Bool] == ["enabled":false, "required":false])
        let name = try #require(servers.keys.first(where: { $0 != "unrelated" }))
        let own = try #require(servers[name] as? Object)
        #expect(own["command"] as? String == executable)
        #expect(own["args"] as? [String] == ["--mcp","--voice-owner",owner.uuidString])
        #expect(own["enabled_tools"] as? [String] == allowed)
        let created: Object = ["thread":["id":"t1"],"sandbox":["type":"readOnly","networkAccess":false] as Object,
                               "approvalPolicy":"never"]
        let check = try outbound(reply(codec, start, created), "mcpServerStatus/list")
        #expect((check["params"] as? Object)?["threadId"] as? String == "t1")
        var tools = Dictionary(uniqueKeysWithValues: allowed.map { ($0, Object()) })
        if extraTool { tools["new_tool"] = [:] }
        let serversReply: [Object] = [["name":name,"runtimeStatus":"connected","tools":tools],
                                      ["name":"unrelated","runtimeStatus":extra ? "connected" : "disabled"]]
        let event = try reply(codec, check, ["data":serversReply, "nextCursor":NSNull()])
        if extra || extraTool {
            #expect(event["error"] is String)
            #expect(codec.submit("denied").isEmpty)
        } else { #expect(event["ready"] as? Bool == true) }
        return codec
    }

    @Test func rejectsUnrelatedServersOrUnexpectedTools() throws {
        _ = try started(extra: true)
        _ = try started(extraTool: true)
    }

    @Test func waitsForCorrectTurnAndAcknowledgedInterruption() throws {
        let codec = try started()
        let outgoing = codec.submit("点击蓝色方块")
        #expect(outgoing["method"] as? String == "turn/start")
        #expect(codec.interrupt() == nil)
        let interrupt = try outbound(reply(codec, outgoing, ["turn": ["id":"turn-1"]]), "turn/interrupt")
        #expect(interrupt["params"] as? [String:String] == ["turnId":"turn-1","threadId":"t1"])
        #expect(codec.interrupt() == nil)
        let acknowledged = try reply(codec, interrupt)
        #expect(acknowledged.isEmpty)
        #expect(codec.submit("early").isEmpty)
        #expect(codec.receive(delta("late")).isEmpty)
        #expect(codec.receive(completion("turn-1", thread: "other")).isEmpty)
        #expect(codec.receive(completion("other")).isEmpty)
        let result = codec.receive(completion("turn-1", status: "interrupted"))
        #expect(result["result"] as? String == "")
        let corrected = codec.submit("改成红色方块")
        #expect((corrected["params"] as? Object)?["threadId"] as? String == "t1")
        _ = try reply(codec, corrected, ["turn": ["id":"turn-2"]])
        #expect(codec.receive(delta("old")).isEmpty)
        #expect(codec.receive(delta("good", turn:"turn-2"))["delta"] as? String == "good")
        #expect(codec.receive(completion("turn-2"))["result"] as? String == "good")
    }

    @Test func delayedCancellationAckDoesNotEndNextTurn() throws {
        let codec = try started()
        _ = try reply(codec, codec.submit("first"), ["turn": ["id":"turn-1"]])
        let interrupt = try #require(codec.interrupt())
        #expect(codec.receive(completion("turn-1"))["result"] as? String == "")
        let next = codec.submit("new task")
        _ = try reply(codec, next, ["turn": ["id":"turn-2"]])
        #expect(try reply(codec, interrupt).isEmpty)
        let event = codec.receive(completion("turn-2", status:"failed"))
        #expect(event["error"] is String)
        #expect(event["result"] == nil)
    }

    private func completion(_ turn: String, status: String = "completed", thread: String = "t1") -> Object {
        ["method":"turn/completed", "params":["threadId":thread,"turn":["id":turn,"status":status]] as Object]
    }
    private func delta(_ text: String, turn: String = "turn-1") -> Object {
        ["method":"item/agentMessage/delta", "params":["threadId":"t1","turnId":turn,"delta":text]]
    }
}
