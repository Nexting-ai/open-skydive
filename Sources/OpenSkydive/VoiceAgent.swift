import AppKit
import AssistantCore

typealias VoiceJSON = [String: Any]

/// An ACP client with no filesystem or terminal capabilities. The user's
/// selected executable runs directly, never through a command string.
@MainActor final class ACPVoice {
    let root: String
    let bridge: String
    let owner: UUID
    private var id = 2
    private(set) var session = ""
    private let offeredStream: UUID?
    private var initialized = false
    private(set) var audio: AgentAudioStream?
    init(root: String, bridge: String, owner: UUID, liveMedia: Bool = false) {
        offeredStream = liveMedia ? UUID() : nil
        self.root = root
        self.bridge = bridge
        self.owner = owner
    }
    private func request(_ method: String, _ params: VoiceJSON, _ id: Int? = nil) -> VoiceJSON {
        var message: VoiceJSON = ["jsonrpc":"2.0","method":method,"params":params]
        if let id { message["id"] = id }
        return message
    }
    func start() -> VoiceJSON {
        var caps = VoiceJSON()
        if let offeredStream { caps["_meta"] = AgentMedia.offer(offeredStream) }
        return request("initialize", ["protocolVersion":1,"clientCapabilities":caps], 1)
    }
    func submit(_ text: String) -> VoiceJSON {
        id += 1
        var params: VoiceJSON = ["sessionId":session,"prompt":[["type":"text","text":text]]]
        if let audio {
            params["_meta"] = [AgentMedia.key: ["streamId":audio.stream.uuidString, "throughSample":audio.samples] as VoiceJSON]
        }
        return request("session/prompt", params, id)
    }
    func interrupt() -> VoiceJSON { request("session/cancel", ["sessionId":session]) }

    func receive(_ message: VoiceJSON) -> VoiceJSON {
        let params = message["params"] as? VoiceJSON ?? [:]
        if let method = message["method"] as? String {
            if let rid = message["id"] {
                var response: VoiceJSON = ["jsonrpc":"2.0","id":rid]
                if method == "session/request_permission" {
                    response["result"] = ["outcome":["outcome":"cancelled"]]
                } else { response["error"] = ["code":-32601,"message":"Not supported"] }
                return ["send":[response]]
            }
            if method == "session/update", params["sessionId"] as? String == session,
               let update = params["update"] as? VoiceJSON, update["sessionUpdate"] as? String == "agent_message_chunk",
               let content = update["content"] as? VoiceJSON, let text = content["text"] as? String {
                return ["delta":text]
            }
            return [:]
        }
        guard let rid = message["id"] as? Int else { return [:] }
        guard let result = message["result"] as? VoiceJSON else {
            return ["error":"Agent 请求失败，请检查 ACP 支持、登录和可用额度。"]
        }
        if rid == 1 {
            guard !initialized else { return [:] }
            if let offeredStream {
                let caps = result["agentCapabilities"] as? VoiceJSON
                guard AgentMedia.accepted(caps?["_meta"], stream: offeredStream) else {
                    return ["error":L("This agent does not support live media. Select text mode.")]
                }
            }
            initialized = true
            guard result["protocolVersion"] as? Int == 1 else { return ["error":"需要支持 ACP v1 的客户端。"] }
            let mcp: VoiceJSON = ["name":"openskydive", "command":bridge,
                                  "args":["--mcp","--voice-owner",owner.uuidString],"env":[]]
            return ["send":[request("session/new", ["cwd":root,"mcpServers":[mcp]], 2)]]
        }
        if rid == 2 {
            guard initialized, session.isEmpty, let sid = result["sessionId"] as? String,
                  !sid.isEmpty, sid.utf8.count <= 4096 else { return ["error":"无效的 ACP 会话。"] }
            session = sid
            if let offeredStream { audio = AgentAudioStream(stream: offeredStream, session: sid) }
            return ["ready":true]
        }
        guard rid == id, !session.isEmpty else { return [:] }
        if result["stopReason"] as? String == "cancelled" { return ["interrupted": true] }
        return ["result":""]
    }
}

enum VoiceRoute: Equatable {
    case managed(InstalledAgent, session: LocalSession? = nil)
    case linked(AgentPeer)
    var name: String {
        switch self { case .managed(let item, _): item.name; case .linked(let peer): peer.name }
    }
    // Only the built-in voice adapters bind a fresh process to this mic.
    // External push connections and arbitrary ACP executables stay separate.
    var usesMicAccess: Bool {
        guard case .managed(let item, _) = self else { return false }
        return item.executable == "codex" || item.executable == "claude"
    }
    var sendClips: Bool {
        guard case .managed(let item, _) = self else { return false }
        return item.executable == "codex" && item.sendClips
    }
    var liveMedia: Bool {
        guard case .managed(let item, nil) = self else { return false }
        return item.liveMedia && item.executable.hasPrefix("/")
    }
    func controlDestination(owner: UUID, quick: Bool) -> SessionExecutor.Destination? {
        guard case .managed(let item, let session) = self,
              let engine = LocalSession.Engine(executable: item.executable) else { return nil }
        if let session { return session.engine == engine ? .resumed(session) : nil }
        return quick ? .temporary(engine, owner: owner) : nil
    }
    var label: String {
        if liveMedia { return L("Live audio") }
        if sendClips, case .managed(_, let session) = self {
            return L("Voice clips") + (session.map { " · #" + $0.code } ?? "")
        }
        switch self {
        case .managed(_, let session):
            if let session { return "#" + session.code + " · " + session.title }
            return usesMicAccess ? L("Temporary chat") : L("Separate voice session")
        case .linked(let peer): return peer.code
        }
    }
}

extension InstalledAgent {
    var voiceExecutable: URL? {
        if executable == "codex" { return CodexPlanner.installed }
        if executable == "claude" { return URL(fileURLWithPath: "/bin/zsh") }
        if executable.hasPrefix("/") {
            return FileManager.default.isExecutableFile(atPath: executable) ? URL(fileURLWithPath: executable) : nil
        }
        guard ["gemini", "opencode", "cursor-agent"].contains(executable) else { return nil }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let folders = ["\(home)/.local/bin", "\(home)/.opencode/bin", "/opt/homebrew/bin", "/usr/local/bin"]
            + (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        return folders.filter { $0.hasPrefix("/") }.map { URL(fileURLWithPath: $0).appendingPathComponent(executable) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}

@MainActor enum LocalAppLauncher {
    static func resolve(_ command: QuickLaunch) -> URL? {
        if let id = command.bundleID { return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }
        // Query Launch Services for the handler only. No web page is loaded.
        guard let scheme = URL(string: "https://example.invalid") else { return nil }
        return NSWorkspace.shared.urlForApplication(toOpen: scheme)
    }

    static func open(_ command: QuickLaunch) async throws -> String {
        guard let url = resolve(command) else { throw AssistantError("没找到这个应用，请检查是否已安装。") }
        try Task.checkCancellation()
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.createsNewApplicationInstance = false
        let app = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        let end = ContinuousClock.now + .seconds(2)
        while !app.isActive && !app.isTerminated && ContinuousClock.now < end {
            try await Task.sleep(for: .milliseconds(25))
        }
        guard app.isActive else { throw AssistantError("应用未切到前台，请检查窗口。") }
        return app.localizedName ?? url.deletingPathExtension().lastPathComponent
    }
}

/// One process and one chat per microphone session. Never write to a
/// frontmost window. Final speech can revise a running task in a supported
/// conversation. A hard cancellation still waits for the terminal event.
@MainActor @Observable final class VoiceAgent {
    private(set) var route: VoiceRoute?
    private(set) var owner = UUID()
    private(set) var status = ""
    private(set) var heard = ""
    private(set) var desktopAllowed = false
    private(set) var desktopMessage = ""
    private(set) var desktopPending = false
    private(set) var desktopSharing = false
    var managed: Bool { if case .managed = route { return true }; return false }
    @ObservationIgnored var control: SessionControl?
    @ObservationIgnored private var localInput = false
    @ObservationIgnored private var history = LocalActionHistory()
    @ObservationIgnored private var permitsDesktopTool = false
    @ObservationIgnored private var speechTarget: NSRunningApplication?
    @ObservationIgnored private var queuedLocal = false
    var selectedSession: LocalSession? {
        if case .managed(_, let session) = route { return session }
        return nil
    }
    private var controlDestination: SessionExecutor.Destination? {
        demoOnly ? nil : route?.controlDestination(owner: owner, quick: quickTurns)
    }
    @ObservationIgnored var targetProvider: (() -> NSRunningApplication?)?
    @ObservationIgnored var launchApplication: (QuickLaunch) async throws -> String = LocalAppLauncher.open
    @ObservationIgnored private var localTask: Task<Void, Never>?
    @ObservationIgnored private var permitTask: Task<Void, Never>?
    @ObservationIgnored private var target: NSRunningApplication?
    @ObservationIgnored private var launchFocus: NSRunningApplication?
    @ObservationIgnored private var grantedPeer: AgentPeer?
    @ObservationIgnored private var workScope: UUID?
    @ObservationIgnored private var receiptTask: Task<Void, Never>?
    @ObservationIgnored private var lastDecision: UUID?
    @ObservationIgnored private var localID = UUID()
    private(set) var answer = ""
    private(set) var ready = false
    private(set) var inFlight = false
    private(set) var interrupting = false
    private(set) var acknowledgedFrames = 0
    private(set) var submitted = 0
    private(set) var speechUpdates = 0
    @ObservationIgnored private var speech = SpeechRevisions()
    @ObservationIgnored private var followingSpeech = false
    @ObservationIgnored private var nextIsFinal = false
    private(set) var completed = 0
    private(set) var interrupts = 0
    private(set) var events = 0
    private(set) var demos = 0
    var active: Bool { route != nil }
    @ObservationIgnored var onFailure: ((String) -> Void)?
    @ObservationIgnored var onReady: (() -> Void)?
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var input: FileHandle?
    @ObservationIgnored private var reader: Task<Void, Never>?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var outbound: Task<Void, Never>?
    @ObservationIgnored private var next: String? {
        didSet { nextRevision = nil; nextClip = nil; nextCanBind = false; nextIsFinal = false; holdNext = false }
    }
    @ObservationIgnored private var queueExpiry: Task<Void, Never>?
    @ObservationIgnored private var holdNext = false {
        didSet {
            queueExpiry?.cancel()
            guard holdNext else { queueExpiry = nil; return }
            // Reset on each partial. Noise without words must never leave
            // a request armed until an unrelated utterance minutes later.
            queueExpiry = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                guard let self, self.holdNext else { return }
                self.next = nil
                self.bindingScope = UUID()
                self.status = L("Interrupted · Listening")
            }
        }
    }
    @ObservationIgnored private var preparingSpeech: String?
    @ObservationIgnored private var correctingSpeech: String?
    @ObservationIgnored private var nextClip: Data?
    @ObservationIgnored private var nextCanBind = false
    private(set) var sentClip = false
    @ObservationIgnored private var codex: CodexVoice?
    @ObservationIgnored private var claude: ClaudeCodeVoice?
    @ObservationIgnored private var acp: ACPVoice?
    @ObservationIgnored private weak var directory: AgentDirectory?
    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private var lastPush = false
    @ObservationIgnored private var revoking = false
    @ObservationIgnored private var discovery: Task<Void, Never>?
    @ObservationIgnored private let preparedLink = PreparedVoiceLink()
    @ObservationIgnored private var liveLink: LiveChannel?
    @ObservationIgnored private var preparation: VoicePreparation?
    @ObservationIgnored private var fastPlan: (revision: UUID, endpoint: VoiceStrategy.Endpoint, pid: pid_t, expiry: ContinuousClock.Instant)?
    var fastEnabled: Bool {
        guard let plan = fastPlan, ContinuousClock.now < plan.expiry, active, ready, quickTurns, desktopAllowed,
              !inFlight, !interrupting, !revoking, let app = speechTarget else { return false }
        return app.processIdentifier == plan.pid && app.isActive && !app.isTerminated && !app.isHidden
    }

    private struct Revision {
        let raw: String
        let previous: VoiceCorrection
        let work: UUID?
    }
    @ObservationIgnored private var previousCommand: (original: VoiceCorrection, work: UUID?)?
    @ObservationIgnored private var nextRevision: Revision?

    func fastCommand(_ text: String) -> Bool {
        guard fastEnabled, let endpoint = fastPlan?.endpoint else { return false }
        return endpoint.matches(text) ||
            previousCommand?.original.replacement(text, endpoint: endpoint) != nil
    }

    func prepareVoiceFrame() {
        guard fastEnabled, let plan = fastPlan, let app = speechTarget,
              let peer = directory?.peers.first(where: { $0.voiceOwner == owner }),
              let prior = grantedPeer, prior.pid == peer.pid, prior.connectionID == peer.connectionID,
              prior.client == peer.client, !peer.identity.requiresRenewal(from: prior.identity),
              let process, process.isRunning,
              VoiceProcess.ancestor(of: peer.pid, matching: { $0 == process.processIdentifier }) != nil,
              CGPreflightScreenCaptureAccess(), AXIsProcessTrusted() else { return }
        preparedLink.prime(peer: peer, app: app.processIdentifier, scope: bindingScope, revision: plan.revision)
    }

    @ObservationIgnored private var preparationExpiry: Task<Void, Never>?
    @ObservationIgnored private var bindingScope = UUID() {
        didSet {
            preparationExpiry?.cancel()
            preparedLink.discard()
            previousCommand = nil
            if nextRevision != nil { next = nil }
            fastPlan = nil
            preparation = nil
        }
    }
    @ObservationIgnored private var frameTask: Task<Void, Never>?
    @ObservationIgnored private var preparingFrame = false
    private(set) var quickTurns = false
    // An injected virtual frame has no grant and cannot authorize Mac input.
    @ObservationIgnored var virtualFrame: (() throws -> LiveFrame?)?
    private let demoOnly: Bool
    init(demoOnly: Bool = false) { self.demoOnly = demoOnly }
    private let writer = DispatchQueue(label: "org.openskydive.voice.write")

    func connect(_ route: VoiceRoute, directory: AgentDirectory, bridge: String = MCPSetup.executable, quick: Bool = false) {
        stop()
        quickTurns = quick && !demoOnly && route.usesMicAccess
        self.directory = directory
        if case .linked(let peer) = route, !matchesCurrent(peer) {
            fail("语音连接已变化，请在 Agent 页重新选择。")
            return
        }
        self.route = route
        acknowledgedFrames = 0
        speechUpdates = 0
        submitted = 0; completed = 0; interrupts = 0; events = 0; demos = 0
        heard = ""; answer = ""; status = L("Connecting…") + " " + route.name
        switch route {
        case .linked:
            becameReady()
        case .managed(let client, let session):
            do {
                try session?.validate(for: client.executable)
                try launch(client, bridge: bridge, session: session, quick: quick)
            }
            catch { fail("无法启动 " + client.name + "。" + error.localizedDescription) }
        }
    }

    private func launch(_ client: InstalledAgent, bridge: String, session: LocalSession?, quick: Bool) throws {
        guard let program = client.voiceExecutable else { throw AssistantError("未找到可执行文件。") }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("OpenSky-" + owner.uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions:0o700])
        folder = dir
        let child = Process(), sink = Pipe(), source = Pipe()
        child.currentDirectoryURL = dir
        child.executableURL = program
        let initial: VoiceJSON
        switch client.executable {
        case "codex":
            let codec = CodexVoice(directory: dir.path, executable: bridge, owner: owner, demoOnly: demoOnly, resumeID: session?.sessionID, requestAudio: route?.sendClips == true, quick: quick)
            codex = codec
            child.arguments = codec.arguments
            initial = codec.start()
        case "claude":
            if let session { child.currentDirectoryURL = URL(fileURLWithPath: session.project, isDirectory: true) }
            let config: VoiceJSON = ["mcpServers":["openskydive":["command":bridge, "args":["--mcp","--voice-owner",owner.uuidString]]]]
            let string = String(decoding: try JSONSerialization.data(withJSONObject: config), as: UTF8.self)
            let codec = ClaudeCodeVoice(executable: bridge, mcpConfig: string, demoOnly: demoOnly, resumeID: session?.sessionID, quick: quick)
            claude = codec
            child.arguments = codec.arguments
            initial = codec.initialize()
        default:
            let codec = ACPVoice(root: dir.path, bridge: bridge, owner: owner, liveMedia: route?.liveMedia == true && !demoOnly)
            acp = codec
            switch client.executable {
            case "gemini": child.arguments = ["--acp"]
            case "cursor-agent", "opencode": child.arguments = ["acp"]
            default: child.arguments = []
            }
            initial = codec.start()
        }
        let allowed = ["HOME","PATH","USER","LOGNAME","TMPDIR","LANG","LC_ALL","CODEX_HOME","CLAUDE_CONFIG_DIR",
                       "HTTP_PROXY","HTTPS_PROXY","ALL_PROXY","NO_PROXY","http_proxy","https_proxy","all_proxy","no_proxy"]
        var env = ProcessInfo.processInfo.environment.filter { allowed.contains($0.key) }
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
        if client.executable == "cursor-agent" { env["NO_OPEN_BROWSER"] = "1" }
        child.environment = env
        child.standardInput = sink; child.standardOutput = source; child.standardError = FileHandle.nullDevice
        try child.run()
        process = child
        input = sink.fileHandleForWriting
        _ = fcntl(sink.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let generation = owner
        let handle = source.fileHandleForReading
        reader = Task.detached { [weak self] in
            var data = Data()
            while !Task.isCancelled {
                let part = handle.availableData
                if part.isEmpty { break }
                data.append(part)
                if data.count > 4_194_304 { break }
                while let offset = data.firstIndex(of: 10) {
                    let line = Data(data[..<offset])
                    data.removeSubrange(...offset)
                    if Task.isCancelled { return }
                    await self?.receive(line, generation: generation)
                }
            }
            if !Task.isCancelled { await self?.disconnected(generation) }
        }
        deadline(35, "连接超时，请检查客户端登录和网络。")
        write(initial)
    }

    private func disconnected(_ generation: UUID) {
        guard generation == owner, let route else { return }
        fail(route.name + " 已退出。请检查登录、客户端版本和网络。")
    }
    private func deadline(_ seconds: Int, _ message: String) {
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.fail(message)
        }
    }
    func microphone(_ pcm: Data, owner generation: UUID) {
        guard generation == owner, ready, let audio = acp?.audio else { return }
        audio.append(pcm) { write($0, audio: audio) }
    }

    private func write(_ object: VoiceJSON, audio: AgentAudioStream? = nil) {
        guard let input, var data = try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes]) else {
            fail("无法写入语音会话。"); return
        }
        data.append(10)
        let line = data, generation = owner
        writer.async { [weak self] in
            do {
                try input.write(contentsOf: line)
                if let audio { Task { @MainActor in audio.written() } }
            }
            catch { Task { @MainActor in self?.disconnected(generation) } }
        }
    }

    private func receive(_ data: Data, generation: UUID) {
        guard generation == owner, let obj = try? JSONSerialization.jsonObject(with: data) as? VoiceJSON else { return }
        let event = codex?.receive(obj) ?? claude?.receive(obj) ?? acp?.receive(obj) ?? [:]
        if event["demoCompleted"] as? Bool == true && !interrupting { demos += 1 }
        if let messages = event["send"] as? [VoiceJSON] { for item in messages { write(item) } }
        if let message = event["send"] as? VoiceJSON { write(message) }
        if let error = event["error"] as? String { fail(error); return }
        if event["ready"] as? Bool == true, !ready { becameReady() }
        guard inFlight else { return }
        if event["interrupted"] as? Bool == true {
            // A remote abort can arrive without a local interrupt request. Close
            // the writer now, even when the tool has already returned "pending".
            let remote = !interrupting
            let hadAccess = workScope != nil || desktopSharing || desktopPending || liveLink != nil
            bindingScope = UUID()
            endFrames()
            permitTask?.cancel()
            if remote {
                interrupts += 1
                interrupting = true
                answer = hadAccess ? L("Interrupted. Some input may have been sent.") : ""
                status = L("Interrupted · Listening")
                revokeOwned()
            }
            finishTurn("")
            return
        }
        guard receiptTask == nil else { return }
        if event["steered"] as? Bool == true && !interrupting { acknowledgedFrames += 1 }
        if !interrupting && (event["speechUnconfirmed"] as? Bool == true || event["speechRejected"] as? Bool == true) {
            fail("未能确认补充指令已送达，已停止本次操作。请核对结果。")
            return
        }
        if let delta = event["delta"] as? String, workScope == nil, !interrupting, !speech.listening, speech.revision == 0 {
            status = L("Replying")
            answer = String((answer + delta).suffix(1800))
        }
        if let result = event["result"] as? String {
            if let scope = workScope, let peer = grantedPeer, !interrupting, !speech.listening, speech.unsent == nil {
                awaitOutcome(scope, peer: peer, result: result)
            } else {
                finishTurn(result)
            }
        } else {
            drainSpeech()
        }
    }

    // A model may finish as soon as it receives "pending". Keep the action
    // channel cancellable and withhold its reply until the bridge confirms
    // the outcome for this exact request. Never trust a cached peer snapshot.
    private func awaitOutcome(_ scope: UUID, peer: AgentPeer, result: String) {
        let generation = owner
        permitTask?.cancel()
        receiptTask = Task { [weak self] in
            let deadline = ContinuousClock.now + .seconds(8)
            while !Task.isCancelled {
                let latest = await Task.detached(priority: .userInitiated) {
                    AgentDirectory.request(peer.pid)
                }.value
                guard let self, !Task.isCancelled, self.owner == generation, self.workScope == scope,
                      self.inFlight, !self.interrupting else { return }
                let state = latest?.outcome(for: scope, owner: generation, from: peer)
                if state != .pending, state != nil,
                   state != .verified || latest?.desktopOutcome?.strategyID != self.fastPlan?.revision {
                    self.fastPlan = nil
                }
                switch state {
                case .issued:
                    self.finishTurn(L("Input sent. Result not verified."))
                    return
                case .idle, .verified:
                    self.finishTurn(result)
                    return
                case .failed, .cancelled:
                    self.finishTurn("操作未完成，部分更改可能已生效。请核对当前状态，未自动重试。")
                    return
                case .pending, nil:
                    guard ContinuousClock.now < deadline else {
                        self.fastPlan = nil
                        self.finishTurn("未能核验最终状态。请检查实际结果，未自动重试。")
                        return
                    }
                    self.status = "正在核对操作结果"
                }
                do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
            }
        }
    }

    private func finishTurn(_ result: String) {
        permitTask?.cancel()
        let listening = speech.listening
        let unsent = followingSpeech && !interrupting ? speech.unsent : nil
        if !interrupting {
            if !result.isEmpty && !speech.listening && unsent == nil { answer = String(result.suffix(1800)) }
            completed += 1
            status = L("Listening")
        }
        endFrames()
        watchdog?.cancel()
        directory?.awaitingDesktop = false
        if managed && (desktopPending || desktopSharing) { revokeOwned() }
        inFlight = false
        interrupting = false
        resetSpeech()
        if let unsent {
            next = unsent
            nextIsFinal = true
            holdNext = listening
        }
        drain()
    }

    private func becameReady() {
        watchdog?.cancel()
        ready = true
        status = L("Listening")
        onReady?()
        warmDiscovery()
        drain()
    }

    // Only discover local bridge metadata. A partial may preconnect below,
    // but the bridge cannot open a desktop without a final request.
    private func warmDiscovery() {
        guard quickTurns, ready, desktopAllowed, !inFlight, !revoking, discovery == nil,
              codex?.acceptsScreen == true || claude != nil, let directory,
              !directory.peers.contains(where: { $0.voiceOwner == owner }) else { return }
        let generation = owner
        discovery = Task { [weak self] in
            guard !Task.isCancelled else { return }
            await directory.refresh(scan: false)
            guard !Task.isCancelled, self?.owner == generation else { return }
            self?.discovery = nil
        }
    }

    private func prepareLink() {
        guard quickTurns, ready, desktopAllowed, !inFlight, !revoking,
              codex?.acceptsScreen == true || claude != nil, let app = speechTarget,
              app.isActive, !app.isHidden, !app.isTerminated, let process, process.isRunning,
              let peers = directory?.peers.filter({ $0.voiceOwner == owner }),
              peers.count == 1, let peer = peers.first,
              VoiceProcess.ancestor(of: peer.pid, matching: { $0 == process.processIdentifier }) != nil
        else { preparedLink.discard(); return }
        preparedLink.prepare(peer: peer, app: app.processIdentifier)
    }

    private func cancelDiscovery() {
        preparedLink.discard()
        discovery?.cancel()
        discovery = nil
    }

    private func resetSpeech() {
        followingSpeech = false
        speech = SpeechRevisions()
    }

    // No partial words are sent to a client. Close the old action channel
    // before waiting for recognition or any remote acknowledgement.
    private func hearUpdate() -> Bool {
        if receiptTask != nil { cancelCurrent(); return false }
        if nextIsFinal {
            holdNext = true
            return true
        }
        guard followingSpeech, inFlight, !interrupting else { return false }
        if preparingFrame {
            // Before the socket exists, no request has reached a model or a
            // local action. Once connected, never replay an uncertain action.
            guard liveLink == nil, let original = preparingSpeech else { return false }
            cancelCurrent()
            next = original
            nextIsFinal = true
            holdNext = true
            return true
        }
        if speech.began() {
            bindingScope = UUID()
            answer = ""
            status = L("Listening")
            permitTask?.cancel()
            let hadDesktop = liveLink != nil || desktopSharing || desktopPending || desktopAllowed
            endFrames()
            if hadDesktop { revokeOwned() }
        }
        return true
    }

    private func drainSpeech() {
        // A late final may supply context, never a standalone actionable turn.
        guard followingSpeech, inFlight, !speech.listening, !revoking, !interrupting, !preparingFrame else { return }
        while let update = speech.first {
            permitsDesktopTool = VoiceIntent(update.text).allowsDesktopTool
            let desktop = permitsDesktopTool && !speech.listening && desktopAllowed && target?.isActive == true
            let text = update.message(desktop: desktop)
            let message: VoiceJSON?
            if let codex {
                if codex.waitingToSteerSpeech { return }
                message = codex.steerSpeech(text)
            } else if let claude {
                // Claude announces its session identity after the first user message.
                if claude.waitingToSteerSpeech { return }
                message = claude.steerSpeech(text)
            } else { return }
            guard let message else {
                fail("无法将补充指令送入当前会话，操作已停止。")
                return
            }
            speech.sent(update)
            speechUpdates += 1
            status = L("Waiting for %@", route?.name ?? "Agent")
            write(message)
        }
    }

    // First sound after a short endpoint. Only stop the matching pending
    // command. Do not bind a new target, submit text or trigger voice input.
    func brakeFastCommand(_ transcript: String) {
        let original = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard active, quickTurns, desktopAllowed, let plan = fastPlan else { return }
        if !inFlight, nextIsFinal, next == original || nextRevision?.raw == original { next = nil; return }
        guard inFlight, preparingFrame else { return }
        if correctingSpeech == original {
            cancelCurrent()
            history.uncertain()
            answer = L("Interrupted. Some input may have been sent.")
            return
        }
        guard preparingSpeech == original, plan.endpoint.matches(original) else { return }
        let transmitted = liveLink != nil
        // EOF is the synchronous input brake. Only this exact, local
        // command may preserve its context for one authenticated correction.
        if previousCommand?.original.previous == original {
            endFrames()
            inFlight = false
            watchdog?.cancel()
            directory?.awaitingDesktop = false
            resetSpeech()
            status = L("Listening")
        } else { cancelCurrent() }
        if transmitted {
            history.uncertain()
            answer = L("Interrupted. Some input may have been sent.")
        }
    }

    // An energy rise is only a brake. It never grants access or sends text.
    func voiceActivity() {
        guard active else { return }
        preparedLink.discard()
        preparation?.brake()
        // Include queued launches and local input, even with screen access off.
        localTask?.cancel()
        localID = UUID()
        stopLocalInput()
        if !nextIsFinal { next = nil }
        // An isolated sound should not hide a text-only response. For a
        // desktop session we must brake before the first word is recognized.
        if !desktopAllowed && !desktopPending && !desktopSharing && liveLink == nil && virtualFrame == nil { return }
        if hearUpdate() { return }
        if quickTurns && inFlight && (liveLink != nil || preparingFrame || virtualFrame != nil || desktopSharing || desktopPending) {
            change("")
        }
        guard controlDestination != nil || acp?.audio != nil, desktopAllowed else { return }
        if inFlight && (desktopSharing || desktopPending) {
            change("")
        }
        speechTarget = targetProvider?()
    }

    private func stopLocalInput() {
        control?.stop()
        if queuedLocal { next = nil; queuedLocal = false }
        if localInput {
            localID = UUID()
            localTask?.cancel()
            localInput = false
            status = L("Interrupted · Listening")
            answer = L("Interrupted. Some input may have been sent.")
            history.uncertain()
        }
    }

    func speechBegan() {
        stopLocalInput()
        if desktopAllowed, controlDestination != nil, speechTarget == nil { speechTarget = targetProvider?() }
        guard active, inFlight || lastPush || next != nil else { return }
        if hearUpdate() { return }
        // A short non-speech sound must not erase a streaming answer.
        // While control is armed, still interrupt at the first voice activity.
        if !desktopAllowed && !desktopPending && !answer.isEmpty && !lastPush { return }
        change("")
    }

    private func localCommand(_ text: String) -> SessionAction? {
        guard let command = SessionAction(text) else { return nil }
        if case .navigation = command, !quickTurns { return nil }
        return command
    }

    func change(_ text: String) {
        guard active else { return }
        heard = text
        if localInput || queuedLocal { stopLocalInput() }
        if hearUpdate() { return }
        let intent = VoiceIntent(text)
        if desktopAllowed, quickTurns, !inFlight, !revoking {
            preparation?.update(text)
        } else { preparation?.brake() }
        if (intent == .visual || intent == .indexedOnly || fastCommand(text)) && SessionAction(text) == nil {
            warmDiscovery()
            prepareLink()
        } else { cancelDiscovery() }
        if let session = controlDestination, let app = speechTarget,
           ready, desktopAllowed, !inFlight, !revoking, !demoOnly,
           intent != .textOnly, let command = localCommand(text) {
            let navigation = if case .navigation = command { true } else { false }
            control?.prepare(session, target: app, navigation: navigation)
        }
        localTask?.cancel()
        localID = UUID()
        cancelCurrent()
    }

    private func cancelCurrent() {
        resetSpeech()
        next = nil
        if inFlight && !interrupting {
            bindingScope = UUID()
            let preparing = preparingFrame || receiptTask != nil
            endFrames()
            if preparing {
                inFlight = false
                watchdog?.cancel()
                directory?.awaitingDesktop = false
                revokeOwned()
                status = L("Listening")
                return
            }
            interrupts += 1
            interrupting = true
            status = L("Interrupted · Listening")
            permitTask?.cancel()
            revokeOwned()
            if let message = codex?.interrupt() ?? claude?.interrupt() ?? acp?.interrupt() { write(message) }
            deadline(6, "未能确认旧任务已停止，本次会话已关闭。")
        } else if lastPush {
            lastPush = false
            interrupts += 1
            revokeOwned()
            push("interrupt", "")
        }
    }

    func stable(_ text: String) { stable(text, clip: nil) }

    func stable(_ raw: String, clip: Data?, final: Bool = false, newerActivity detected: Bool = false) {
        guard active else { return }
        if nextRevision != nil { next = nil }
        let prior = previousCommand
        previousCommand = nil
        var text = raw
        var revision: Revision?
        if final, fastEnabled, let endpoint = fastPlan?.endpoint, VoiceReceiver.valid(raw) {
            if !detected, let prior, let replacement = prior.original.replacement(raw, endpoint: endpoint) {
                text = replacement
                revision = Revision(raw: raw, previous: prior.original, work: prior.work)
            } else if endpoint.matches(raw), let context = VoiceCorrection(previous: raw) {
                previousCommand = (context, nil)
                // Superseded finals may only supply context, never a command.
                if detected { return }
            }
        }
        defer { speechTarget = nil }
        let canBind = quickTurns && controlDestination != nil && Self.canIndex(text, final: final)
        if !canBind { bindingScope = UUID() }
        guard VoiceReceiver.valid(text) else {
            stopLocalInput()
            cancelCurrent()
            status = L("Not sent. Use shorter phrases.")
            return
        }
        desktopMessage = ""
        checkConnection()
        guard active else { return }
        heard = text
        let continuous = final && quickTurns && controlDestination != nil && (codex != nil || claude != nil)
        let newerActivity = detected && continuous
        if detected && (!continuous || SessionAction(text) != nil || QuickLaunch.spoken(text) != nil) {
            // A superseded local command must neither execute nor become a model prompt.
            stopLocalInput()
            cancelCurrent()
            return
        }
        if controlDestination != nil, VoiceIntent(text) != .textOnly, localCommand(text) != nil {
            guard desktopAllowed else {
                stopLocalInput()
                cancelCurrent()
                answer = L("Desktop control is off.")
                status = L("Listening")
                return
            }
            if inFlight && !interrupting { cancelCurrent() }
            target = speechTarget ?? targetProvider?()
            queuedLocal = true
            next = text
            drain()
            return
        }
        stopLocalInput()
        if !demoOnly, let command = QuickLaunch.spoken(text) {
            if inFlight && !interrupting || lastPush { cancelCurrent() }
            next = nil
            runLocal(command)
            return
        }
        if followingSpeech && (!continuous || !hearUpdate()) { cancelCurrent() }
        if continuous && followingSpeech && inFlight && !interrupting {
            do { try speech.append(text, newerActivity: newerActivity) }
            catch { fail("本次连续语音过长，操作已停止。请核对结果。"); return }
            drainSpeech()
            return
        }
        if continuous && nextIsFinal, let previous = next {
            // No client request has been sent yet. Preserve a short burst in
            // order and let the client interpret updates as a single message.
            let combined = previous + "\n" + text
            guard combined.utf8.count <= 8192, combined.split(separator: "\n").count <= 8 else {
                fail("等待中的语音指令过多，已停止本次会话。"); return
            }
            next = combined
            nextIsFinal = true
            holdNext = newerActivity
            drain()
            return
        }
        // Never replay a request made while the system permission was missing.
        target = desktopAllowed || route?.usesMicAccess != true ? (speechTarget ?? targetProvider?()) : nil
        // A launch needs a stable foreground, not a window to capture. If the
        // mic still owns focus, bind only that launch to our own process.
        launchFocus = desktopAllowed && route?.usesMicAccess == true ? NSWorkspace.shared.frontmostApplication : nil
        next = text
        nextRevision = revision
        nextIsFinal = continuous
        holdNext = newerActivity
        nextCanBind = canBind && !newerActivity
        if route?.sendClips == true { nextClip = clip }
        drain()
    }

    private func runInput(_ command: SessionAction) {
        guard let session = controlDestination, let control, desktopAllowed,
              let target, target.isActive, !target.isTerminated, process?.isRunning == true else {
            stopLocalInput()
            answer = L("Display or target app changed. Stopped.")
            return
        }
        localID = UUID()
        let id = localID, generation = owner
        localInput = true
        status = L("Running. Stop or revise anytime.")
        answer = ""
        localTask = Task { [weak self] in
            guard let self, !Task.isCancelled, self.owner == generation, self.localID == id else { return }
            defer {
                if self.localID == id && self.owner == generation {
                    self.localInput = false
                    self.status = L("Listening")
                }
            }
            do {
                let count = try await control.execute(command, session: session, target: target)
                guard self.localID == id, self.owner == generation else { return }
                self.answer = L("Local input sent · %@. Check the result.", count)
                switch command {
                case .navigation: self.history.navigationIssued(count: count)
                case .type: self.history.issued(typing: true, count: count)
                default: self.history.issued(typing: false, count: count)
                }
            } catch {
                guard self.localID == id, self.owner == generation else { return }
                self.answer = error.localizedDescription
                self.history.uncertain()
            }
        }
    }

    private func runLocal(_ command: QuickLaunch) {
        localTask?.cancel()
        localID = UUID()
        let id = localID, generation = owner
        status = L("Opening app")
        answer = ""
        localTask = Task { [weak self] in
            guard let self else { return }
            do {
                try Task.checkCancellation()
                let name = try await self.launchApplication(command)
                guard self.owner == generation, self.localID == id, !Task.isCancelled else { return }
                self.answer = "已打开 " + name
                self.status = L("Listening")
            } catch {
                if self.owner == generation && self.localID == id && !Task.isCancelled {
                    self.status = L("Cannot open app")
                    self.answer = error.localizedDescription
                }
            }
        }
    }

    func setDesktopAllowed(_ enabled: Bool) {
        guard active, managed, !demoOnly else { return }
        if enabled {
            guard CGPreflightScreenCaptureAccess() else { desktopMessage = MacDesktop.screenHelp; return }
            guard AXIsProcessTrusted() else { desktopMessage = MacDesktop.inputHelp; return }
            desktopAllowed = true
            desktopMessage = ""
            // A click on our floating mic can make OpenSkydive frontmost.
            // Restore only our own focus, never pull the user back after a switch.
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid(),
               let previous = targetProvider?(), !previous.isHidden, !previous.isTerminated {
                _ = previous.activate()
            }
            checkConnection()
            warmDiscovery()
        } else {
            cancelDiscovery()
            stopLocalInput()
            speechTarget = nil
            target = nil
            launchFocus = nil
            history = LocalActionHistory()
            bindingScope = UUID()
            desktopAllowed = false
            grantedPeer = nil
            permitTask?.cancel()
            desktopMessage = ""
            if inFlight { cancelCurrent() }
            else {
                next = nil
                resetSpeech()
                revokeOwned()
            }
        }
    }

    private func serviceDesktop() {
        guard managed, !demoOnly, let process, process.isRunning, let directory else { return }
        let peers = directory.peers.filter { $0.voiceOwner == owner }
        guard peers.count == 1, let peer = peers.first, peer.connectionID != nil,
              VoiceProcess.ancestor(of: peer.pid, matching: { $0 == process.processIdentifier }) != nil else {
            desktopPending = false
            desktopSharing = false
            if grantedPeer != nil { setDesktopAllowed(false) }
            return
        }
        desktopPending = peer.desktopTicket != nil
        desktopSharing = peer.shared
        if let bound = grantedPeer, bound.connectionID != peer.connectionID || bound.pid != peer.pid ||
             bound.client != peer.client || peer.identity.requiresRenewal(from: bound.identity) {
            setDesktopAllowed(false)
            desktopMessage = "接收方已变化，请重新开麦。"
            return
        }
        guard let ticket = peer.desktopTicket, inFlight, receiptTask == nil, !interrupting, !revoking, lastDecision != ticket.id else { return }
        // A second grant could overwrite a pending or failed receipt. The
        // next spoken instruction closes the old scope before steering.
        if workScope != nil {
            lastDecision = ticket.id
            directory.revoke(peer)
            return
        }
        let launch = route?.usesMicAccess == true ? peer.desktopGoal.flatMap(QuickLaunch.spoken) : nil
        guard permitsDesktopTool, speech.allowsDesktop(peer.desktopRevision), peer.desktopRevision == nil || launch == nil else {
            lastDecision = ticket.id
            directory.revoke(peer)
            return
        }
        let destination = launch == nil ? target : launchFocus
        if route?.usesMicAccess == true && (!desktopAllowed || destination == nil) {
            lastDecision = ticket.id
            directory.revoke(peer)
            desktopMessage = desktopAllowed ? L("Display or target app changed. Stopped.") : L("Desktop control is off.")
            return
        }
        guard desktopAllowed else { return }
        lastDecision = ticket.id
        guard let target = destination, !target.isTerminated, !target.isHidden else {
            directory.revoke(peer)
            desktopMessage = "没有可操作的前台应用。切到目标后请再说一次。"
            return
        }
        let generation = owner
        grantedPeer = peer
        permitTask?.cancel()
        permitTask = Task { [weak self] in
            guard let self else { return }
            do {
                for _ in 0..<15 where !target.isActive {
                    try await Task.sleep(for: .milliseconds(20))
                }
                try Task.checkCancellation()
                guard self.owner == generation, self.desktopAllowed, self.inFlight, !self.interrupting,
                      self.receiptTask == nil, self.permitsDesktopTool, self.workScope == nil, self.lastDecision == ticket.id else { return }
                guard target.isActive, !target.isTerminated else {
                    throw AssistantError("前台应用已变化，本轮没有共享。")
                }
                guard self.speech.allowsDesktop(peer.desktopRevision) else { throw CancellationError() }
                if let scope = peer.liveDesktopScope, let connection = peer.connectionID {
                    guard self.liveLink?.open != true else { throw CancellationError() }
                    if let revision = peer.desktopRevision {
                        guard self.followingSpeech, self.speech.claimDesktop(revision) else { throw CancellationError() }
                    }
                    let link = try VoiceReceiver.connectLive(ticket, to: peer.pid)
                    self.liveLink = link
                    let work = UUID()
                    self.workScope = work
                    self.answer = ""
                    do {
                        try await link.write(LiveRequest(ticket: ticket.id, owner: generation, connection: connection,
                                                        pid: target.processIdentifier, updates: false, scope: scope, workScope: work))
                    } catch {
                        link.close()
                        if self.liveLink === link {
                            self.liveLink = nil
                            if !Task.isCancelled { self.workScope = nil }
                        }
                        throw error
                    }
                    return
                }
                try await VoiceReceiver.authorize(peer, owner: generation, target: target.processIdentifier, launch: launch, frames: self.acp?.audio?.stream)
            } catch {
                if self.owner == generation && self.inFlight && !self.interrupting && !Task.isCancelled {
                    directory.revoke(peer)
                    self.desktopMessage = error.localizedDescription
                }
            }
        }
    }

    private func drain() {
        guard ready, !inFlight, !revoking, !holdNext, let next else { return }
        let clip = nextClip, canBind = nextCanBind, continuous = nextIsFinal, revision = nextRevision
        self.next = nil
        if queuedLocal {
            queuedLocal = false
            if let command = localCommand(next) { runInput(command) }
            return
        }
        answer = ""
        if case .linked = route {
            submitted += 1
            lastPush = true
            push("instruction", next)
            return
        }
        resetSpeech()
        followingSpeech = continuous
        inFlight = true
        directory?.awaitingDesktop = managed
        status = L("Waiting for %@", route?.name ?? "Agent")
        deadline(135, "Agent 长时间未回应，已停止。")
        // Classify the user's words, never the local history or a model's
        // suggested task. The latest line is decisive in a held correction.
        let intent = VoiceIntent(next.split(separator: "\n").last.map(String.init) ?? next)
        permitsDesktopTool = intent.allowsDesktopTool
        let supported = quickTurns && (codex?.acceptsScreen == true || claude != nil)
        if let revision {
            // Never send an expanded, locally inferred command to a model.
            guard supported, desktopAllowed, canBind, revision.previous.isCurrent(),
                  let target, target.isActive, let directory else {
                cancelCurrent()
                answer = L("Display or target app changed. Stopped.")
                return
            }
            preparingSpeech = next
            prepareFrame(next, phrase: next, clip: nil, target: target, directory: directory,
                         indexOnly: false, revision: revision)
        } else if supported, let virtualFrame, !desktopAllowed {
            do { sendTurn(next, clip: clip, frame: try virtualFrame(), prepare: canBind) }
            catch { fail("Virtual screen failed.") }
        } else if supported, desktopAllowed, let target, target.isActive,
                  intent == .visual || (canBind && intent == .indexedOnly), let directory {
            preparingSpeech = continuous ? next : nil
            prepareFrame(next, phrase: canBind ? next : nil, clip: clip, target: target, directory: directory,
                         indexOnly: intent == .indexedOnly)
        } else {
            bindingScope = UUID()
            sendTurn(next, clip: clip, frame: nil)
        }
    }

    static func canIndex(_ text: String, final: Bool) -> Bool {
        guard final, VoiceBindings.accepts(text) else { return false }
        let intent = VoiceIntent(text)
        return intent == .visual || intent == .indexedOnly
    }

    static func needsScreen(_ text: String) -> Bool { VoiceIntent(text) == .visual }

    private func sendTurn(_ text: String, clip: Data?, frame: LiveFrame?, prepare: Bool = false) {
        guard inFlight, !interrupting else { return }
        preparingSpeech = nil
        preparedLink.discard()
        // Consume only when actually submitting to the same agent. A local
        // match, a cancelled preparation or a rejected frame consumes nothing.
        let prompt = history.consume() + (followingSpeech ? SpeechRevisions.prompt(for: text) : text)
        let input = frame.map { frame in
            let hint = prepare && !frame.controls.isEmpty ? (VoiceBindings.acceptsOption(text) ? """
            \nFor a named radio or tab with option_group, call select_option with just its ID in ids. In continue_ids include every ID in that option_group only if all are ordinary, enabled and uniquely named. Never bind sensitive or destructive controls. The index cannot act by itself.
            """ : """
            \nContinuous voice mode: perform the requested change and prepare a voice_strategy in ONE set_checked call.
            Put only the requested targets in ids, up to five with the same desired state. In voice_strategy, choose separately which ordinary uniquely named enabled checkboxes in this group may be checked or unchecked later under the current task's constraints. Include safe siblings. At most 16 distinct IDs total. Use an empty array to forbid a direction. Exclude sensitive, destructive or uncertain controls. Omit the strategy when unsafe. Never mix it with continue_ids.
            Example for reversible display filters A, B, C where C must remain enabled if checked: ids:["B"],checked:true,voice_strategy:{"check":["A","B","C"],"uncheck":["A","B"]}. Use actual IDs. Every later action requires a new explicit instruction and live checks.
            """) : ""
            return frame.context + hint + "\n" + prompt
        } ?? prompt
        guard let object = codex?.submit(input, pcm: clip, jpeg: frame?.jpeg)
                ?? claude?.submit(input, jpeg: frame?.jpeg) ?? acp?.submit(input), !object.isEmpty else {
            fail("Agent 未接收本轮指令。")
            return
        }
        submitted += 1
        sentClip = clip != nil && codex?.acceptsAudio == true
        write(object)
    }

    @discardableResult func updateFrame(_ frame: LiveFrame) -> Bool {
        guard quickTurns, inFlight, !interrupting, !preparingFrame,
              (desktopAllowed && liveLink?.open == true) || (!desktopAllowed && virtualFrame != nil),
              let message = codex?.steer("The screen changed. Discard the previous frame. " + frame.context, jpeg: frame.jpeg)
        else { return false }
        write(message)
        return true
    }

    private func endFrames() {
        receiptTask?.cancel()
        receiptTask = nil
        workScope = nil
        liveLink?.close()
        liveLink = nil
        frameTask?.cancel()
        frameTask = nil
        preparingSpeech = nil
        correctingSpeech = nil
        preparingFrame = false
    }

    private func prepareFrame(_ text: String, phrase: String?, clip: Data?, target app: NSRunningApplication, directory: AgentDirectory, indexOnly: Bool, revision: Revision? = nil) {
        let generation = owner
        correctingSpeech = revision?.raw
        preparingFrame = true
        frameTask = Task { [weak self] in
            guard let self else { return }
            @MainActor func current() -> Bool {
                !Task.isCancelled && self.owner == generation && self.inFlight && !self.interrupting &&
                self.desktopAllowed && self.target == app && app.isActive && !app.isHidden && !app.isTerminated &&
                CGPreflightScreenCaptureAccess() && AXIsProcessTrusted()
            }
            if let discovery { await discovery.value }
            if !directory.peers.contains(where: { $0.voiceOwner == generation && !$0.busy }) {
                await directory.refresh(scan: false)
            }
            guard current() else {
                if !Task.isCancelled && self.owner == generation { self.cancelCurrent() }
                return
            }
            let peers = directory.peers.filter { $0.voiceOwner == generation }
            guard peers.count == 1, let peer = peers.first, let token = peer.liveTicket, !peer.busy,
                  let id = peer.connectionID, let process, process.isRunning,
                  VoiceProcess.ancestor(of: peer.pid, matching: { $0 == process.processIdentifier }) != nil else {
                if revision != nil {
                    cancelCurrent()
                    answer = L("Display or target app changed. Stopped.")
                    return
                }
                preparingFrame = false
                bindingScope = UUID()
                sendTurn(text, clip: clip, frame: nil)
                return
            }
            if let prior = grantedPeer, prior.connectionID != id || prior.pid != peer.pid ||
                prior.client != peer.client || peer.identity.requiresRenewal(from: prior.identity) {
                self.setDesktopAllowed(false)
                return
            }
            do {
                let link = try preparedLink.take(peer: peer, app: app.processIdentifier)
                    ?? VoiceReceiver.connectLive(token, to: peer.pid)
                liveLink = link
                grantedPeer = peer
                let updates = codex != nil && !indexOnly
                let follow = phrase != nil
                let work = UUID()
                workScope = work
                let scope = self.bindingScope
                let hint = phrase.flatMap { self.preparation?.take($0) }
                if let prior = previousCommand, prior.original.previous == phrase {
                    previousCommand = (prior.original, work)
                }
                try await link.submit(LiveRequest(ticket: token.id, owner: generation, connection: id,
                                                 pid: app.processIdentifier, updates: updates,
                                                 scope: follow ? scope : nil, phrase: phrase, workScope: work, indexOnly: indexOnly,
                                                 preparedID: hint, correction: revision?.raw, priorWork: revision?.work,
                                                 unsentPrior: revision?.work == nil ? revision?.previous.previous : nil))
                let frame = try await link.read(LiveFrame.self, timeout: .seconds(6))
                guard current(), self.bindingScope == scope else { throw CancellationError() }
                if indexOnly, frame.noLocalMatch == true, frame.jpeg.isEmpty, frame.controls.isEmpty,
                   frame.verifiedState == nil {
                    endFrames()
                    bindingScope = UUID()
                    sendTurn(text, clip: clip, frame: nil)
                    return
                }
                guard link.open else { throw CancellationError() }
                if let checked = frame.verifiedState {
                    guard let phrase, frame.jpeg.isEmpty, frame.controls.isEmpty else { throw CancellationError() }
                    // No new model turn. Never resend a local input on a lost acknowledgement.
                    guard let before = frame.observedBefore else { throw CancellationError() }
                    if let restored = frame.restoredPhrase {
                        guard let revision,
                              let old = VoiceBindings.spokenTargets(revision.previous.previous, checked: checked),
                              old == VoiceBindings.spokenTargets(restored, checked: !checked), old.count == 1
                        else { throw CancellationError() }
                        try self.history.record(phrase: restored, before: [checked], checked: !checked)
                    }
                    try self.history.record(phrase: phrase, before: before, checked: checked)
                    self.answer = "✓ " + (frame.restoredPhrase.map { $0 + "，" } ?? "") + phrase
                    self.status = L("Listening")
                    self.watchdog?.cancel()
                    self.directory?.awaitingDesktop = false
                    self.inFlight = false
                    self.resetSpeech()
                    self.endFrames()
                    self.revokeOwned()
                    return
                }
                guard revision == nil, !indexOnly, !frame.jpeg.isEmpty, frame.jpeg.count <= 2_097_152 else { throw CancellationError() }
                preparingFrame = false
                desktopSharing = true
                preparationExpiry?.cancel()
                fastPlan = nil
                preparation = nil
                if follow, let hints = frame.preparationHints, !hints.isEmpty {
                    preparation = VoicePreparation(hints)
                    preparationExpiry = Task { [weak self] in
                        do { try await Task.sleep(for: VoiceBindings.lifetime) } catch { return }
                        guard self?.bindingScope == scope else { return }
                        self?.preparation = nil
                    }
                }
                sendTurn(text, clip: clip, frame: frame, prepare: follow)
                // Claude gets fresh images as tool results. Do not enqueue a
                // second uncorrelated Claude user turn while an action runs.
                let expires = ContinuousClock.now + VoiceBindings.lifetime
                while updates || follow {
                    guard let newer = try? await link.read(LiveFrame.self, timeout: .seconds(28)),
                          current(), link.open, newer.id != frame.id, self.bindingScope == scope,
                          self.workScope == work else { return }
                    if let endpoint = newer.strategyEndpoint {
                        guard follow, newer.jpeg.isEmpty, newer.controls.isEmpty, ContinuousClock.now < expires else { return }
                        self.fastPlan = (newer.id, endpoint, app.processIdentifier, expires)
                        continue
                    }
                    guard updates, !newer.jpeg.isEmpty else { return }
                    _ = updateFrame(newer)
                }
            } catch {
                guard !Task.isCancelled, self.owner == generation else { return }
                self.cancelCurrent()
                if revision != nil {
                    self.history.uncertain()
                    self.answer = L("Interrupted. Some input may have been sent.")
                }
                self.desktopMessage = L("Display or target app changed. Stopped.")
            }
        }
    }

    private func push(_ kind: String, _ text: String) {
        guard case .linked(let peer) = route, let ticket = peer.pushTicket else { return }
        events += 1
        guard let data = try? JSONSerialization.data(withJSONObject: ["kind":kind, "sequence":events, "text":text]) else { return }
        let message = String(decoding: data, as: UTF8.self)
        let previous = outbound, generation = owner
        outbound = Task { [weak self] in
            await previous?.value
            guard !Task.isCancelled, let self, self.active, self.owner == generation else { return }
            do {
                try await VoiceReceiver.deliver(message, to: peer, push: ticket)
                if !Task.isCancelled && kind == "instruction" { self.status = L("Sent · Listening") }
            } catch { if !Task.isCancelled { self.fail(error.localizedDescription) } }
        }
    }

    private func matchesCurrent(_ peer: AgentPeer) -> Bool {
        guard peer.connectionID != nil, peer.pushTicket != nil, let directory else { return false }
        return directory.peers.contains {
            $0.connectionID == peer.connectionID && $0.pid == peer.pid && $0.pushTicket == peer.pushTicket
                && $0.client == peer.client && !$0.identity.requiresRenewal(from: peer.identity)
        }
    }

    func checkConnection() {
        if desktopAllowed, route?.usesMicAccess == true {
            if !CGPreflightScreenCaptureAccess() {
                setDesktopAllowed(false)
                desktopMessage = MacDesktop.screenHelp
            } else if !AXIsProcessTrusted() {
                setDesktopAllowed(false)
                desktopMessage = MacDesktop.inputHelp
            }
        }
        serviceDesktop()
        if case .linked(let peer) = route, !matchesCurrent(peer) {
            fail("连接、模型或计费已变化，麦克风已关闭。请重新选择 Agent。")
        }
    }

    private func revokeOwned() {
        guard let route, let directory else { return }
        if case .linked(let source) = route {
            if let peer = directory.busy.first(where: {
                $0.connectionID == source.connectionID && $0.pid == source.pid
            }) { directory.revoke(peer) }
            return
        }
        // A tool may have started after the last UI poll. Read the actual
        // request ID and revoke only this microphone's bridge. Keep a
        // replacement queued until the old request is no longer active.
        guard !revoking else { return }
        revoking = true
        let generation = owner
        let known = directory.peers.filter { $0.voiceOwner == generation }.map(\.pid)
        let pids = Set(known + AgentDirectory.bridgePIDs())
        Task { [weak self] in
            let confirmed = await Task.detached(priority: .userInitiated) {
                await withTaskGroup(of: Bool.self) { group in
                    for pid in pids {
                        group.addTask {
                            guard let peer = AgentDirectory.request(pid) else { return !known.contains(pid) }
                            guard peer.voiceOwner == generation, peer.busy else { return true }
                            guard var current = AgentDirectory.request(pid, revoke: peer.id) else { return false }
                            if !current.busy { return true }
                            // The cancellation receipt can precede the last
                            // device callback. Wait for this writer to exit
                            // without revoking a replacement request.
                            let deadline = ContinuousClock.now + .seconds(2)
                            while current.busy, current.desktopOutcome?.state == .cancelled,
                                  current.id == peer.id, current.voiceOwner == generation,
                                  ContinuousClock.now < deadline {
                                do { try await Task.sleep(for: .milliseconds(12)) } catch { return false }
                                guard let next = AgentDirectory.request(pid) else { return false }
                                current = next
                            }
                            return current.voiceOwner == generation && current.connectionID == peer.connectionID &&
                                current.id == peer.id && !current.busy
                        }
                    }
                    var ok = true
                    for await result in group { if !result { ok = false } }
                    return ok
                }
            }.value
            guard let self, self.owner == generation else { return }
            self.revoking = false
            if !confirmed { self.fail("无法确认旧操作已停止，语音连接已关闭。"); return }
            self.drainSpeech()
            self.drain()
        }
    }

    func stop() {
        resetSpeech()
        endFrames()
        cancelDiscovery()
        virtualFrame = nil
        quickTurns = false
        stopLocalInput()
        speechTarget = nil
        history = LocalActionHistory()
        permitsDesktopTool = false
        permitTask?.cancel()
        localTask?.cancel()
        desktopAllowed = false
        desktopPending = false
        desktopSharing = false
        desktopMessage = ""
        grantedPeer = nil
        target = nil
        launchFocus = nil
        lastDecision = nil
        directory?.awaitingDesktop = false
        revokeOwned()
        outbound?.cancel()
        if case .linked(let peer) = route, let ticket = peer.pushTicket {
            Task { try? await VoiceReceiver.deliver(#"{"kind":"stop","text":""}"#, to: peer, push: ticket) }
        }
        owner = UUID()
        bindingScope = UUID()
        route = nil
        watchdog?.cancel(); reader?.cancel()
        watchdog = nil; reader = nil; outbound = nil
        let old = process, handle = input, dir = folder
        process = nil; input = nil; folder = nil
        try? handle?.close()
        if let old, old.isRunning { old.terminate() }
        Task.detached {
            if let old { old.waitUntilExit() }
            if let dir { _ = rmdir(dir.path) }
        }
        ready = false; inFlight = false; interrupting = false; lastPush = false; revoking = false
        sentClip = false
        next = nil; claude = nil; codex = nil; acp = nil
    }
    private func fail(_ error: String) {
        stop()
        onFailure?(error)
    }
}
