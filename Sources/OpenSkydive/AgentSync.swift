import AppKit
import AssistantCore
import Observation

// Only the grant nonce and outcome cross the local directory. No control
// labels, action parameters, frame IDs or receipt text are published here.
struct DesktopOutcome: Codable, Sendable, Equatable {
    enum State: String, Codable, Sendable { case idle, pending, issued, verified, failed, cancelled }
    let scope: UUID
    let state: State
    // Random receipt ID only. The strategy stays on the private socket.
    var strategyID: UUID? = nil
}

// One accepted MCP action at a time. A new synchronous action must hide
// any older job's success before it can suspend or fail during validation.
struct DesktopActionReceipt {
    private var token: UUID?
    private var result: DesktopOutcome.State = .idle

    mutating func begin() -> UUID {
        let id = UUID()
        token = id
        result = .pending
        return id
    }

    mutating func finish(_ id: UUID, state: DesktopOutcome.State) {
        guard token == id, result == .pending else { return }
        result = state
        token = nil
    }

    func state(job: DesktopOutcome.State?) -> DesktopOutcome.State {
        // A queued job survives its submitting RPC. An unverified job cannot
        // be overwritten by a later successful call.
        if let job, job != .verified { return job }
        if result == .idle, let job { return job }
        return result
    }
}

struct AgentPeer: Codable, Sendable, Equatable, Identifiable {
    let pid: Int32
    // id changes on each permission request. The connection survives a stop.
    let id: UUID
    // Older running bridges report only the PID. Never display the changing
    // permission request ID as if it identified a chat or a connection.
    let connectionID: UUID?
    var connectionKey: String { connectionID?.uuidString ?? "pid-\(pid)" }
    var code: String { connectionID.map { "#" + String($0.uuidString.prefix(8)) } ?? L("Legacy PID %@", pid) }
    let client: String
    let identity: AgentIdentity
    let phase: String
    let busy: Bool
    let shared: Bool
    let control: Bool
    let activity: String
    let seconds: Int
    var voiceTicket: VoiceTicket? = nil
    var supportsVoice: Bool? = nil
    var pushTicket: VoiceTicket? = nil
    var voiceOwner: UUID? = nil
    var desktopTicket: VoiceTicket? = nil
    var desktopRevision: UUID? = nil
    var liveTicket: VoiceTicket? = nil
    var desktopGoal: String? = nil
    var desktopOutcome: DesktopOutcome? = nil

    func outcome(for grant: UUID, owner: UUID, from original: AgentPeer) -> DesktopOutcome.State? {
        guard let connectionID, connectionID == original.connectionID, voiceOwner == owner,
              pid == original.pid, client == original.client, !identity.requiresRenewal(from: original.identity),
              desktopOutcome?.scope == grant else { return nil }
        return desktopOutcome?.state
    }

    // A quick bridge holds the initial desktop grant open too. Its first
    // request predates any speech update, so bind that grant to the request ID.
    static func liveDesktopScope(request: UUID, revision: UUID?, live: Bool, goal: String) -> UUID? {
        guard live, QuickLaunch.spoken(goal) == nil else { return nil }
        return revision ?? request
    }

    var liveDesktopScope: UUID? {
        guard desktopTicket != nil, let desktopGoal else { return nil }
        return Self.liveDesktopScope(request: id, revision: desktopRevision, live: liveTicket != nil, goal: desktopGoal)
    }

    var name: String { InstalledAgent.display(client) }
    // Existing bridges send these stable status values. Translate only for display.
    static func localizedStatus(_ status: String) -> String {
        switch status {
        case "已连接": L("Connected")
        case "待授权": L("Permission needed")
        case "等待语音": L("Waiting")
        case "请求打开应用": L("Open app request")
        case "仅共享": L("Sharing only")
        case "点击和打字": L("Click and type")
        case "仅点击": L("Click only")
        case "仅打字": L("Type only")
        case "禁止输入": L("Input blocked")
        case "等待浮窗文字": L("Awaiting text")
        case "已停止": L("Stopped")
        default: status
        }
    }

    var detail: String {
        let model = (identity.model ?? "模型未报告") + (identity.effort.map { " / " + $0 } ?? "")
        return [model, identity.billing.label, identity.usage].joined(separator: "  ·  ")
    }
}

struct InstalledAgent: Sendable, Identifiable, Equatable {
    let name: String
    let executable: String
    let company: String
    var liveMedia = false
    var sendClips = false
    var id: String { name }
    static let other = InstalledAgent(name: "其他 Agent", executable: "", company: "MCP · stdio")
    static let known = [
        InstalledAgent(name: "Codex", executable: "codex", company: "OpenAI"),
        InstalledAgent(name: "Claude Code", executable: "claude", company: "Anthropic"),
        InstalledAgent(name: "Gemini CLI", executable: "gemini", company: "Google"),
        InstalledAgent(name: "Cursor Agent", executable: "cursor-agent", company: "Cursor"),
        InstalledAgent(name: "OpenCode", executable: "opencode", company: "OpenCode")
    ]
    static func display(_ client: String) -> String {
        let lower = client.lowercased()
        for (prefix, label) in [("claude", "Claude Code"),("codex", "Codex"),("gemini", "Gemini CLI"),
                                ("cursor","Cursor Agent"),("opencode","OpenCode")] where lower.hasPrefix(prefix) {
            return label
        }
        return client.isEmpty ? "MCP Agent" : client
    }
    static func scan() -> [Self] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let dirs = ["\(home)/.local/bin","\(home)/.opencode/bin","/opt/homebrew/bin","/usr/local/bin"]
            + (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        return known.filter { item in
            if item.executable == "codex", CodexPlanner.installed != nil { return true }
            return dirs.contains { $0.hasPrefix("/") && fm.isExecutableFile(atPath: $0 + "/" + item.executable) }
        }
    }
}

/// Session-scoped metadata channel. The only mutation is revocation. No path
/// on this channel can grant, capture, execute or carry a task or a credential.
@MainActor final class AgentPublisher {
    private var port: CFMessagePort?
    private let read: @MainActor () -> AgentPeer?
    private let revoke: @MainActor () -> Void
    init(read: @escaping @MainActor () -> AgentPeer?, revoke: @escaping @MainActor () -> Void) {
        self.read = read
        self.revoke = revoke
    }
    nonisolated static func address(_ pid: Int32) -> CFString {
        "org.openskydive.peer.\(getuid()).\(pid)" as CFString
    }
    func start() {
        var context = CFMessagePortContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        port = CFMessagePortCreateLocal(nil, Self.address(getpid()), { _, command, payload, pointer in
            guard let pointer else { return nil }
            let owner = Unmanaged<AgentPublisher>.fromOpaque(pointer).takeUnretainedValue()
            let request = payload as Data?
            let bytes: Data? = MainActor.assumeIsolated {
                guard let peer = owner.read() else { return nil }
                if command == 2, request == Data(peer.id.uuidString.utf8) { owner.revoke() }
                return try? JSONEncoder().encode(owner.read())
            }
            guard let bytes else { return nil }
            return Unmanaged.passRetained(bytes as CFData)
        }, &context, nil)
        if let port { CFMessagePortSetDispatchQueue(port, .main) }
    }
    func close() {
        if let port { CFMessagePortInvalidate(port) }
        port = nil
    }
}

@MainActor @Observable final class AgentDirectory {
    let claude = ClaudeConnection()
    var showConnections = UUID()
    private(set) var pinned: String?
    var targets: [InstalledAgent] {
        installed + InstalledAgent.known.filter { !installed.contains($0) } + [.other]
    }
    private(set) var peers: [AgentPeer] = []
    private(set) var installed = InstalledAgent.scan()
    private(set) var failure = ""
    private(set) var refreshing = false
    @ObservationIgnored private var polling: Task<Void,Never>?
    @ObservationIgnored private var sequence = 0
    @ObservationIgnored var awaitingDesktop = false
    // One busy connection takes priority over a pinned idle one.
    var focus: AgentPeer? {
        let candidates = busy.isEmpty ? peers : busy
        return candidates.first { $0.connectionKey == pinned } ?? candidates.first
    }

    func pin(_ peer: AgentPeer) { pinned = peer.connectionKey }
    func sync(_ connections: [AgentPeer]) {
        peers = connections.sorted {
            if $0.busy != $1.busy { return $0.busy }
            if $0.shared != $1.shared { return $0.shared }
            return $0.pid > $1.pid
        }
        if !peers.contains(where: { $0.connectionKey == pinned }) { pinned = nil }
    }
    var busy: [AgentPeer] { peers.filter(\.busy) }

    func start() {
        guard polling == nil else { return }
        polling = Task { [weak self] in
            var count = 0
            while !Task.isCancelled {
                guard self != nil else { return }
                await self?.refresh(scan: count % 15 == 0)
                count += 1
                try? await Task.sleep(for: .milliseconds(self?.awaitingDesktop == true ? 160 : 800))
            }
        }
    }

    func stop() { polling?.cancel(); polling = nil }

    nonisolated static func request(_ pid: Int32, revoke: UUID? = nil) -> AgentPeer? {
        guard let port = CFMessagePortCreateRemote(nil, AgentPublisher.address(pid)) else { return nil }
        var reply: Unmanaged<CFData>?
        let payload = revoke.map { Data($0.uuidString.utf8) } ?? Data()
        let status = CFMessagePortSendRequest(port, revoke == nil ? 1 : 2, payload as CFData,
                                              0.18, 0.35, CFRunLoopMode.defaultMode.rawValue, &reply)
        guard status == kCFMessagePortSuccess, let response = reply?.takeRetainedValue() as Data?,
              response.count < 8192, let peer = try? JSONDecoder().decode(AgentPeer.self, from: response),
              peer.pid == pid else { return nil }
        return peer
    }

    static func bridgePIDs() -> [Int32] {
        let here = Bundle.main.executableURL?.resolvingSymlinksInPath()
        return NSWorkspace.shared.runningApplications.compactMap { app -> Int32? in
            guard app.processIdentifier != getpid(), app.bundleIdentifier == Bundle.main.bundleIdentifier,
                  app.executableURL?.resolvingSymlinksInPath() == here else { return nil }
            return app.processIdentifier
        }
    }

    func refresh(scan: Bool = true) async {
        sequence += 1
        let version = sequence
        if scan { refreshing = true }
        let pids = Self.bridgePIDs()
        let result = await Task.detached {
            (pids.compactMap { Self.request($0) }, scan ? InstalledAgent.scan() : nil)
        }.value
        if scan { refreshing = false }
        guard version == sequence else { return }
        sync(result.0)
        if let list = result.1 { installed = list }
    }

    func revokeOnExit() {
        // Always use the exact request IDs shown in this UI. A newly opened
        // session must never inherit a delayed stop for a previous session.
        for peer in busy { _ = Self.request(peer.pid, revoke: peer.id) }
    }

    func revoke(_ peer: AgentPeer) {
        failure = ""
        Task {
            let answer = await Task.detached(priority: .userInitiated) { Self.request(peer.pid, revoke: peer.id) }.value
            if answer?.busy != false { failure = "未确认撤销，请在对应的 Agent 窗口点结束会话。" }
            await refresh(scan: false)
        }
    }
}

enum MCPSetup {
    static var executable: String { Bundle.main.executableURL?.path ?? CommandLine.arguments[0] }
    static let verify = "请调用 OpenSkydive 的 opensky_status，只返回连接编号和授权状态。"
    static func configuration(for path: String, client: String = "") throws -> String {
        let server: [String: Any] = ["command": path, "args": ["--mcp"]]
        let config: [String: Any]
        switch client {
        case "codex":
            let literal = try JSONSerialization.data(withJSONObject: path, options: [.fragmentsAllowed, .withoutEscapingSlashes])
            return """
            [mcp_servers.openskydive]
            command = \(String(decoding: literal, as: UTF8.self))
            args = ["--mcp"]
            tool_timeout_sec = 60
            """
        case "opencode":
            config = ["mcp": ["openskydive": ["type": "local", "command": [path, "--mcp"]]]]
        default:
            config = ["mcpServers": ["openskydive": server]]
        }
        let data = try JSONSerialization.data(withJSONObject: config, options: [.sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    static func addCommand(for path: String) -> String {
        let quoted = "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return "claude mcp add --scope user --transport stdio openskydive -- " + quoted + " --mcp"
    }

}

extension InstalledAgent {
    var destination: String {
        switch executable {
        case "codex": "Codex 的 config.toml"
        case "claude": "项目根目录的 .mcp.json"
        case "gemini": "Gemini CLI 的 settings.json"
        case "cursor-agent": "Cursor 的 mcp.json"
        case "opencode": "OpenCode 的 opencode.json"
        default: "客户端的本地 MCP 配置"
        }
    }
}

/// A Terminal launch can only display instructions. AgentDirectory is the
/// sole source of connection state, including for simultaneous CC processes.
@MainActor @Observable final class ClaudeConnection {
    private(set) var message = ""
    private(set) var opening = false

    func open() {
        guard !opening else { return }
        guard let script = Bundle.main.url(forResource: "Claude", withExtension: "command"),
              FileManager.default.isExecutableFile(atPath: script.path),
              let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            message = "无法打开终端，请使用完整应用或复制接入命令。"
            return
        }
        opening = true
        message = ""
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open([script], withApplicationAt: terminal, configuration: config) { [weak self] _, failure in
            let failed = failure != nil
            Task { @MainActor in
                self?.opening = false
                self?.message = failed ? "终端未能打开。可改用项目配置。" : "请在终端继续。若显示「进程已完成」，该次启动已结束。"
            }
        }
    }
}
