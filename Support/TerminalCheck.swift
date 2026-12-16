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

        func activeChat() -> ClaudeCodeVoice {
            ClaudeCodeVoice(executable: path, mcpConfig: config, resumeID: chosen, quick: true)
        }
        let session: Object = ["type": "system", "subtype": "init", "session_id": chosen.uuidString]
        func completed(_ ids: [String], trigger: String? = nil, result: String = "完成") -> Object {
            var msg: Object = ["type": "result", "subtype": "success", "result": result,
                               "session_id": chosen.uuidString, "user_message_uuids": ids]
            msg["user_message_uuid"] = trigger
            return msg
        }

        // New chats use the ID reported by this process. They remain temporary.
        precondition(quick.contains("--no-session-persistence") && !quick.contains("--resume"))
        precondition(stream.waitingToSteerSpeech && stream.steerSpeech("early") == nil)
        permission(act, expect: "deny", using: stream)
        precondition(stream.receive(session).isEmpty && stream.canSteerSpeech)
        permission(act, expect: "allow", using: stream)
        let follow = stream.steerSpeech("改成月报")!
        precondition(follow["session_id"] as? String == chosen.uuidString.lowercased())
        precondition(stream.receive(completed([firstFrame["uuid"] as! String])).isEmpty)
        precondition(stream.receive(completed([follow["uuid"] as! String]))["speechCount"] as? Int == 1)
        precondition(stream.steerSpeech("idle") == nil)
        let more = stream.submit("下一句")
        precondition(more["session_id"] as? String == chosen.uuidString.lowercased())
        let update = stream.steerSpeech("补充")!
        precondition(stream.receive(completed([more["uuid"] as! String, update["uuid"] as! String]))["speechSteered"] as? Bool == true)
        precondition(stream.receive(mismatch)["error"] != nil)
        for message: Object in [assistant, delta, ["type":"system", "subtype":"init", "session_id":"default"]] {
            let unbound = ClaudeCodeVoice(executable: path, mcpConfig: config, quick: true)
            _ = unbound.submit("first")
            precondition(unbound.receive(message)["error"] != nil && !unbound.canSteerSpeech)
        }
        // No stream injection into demos, ordinary chat, an unconfirmed resume or an idle process.
        precondition(resumed.steerSpeech("slow") == nil)
        let legacy: Object = ["type": "result", "subtype": "success", "result": "已完成"]
        precondition(resumed.receive(legacy)["result"] as? String == "已完成")
        let demoChat = ClaudeCodeVoice(executable: path, mcpConfig: config, demoOnly: true, resumeID: chosen, quick: true)
        _ = demoChat.submit("go")
        _ = demoChat.receive(session)
        precondition(demoChat.steerSpeech("test") == nil)
        let chat = activeChat()
        let original = chat.submit("勾选每日新闻", jpeg: Data([1,2,3]))["uuid"] as! String
        precondition(chat.waitingToSteerSpeech && !chat.canSteerSpeech && chat.steerSpeech("尚未确认") == nil)
        _ = chat.receive(session)
        precondition(!chat.waitingToSteerSpeech && chat.canSteerSpeech && chat.steerSpeech(" \n ") == nil)
        precondition(chat.submit("不能另起一轮").isEmpty)
        let extraWords = "再加上天气预报"
        let addition = chat.steerSpeech(extraWords)!
        let secondID = addition["uuid"] as! String
        let changeID = chat.steerSpeech("不对，把天气预报换成电影推荐")!["uuid"] as! String
        let batch = [original, secondID, changeID]
        precondition(Set(batch).count == 3 && batch.allSatisfy { UUID(uuidString: $0) != nil })
        precondition(JSONSerialization.isValidJSONObject(addition))
        precondition(addition["type"] as? String == "user" && addition["session_id"] as? String == chosen.uuidString.lowercased())
        precondition((addition["message"] as? Object)?["content"] as? String == extraWords)
        permission(act, expect: "allow", using: chat)
        permission("Bash", expect: "deny", using: chat)
        precondition(chat.receive(delta).isEmpty && chat.receive(assistant).isEmpty)
        precondition(chat.receive(completed([UUID().uuidString])).isEmpty)
        let answer = chat.receive(completed(batch, trigger: original.uppercased(), result: "每日新闻、电影推荐"))
        precondition(answer["result"] as? String == "每日新闻、电影推荐" && answer["speechCount"] as? Int == 2)
        precondition(answer["speechSteered"] as? Bool == true && chat.steerSpeech("结束后") == nil)
        permission(act, expect: "deny", using: chat)

        // A result for a prefix must not be displayed. Do not resend the remaining messages.
        let a = chat.submit("第一项")["uuid"] as! String
        let b = chat.steerSpeech("第二项")!["uuid"] as! String
        let c = chat.steerSpeech("改成第三项")!["uuid"] as! String
        precondition(chat.receive(completed(batch)).isEmpty)
        precondition(chat.receive(completed([a,b], trigger: b)).isEmpty)
        precondition(chat.receive(completed([a,b], trigger: b)).isEmpty)
        precondition(chat.receive(delta).isEmpty)
        precondition(chat.receive(completed([c], trigger: c))["speechCount"] as? Int == 2)

        var single = legacy
        single["user_message_uuid"] = chat.submit("初始")["uuid"]
        let nextID = chat.steerSpeech("追加")!["uuid"]
        precondition(chat.receive(single).isEmpty)
        single["user_message_uuid"] = nextID
        precondition(chat.receive(single)["speechCount"] as? Int == 1)

        // An interrupt can leave old messages on the wire. Their results cannot close a fresh prompt.
        let d = chat.submit("旧任务")["uuid"] as! String
        let e = chat.steerSpeech("旧补充")!["uuid"] as! String
        let request = chat.interrupt()
        precondition(!chat.canSteerSpeech && chat.submit("还没停止").isEmpty)
        permission(act, expect: "deny", using: chat)
        let ack: Object = ["request_id": request["request_id"]!, "subtype": "success"]
        precondition(chat.receive(["type": "control_response", "response": ack])["interrupted"] as? Bool == true)
        let fresh = chat.submit("新任务")["uuid"] as! String
        precondition(chat.receive(completed([d,e])).isEmpty)
        precondition(chat.receive(delta).isEmpty && chat.receive(assistant).isEmpty)
        var started: Object = ["type": "stream_event", "event": ["type": "message_start"], "user_message_uuid": d]
        precondition(chat.receive(started).isEmpty && chat.receive(delta).isEmpty)
        started["user_message_uuid"] = fresh
        precondition(chat.receive(started).isEmpty && chat.receive(delta)["delta"] as? String == "已收到")
        precondition(chat.receive(completed([fresh]))["result"] as? String == "完成")

        for kind in ["missing", "malformed", "empty", "incomplete", "conflicting", "foreign", "duplicate", "reversed", "error"] {
            let test = activeChat()
            _ = test.receive(session)
            let firstID = test.submit("初始")["uuid"] as! String
            let lastID = test.steerSpeech("改口")!["uuid"] as! String
            var message = completed([firstID, lastID], trigger: firstID)
            switch kind {
            case "missing":
                message["user_message_uuids"] = nil
                message["user_message_uuid"] = nil
            case "malformed": message["user_message_uuids"] = [firstID, NSNull()] as [Any]
            case "empty": message["user_message_uuids"] = [String]()
            case "incomplete": message["user_message_uuids"] = [lastID]
            case "conflicting": message["user_message_uuid"] = UUID().uuidString
            case "foreign": message["session_id"] = UUID().uuidString
            case "duplicate": message["user_message_uuids"] = [firstID, firstID]
            case "reversed": message["user_message_uuids"] = [lastID, firstID]
            default: message["is_error"] = true
            }
            precondition(test.receive(message)["error"] != nil, kind)
        }
        let bounded = activeChat()
        _ = bounded.receive(session)
        _ = bounded.submit("initial")
        for _ in 1...63 { precondition(bounded.steerSpeech("more") != nil) }
        precondition(!bounded.canSteerSpeech && bounded.steerSpeech("overflow") == nil)
        print("Claude voice protocol verified with fixtures: argv isolation, controls, scoped permissions, streaming, interruption, stale result, merged and split speech receipts.")
    }
}
