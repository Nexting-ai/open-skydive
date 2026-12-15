import Foundation

/// A native session on this computer. Neither a project nor a connected MCP
/// process identifies a conversation. Never use a title as a routing key.
public struct LocalSession: Equatable, Identifiable, Sendable {
    public enum Engine: String, Sendable {
        case codex, cc
        public var executable: String { self == .cc ? "claude" : "codex" }
        public init?(executable: String) {
            switch executable {
            case "codex": self = .codex
            case "claude": self = .cc
            default: return nil
            }
        }
    }

    public let engine: Engine
    public let sessionID: UUID
    public var id: String { engine.rawValue + ":" + sessionID.uuidString.lowercased() }
    public let title: String
    public let project: String
    public let modified: Date
    public var code: String { String(sessionID.uuidString.suffix(8)) }
    fileprivate let file: URL
    fileprivate let stamp: Stamp

    fileprivate struct Stamp: Equatable, Sendable {
        let modified: Date
        let size: Int
        let inode: UInt64

        init?(_ file: URL) {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
                  attrs[.type] as? FileAttributeType == .typeRegular,
                  let modified = attrs[.modificationDate] as? Date,
                  let size = attrs[.size] as? Int, size > 0,
                  let inode = attrs[.systemFileNumber] as? UInt64 else { return nil }
            self.modified = modified
            self.size = size
            self.inode = inode
        }
    }

    /// Recheck on microphone start. A turn elsewhere invalidates the selection.
    public func validate(for executable: String, catalog: SessionCatalog = .local) throws {
        guard executable == engine.executable, catalog.owns(file, engine: engine),
              Stamp(file) == stamp, FileManager.default.fileExists(atPath: project) else {
            throw AssistantError("原会话或项目已变化，请刷新列表并重新选择。")
        }
    }
}

public struct SessionCatalog: Sendable {
    public static var local: SessionCatalog {
        let env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser
        func root(_ name: String, _ fallback: String) -> URL {
            if let path = env[name], path.hasPrefix("/") { return URL(fileURLWithPath: path) }
            return home.appendingPathComponent(fallback)
        }
        return SessionCatalog(codex: root("CODEX_HOME", ".codex"), claude: root("CLAUDE_CONFIG_DIR", ".claude"))
    }

    private let codex: URL
    private let claude: URL
    public init(codex: URL, claude: URL) {
        self.codex = codex.appendingPathComponent("sessions").resolvingSymlinksInPath()
        self.claude = claude.appendingPathComponent("projects").resolvingSymlinksInPath()
    }

    fileprivate func owns(_ file: URL, engine: LocalSession.Engine) -> Bool {
        let base = engine == .cc ? claude : codex
        // Foundation may spell /var as /private/var on enumeration.
        // Rebuild the exact relative path and reject links at every level.
        let components = file.pathComponents.suffix(engine == .cc ? 2 : 4)
        var candidate = base
        for component in components {
            candidate.appendPathComponent(component)
            guard (try? candidate.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { return false }
        }
        return candidate.resolvingSymlinksInPath().path == file.resolvingSymlinksInPath().path
    }

    /// On demand only. Inspect top-level Claude sessions and dated Codex
    /// rollouts. Read bounded excerpts, never model reasoning or tool output.
    public func recent(_ engine: LocalSession.Engine, matching requested: UUID? = nil) throws -> [LocalSession] {
        let fm = FileManager.default
        let root = engine == .cc ? claude : codex
        guard fm.fileExists(atPath: root.path) else { return [] }
        var folders = [root]
        for _ in 0..<(engine == .cc ? 1 : 3) {
            var nested: [URL] = []
            for dir in folders {
                try Task.checkCancellation()
                for entry in try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: .skipsHiddenFiles) {
                    let flags = try entry.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                    guard flags.isDirectory == true, flags.isSymbolicLink != true,
                          engine == .cc || entry.lastPathComponent.allSatisfy(\.isNumber) else { continue }
                    nested.append(entry)
                }
            }
            folders = nested
        }
        var files: [UUID: (URL, LocalSession.Stamp)] = [:]
        var duplicates = Set<UUID>()
        for dir in folders {
            try Task.checkCancellation()
            for file in try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) where file.pathExtension == "jsonl" {
                let name = file.deletingPathExtension().lastPathComponent
                guard engine == .cc ? name.count == 36 : name.hasPrefix("rollout-"),
                      let key = UUID(uuidString: String(name.suffix(36))),
                      requested == nil || requested == key, let stamp = LocalSession.Stamp(file) else { continue }
                if files.updateValue((file, stamp), forKey: key) != nil { duplicates.insert(key) }
            }
        }
        let titles = engine == .codex ? codexTitles(for: Set(files.keys)) : [:]
        var rows: [LocalSession] = []
        for (key, (file, stamp)) in files.sorted(by: { $0.value.1.modified > $1.value.1.modified }) {
            try Task.checkCancellation()
            guard !duplicates.contains(key), owns(file, engine: engine),
                  let row = try? read(file, engine: engine, key: key, stamp: stamp, name: titles[key]) else { continue }
            rows.append(row)
            if rows.count == 60 { break }
        }
        return rows
    }

    private typealias Object = [String: Any]
    // Prefer the same renamed thread title shown in the Codex sidebar.
    // A stale index entry can label an existing row but never creates one.
    private func codexTitles(for keys: Set<UUID>) -> [UUID: String] {
        let index = codex.deletingLastPathComponent().appendingPathComponent("session_index.jsonl")
        guard !keys.isEmpty, let stamp = LocalSession.Stamp(index),
              let input = try? FileHandle(forReadingFrom: index) else { return [:] }
        defer { try? input.close() }
        let budget = 2 * 1024 * 1024
        let offset = max(0, stamp.size - budget)
        guard (try? input.seek(toOffset: UInt64(offset))) != nil,
              let data = try? input.read(upToCount: budget) else { return [:] }
        var names: [UUID: String] = [:]
        for line in data.split(separator: 10).dropFirst(offset == 0 ? 0 : 1) {
            guard let record = try? JSONSerialization.jsonObject(with: Data(line)) as? Object,
                  let key = UUID(uuidString: record["id"] as? String ?? ""), keys.contains(key),
                  let name = record["thread_name"] as? String, !name.isEmpty else { continue }
            names[key] = name
        }
        return names
    }

    private func read(_ file: URL, engine: LocalSession.Engine, key: UUID, stamp: LocalSession.Stamp,
                      name: String?) throws -> LocalSession? {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let budget = 256 * 1024
        var data = try handle.read(upToCount: budget) ?? Data()
        if stamp.size > budget {
            guard let end = data.lastIndex(of: 10) else { return nil }
            data = data.prefix(through: end)
            try handle.seek(toOffset: UInt64(max(end + 1, stamp.size - 65536)))
            let tail = try handle.read(upToCount: 65536) ?? Data()
            if stamp.size - 65536 <= end + 1 { data.append(tail) }
            else { data.append(tail.drop(while: { $0 != 10 })) }
        }
        var project: String?
        var title = name
        var busy = false
        for line in data.split(separator: 10) {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? Object,
                  let kind = obj["type"] as? String else { continue }
            if engine == .codex {
                guard let payload = obj["payload"] as? Object else { continue }
                if kind == "session_meta" {
                    guard UUID(uuidString: payload["id"] as? String ?? "") == key,
                          (payload["source"] as? Object)?["subagent"] == nil else { return nil }
                    project = payload["cwd"] as? String
                } else if kind == "event_msg" {
                    switch payload["type"] as? String {
                    case "user_message": title = title ?? payload["message"] as? String
                    case "task_started": busy = true
                    case "task_complete", "turn_aborted": busy = false
                    default: break
                    }
                }
            } else if kind == "user" || kind == "assistant" {
                guard UUID(uuidString: obj["sessionId"] as? String ?? "") == key,
                      obj["isSidechain"] as? Bool != true else { return nil }
                project = project ?? obj["cwd"] as? String
                if let message = obj["message"] as? Object {
                    if kind == "user" {
                        busy = true
                        if obj["isMeta"] as? Bool != true {
                            title = title ?? message["content"] as? String ??
                                (message["content"] as? [Object])?.first(where: { $0["type"] as? String == "text" })?["text"] as? String
                        }
                    } else { busy = message["stop_reason"] as? String == "tool_use" }
                }
            }
        }
        guard !busy, let project, project.hasPrefix("/"), !project.utf8.contains(0),
              LocalSession.Stamp(file) == stamp else { return nil }
        let clean = (title ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return LocalSession(engine: engine, sessionID: key, title: clean.isEmpty ? "未命名会话" : String(clean.prefix(90)),
                            project: project, modified: stamp.modified, file: file, stamp: stamp)
    }
}

/// Optional local handoff from Nexting's SessionRowIdentity. This is a
/// preselection only. The host supplies its own device ID separately, and
/// OpenSkydive resolves a local file before the user can choose Continue.
public struct NextingSelection: Sendable {
    public let engine: LocalSession.Engine
    public let sessionID: UUID

    public init(localDeviceID: String, row: Data) throws {
        struct Row: Decodable { let engine, sourceDeviceId, sessionId: String }
        guard !localDeviceID.isEmpty, localDeviceID.utf8.count <= 512,
              localDeviceID.rangeOfCharacter(from: .controlCharacters) == nil,
              row.count <= 4096, let item = try? JSONDecoder().decode(Row.self, from: row),
              localDeviceID.utf8.elementsEqual(item.sourceDeviceId.utf8),
              let engine = LocalSession.Engine(rawValue: item.engine),
              let key = UUID(uuidString: item.sessionId) else {
            throw AssistantError("请选择当前电脑上的 Codex 或 Claude Code 会话。")
        }
        self.engine = engine
        sessionID = key
    }
}
