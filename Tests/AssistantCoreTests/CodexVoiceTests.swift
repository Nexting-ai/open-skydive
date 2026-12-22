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

    @Test(arguments: [true, false])
    func speechUsesOnlyVerifiedModelOnResumedAndTemporaryThread(_ resumeExisting: Bool) throws {
        for mode in ["audio", "unsupported", "other", "error", "default", "quick", "quick-other", "quick-high", "quick-error"] {
            let selected = UUID()
            let quick = mode.hasPrefix("quick")
            let codec = CodexVoice(directory: "/fixture", executable: executable, owner: owner,
                                   resumeID: resumeExisting ? selected : nil, requestAudio: !quick && mode != "default", quick: quick)
            let config = try outbound(reply(codec, codec.start()), "config/read")
            let method = resumeExisting ? "thread/resume" : "thread/start"
            let resume = try outbound(reply(codec, config, ["config": Object()]), method)
            let options = try #require(resume["params"] as? Object)
            if resumeExisting {
                #expect(options["threadId"] as? String == selected.uuidString.lowercased())
                #expect(options["ephemeral"] == nil)
            } else {
                #expect(options["threadId"] == nil && options["ephemeral"] as? Bool == true)
            }
            let paramsJSON = try JSONSerialization.data(withJSONObject: resume)
            #expect(String(decoding: paramsJSON, as: UTF8.self).contains("--rulers") == quick)
            let thread: Object = ["id": selected.uuidString, "status": ["type": "idle"]]
            let check = try outbound(reply(codec, resume, ["thread":thread, "approvalPolicy":"never",
                "sandbox":["type":"readOnly","networkAccess":false] as Object,
                "model":"chosen","modelProvider":"fixture"]), "mcpServerStatus/list")
            let app: Object = ["name":"osv_" + owner.uuidString.prefix(8).lowercased(),"runtimeStatus":"connected",
                               "tools":Dictionary(uniqueKeysWithValues: allowed.map { ($0, Object()) })]
            var ready = try reply(codec, check, ["data":[app]])
            if mode != "default" {
                let models = try outbound(ready, "model/list")
                #expect((models["params"] as? Object)?["modelProvider"] as? String == "fixture")
                #expect(codec.submit("before verification").isEmpty)
                if mode.hasSuffix("error") {
                    ready = codec.receive(["id":try #require(models["id"] as? Int), "error":["code":-32601]])
                } else {
                    let record: Object = ["model":mode.hasSuffix("other") ? "wrong" : "chosen",
                                          "supportedReasoningEfforts":[["reasoningEffort":mode == "quick-high" ? "high" : "low"]],
                                          "inputModalities":mode == "unsupported" ? ["text"] : ["text","audio","image"]]
                    ready = try reply(codec, models, ["data":[record]])
                }
            }
            #expect(ready["ready"] as? Bool == true)
            let canShare = mode == "quick" || mode == "quick-high"
            #expect(codec.acceptsScreen == canShare)
            let request = codec.submit("test", pcm: Data([1,2,3,4]), jpeg: Data([1,2,3]))
            #expect(request["method"] as? String == "turn/start")
            let params = try #require(request["params"] as? Object)
            #expect(params["threadId"] as? String == selected.uuidString)
            #expect(params["effort"] as? String == (mode == "quick" ? "low" : nil))
            let input = try #require(params["input"] as? [Object])
            #expect(input.first?["text"] as? String == "test")
            if canShare {
                #expect(input.count == 2 && input.last?["type"] as? String == "image")
                #expect(input.last?["url"] as? String == "data:image/jpeg;base64,AQID")
                #expect(codec.steer("early", jpeg: Data([1])) == nil)
                _ = try reply(codec, request, ["turn":["id":"current"]])
                let update = try #require(codec.steer("changed", jpeg: Data([4])))
                #expect(update["method"] as? String == "turn/steer")
                #expect((update["params"] as? Object)?["expectedTurnId"] as? String == "current")
                #expect(codec.steer("queued", jpeg: Data([2])) == nil)
                #expect(codec.waitingToSteerSpeech && !codec.canSteerSpeech)
                #expect(codec.steerSpeech("add a detail") == nil)
                #expect(try reply(codec, update, ["turnId":"current"])["steered"] as? Bool == true)
                let speech = try #require(codec.steerSpeech("add a detail"))
                #expect(codec.steer("frame", jpeg: Data([2])) == nil)
                #expect(try reply(codec, speech, ["turnId":"current"])["speechSteered"] as? Bool == true)
                let late = try #require(codec.steer("again", jpeg: Data([2])))
                _ = codec.interrupt()
                #expect(try reply(codec, late, ["turnId":"current"]).isEmpty)
                #expect(try reply(codec, update, ["turnId":"current"]).isEmpty)
                #expect(codec.steer("late", jpeg: Data([3])) == nil)
            } else if mode == "audio" {
                #expect(input.count == 2 && params["model"] as? String == "chosen")
                #expect(input.last?["type"] as? String == "audio")
                let url = try #require(input.last?["url"] as? String)
                #expect(url.hasPrefix("data:audio/wav;base64,"))
                let wave = try #require(Data(base64Encoded: String(url.dropFirst("data:audio/wav;base64,".count))))
                #expect(wave.prefix(4) == Data("RIFF".utf8) && wave.dropFirst(44) == Data([1,2,3,4]))
            } else {
                #expect(input.count == 1 && params["model"] == nil)
            }
        }
    }

    private func started(extra: Bool = false, extraTool: Bool = false) throws -> CodexVoice {
        let codec = CodexVoice(directory: "/fixture", executable: executable, owner: owner)
        #expect(codec.arguments.contains("stdio://"))
        #expect(!codec.arguments.contains("code_mode_host"))
        #expect(codec.arguments.contains("shell_tool"))
        #expect(codec.arguments.contains("sandbox_mode=\"read-only\""))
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
        let instructions = try #require(p["developerInstructions"] as? String)
        #expect(instructions.contains("mcp__" + name + "__"))
        #expect(instructions.contains("ALL_TOOLS"))
        let own = try #require(servers[name] as? Object)
        #expect(own["command"] as? String == executable)
        #expect(own["args"] as? [String] == ["--mcp","--voice-owner",owner.uuidString])
        #expect(own["enabled_tools"] as? [String] == allowed)
        let policies = try #require(own["tools"] as? [String: [String: String]])
        #expect(Set(policies.keys) == Set(allowed))
        #expect(policies.values.allSatisfy { $0 == ["approval_mode": "approve"] })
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

    @Test func remoteInterruptionIsDistinctFromAnEmptySuccessfulAnswer() throws {
        let codec = try started()
        _ = try reply(codec, codec.submit("first"), ["turn": ["id":"turn-1"]])
        _ = codec.receive(delta("stale reply"))
        #expect(codec.receive(completion("other", status: "interrupted")).isEmpty)
        let stopped = codec.receive(completion("turn-1", status: "interrupted"))
        #expect(stopped["interrupted"] as? Bool == true)
        #expect(stopped["result"] as? String == "")
        _ = try reply(codec, codec.submit("second"), ["turn": ["id":"turn-2"]])
        #expect(codec.receive(completion("turn-1", status: "interrupted")).isEmpty)
        let completed = codec.receive(completion("turn-2"))
        #expect(completed["interrupted"] == nil && completed["result"] as? String == "")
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

    private func message(_ id: String, _ text: String, phase: String = "final_answer", started: Bool = false) -> Object {
        let item = ["id":id, "type":"agentMessage", "text":text, "phase":phase]
        return ["method":started ? "item/started" : "item/completed",
                "params":["threadId":"t1","turnId":"turn-1","item":item] as Object]
    }

    @Test func steersTwiceWithoutScreenOrNewTurnAndWaitsForLastAnswer() throws {
        let codec = try started()
        #expect(!codec.acceptsScreen && !codec.canSteerSpeech && !codec.waitingToSteerSpeech)
        #expect(codec.steerSpeech("idle") == nil)
        let start = codec.submit("勾选每日新闻")
        #expect(!codec.canSteerSpeech && codec.waitingToSteerSpeech)
        #expect(codec.steerSpeech("early") == nil)
        _ = try reply(codec, start, ["turn":["id":"turn-1"]])
        #expect(codec.canSteerSpeech && !codec.waitingToSteerSpeech)
        #expect(codec.steerSpeech("  \n") == nil)
        _ = codec.receive(message("original", "每日新闻"))
        let speech = try #require(codec.steerSpeech("再加上天气预报"))
        #expect(JSONSerialization.isValidJSONObject(speech))
        #expect(speech["method"] as? String == "turn/steer")
        let params = try #require(speech["params"] as? Object)
        #expect(Set(params.keys) == ["threadId", "expectedTurnId", "input"])
        #expect(params["threadId"] as? String == "t1")
        #expect(params["expectedTurnId"] as? String == "turn-1")
        #expect(params["input"] as? [[String:String]] == [["type":"text","text":"再加上天气预报"]])
        #expect(!codec.canSteerSpeech && codec.waitingToSteerSpeech)
        #expect(codec.steerSpeech("busy") == nil)
        #expect(codec.receive(["id":-1, "result":["turnId":"turn-1"]]).isEmpty)
        #expect(codec.waitingToSteerSpeech)
        #expect(try reply(codec, speech, ["turnId":"turn-1"])["speechSteered"] as? Bool == true)
        #expect(codec.canSteerSpeech)
        let correction = try #require(codec.steerSpeech("把天气预报换成电影推荐"))
        #expect(try reply(codec, speech, ["turnId":"turn-1"]).isEmpty)
        #expect(codec.waitingToSteerSpeech)
        #expect(try reply(codec, correction, ["threadId":"t1","turnId":"turn-1"])["speechSteered"] as? Bool == true)
        #expect(codec.receive(delta("旧内容")).isEmpty)
        #expect(codec.receive(message("prior", "每日新闻、天气预报")).isEmpty)
        #expect(codec.receive(message("revised", "每日新闻、电影推荐")).isEmpty)
        #expect(codec.receive(completion("turn-1"))["result"] as? String == "每日新闻、电影推荐")
        #expect(!codec.canSteerSpeech && !codec.waitingToSteerSpeech)
    }

    @Test func malformedOrMisroutedSpeechReceiptsNeverTriggerRetry() throws {
        for wrong in [Object(), ["turnId":"other"], ["threadId":"other","turnId":"turn-1"]] {
            let codec = try started()
            _ = try reply(codec, codec.submit("first"), ["turn":["id":"turn-1"]])
            let request = try #require(codec.steerSpeech("second"))
            let event = try reply(codec, request, wrong)
            #expect(event["speechUnconfirmed"] as? Bool == true)
            #expect(event["speechSteered"] == nil && event["speechRejected"] == nil && event["send"] == nil)
            #expect(!codec.canSteerSpeech && !codec.waitingToSteerSpeech)
            #expect(codec.receive(message("stale", "ignore")).isEmpty)
            #expect(codec.receive(completion("turn-1"))["result"] as? String == "")
        }
    }

    @Test func rejectedCancelledAndUnacknowledgedSpeechRemainScopedToOriginalTurn() throws {
        for outcome in ["rejected", "cancelled", "completed"] {
            let codec = try started()
            _ = try reply(codec, codec.submit("first"), ["turn":["id":"turn-1"]])
            let request = try #require(codec.steerSpeech("second"))
            if outcome == "rejected" {
                let event = codec.receive(["id":try #require(request["id"] as? Int), "error":["code":-32602]])
                #expect(event["speechRejected"] as? Bool == true && event["send"] == nil)
            } else if outcome == "cancelled" {
                _ = try #require(codec.interrupt())
                #expect(try reply(codec, request, ["turnId":"turn-1"]).isEmpty)
            }
            #expect(!codec.canSteerSpeech)
            #expect(codec.receive(completion("turn-1", thread:"wrong")).isEmpty)
            let terminal = codec.receive(completion("turn-1"))
            #expect(terminal["result"] as? String == "")
            #expect((terminal["speechUnconfirmed"] as? Bool == true) == (outcome == "completed"))
            _ = try reply(codec, codec.submit("new"), ["turn":["id":"turn-2"]])
            #expect(try reply(codec, request, ["turnId":"turn-1"]).isEmpty)
            #expect(codec.receive(delta("clean", turn:"turn-2"))["delta"] as? String == "clean")
            #expect(codec.receive(completion("turn-2"))["result"] as? String == "clean")
        }
    }

    @Test func noOldDraftOrCommentaryAsFinalAfterSpeech() throws {
        let codec = try started()
        _ = try reply(codec, codec.submit("first"), ["turn":["id":"turn-1"]])
        _ = codec.receive(message("a", "previous answer"))
        _ = codec.receive(message("b", "", started: true))
        let request = try #require(codec.steerSpeech("replace"))
        _ = try reply(codec, request, ["turnId":"turn-1"])
        #expect(codec.receive(message("b", "already being generated")).isEmpty)
        #expect(codec.receive(message("c", "checking", phase:"commentary")).isEmpty)
        #expect(codec.receive(delta("draft")).isEmpty)
        let terminal = codec.receive(completion("turn-1"))
        #expect(terminal["result"] as? String == "" && terminal["speechUnconfirmed"] as? Bool == true)
    }

    private func completion(_ turn: String, status: String = "completed", thread: String = "t1") -> Object {
        ["method":"turn/completed", "params":["threadId":thread,"turn":["id":turn,"status":status]] as Object]
    }
    private func delta(_ text: String, turn: String = "turn-1") -> Object {
        ["method":"item/agentMessage/delta", "params":["threadId":"t1","turnId":turn,"delta":text]]
    }
}
