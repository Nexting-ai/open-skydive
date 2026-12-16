import AppKit
import AssistantCore
import SwiftUI

/// Run the actual floating view and model picker in memory, without acquiring
/// the screen, a microphone, or a window in another application.
@main @MainActor struct BarCheck {
    // Exercise the actual MCP child with an incorrect owner and a non-target
    // PID. Even with a valid endpoint this must not start screen capture.
    static func checkLiveIsolation() async throws {
        let owner = UUID(), proc = Process(), input = Pipe(), output = Pipe()
        proc.executableURL = Bundle.main.executableURL
        proc.arguments = ["--mcp", "--voice-owner", owner.uuidString, "--live"]
        proc.standardInput = input
        proc.standardOutput = output
        try proc.run()
        defer { if proc.isRunning { proc.terminate() } }
        let messages = [
            #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"claude"}}}"#,
            #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#,
            #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#
        ]
        try input.fileHandleForWriting.write(contentsOf: Data((messages.joined(separator:"\n") + "\n").utf8))
        let end = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < end {
            if let peer = AgentDirectory.request(proc.processIdentifier), let token = peer.liveTicket,
               let id = peer.connectionID, peer.voiceOwner == owner {
                precondition(!peer.shared && !peer.control && !peer.busy)
                let link = try VoiceReceiver.connectLive(token, to: peer.pid)
                defer { link.close() }
                let renewal = #"{"jsonrpc":"2.0","method":"notifications/opensky/context","params":{"model":"other"}}"#
                try input.fileHandleForWriting.write(contentsOf: Data((renewal + "\n").utf8))
                var changed: VoiceTicket?
                for _ in 0..<40 {
                    if let renewed = AgentDirectory.request(peer.pid)?.liveTicket, renewed.id != token.id {
                        changed = renewed
                        break
                    }
                    try await Task.sleep(for: .milliseconds(10))
                }
                precondition(changed?.path == token.path)
                try await link.write(LiveRequest(ticket: token.id, owner: owner, connection: id, pid: -1, updates: false))
                for _ in 0..<100 where link.open { try await Task.sleep(for: .milliseconds(10)) }
                precondition(!link.open && AgentDirectory.request(peer.pid)?.busy == false)
                let other = try VoiceReceiver.connectLive(changed!, to: peer.pid)
                defer { other.close() }
                try await other.write(LiveRequest(ticket: changed!.id, owner: UUID(), connection: id, pid: -1, updates: false))
                for _ in 0..<100 where other.open { try await Task.sleep(for: .milliseconds(10)) }
                precondition(!other.open && AgentDirectory.request(peer.pid)?.busy == false)
                print("Live MCP rotated the ticket on model change and rejected a mismatched owner without desktop access.")
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw AssistantError("Missing managed live channel")
    }

    static func checkLiveMedia() async throws {
        let codec = ACPVoice(root: "/", bridge: "", owner: UUID(), liveMedia: true)
        let early = codec.receive(["id":2,"result":["sessionId":"early"]])
        precondition(early["error"] != nil && codec.audio == nil)
        let ordinary = codec.receive(["id":1,"result":["protocolVersion":1,"agentCapabilities":["promptCapabilities":["audio":true]] as VoiceJSON] as VoiceJSON])
        precondition(ordinary["error"] != nil && codec.audio == nil)
        let peer = AgentDirectory()
        let voice = VoiceAgent()
        defer { voice.stop() }
        func wait(_ test: () -> Bool) async throws {
            let end = ContinuousClock.now + .seconds(6)
            while !test() {
                guard voice.active, ContinuousClock.now < end else { throw AssistantError("Live fixture timeout") }
                try await Task.sleep(for: .milliseconds(10))
            }
        }
        let path = URL(fileURLWithPath: "Support/mock-live-acp").path
        let pcm = Data(repeating: 42, count: 960)
        var previous = UUID()
        for live in [false, true, true] {
            let client = InstalledAgent(name: "Fixture", executable: path, company: "ACP", liveMedia: live)
            let route = VoiceRoute.managed(client)
            precondition(!route.usesMicAccess && route.liveMedia == live)
            voice.connect(route, directory: peer)
            let owner = voice.owner
            voice.microphone(pcm, owner: owner)
            try await wait { voice.ready }
            voice.microphone(pcm, owner: previous)
            voice.microphone(pcm, owner: owner)
            voice.microphone(pcm, owner: owner)
            voice.stable("test")
            try await wait { voice.completed == 1 }
            precondition(voice.answer == (live ? "960" : "0") && voice.submitted == 1)
            voice.stop()
            voice.microphone(pcm, owner: owner)
            previous = owner
        }
        print("Live ACP passed: opt-in, session negotiation, packet order, prompt boundary, stop and stale mic.")
    }

    static func checkAgentVoice(_ bar: BarController) async throws {
        let proc = Process(), input = Pipe(), output = Pipe()
        proc.executableURL = Bundle.main.executableURL
        proc.arguments = ["--mcp"]
        proc.standardInput = input
        proc.standardOutput = output
        try proc.run()
        defer { if proc.isRunning { proc.terminate() } }
        func send(_ line: String) throws {
            try input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))
        }
        func read() throws -> String {
            var fd = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&fd, 1, 5000) > 0 else { throw AssistantError("Voice MCP timeout") }
            return String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
        }
        func pending() async throws -> AgentPeer {
            let deadline = ContinuousClock.now + .seconds(4)
            while ContinuousClock.now < deadline {
                if let peer = AgentDirectory.request(proc.processIdentifier), peer.voiceTicket != nil { return peer }
                try await Task.sleep(for: .milliseconds(30))
            }
            throw AssistantError("No pending voice request")
        }
        try send(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"codex-cli"},"capabilities":{"experimental":{"org.openskydive/voice":{"version":1}}}}}"#)
        _ = try read()
        try send(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
        try send(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"opensky_listen"}}"#)
        let peer = try await pending()
        precondition(peer.busy && !peer.shared && !peer.control && !bar.listening)
        let directory = bar.settings.directory
        directory.sync([peer])
        bar.openDraft()
        bar.editDraft("输入明天出发")
        bar.editDraft("改成周五出发")
        directory.sync([])
        bar.submitDraft()
        precondition(!bar.sending && bar.waitingPeer == nil)
        directory.sync([peer])
        bar.submitDraft()
        precondition(bar.sending)
        while bar.sending { try await Task.sleep(for: .milliseconds(15)) }
        guard bar.feedback == L("Sent to %@ %@", peer.name, peer.code) else { throw AssistantError(bar.feedback) }
        let reply = try read()
        precondition(reply.contains("改成周五出发") && !reply.contains("明天") && !bar.loop.active)
        bar.stop()
        try send(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"opensky_listen"}}"#)
        let second = try await pending()
        precondition(peer.voiceTicket != second.voiceTicket && peer.connectionID == second.connectionID)
        do {
            try await VoiceReceiver.deliver("stale", to: peer)
            preconditionFailure("Stale request accepted")
        } catch {}
        directory.sync([second])
        bar.openDraft()
        bar.editDraft("cancel")
        bar.submitDraft()
        bar.stop()
        try send(#"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":3}}"#)
        let cancelled = try read()
        precondition(cancelled.contains("isError") && !bar.drafting && bar.draft.isEmpty)
        guard let online = AgentDirectory.request(proc.processIdentifier), online.pushTicket != nil else {
            throw AssistantError("Missing opt-in voice channel")
        }
        directory.sync([])
        bar.choosingAgent = true
        bar.selectVoice(.linked(online))
        precondition(bar.choosingAgent && bar.settings.voiceRoute == nil)
        directory.sync([online])
        bar.selectVoice(.linked(online))
        precondition(!VoiceRoute.linked(online).usesMicAccess)
        precondition(!bar.choosingAgent && bar.voiceRoute == .linked(online) && !bar.busy)
        bar.choosingAgent = true
        bar.selectVoice(nil)
        precondition(bar.settings.voiceRoute == nil && bar.voiceRoute == .linked(online))
        let talk = bar.talk
        talk.connect(.linked(online), directory:directory)
        precondition(talk.active && talk.ready && !bar.listening)
        var launches = 0
        talk.launchApplication = { command in
            precondition(command == .browser)
            launches += 1
            return "Browser"
        }
        let speech = ContinuousTurns(requireFinal: true, onSpeechBegan: talk.speechBegan,
                                     onChange: talk.change, onStable: talk.stable, onStop: talk.stop)
        speech.receive("嗯。", final: true)
        speech.beginRecognition()
        speech.receive("打开浏览器")
        precondition(launches == 0 && talk.submitted == 0)
        speech.receive("打开浏览器", final: true)
        try await Task.sleep(for: .milliseconds(60))
        precondition(talk.submitted == 0 && launches == 1 && talk.answer == "已打开 Browser")
        talk.launchApplication = { command in
            precondition(command == .chrome)
            launches += 1
            return "Google Chrome"
        }
        speech.beginRecognition()
        speech.receive("帮我把 Chrome 打开")
        precondition(launches == 1)
        speech.receive("帮我把 Chrome 打开。", final: true)
        try await Task.sleep(for: .milliseconds(60))
        precondition(talk.submitted == 0 && launches == 2 && talk.answer == "已打开 Google Chrome")
        talk.change("帮我点一下")
        talk.stable("帮我点一下")
        try await Task.sleep(for:.milliseconds(240))
        let direct = try read()
        precondition(direct.contains("instruction") && direct.contains("帮我点一下"))
        talk.speechBegan()
        try await Task.sleep(for:.milliseconds(200))
        let interrupt = try read()
        precondition(interrupt.contains("interrupt"))
        talk.change("改成红色")
        talk.stable("改成红色")
        try await Task.sleep(for:.milliseconds(200))
        let replacement = try read()
        precondition(replacement.contains("改成红色") && talk.submitted == 2)
        directory.sync([])
        talk.checkConnection()
        precondition(!talk.active)
        try await Task.sleep(for:.milliseconds(200))
        let stopped = try read()
        precondition(stopped.contains("stop"))
        directory.sync([online])
        talk.connect(.linked(online), directory:directory)
        var changed = AgentIdentity()
        changed.update(["model":"Different", "billing":"api"])
        let other = AgentPeer(pid:online.pid,id:online.id,connectionID:online.connectionID,client:online.client,
                              identity:changed,phase:"已连接",busy:false,shared:false,control:false,
                              activity:"",seconds:0,pushTicket:online.pushTicket)
        directory.sync([other])
        talk.stable("do not forward")
        precondition(!talk.active && talk.submitted == 0)
        try await Task.sleep(for:.milliseconds(200))
        let last = try read()
        precondition(last.contains("stop") && !last.contains("do not forward"))
        talk.connect(.linked(online), directory:directory)
        precondition(!talk.active)
        print("PASS direct MCP push without listen: instruction, barge-in, replacement, disconnect, model change")
        try input.fileHandleForWriting.close()
        directory.sync([])
        print("Agent voice passed: scoped text, correction, no auto-recording, stale request, stop, cancellation.")
    }

    static func checkManagedLaunch() async throws {
        if let url = LocalAppLauncher.resolve(.chrome) {
            precondition(Bundle(url: url)?.bundleIdentifier == QuickLaunch.chrome.bundleID)
            print("Resolved Chrome via Launch Services:", url.lastPathComponent)
        }
        let panel = AgentPanel()
        let receiver = VoiceReceiver()
        defer { panel.stop(); receiver.close() }
        let ticket = try receiver.begin()
        let owner = UUID()
        try panel.request(client: "test", goal: "Open Google Chrome", control: true)
        let peer = AgentPeer(pid: getpid(), id: panel.requestID, connectionID: panel.connectionID,
                             client: "test", identity: AgentIdentity(), phase: "", busy: true, shared: false,
                             control: false, activity: "", seconds: 0, voiceOwner: owner,
                             desktopTicket: ticket, liveTicket: ticket, desktopGoal: panel.task)
        precondition(peer.liveDesktopScope == nil)
        do {
            try await VoiceReceiver.authorize(peer, owner: UUID(), target: getpid(), launch: .chrome)
            preconditionFailure("Wrong microphone owner")
        } catch is AssistantError {}
        let reply = Task { @MainActor in try await receiver.wait(from: getpid()) }
        try await VoiceReceiver.authorize(peer, owner: owner, target: getpid(), launch: .chrome)
        let fields = try await reply.value.split(separator: " ")
        precondition(fields.count == 3 && fields[0] == panel.requestID.uuidString && Int32(fields[1]) == getpid())
        func rejected(_ scope: String, _ id: UUID) async throws {
            do {
                _ = try await panel.launchOnce(scope: scope, request: id) { _ in preconditionFailure("Unexpected launch") }
                preconditionFailure("Expected rejection")
            } catch is AssistantError {}
        }
        try await rejected("launch=chrome", UUID())
        try await rejected("launch=notes", panel.requestID)
        let receipt = try await panel.launchOnce(scope: String(fields[2]), request: peer.id) { command in
            precondition(command == .chrome)
            return "Google Chrome"
        }
        precondition(receipt.contains("Opened Google Chrome") && panel.access == nil && !panel.session.loop.active)
        try await rejected("launch=chrome", peer.id)
        panel.stop()
        try panel.request(client: "test", goal: "Open Chrome", control: false)
        try await rejected("launch=chrome", panel.requestID)
        panel.stop()
        try panel.request(client: "test", goal: "Open Chrome and search", control: true)
        try await rejected("launch=chrome", panel.requestID)
        print("Managed launch passed: owner, socket, target, request, app, preview, compound task and replay.")
    }

    static func checkLaunchAccess() async throws {
        let panel = AgentPanel()
        let goal = "打开用户的浏览器"
        try panel.request(client: "claude-code", goal: goal, control: true, allowLocalLaunch: true)
        let old = panel.requestID
        precondition(panel.localLaunch == .browser && !panel.launchConfirmed && !panel.wantsControl)
        panel.preview()
        precondition(panel.access == nil && !panel.session.loop.active)
        let cancel = Task { @MainActor in
            try await panel.waitForConsent { _ in preconditionFailure("Unconfirmed launch") }
        }
        try await Task.sleep(for: .milliseconds(90))
        panel.stop()
        do { _ = try await cancel.value; preconditionFailure("Expected refusal") }
        catch is AssistantError {}
        try panel.request(client: "claude-code", goal: goal, control: true, allowLocalLaunch: true)
        panel.confirmLaunch(old)
        precondition(!panel.launchConfirmed)
        panel.confirmLaunch(panel.requestID)
        let receipt = try await panel.waitForConsent { command in
            precondition(command == .browser)
            return "Test Browser"
        }
        precondition(receipt.contains("Opened Test Browser") && panel.status == "idle" && panel.access == nil)
        try panel.request(client: "claude-code", goal: goal, control: true, allowLocalLaunch: true)
        panel.confirmLaunch(panel.requestID)
        do {
            _ = try await panel.waitForConsent { _ in throw AssistantError("not installed") }
            preconditionFailure("Expected failure")
        } catch { precondition(error.localizedDescription == "not installed") }
        precondition(panel.status == "idle" && !panel.launchConfirmed && panel.access == nil)
        for (task, control, external) in [(goal, false, true), (goal, true, false), (goal + "并登录", true, true)] {
            try panel.request(client: "test", goal: task, control: control, allowLocalLaunch: external)
            panel.confirmLaunch(panel.requestID)
            precondition(panel.localLaunch == nil && !panel.launchConfirmed)
            panel.stop()
        }
        print("Local launch passed: confirmation, stale request, denial, failure, control scope, no desktop grant.")
    }

    static func checkMicAccess() async throws {
        let access = MicAccess()
        let codex = VoiceRoute.managed(InstalledAgent.known.first { $0.executable == "codex" }!)
        let claude = VoiceRoute.managed(InstalledAgent.known.first { $0.executable == "claude" }!)
        var allowed = 0
        var prompts: [SystemPrivacy] = []
        var missing: SystemPrivacy?
        var current = true
        func start(_ route: VoiceRoute) {
            access.start(for: route, current: { current }, check: { missing },
                         request: { prompts.append($0) }, ready: { allowed += 1 })
        }
        func wait(_ condition: () -> Bool) async throws {
            let limit = ContinuousClock.now + .seconds(3)
            while !condition() {
                guard ContinuousClock.now < limit else { throw AssistantError("Permission test timed out") }
                try await Task.sleep(for: .milliseconds(25))
            }
        }
        start(.managed(.init(name: "Codex", executable: "/tmp/other", company: "ACP")))
        precondition(!access.started && allowed == 0)
        start(codex)
        start(claude)
        precondition(allowed == 2 && prompts.isEmpty && access.missing == nil)
        missing = .screen
        start(claude)
        try await wait { prompts == [.screen] }
        try await Task.sleep(for: .milliseconds(550))
        precondition(prompts == [.screen] && access.missing == .screen && allowed == 2)
        missing = .input
        try await wait { prompts == [.screen, .input] }
        missing = nil
        try await wait { allowed == 3 }
        precondition(access.missing == nil)
        // A manual revoke after success must not be undone by another poll.
        allowed = 0
        try await Task.sleep(for: .milliseconds(550))
        precondition(allowed == 0)
        missing = .input
        start(codex)
        try await wait { prompts.count == 3 }
        current = false
        missing = nil
        try await Task.sleep(for: .milliseconds(550))
        precondition(allowed == 0)
        current = true
        missing = .screen
        start(claude)
        access.stop()
        missing = nil
        try await Task.sleep(for: .milliseconds(550))
        precondition(allowed == 0 && prompts.count == 3 && !access.started && access.missing == nil)
        print("Mic access passed: both adapters, external isolation, sequential prompts, no repeats, recovery, revoke, stale owner and stop.")
    }

    // No app, permissions or real client. Keep the listener hot across independent
    // turn sockets, including a timeout, cancellation and synchronous EOF.
    static func checkLiveSockets() async throws {
        for item in InstalledAgent.known {
            let route = VoiceRoute.managed(item)
            precondition(route.controlDestination(owner: UUID(), quick: false) == nil)
            precondition((route.controlDestination(owner: UUID(), quick: true) != nil) == route.usesMicAccess)
        }
        let receiver = VoiceReceiver()
        defer { receiver.close() }
        let ticket = try receiver.begin()
        do {
            _ = try await receiver.acceptLive(from: getpid(), timeout: .milliseconds(10))
            preconditionFailure("Empty listener accepted a grant")
        } catch is CancellationError {}
        let owner = UUID(), connection = UUID(), revision = UUID()
        var peer = AgentPeer(pid: getpid(), id: UUID(), connectionID: connection, client: "test",
                             identity: AgentIdentity(), phase: "", busy: true, shared: false, control: false,
                             activity: "", seconds: 0, voiceOwner: owner, desktopTicket: ticket, desktopGoal: "点击右上角")
        let workScope = UUID()
        let original = peer
        var idle = AgentPeer(pid: getpid(), id: UUID(), connectionID: connection, client: "test",
                             identity: AgentIdentity(), phase: "", busy: false, shared: false, control: false,
                             activity: "", seconds: 0, voiceOwner: owner, liveTicket: ticket)
        let prepared = PreparedVoiceLink()
        for test in ["same", "changed app", "expired", "different owner", "withdrawn"] {
            let start = ContinuousClock.now
            prepared.prepare(peer: idle, app: getpid(), now: start)
            let socket = try await receiver.acceptLive(from: getpid(), timeout: .seconds(1))
            defer { socket.close() }
            precondition(socket.held) // No partial words or permission bytes.
            if test == "withdrawn" { prepared.discard() }
            if test == "different owner" { idle.voiceOwner = UUID() }
            let link = prepared.take(peer: idle, app: test == "changed app" ? 0 : getpid(),
                                     now: test == "expired" ? start + .seconds(1) : start)
            precondition((link != nil) == (test == "same"))
            precondition(prepared.take(peer: idle, app: getpid()) == nil)
            link?.close()
            precondition(!socket.held)
            idle.voiceOwner = owner
        }
        do {
            let scope = UUID(), strategy = UUID()
            prepared.prime(peer: idle, app: getpid(), scope: scope, revision: strategy)
            let bridge = try await receiver.acceptLive(from: getpid(), timeout: .seconds(1))
            defer { bridge.close() }
            let first = try await bridge.read(LiveRequest.self)
            precondition(first.isPreparation && first.prime == strategy && first.phrase == nil)
            precondition(!first.matchesDesktop(ticket: ticket, owner: owner, connection: connection, revision: scope))
            guard let host = prepared.take(peer: idle, app: getpid()) else { preconditionFailure("Lost acquisition") }
            defer { host.close() }
            let final = LiveRequest(ticket: ticket.id, owner: owner, connection: connection, pid: getpid(),
                                    updates: false, scope: scope, phrase: "勾选月报", workScope: UUID())
            try await host.submit(final)
            let received = try await bridge.read(LiveRequest.self)
            precondition(!received.isPreparation && received.follows(first) && bridge.held)
            var stale = first
            stale.scope = UUID()
            precondition(!received.follows(stale))
            stale = first
            stale.correction = "改成月报"
            precondition(!stale.isPreparation && !received.follows(stale))
            host.close()
            precondition(!bridge.held)
        }
        var actions = DesktopActionReceipt()
        let background = actions.begin()
        actions.finish(background, state: .idle)
        precondition(actions.state(job: .pending) == .pending)
        precondition(actions.state(job: .verified) == .verified)
        let sync = actions.begin()
        actions.finish(background, state: .verified)
        precondition(actions.state(job: .verified) == .pending)
        actions.finish(sync, state: .failed)
        precondition(actions.state(job: .verified) == .failed)
        var newScope = DesktopActionReceipt()
        newScope.finish(sync, state: .verified)
        precondition(newScope.state(job: nil) == .idle)
        let sent = newScope.begin()
        newScope.finish(sent, state: .issued)
        precondition(newScope.state(job: nil) == .issued)
        precondition(newScope.state(job: .cancelled) == .cancelled)
        for state in [DesktopOutcome.State.idle, .pending, .issued, .verified, .cancelled, .failed] {
            peer.desktopOutcome = DesktopOutcome(scope: workScope, state: state)
            let decoded = try JSONDecoder().decode(AgentPeer.self, from: JSONEncoder().encode(peer))
            precondition(decoded.outcome(for: workScope, owner: owner, from: original) == state)
            precondition(decoded.outcome(for: UUID(), owner: owner, from: original) == nil)
            precondition(decoded.outcome(for: workScope, owner: UUID(), from: original) == nil)
        }
        let legacy = try JSONDecoder().decode(AgentPeer.self, from: JSONEncoder().encode(original))
        precondition(legacy.outcome(for: workScope, owner: owner, from: original) == nil)
        precondition(peer.liveDesktopScope == nil)
        peer.liveTicket = VoiceTicket(id: UUID(), path: ticket.path)
        for speechID in [nil, revision] {
            peer.desktopRevision = speechID
            let scope = speechID ?? peer.id
            precondition(peer.liveDesktopScope == scope)
            let host = try VoiceReceiver.connectLive(ticket, to: peer.pid)
            defer { host.close() }
            let child = try await receiver.acceptLive(from: getpid(), timeout: .seconds(1))
            defer { child.close() }
            try await host.write(LiveRequest(ticket: ticket.id, owner: owner, connection: connection,
                                             pid: getpid(), updates: false, scope: peer.liveDesktopScope, workScope: workScope))
            let received = try await child.read(LiveRequest.self)
            precondition(received.workScope == workScope)
            precondition(received.matchesDesktop(ticket: ticket, owner: owner, connection: connection, revision: scope))
            let item = WindowItem(id: "safe", role: "checkbox", label: "日报", checked: false,
                                  enabled: true, bounds: CGRect(x: 0, y: 0, width: 40, height: 20))
            let bindings = VoiceBindings(strategy: VoiceStrategy(check: ["safe"], uncheck: []), items: [item])
            let receiptID = UUID()
            try await child.write(LiveFrame(id: receiptID, jpeg: Data(), rulers: false, strategyEndpoint: bindings?.endpoint))
            let hint = try await host.read(LiveFrame.self)
            precondition(hint.id == receiptID && hint.jpeg.isEmpty && hint.controls.isEmpty)
            precondition(hint.strategyEndpoint?.matches("勾选日报") == true)
            precondition(hint.strategyEndpoint?.matches("取消勾选日报") == false)
            peer.desktopOutcome = DesktopOutcome(scope: workScope, state: .verified, strategyID: receiptID)
            let published = try JSONEncoder().encode(peer)
            precondition(!String(decoding: published, as: UTF8.self).contains("日报"))
            let readback = try JSONDecoder().decode(AgentPeer.self, from: published)
            precondition(readback.desktopOutcome?.strategyID == hint.id)
            let monitor = Task { try await child.waitForRelease() }
            await Task.yield()
            precondition(child.held)
            host.close()
            precondition(!child.held)
            try await monitor.value
        }
        peer.desktopRevision = nil
        peer.desktopGoal = "Open Google Chrome"
        precondition(peer.liveDesktopScope == nil)
        let grant = LiveRequest(ticket: ticket.id, owner: owner, connection: connection, pid: getpid(),
                                updates: false, scope: revision)
        precondition(grant.matchesDesktop(ticket: ticket, owner: owner, connection: connection, revision: revision))
        precondition(!grant.matchesDesktop(ticket: ticket, owner: UUID(), connection: connection, revision: revision))
        precondition(!grant.matchesDesktop(ticket: ticket, owner: owner, connection: UUID(), revision: revision))
        precondition(!grant.matchesDesktop(ticket: ticket, owner: owner, connection: connection, revision: UUID()))
        for turn in 0..<3 {
            let connect = Task { @MainActor in try VoiceReceiver.connectLive(ticket, to: getpid()) }
            let child = try await receiver.acceptLive(from: getpid())
            defer { child.close() }
            let host = try await connect.value
            defer { host.close() }
            do {
                _ = try await host.read(LiveFrame.self, timeout: .milliseconds(10))
                preconditionFailure("Unexpected data before the request")
            } catch is CancellationError {}
            let request = LiveRequest(ticket: ticket.id, owner: UUID(), connection: UUID(), pid: getpid(),
                                      updates: false, scope: UUID(), phrase: "取消勾选日报")
            try await host.write(request)
            let incoming = try await child.read(LiveRequest.self)
            precondition(incoming.scope == request.scope && incoming.phrase == request.phrase)
            precondition(!incoming.matchesDesktop(ticket: ticket, owner: request.owner,
                                                  connection: request.connection, revision: request.scope!))
            precondition(child.held)
            if turn == 1 {
                try await host.write(grant)
                precondition(!child.held)
                _ = try await child.read(LiveRequest.self)
            }
            let original = turn == 0
                ? LiveFrame(id: UUID(), jpeg: Data(repeating: UInt8(turn), count: 512000), rulers: false)
                : LiveFrame(id: UUID(), jpeg: Data(), rulers: false, verifiedState: turn == 1,
                            observedBefore: [turn != 1])
            let output = Task { try await child.write(original) }
            let received = try await host.read(LiveFrame.self)
            try await output.value
            precondition(original.id == received.id && original.jpeg == received.jpeg)
            precondition(original.verifiedState == received.verifiedState && received.controls.isEmpty)
            precondition(original.observedBefore == received.observedBefore)
            let close = Task { @MainActor in
                host.close()
                precondition(!child.open && !child.held)
            }
            do {
                _ = try await host.read(LiveFrame.self)
                preconditionFailure("Closed channel returned a frame")
            } catch is CancellationError {}
            await close.value
        }
        let waiting = Task { try await receiver.acceptLive(from: getpid()) }
        await Task.yield()
        waiting.cancel()
        do {
            _ = try await waiting.value
            preconditionFailure("Cancelled listener accepted a channel")
        } catch is CancellationError {}
        let close = Task { @MainActor in receiver.close() }
        do {
            _ = try await receiver.acceptLive(from: getpid())
            preconditionFailure("Closed listener accepted a channel")
        } catch is CancellationError {}
        await close.value
        print("Live sockets passed: reuse, timeout, large frame, cancellation and immediate EOF.")
    }

    static func main() async throws {
        if CommandLine.arguments.dropFirst().first == "--mcp" { AgentServer.run(); return }
        if CommandLine.arguments.dropFirst().first == "--live-sockets-only" { try await checkLiveSockets(); return }
        _ = NSApplication.shared
        // Exercise the same standalone vector used by the packaged app. Rendering
        // stays in memory so an acceptance run never covers another window.
        guard let logo = NSImage(contentsOfFile: "Assets/Claude.svg"), logo.isValid,
              logo.setName("Claude") else { preconditionFailure("Missing Claude vector") }
        for size: CGFloat in [22, 52] {
            let mark = NSHostingView(rootView: AgentMark(name: "Claude Code", size: size))
            mark.frame = CGRect(x: 0, y: 0, width: size, height: size)
            mark.layoutSubtreeIfNeeded()
            let image = mark.bitmapImageRepForCachingDisplay(in: mark.bounds)!
            mark.cacheDisplay(in: mark.bounds, to: image)
            let center = image.colorAt(x: image.pixelsWide / 2, y: image.pixelsHigh / 2)!.usingColorSpace(.sRGB)!
            precondition(center.alphaComponent > 0.9 && center.redComponent > center.blueComponent + 0.25)
            precondition(image.colorAt(x: 1, y: 1)!.alphaComponent < 0.05)
        }
        precondition(!NSApp.windows.contains(where: { $0.isVisible }))
        let bar = BarController(desktop: MacDesktop())
        if CommandLine.arguments.dropFirst().first == "--operate-test-window" {
            do { try await managedAccess(bar) }
            catch { print("FAIL", error.localizedDescription); exit(1) }
            return
        }
        for live in [false, true] {
            let tools = AgentServer.managedTools(live: live)
            precondition(JSONSerialization.isValidJSONObject(tools))
            let start = tools.first { $0["name"] as? String == "opensky_start" }!
            let startSchema = start["inputSchema"] as! AgentServer.Object
            let startProps = startSchema["properties"] as! AgentServer.Object
            precondition((startProps["speech_id"] != nil) == live)
            let id = UUID()
            let task: AgentServer.Object = ["task": "勾选周报", "speech_id": id.uuidString]
            let parsed = try? AgentServer.speechRevision(in: task, live: live)
            precondition(parsed == (live ? id : nil))
            for bad in [["task": "打开 Chrome", "speech_id": id.uuidString],
                        ["task": "勾选周报", "speech_id": "broken"]] {
                do {
                    _ = try AgentServer.speechRevision(in: bad, live: live)
                    preconditionFailure("Accepted invalid voice update")
                } catch is AssistantError {}
            }
            let status = tools.first { $0["name"] as? String == "opensky_status" }!
            let statusSchema = status["inputSchema"] as! AgentServer.Object
            let statusProps = statusSchema["properties"] as! AgentServer.Object
            precondition((statusProps["job_id"] != nil) == live)
            let act = tools.first { $0["name"] as? String == "opensky_act" }!
            let schema = act["inputSchema"] as! AgentServer.Object
            let properties = schema["properties"] as! AgentServer.Object
            let action = properties["action"] as! AgentServer.Object
            precondition(action["enum"] as? [String] == ["click","type"] + (live ? ["navigate"] + DesktopPolicy.names : []))
            for field in ["keys","ids","checked","count","region","then_clicks","continue_ids","voice_strategy","background"] {
                precondition((properties[field] != nil) == live)
            }
        }
        for raw in ["true", "false", "1", "0", "null", "\"true\""] {
            let bytes = Data("{\"action\":\"set_checked\",\"background\":\(raw)}".utf8)
            var fields = try JSONSerialization.jsonObject(with: bytes) as! AgentServer.Object
            let flag = try? AgentServer.takeBackground(&fields)
            precondition(flag == Bool(raw))
            precondition(fields.count == 1)
        }
        for action in ["press", "follow", "click", "type"] {
            var fields: AgentServer.Object = ["action":action, "background":true]
            precondition((try? AgentServer.takeBackground(&fields)) == nil)
        }
        precondition(VoiceAgent.needsScreen("请帮我点击右上角"))
        precondition(VoiceAgent.needsScreen("勾选日报、周报和月报"))
        precondition(VoiceAgent.needsScreen("Keep clicking the moving icon"))
        precondition(!VoiceAgent.needsScreen("不要勾选这一项"))
        precondition(!VoiceAgent.needsScreen("打开 Chrome"))
        precondition(!VoiceAgent.needsScreen("check my code"))
        precondition(!VoiceAgent.canIndex("勾选日报", final: false))
        precondition(!VoiceAgent.canIndex("check my code", final: true))
        precondition(!VoiceAgent.canIndex("勾旋日报", final: true))
        precondition(VoiceAgent.canIndex("勾选日报", final: true))
        precondition(VoiceAgent.needsScreen("Please check the checkbox Weekly Review"))
        precondition(!VoiceAgent.needsScreen("Please check the Weekly Review"))
        for query in ["check the weather", "check the test results", "勾选是什么意思", "勾选日报吗？", "把这个单词翻译成英语"] {
            precondition(!VoiceAgent.needsScreen(query) && !VoiceAgent.canIndex(query, final: true))
            precondition(!VoiceIntent(query).allowsDesktopTool)
        }
        precondition(VoiceAgent.canIndex("Check Daily and Weekly", final: true))
        precondition(!VoiceAgent.needsScreen("Check Daily and Weekly"))
        precondition(!VoiceAgent.needsScreen("不要点击这里"))
        try await checkLiveSockets()
        try await checkLiveIsolation()
        try await checkLiveMedia()
        try await checkMicAccess()
        let settings = bar.settings
        precondition(settings.brain == .agent && settings.voice == .system && !settings.live)
        let host = NSHostingView(rootView: BarSurface(bar: bar, configure: {}, dismiss: {}, resize: { _ in }))
        host.layoutSubtreeIfNeeded()
        precondition(host.fittingSize == NSSize(width: 420, height: 96))
        bar.microphone()
        precondition(bar.choosingAgent && bar.notice.isEmpty && !bar.busy)
        let quickChooser = NSHostingView(rootView: AgentChooser(bar: bar, manage: {}))
        quickChooser.layoutSubtreeIfNeeded()
        precondition(quickChooser.fittingSize.width == 380 && quickChooser.fittingSize.height <= 460)
        bar.stop()
        let first = InstalledAgent.known[0], second = InstalledAgent.known[1]
        bar.selectVoice(.managed(first))
        precondition(!bar.choosingAgent && settings.voiceRoute == nil)
        for agent in [first, second] {
            bar.choosingAgent = true
            bar.selectVoice(.managed(agent))
            precondition(bar.voiceRoute == .managed(agent) && !bar.choosingAgent)
            precondition(!bar.busy && !bar.talk.active && !bar.talk.desktopAllowed && !settings.live)
        }
        bar.choosingAgent = true
        bar.selectVoice(nil)
        precondition(bar.voiceRoute == nil && !bar.busy)
        print("Picker passed: missing destination, dismiss, select, switch and reset without mic or desktop.")
        bar.edit("输入 Sky42")
        bar.submit()
        precondition(!bar.listening && !bar.loop.active && bar.session.conversation == nil && bar.commands.text == "输入 Sky42")
        try await checkManagedLaunch()
        try await checkLaunchAccess()
        try await checkAgentVoice(bar)
        let lab = Playground()
        lab.submit("输入 Sky42")
        try await Task.sleep(for: .milliseconds(750))
        precondition(lab.note == "Sky42")
        let path = "/Users/test/a b'c/中文"
        let config = try MCPSetup.configuration(for: path)
        let servers = try JSONSerialization.jsonObject(with: Data(config.utf8)) as? [String: [String: [String: Any]]]
        let bridge = servers?["mcpServers"]?["openskydive"]
        precondition(bridge?["args"] as? [String] == ["--mcp"] && bridge?["command"] as? String == path)
        precondition(MCPSetup.addCommand(for: path).contains(#"'/Users/test/a b'\''c/中文'"#))
        precondition(settings.directory.targets.count == 6)
        let toml = try MCPSetup.configuration(for: path, client: "codex")
        precondition(toml.contains("[mcp_servers.openskydive]") && toml.contains(path))
        let local = try MCPSetup.configuration(for: path, client: "opencode")
        let serversOC = try JSONSerialization.jsonObject(with: Data(local.utf8)) as? [String: [String: [String: Any]]]
        precondition(serversOC?["mcp"]?["openskydive"]?["command"] as? [String] == [path, "--mcp"])
        for name in ["gemini", "cursor-agent", "claude"] {
            let generated = try MCPSetup.configuration(for: path, client: name)
            precondition(generated == config)
        }
        host.layoutSubtreeIfNeeded()
        precondition(host.fittingSize.height == Studio.height)
        bar.stop()
        settings.chooseVoice(.managed(first))
        settings.brain = .codex
        precondition(settings.voiceRoute == .managed(first) && !settings.live)
        precondition(bar.commands.text.isEmpty)
        bar.edit("private draft")
        settings.model = "test-model"
        precondition(bar.commands.text.isEmpty && !bar.recall(older: true))
        bar.edit("different draft")
        settings.token = "test-token"
        precondition(bar.commands.text.isEmpty)
        settings.token = ""
        let direct = NSHostingView(rootView: ModelSettingsView(settings: settings, done: {}, workbench: {}))
        direct.layoutSubtreeIfNeeded()
        settings.brain = .agent
        precondition(bar.voiceRoute == .managed(first) && !settings.live)
        settings.chooseVoice(nil)
        settings.brain = .cloud
        host.layoutSubtreeIfNeeded()
        precondition(host.fittingSize.height == Studio.height + Studio.contextHeight)
        precondition(settings.voice == .native && !settings.endpoint.isEmpty && !settings.model.isEmpty)
        settings.live = true
        settings.automatic = true
        precondition(settings.automatic)
        settings.brain = .text
        precondition(!settings.live && !settings.automatic && settings.voice == .system)
        settings.voice = .transcription
        settings.live = true
        settings.automatic = true
        settings.speechEndpoint = "http://127.0.0.1:7021/v1/audio/transcriptions"
        precondition(!settings.live && !settings.automatic)
        settings.brain = .vision
        settings.live = true
        settings.endpoint = "http://example.invalid/v1/chat/completions"
        precondition(!settings.live)
        bar.edit("测试错误提示")
        bar.submit()
        precondition(!bar.notice.isEmpty && !bar.loop.active && bar.session.conversation == nil)
        host.layoutSubtreeIfNeeded()
        precondition(host.fittingSize.height > Studio.height + Studio.contextHeight)
        bar.stop()
        settings.brain = .agent
        settings.live = true
        precondition(!settings.live && settings.voice == .system)
        let picker = NSHostingView(rootView: ModelSettingsView(settings: settings, done: {}, workbench: {}))
        picker.layoutSubtreeIfNeeded()
        precondition(picker.fittingSize == NSSize(width: 624, height: 564))
        print("Bar and settings passed: Agent picker, five clients and generic setup, offline workspace, resizing, capability changes, access reset, address rejection.")
    }
}
