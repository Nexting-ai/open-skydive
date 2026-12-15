import Foundation
import AssistantCore

/// Private child, no capture or input. The test asks for access and revokes
/// the pending request via the same channel used by the floating bar.
@main struct SyncCheck {
    /// Independent stdio clients only. No model, window or task is started.
    @MainActor static func checkConnections() throws {
        let directory = AgentDirectory()
        var children: [(Process, Pipe)] = []
        var peers: [AgentPeer] = []
        defer {
            for (child, input) in children where child.isRunning {
                try? input.fileHandleForWriting.close()
                child.terminate()
            }
        }
        for client in ["codex-cli", "claude-code", "codex-cli", "gemini-cli", "cursor", "opencode", "custom"] {
            let child = Process(), input = Pipe(), output = Pipe()
            child.executableURL = URL(fileURLWithPath: ".build/OpenSkydive.app/Contents/MacOS/OpenSkydive")
            child.arguments = ["--mcp"]
            child.standardInput = input
            child.standardOutput = output
            try child.run()
            children.append((child, input))
            let pid = child.processIdentifier
            func send(_ line: String) throws {
                try input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))
            }
            func receive() throws -> String {
                var fd = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
                guard poll(&fd, 1, 5000) > 0 else { throw AssistantError("MCP response timeout") }
                return String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
            }
            try send(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"\#(client)"},"protocolVersion":"2025-11-25"}}"#)
            let initial = try receive()
            precondition(initial.contains("serverInfo") && AgentDirectory.request(pid) == nil)
            try send(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
            let status = #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"opensky_status"}}"#
            try send(status)
            let reply = try receive()
            guard let peer = AgentDirectory.request(pid), peer.connectionID != nil, reply.contains(peer.code),
                  reply.contains("idle"), !peer.busy, !peer.shared, !peer.control else {
                throw AssistantError("Missing connection or mismatched status")
            }
            try send(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"opensky_stop"}}"#)
            let stopped = try receive()
            precondition(stopped.contains("stopped"))
            try send(status)
            let current = try receive()
            precondition(current.contains(peer.code))
            peers.append(peer)
        }
        precondition(peers.map(\.name) == ["Codex","Claude Code","Codex","Gemini CLI","Cursor Agent","OpenCode","custom"])
        precondition(Set(peers.map(\.code)).count == peers.count)
        directory.sync(peers)
        directory.pin(peers[0])
        directory.sync(peers.reversed())
        precondition(directory.focus?.code == peers.first?.code)
        for (child, input) in children {
            try input.fileHandleForWriting.close()
            let deadline = ContinuousClock.now + .seconds(3)
            while child.isRunning && ContinuousClock.now < deadline { Thread.sleep(forTimeInterval: 0.05) }
            precondition(!child.isRunning && AgentDirectory.request(child.processIdentifier) == nil)
            directory.sync(peers.compactMap { AgentDirectory.request($0.pid) })
            precondition(directory.pinned == nil)
        }
        precondition(directory.focus == nil)
        print("Passed: seven simultaneous MCP connections, handshake, distinct IDs, status, stop, focus and disconnect.")
    }

    @MainActor static func main() throws {
        try checkConnections()
        if CommandLine.arguments.contains("--connections-only") { return }
        let executable = URL(fileURLWithPath: ".build/OpenSkydive.app/Contents/MacOS/OpenSkydive")
        let child = Process()
        child.executableURL = executable
        child.arguments = ["--mcp"]
        let input = Pipe()
        let output = Pipe()
        child.standardInput = input
        child.standardOutput = output
        try child.run()
        defer { if child.isRunning { child.terminate() } }
        let pid = child.processIdentifier
        func send(_ line: String) throws {
            try input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))
        }
        func wait(_ predicate: (AgentPeer) -> Bool) throws -> AgentPeer {
            let deadline = ContinuousClock.now + .seconds(5)
            while child.isRunning && ContinuousClock.now < deadline {
                if let peer = AgentDirectory.request(pid), predicate(peer) { return peer }
                Thread.sleep(forTimeInterval: 0.06)
            }
            throw AssistantError("No matching Agent state before deadline.")
        }
        try send(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","clientInfo":{"name":"claude-code","version":"fixture"}}}"#)
        try send(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
        let connected = try wait { $0.name == "Claude Code" && !$0.busy && $0.identity.billing == .unknown }
        try send(#"{"jsonrpc":"2.0","method":"notifications/opensky/context","params":{"model":"Sonnet","effort":"high","billing":"subscription","inputTokens":700,"outputTokens":51}}"#)
        _ = try wait { $0.identity.usage == "751 tokens" && $0.identity.billing == .subscription }
        try send(#"{"jsonrpc":"2.0","method":"notifications/opensky/context","params":{"model":"Opus","billing":"api"}}"#)
        _ = try wait { $0.identity.model == "Opus" && $0.identity.input == nil && $0.identity.billing == .api }
        try send(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"opensky_start","arguments":{"task":"同步演练 · 不共享画面，不操作电脑","mode":"control"}}}"#)
        let pending = try wait { $0.busy && !$0.shared && !$0.control }
        guard pending.connectionID == connected.connectionID, pending.id != connected.id,
              AgentDirectory.request(pid, revoke: connected.id)?.busy == true,
              AgentDirectory.request(pid, revoke: pending.id)?.busy == false else {
            throw AssistantError("Unexpected result for expired or active revoke ID.")
        }
        try send(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"opensky_start","arguments":{"task":"打开用户的浏览器","mode":"control"}}}"#)
        let launch = try wait { $0.busy && $0.phase == "请求打开应用" }
        guard !launch.shared, !launch.control, launch.id != pending.id,
              AgentDirectory.request(pid, revoke: launch.id)?.busy == false else {
            throw AssistantError("Local app launch acquired desktop access or could not be cancelled.")
        }
        try input.fileHandleForWriting.close()
        let deadline = ContinuousClock.now + .seconds(4)
        while child.isRunning && ContinuousClock.now < deadline { Thread.sleep(forTimeInterval: 0.05) }
        guard !child.isRunning && AgentDirectory.request(pid) == nil else { throw AssistantError("Client did not disconnect.") }
        print("Sync passed: connect, context change, usage reset, deny stale revoke, cancel via bar channel, EOF.")
    }
}
