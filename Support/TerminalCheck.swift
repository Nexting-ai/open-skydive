import Foundation

/// Run with AgentTerminal.swift. No shell, Claude process, microphone or network.
@main enum TerminalCheck {
    typealias Object = [String: Any]

    static func main() throws {
        let path = "/Users/test/a b'c/中文/$(untrusted)"
        let owner = UUID().uuidString
        let server: Object = ["command": path, "args": ["--mcp", "--voice-owner", owner]]
        func make(_ servers: Object) throws -> ClaudeCodeVoice {
            let config = try JSONSerialization.data(withJSONObject: ["mcpServers": servers])
            return ClaudeCodeVoice(executable: path, mcpConfig: String(decoding: config, as: UTF8.self))
        }
        let transport = try make(["openskydive": server])
        let args = transport.arguments
        precondition(Array(args.prefix(3)) == ["-ilc", #"claude "$@""#, "OpenSkydive"])
        precondition(args.contains("--strict-mcp-config") && args.contains("--disable-slash-commands"))
        precondition(args[args.firstIndex(of: "--tools")! + 1] == "")
        precondition(args[args.firstIndex(of: "--permission-mode")! + 1] == "default")
        precondition(!args.contains("--dangerously-skip-permissions") && !args.contains("--allowedTools"))
        let config = args[args.firstIndex(of: "--mcp-config")! + 1]
        precondition(config.contains(owner) && config.contains(path))
        precondition(!args.contains("--effort"))
        let quick = ClaudeCodeVoice(executable: path, mcpConfig: config, quick: true).arguments
        precondition(quick[quick.firstIndex(of: "--effort")! + 1] == "low")
        let liveConfig = quick[quick.firstIndex(of: "--mcp-config")! + 1]
        precondition(liveConfig.contains("--live") && liveConfig.contains(owner) && !config.contains("--live"))
        let demo = ClaudeCodeVoice(executable: path, mcpConfig: config, demoOnly: true, quick: true)
        precondition(!demo.arguments.contains("--effort"))
        let stream = ClaudeCodeVoice(executable: path, mcpConfig: config, quick: true)
        let firstFrame = stream.submit("click", jpeg: Data([1,2,3]))
        let blocks = (firstFrame["message"] as! Object)["content"] as! [Object]
        precondition(blocks.count == 2 && blocks[0]["text"] as? String == "click")
        precondition((blocks[1]["source"] as? Object)?["data"] as? String == "AQID")
        let chosen = UUID()
        let resumed = ClaudeCodeVoice(executable: path, mcpConfig: config, resumeID: chosen)
        precondition(resumed.arguments[resumed.arguments.firstIndex(of: "--resume")! + 1] == chosen.uuidString.lowercased())
        precondition(!resumed.arguments.contains("--no-session-persistence"))
        precondition(resumed.submit("go")["session_id"] as? String == chosen.uuidString.lowercased())
        let mismatch: Object = ["type":"system","subtype":"init","session_id":UUID().uuidString]
        precondition(resumed.receive(mismatch)["error"] != nil)
        precondition(resumed.receive(["type":"system","subtype":"init","session_id":NSNull()])["error"] != nil)
        var extra = server
        extra["env"] = ["PATH": "/unexpected"]
        for unsafe: Object in [
            ["openskydive": server, "extra": server],
            ["openskydive": extra],
            ["openskydive": ["command": "/bin/sh", "args": ["--mcp"]] as Object],
            ["openskydive": ["command": path, "args": ["--mcp", "--voice-owner", "other"]] as Object]
        ] {
            let rejected = try make(unsafe)
            precondition(!rejected.arguments.contains("-ilc"))
        }

        func ack(_ request: Object, success: Bool = true) -> Object {
            transport.receive(["type": "control_response",
                               "response": ["request_id": request["request_id"]!,
                                            "subtype": success ? "success" : "error"] as Object])
        }

        func permission(_ name: String, expect: String, using client: ClaudeCodeVoice? = nil) {
            let input = ["text": "周五下午三点"]
            let requested: Object = ["subtype": "can_use_tool", "tool_name": name, "input": input]
            let action = (client ?? transport).receive(["type": "control_request", "request_id": "example", "request": requested])
            let reply = action["send"] as! Object, result = reply["response"] as! Object
            precondition(JSONSerialization.isValidJSONObject(reply) && reply["type"] as? String == "control_response")
            precondition(result["request_id"] as? String == "example")
            let decision = result["response"] as! Object
            precondition(decision["behavior"] as? String == expect && decision["updatedPermissions"] == nil)
            if expect == "allow" { precondition(decision["updatedInput"] as? [String: String] == input) }
        }

        let start = transport.initialize()
        precondition(ack(start)["ready"] as? Bool == true)
        let act = "mcp__openskydive__opensky_act"
        permission(act, expect: "deny")
        permission(act, expect: "deny", using: resumed)
        _ = resumed.receive(["type":"system","subtype":"init","session_id":chosen.uuidString])
        permission(act, expect: "allow", using: resumed)
        let restricted = ClaudeCodeVoice(executable: path, mcpConfig: config, demoOnly: true)
        _ = restricted.submit("仅在虚拟便签中演练")
        permission(act, expect: "deny", using: restricted)
        permission("mcp__openskydive__opensky_start", expect: "deny", using: restricted)
        permission("mcp__openskydive__opensky_demo", expect: "allow", using: restricted)
        let result: Object = ["type": "tool_result", "content": [["type": "text", "text": "Offline note verified: Sky42."]]]
        let receipt: Object = ["type": "user", "message": ["content": [result]]]
        precondition(restricted.receive(receipt)["demoCompleted"] as? Bool == true)
        _ = restricted.interrupt()
        precondition(restricted.receive(receipt).isEmpty)
        let speech = "写下周五下午三点\n$(untrusted)"
        let first = transport.submit(speech)
        precondition(JSONSerialization.isValidJSONObject(first))
        precondition((first["message"] as? Object)?["content"] as? String == speech)
        for name in ["start", "observe", "act", "stop", "demo", "status"] {
            permission("mcp__openskydive__opensky_" + name, expect: "allow")
        }
        for name in ["Bash", "WebFetch", "mcp__another__opensky_act", act + "_other", "mcp__openskydive__opensky_listen"] {
            permission(name, expect: "deny")
        }
        let delta: Object = ["type": "stream_event", "event": ["type": "content_block_delta",
                             "delta": ["type": "text_delta", "text": "已收到"]] as Object]
        let assistant: Object = ["type": "assistant", "message": ["content": [["type": "text", "text": "已收到"]]]]
        precondition(transport.receive(delta)["delta"] as? String == "已收到")
        precondition(transport.receive(assistant).isEmpty)
        let cancel = transport.interrupt()
        precondition((cancel["request"] as? Object)?["subtype"] as? String == "interrupt")
        permission(act, expect: "deny")
        precondition(transport.receive(delta).isEmpty && ack(start).isEmpty)
        precondition(ack(cancel)["interrupted"] as? Bool == true)
        let second = transport.submit("改成十点")
        var end: Object = ["type": "result", "subtype": "success", "result": "完成", "user_message_uuid": first["uuid"]!]
        precondition(transport.receive(end).isEmpty)
        precondition(transport.receive(assistant)["delta"] as? String == "已收到")
        end["user_message_uuid"] = second["uuid"]
        precondition(transport.receive(end)["result"] as? String == "完成")
        permission(act, expect: "deny")
        precondition(ack(transport.interrupt(), success: false)["error"] is String)
        print("Claude voice protocol verified with fixtures: argv isolation, controls, scoped permissions, streaming, interruption, stale result.")
    }
}
