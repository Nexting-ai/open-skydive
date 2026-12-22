import AVFoundation
import Speech
import AssistantCore
import Observation
import SwiftUI

/// In-memory settings only. Changing a destination revokes that connection's
/// credential and any previously selected permission to issue real input.
@MainActor @Observable final class ModelSettings {
    let directory = AgentDirectory()
    @ObservationIgnored var onDestinationChange: (() -> Void)?
    var showSpeech: UUID?
    var voiceRoute: VoiceRoute?
    var handoff: NextingSelection?

    func chooseVoice(_ route: VoiceRoute?) {
        brain = .agent
        handoff = nil
        voiceRoute = route
    }

    var allowClick = true
    var allowType = true
    var scope: InputScope { .init(click: allowClick, type: allowType) }
    enum Brain: String, CaseIterable {
        case agent, local, cloud, realtime, vision, text, codex

        var title: String {
            switch self {
            case .agent: L("Use an agent")
            case .codex: L("Codex · Separate task")
            case .local: L("Local multimodal")
            case .cloud: L("Cloud multimodal")
            case .realtime: "Realtime"
            case .vision: L("Vision model")
            case .text: L("Language model · OCR")
            }
        }

        var receivesAudio: Bool { self == .local || self == .cloud || self == .realtime }
    }

    enum Voice: String, CaseIterable {
        case native, transcription, system

        var title: String {
            switch self {
            case .native: L("Direct audio to model")
            case .transcription: L("Transcription service")
            case .system: L("System dictation")
            }
        }
    }

    fileprivate struct Preset: Identifiable {
        let name: String
        let url: String
        let model: String
        var id: String { name }
    }

    private let launchPreset: Preset?
    var brain: Brain = .agent {
        didSet {
            guard oldValue != brain else { return }
            onDestinationChange?()
            apply(presets.first)
            if brain == .agent || (voice == .native && !supportsNative) {
                voice = .system
            } else if oldValue == .agent && supportsNative {
                voice = .native
            }
        }
    }
    var voice: Voice = .system {
        didSet {
            guard oldValue != voice else { return }
            speechToken = ""
            live = false
            if (voice == .native && !supportsNative) || (brain == .agent && voice != .system) {
                voice = .system
            }
        }
    }
    var endpoint = "" {
        didSet {
            if oldValue != endpoint { onDestinationChange?(); token = ""; live = false }
        }
    }
    var model = "" {
        didSet { if oldValue != model { onDestinationChange?(); live = false } }
    }
    var token = "" {
        didSet { if oldValue != token { onDestinationChange?(); live = false } }
    }
    var speechEndpoint = "https://api.openai.com/v1/audio/transcriptions" {
        didSet {
            if oldValue != speechEndpoint { speechToken = ""; live = false }
        }
    }
    var speechModel = "gpt-4o-mini-transcribe" {
        didSet { if oldValue != speechModel { live = false } }
    }
    var speechToken = "" {
        didSet { if oldValue != speechToken { live = false } }
    }
    var language = "" { didSet { if oldValue != language { live = false } } }
    var deviceID: UInt32 = 0 {
        didSet { if oldValue != deviceID { live = false } }
    }
    // Connection preference only. The active mic retains its original
    // route and cannot acquire desktop access from this setting alone.
    var quickTurns = true
    var automatic = false {
        didSet { if automatic && (!live || !canAutomate) { automatic = false } }
    }
    var live = false {
        didSet {
            if live && brain == .agent { live = false }
            if !live { automatic = false }
        }
    }

    init() {
        let env = ProcessInfo.processInfo.environment
        func value(_ key: String) -> String {
            env[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        let address = value("OPENSKY_CLOUD_ENDPOINT")
        let name = value("OPENSKY_CLOUD_MODEL")
        let provider = value("OPENSKY_CLOUD_PROVIDER")
        if !address.isEmpty, !name.isEmpty, !provider.isEmpty {
            launchPreset = Preset(name: provider, url: address, model: name)
            brain = .cloud
            voice = .native
            endpoint = address
            model = name
        } else {
            launchPreset = nil
        }
    }

    var supportsNative: Bool { brain.receivesAudio }
    var canAutomate: Bool { brain != .agent }
    var provider: String {
        if brain == .agent { return brain.title }
        if brain == .codex { return "Codex CLI" }
        if let preset = presets.first(where: { $0.url == endpoint }) { return preset.name }
        return URL(string: endpoint)?.host ?? L("Custom")
    }

    fileprivate var presets: [Preset] {
        switch brain {
        case .agent, .codex: return []
        case .local:
            return [Preset(name: "llama.cpp", url: "http://127.0.0.1:18941/v1/chat/completions", model: "gemma-4-E2B")]
        case .cloud:
            var list = [Preset(name: "火山方舟", url: "https://ark.cn-beijing.volces.com/api/v3/chat/completions",
                               model: "doubao-seed-2-0-mini-260428")]
            if let launchPreset {
                list.removeAll { $0.url == launchPreset.url || $0.name == launchPreset.name }
                list.insert(launchPreset, at: 0)
            }
            return list
        case .realtime:
            return [Preset(name: "OpenAI", url: "wss://api.openai.com/v1/realtime", model: "gpt-realtime-2.1")]
        case .vision, .text:
            return [
                Preset(name: "OpenAI", url: "https://api.openai.com/v1/chat/completions", model: "gpt-4.1-mini"),
                Preset(name: "OpenRouter", url: "https://openrouter.ai/api/v1/chat/completions", model: ""),
                Preset(name: "Ollama", url: "http://127.0.0.1:11434/v1/chat/completions", model: "")
            ]
        }
    }

    fileprivate var transcriptionPresets: [Preset] {
        [
            Preset(name: "OpenAI", url: "https://api.openai.com/v1/audio/transcriptions", model: "gpt-4o-mini-transcribe"),
            Preset(name: "Groq", url: "https://api.groq.com/openai/v1/audio/transcriptions", model: "whisper-large-v3")
        ]
    }

    fileprivate func apply(_ preset: Preset?, speech: Bool = false) {
        live = false
        if speech {
            speechToken = ""
            speechEndpoint = preset?.url ?? ""
            speechModel = preset?.model ?? ""
        } else {
            token = ""
            endpoint = preset?.url ?? ""
            model = preset?.model ?? ""
        }
    }
}

typealias Brain = ModelSettings.Brain
typealias Voice = ModelSettings.Voice

struct ModelSettingsView: View {
    @Bindable var settings: ModelSettings
    let done: () -> Void
    let workbench: () -> Void
    @State private var page = Page.agent
    @State private var copyResult = ""
    @State private var target: InstalledAgent?
    @State private var acpPath = ""
    @State private var liveMedia = false
    @State private var microphones: [MicDevice] = []

    init(settings: ModelSettings, done: @escaping () -> Void, workbench: @escaping () -> Void) {
        self.settings = settings
        self.done = done
        self.workbench = workbench
        if let handoff = settings.handoff {
            _target = State(initialValue: InstalledAgent.known.first { $0.executable == handoff.engine.executable })
        }
        let args = CommandLine.arguments
        let initial: Page
        if args.contains("--permissions") { initial = .control }
        else if settings.showSpeech != nil { initial = .speech }
        else { initial = args.contains("--agent-settings") || settings.brain == .agent ? .agent : .model }
        _page = State(initialValue: initial)
    }

    private enum Page: String, CaseIterable {
        case agent, model, speech, control
        var title: String {
            switch self {
            case .agent: "Agent"
            case .model: L("Direct model")
            case .speech: L("Voice")
            case .control: L("Permissions")
            }
        }
        var symbol: String {
            switch self {
            case .model: "cpu"
            case .agent: "point.3.connected.trianglepath.dotted"
            case .speech: "waveform"
            case .control: "hand.raised"
            }
        }
    }

    @State private var search = ""
    @State private var permissions: Set<SystemPrivacy> = []
    private var directory: AgentDirectory { settings.directory }
    private var ink: Color { Studio.graphite }
    @Environment(\.colorScheme) private var scheme
    private var tile: Color { scheme == .dark ? .white.opacity(0.075) : .white.opacity(0.60) }
    @Environment(\.accessibilityReduceTransparency) private var solid

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Text("OpenSkydive").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
            }.frame(height: 42)
            HStack(spacing: 2) {
                ForEach(Page.allCases, id: \.self) { item in
                    Button { page = item } label: {
                        HStack(spacing: 6) {
                            Image(systemName: item.symbol)
                            Text(item.title)
                        }.font(.system(size: 13, weight: .medium)).frame(width: 106, height: 34)
                            .foregroundStyle(page == item ? Color.primary : .secondary)
                            .background {
                                if page == item { Color.clear.floatingGlass(Capsule()) }
                            }.contentShape(Capsule())
                    }.buttonStyle(.plain).accessibilityLabel(item.title)
                }
            }.padding(4).background(.primary.opacity(0.06), in: Capsule())
                .padding(.bottom, 13)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch page {
                    case .agent: agentPage
                    case .model: modelPage
                    case .speech: speechPage
                    case .control:
                        controlPage.task {
                            // System Settings can update while this panel remains visible.
                            while !Task.isCancelled {
                                if NSApp.windows.contains(where: { $0.isVisible && $0.title == "OpenSkydive" }) {
                                    checkPermissions()
                                }
                                do { try await Task.sleep(for: .seconds(1)) } catch { break }
                            }
                        }
                    }
                }.padding(.horizontal, 38).padding(.vertical, 12)
            }.id(page == .agent ? (target?.name ?? "connections") : page.rawValue)
            .onChange(of: settings.showSpeech) { _, _ in page = .speech }
            .onChange(of: directory.showConnections) { _, _ in
                page = .agent
                settings.handoff = nil
                target = nil
                search = ""
                copyResult = ""
            }
            HStack {
                Button(action: workbench) {
                    Label(L("Workspace"), systemImage: "rectangle.split.2x1")
                }.buttonStyle(.plain).foregroundStyle(.secondary).help("离线演练与高级工具")
                Spacer()
                if !directory.busy.isEmpty {
                    Button(L("Revoke all access")) { for p in directory.busy { directory.revoke(p) } }.foregroundStyle(.red)
                }
                Button(L("Done"), action: done).keyboardShortcut(.defaultAction)
                    .buttonStyle(GraphiteButton(compact: true))
            }.padding(.horizontal, 34).frame(height: 58)
        }.frame(width: Studio.settingsSize.width, height: Studio.settingsSize.height)
            .background { backdrop }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .tint(ink)
            .onAppear { microphones = RealtimeMic.devices; checkPermissions() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in checkPermissions() }
    }

    private var backdrop: some View {
        ZStack {
            if solid { Studio.paper }
            else {
                WindowMaterial()
                LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.055 : 0.33), .clear,
                                        .black.opacity(0.025)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }.allowsHitTesting(false)
    }

    @ViewBuilder private var modelPage: some View {
        Text(L("Use a model directly")).font(.system(size: 22, weight: .semibold))
        Text(L("The floating bar sends tasks directly to the selected model. This does not use or change your agent conversation."))
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if settings.brain == .agent {
            Button {
                target = nil
                page = .agent
            } label: {
                HStack {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                    if let route = settings.voiceRoute {
                        Text(L("Using agent · %@", route.name)).fontWeight(.medium)
                        Text(route.label).foregroundStyle(.secondary).lineLimit(1)
                    } else {
                        Text(L("Choose agent or session"))
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                }.padding(.horizontal, 14).frame(height: 40).contentShape(Rectangle())
            }.buttonStyle(.plain).background(tile, in: RoundedRectangle(cornerRadius: 13))
            VStack(spacing: 7) {
                choice(.codex, "terminal", Brain.codex.title, L("New task for each step"))
                choice(.vision, "viewfinder", L("Vision model"), "截图与文字指令")
                choice(.cloud, "waveform", L("Cloud multimodal"), "画面与语音")
                choice(.realtime, "bolt.fill", "Realtime", "连续语音和画面")
                choice(.local, "desktopcomputer", L("Local multimodal"), "连接本机服务")
                choice(.text, "text.alignleft", "纯文字模型", "只发送识别出的文字")
            }
        } else {
            card {
                row(L("Task model")) {
                    Picker(L("Task model"), selection: $settings.brain) {
                        ForEach(Brain.allCases.filter { $0 != .agent }, id: \.self) { Text($0.title).tag($0) }
                    }.labelsHidden().frame(maxWidth: .infinity)
                }
            }
            Button(L("Back to agent bar")) {
                settings.brain = .agent
                target = nil
                page = .agent
            }
            if settings.brain == .codex { codexCard }
            else { connection(speech: false); note(modelHint, symbol: "info.circle") }
            Button { page = .control } label: {
                Label(L("Mouse and keyboard permissions"), systemImage: "hand.raised")
            }.buttonStyle(.plain).foregroundStyle(ink).fontWeight(.medium)
            Text(L("Settings and keys are cleared on quit.")).foregroundStyle(.secondary).font(.caption)
        }
    }

    private var codexCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            card {
                row("本机 CLI") {
                    Text(CodexPlanner.installed == nil ? L("Codex not found") : L("Codex detected"))
                    Spacer()
                    Image(systemName: CodexPlanner.installed == nil ? "exclamationmark.circle" : "checkmark.circle.fill")
                        .foregroundStyle(CodexPlanner.installed == nil ? Color.orange : ink)
                }
                Divider()
                row("模型名称") {
                    TextField(L("Leave blank for Codex default"), text: $settings.model).textFieldStyle(.plain)
                }
            }
            note("请在终端用 codex login 登录 ChatGPT。每一步都会把主屏截图和指令交给 Codex。语音需先转写。", symbol: "lock")
        }
    }

    private func matches(_ label: String) -> Bool {
        search.isEmpty || label.localizedCaseInsensitiveContains(search)
    }

    private var agentPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let target { setup(target) }
            else { connectionList }
            if !directory.failure.isEmpty { Text(directory.failure).foregroundStyle(.red) }
            if settings.brain != .agent {
                Button(L("Back to agent bar")) { settings.brain = .agent }
            }
        }
    }

    private var connectionList: some View {
        let connections = directory.peers.filter {
            matches($0.name + " " + $0.code + " " + $0.client + " " + $0.detail)
        }
        let clients = directory.targets.filter { matches($0.name + " " + $0.company + " " + $0.executable) }
        return VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 12) {
                Text(directory.peers.isEmpty ? L("Connect agent") : L("My connections")).font(.title2.bold())
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(L("Find agent or ID"), text: $search).textFieldStyle(.plain)
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).accessibilityLabel("清除搜索")
                    }
                }.padding(.horizontal, 11).frame(width: 177, height: 30).background(tile, in: Capsule())
                Button { Task { await directory.refresh() } } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 22, height: 28)
                }.buttonStyle(.plain).foregroundStyle(.secondary).help("重新检测").accessibilityLabel("重新检测")
            }
            HStack {
                Text(L("Choose Codex or Claude Code to see local sessions.")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(permissions.isSuperset(of: [.screen, .input]) ? L("Desktop permissions ready") : L("Set up desktop access")) { page = .control }
                    .buttonStyle(.link)
            }
            if !connections.isEmpty {
                card {
                    ForEach(connections, id: \.connectionKey) { peer in
                        if peer != connections.first { Divider() }
                        peerRow(peer)
                    }
                }
                if connections.contains(where: { $0.connectionID == nil }) {
                    note("旧连接仍在运行。要用新版工具，请在原客户端重新连接。", symbol: "info.circle")
                }
                if connections.contains(where: { $0.connectionID != nil }) {
                    HStack {
                        Text(L("An ID identifies a tool connection. Chats may share it."))
                        .font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        verifyButton
                    }
                }
                Text(L("Add connection")).font(.headline).padding(.top, 3)
            } else if directory.peers.isEmpty {
                Text(L("Choose an agent for voice chat or add tools to an existing chat."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            if !clients.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    ForEach(clients) { item in
                        Button {
                            copyResult = ""
                            target = item
                        } label: {
                            HStack(spacing: 11) {
                                if item == .other {
                                    Image(systemName: "plus").font(.title3).frame(width: 33, height: 33)
                                        .background(.primary.opacity(0.055), in: Circle())
                                } else { AgentMark(name: item.name, size: 33) }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.name).font(.system(size: 14, weight: .medium))
                                    Text(item == .other ? L("General MCP setup") :
                                         directory.installed.contains(item) ? "本机已检测到" : item.company)
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }.padding(.horizontal, 15).frame(height: 73)
                                .background(tile, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("接入" + item.name)
                    }
                }
            } else if connections.isEmpty {
                Text(L("No matching agent or ID.")).foregroundStyle(.secondary)
            }
            if directory.peers.isEmpty {
                note("尚未连接。完成配置后，浮窗会显示 Agent 名称和连接编号。", symbol: "link")
            }
        }
    }

    private func copy(_ value: String, label: String) {
        let board = NSPasteboard.general
        board.clearContents()
        copyResult = board.setString(value, forType: .string) ? label : "复制失败，请重试"
    }

    private var verifyButton: some View {
        Button(copyResult == "已复制核对指令" ? copyResult : "复制核对指令") {
            copy(MCPSetup.verify, label: "已复制核对指令")
        }.buttonStyle(.plain).fontWeight(.medium).help(MCPSetup.verify)
    }

    private func chooseVoice(_ route: VoiceRoute) {
        settings.chooseVoice(route)
        target = nil
        done()
    }

    private func setup(_ item: InstalledAgent) -> some View {
        let peers = directory.peers.filter { item == .other || $0.name == item.name }
        let format = item.executable == "codex" ? "TOML" : "JSON"
        return VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 9) {
                Button { settings.handoff = nil; target = nil; copyResult = ""; search = "" } label: {
                    Image(systemName: "chevron.left").foregroundStyle(ink).frame(width: 28, height: 28).background(.primary.opacity(0.07), in: Circle())
                }.buttonStyle(.plain).accessibilityLabel("返回 Agent 列表")
                if item != .other { AgentMark(name: item.name, size: 28) }
                Text(item.name).font(.title2.bold())
                Spacer()
                Text(peers.isEmpty ? "尚未检测到连接" : "\(peers.count) 个在线连接")
                    .foregroundStyle(.secondary).font(.callout)
            }
            if !peers.isEmpty {
                card { ForEach(peers, id: \.connectionKey) { peer in peerRow(peer) } }
            }
            if item == .other {
                card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("接入 ACP 语音 Agent").font(.headline)
                        TextField("受信任的 ACP 可执行文件绝对路径", text: $acpPath)
                        Toggle(L("Live audio"), isOn: $liveMedia)
                            .onChange(of: acpPath) { _, _ in liveMedia = false }
                        Text(liveMedia ? L("Shares mic and background sounds with this agent. Desktop sharing also streams images.") : "开麦时将运行此程序。只选择可信的本地程序，它会收到听写文字并按其自身权限运行。")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Button("设为语音 Agent") {
                            let name = URL(fileURLWithPath: acpPath).lastPathComponent
                            chooseVoice(.managed(InstalledAgent(name: name, executable: acpPath, company: "ACP", liveMedia: liveMedia)))
                        }.disabled(!acpPath.hasPrefix("/") || !FileManager.default.isExecutableFile(atPath: acpPath))
                    }.padding(.vertical, 12)
                }
            } else if item.voiceExecutable != nil {
                if let engine = LocalSession.Engine(executable: item.executable) {
                    card {
                        SessionPicker(engine: engine, initial: settings.handoff?.engine == engine ? settings.handoff?.sessionID : nil) { session in
                            chooseVoice(.managed(item, session: session))
                        }.id(engine.rawValue)
                    }
                }
                card {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label(L("Continuous voice"), systemImage: "waveform").font(.headline)
                            Spacer()
                            Button(L("New voice session")) { chooseVoice(.managed(item)) }.buttonStyle(GraphiteButton(compact:true))
                        }
                        if VoiceRoute.managed(item).usesMicAccess {
                            Text(L("A temporary chat starts without your chat history and ends when you turn off the mic."))
                                .font(.callout).fixedSize(horizontal: false, vertical: true)
                        }
                        Text(VoiceRoute.managed(item).usesMicAccess
                             ? L("The selected agent can view the main display, click and type while the mic is on. Speech is sent as text and uses your quota.")
                             : "点浮窗麦克风就能直接说话，停顿后自动发送。沿用客户端登录和额度，屏幕共享另行授权。")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }.padding(.vertical, 12)
                }
            } else {
                note("此入口提供工具连接。持续语音需支持主动消息的客户端或 ACP 程序。", symbol: "mic")
            }
            card {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("在已有客户端中接入").font(.headline)
                        Spacer()
                        Button(copyResult == "已复制配置" ? copyResult : "复制 " + format + " 配置") {
                            do { copy(try MCPSetup.configuration(for: MCPSetup.executable, client: item.executable), label: "已复制配置") }
                            catch { copyResult = "无法生成配置" }
                        }.buttonStyle(GraphiteButton(compact: true))
                    }
                    Text("将配置合并到\(item.destination)，保留已有工具。重新加载 MCP 或重启客户端。")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if item == .other {
                        Text("仅适用于支持本机 stdio 的客户端。命令为下方路径，参数为 --mcp。")
                            .font(.callout).foregroundStyle(.secondary)
                        Text(verbatim: MCPSetup.executable).textSelection(.enabled).font(.caption.monospaced())
                    }
                    Divider()
                    HStack {
                        Text("在聊天中核对连接").font(.headline)
                        Spacer()
                        verifyButton
                    }
                    Text(peers.contains(where: { $0.connectionID == nil }) ?
                         "旧版连接只能显示进程号。请在客户端重新连接后调用 opensky_status 核对编号。" :
                         "请 Agent 调用 opensky_status。返回的编号应与此处一致，多个聊天可能共用同一编号。")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }.padding(.vertical, 13)
            }
            if copyResult.contains("失败") || copyResult.contains("无法") { Text(copyResult).foregroundStyle(.red) }
            if item.executable == "claude" {
                HStack {
                    Button("在终端新开临时会话 ↗") { directory.claude.open() }
                        .disabled(directory.claude.opening)
                    Spacer()
                    Button(copyResult == "已复制全局命令" ? copyResult : "复制全局接入命令") {
                        copy(MCPSetup.addCommand(for: MCPSetup.executable), label: "已复制全局命令")
                    }
                }.buttonStyle(.plain).fontWeight(.medium)
                Text("临时终端跳过 Claude 工具确认，仅连接 OpenSkydive。看屏和键鼠仍须本机授权。全局命令会为所有项目添加工具。")
                    .font(.callout).foregroundStyle(.secondary)
                if !directory.claude.message.isEmpty { Text(directory.claude.message).font(.callout) }
            }
            note("模型和费用由客户端决定。核对编号不会读取屏幕或控制电脑。", symbol: "shield")
        }
    }

    private func peerRow(_ peer: AgentPeer) -> some View {
        HStack(spacing: 10) {
            AgentMark(name: peer.name, size: 31)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(peer.name).fontWeight(.semibold).lineLimit(1)
                    Text(verbatim: peer.code).font(.caption.monospaced()).textSelection(.enabled)
                    Text(peer.phase).foregroundStyle(peer.control ? Color.orange : ink).font(.caption)
                    if peer.shared { Text("\(peer.seconds)s").monospacedDigit().font(.caption) }
                }
                Text(verbatim: peer.identity == AgentIdentity() ? peer.activity + " · 客户端未报告模型和用量" : peer.detail)
                    .font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            if peer.pushTicket != nil && !peer.busy {
                Button(L("Direct voice")) { chooseVoice(.linked(peer)) }
            }
            if !peer.busy, target == nil, page == .agent,
               let item = InstalledAgent.known.first(where: { $0.name == peer.name }),
               LocalSession.Engine(executable: item.executable) != nil {
                Button(L("Choose session")) { copyResult = ""; target = item }
            }
            if peer.busy {
                Button(L("Revoke")) { directory.revoke(peer) }.foregroundStyle(.red)
            } else if directory.peers.count > 1 && settings.brain == .agent {
                if directory.focus?.connectionKey == peer.connectionKey {
                    Text("浮窗显示").foregroundStyle(.secondary).font(.caption)
                } else {
                    Button("显示在浮窗") { directory.pin(peer) }.disabled(!directory.busy.isEmpty)
                        .help("只切换显示，操作中的连接优先")
                }
            }
        }.padding(.vertical, 11).help("客户端自报 · " + peer.client + "  /  PID \(peer.pid)")
    }

    private func choice(_ brain: Brain, _ symbol: String, _ title: String, _ detail: String) -> some View {
        Button { settings.brain = brain } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium))
                    .foregroundStyle(ink).frame(width: 22)
                Text(title).fontWeight(.medium)
                Spacer()
                Text(detail).font(.callout).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }.padding(.horizontal, 14).frame(height: 41).background(tile, in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.primary.opacity(0.07))).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var modelHint: String {
        switch settings.brain {
        case .agent: "使用外部 Agent。"
        case .codex: "使用已登录的 Codex CLI。"
        case .local: "只连接 127.0.0.1 上的多模态服务。请先启动本机模型。"
        case .cloud: "按句发送画面和任务。直接听取时还会发送语音，连续任务可能再次发送同一句原音。"
        case .realtime: "使用兼容 Realtime 的 WebSocket 接口。授权后发送变化的画面，直接听取时持续传送麦克风音频。"
        case .text: "在本机提取屏幕文字，只把文字发给语言模型。支持按唯一可见文字定位，无法识别图标。"
        case .vision: "使用支持图片和流式输出的 Chat Completions 接口。语音先转成文字。"
        }
    }

    @ViewBuilder private var speechPage: some View {
        card {
            row(L("Voice mode")) {
                if settings.brain == .agent {
                    Text(Voice.system.title)
                } else {
                    Picker(L("Voice mode"), selection: $settings.voice) {
                        ForEach(Voice.allCases.filter { $0 != .native || settings.supportsNative }, id: \.self) {
                            Text($0.title).tag($0)
                        }
                    }.labelsHidden()
                }
            }
            if settings.voice == .system {
                Divider()
                row(L("Dictation language")) {
                    Picker(L("Dictation language"), selection: $settings.language) {
                        Text(L("System default")).tag("")
                        Text(L("Mandarin")).tag("zh-CN")
                        Text(L("Cantonese")).tag("zh-HK")
                        Text("English").tag("en-US")
                    }.labelsHidden()
                }
            }
            Divider()
            row(L("Microphone")) {
                Picker(L("Microphone"), selection: $settings.deviceID) {
                    Text(L("Auto · Physical devices only")).tag(UInt32(0))
                    ForEach(microphones) { mic in Text(verbatim: mic.name + (mic.virtual ? L(" · Virtual input") : "")).tag(mic.id) }
                    if settings.deviceID != 0 && !microphones.contains(where: { $0.id == settings.deviceID }) {
                        Text(L("Device disconnected")).tag(settings.deviceID)
                    }
                }.labelsHidden()
                Button { microphones = RealtimeMic.devices } label: {
                    Image(systemName: "arrow.clockwise")
                }.buttonStyle(.borderless).help("刷新设备")
            }
        }
        switch settings.voice {
        case .native:
            note("麦克风声音和环境音直接发给「\(settings.provider)」。请先确认该模型支持音频输入。", symbol: "waveform")
        case .system:
            if settings.brain == .agent && settings.voiceRoute?.sendClips == true {
                note(L("Send voice clips with text when supported. Background sound may be included."), symbol: "waveform")
            } else if settings.brain == .agent && settings.voiceRoute?.liveMedia == true {
                note(L("Shares mic and background sounds with this agent. Desktop sharing also streams images."), symbol: "waveform")
            } else {
                note("在 Mac 上识别语音，仅使用转换后的文字。", symbol: "mic")
            }
            if settings.brain == .agent {
                if AVCaptureDevice.authorizationStatus(for: .audio) == .denied ||
                   SFSpeechRecognizer.authorizationStatus() == .denied {
                    Button(L("Check microphone and speech access")) { page = .control }
                }
                Text(L("Continuous conversation")).font(.headline)
                Text(L("Select an agent and tap the mic. Pauses send text automatically. Speak to interrupt. Say “停止” or tap the mic to end."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text(settings.voiceRoute.map { $0.name + " · " + $0.label } ?? L("Use the supported agent in the bar"))
                    Spacer()
                    Button(L("Choose agent")) { target = nil; page = .agent }
                    if settings.voiceRoute != nil { Button("恢复跟随") { settings.voiceRoute = nil } }
                }
                Toggle(L("Quick actions for Codex and Claude Code (experimental)"), isOn: $settings.quickTurns)
                note(L("Applies to temporary and resumed chats on the next mic start. Visual commands may immediately share your main screen and control labels and states. Reduced reasoning may affect accuracy."), symbol: "bolt")
                if settings.quickTurns {
                    note(L("With a verified strategy, a pause can start local screen capture during dictation. Only a final command can trigger input."), symbol: "display")
                    note(L("A request can trigger up to five clicks or six arrow keys. Browser controls also include the address bar, Find, Enter and page scrolling."), symbol: "keyboard")
                }
                note(L("Uses the selected agent’s quota. Nearby voices may also be heard."), symbol: "info.circle")
            }
        case .transcription:
            connection(speech: true)
            note("语音片段发给转写服务，文字再交给任务模型。两个服务的密钥分开填写。", symbol: "lock")
        }
    }

    @ViewBuilder private func connection(speech: Bool) -> some View {
        let list = speech ? settings.transcriptionPresets : settings.presets
        let url = speech ? $settings.speechEndpoint : $settings.endpoint
        let model = speech ? $settings.speechModel : $settings.model
        let key = speech ? $settings.speechToken : $settings.token
        let selected = list.first { $0.url == url.wrappedValue }
        card {
            row("提供商") {
                Menu {
                    ForEach(list) { preset in
                        Button(preset.name) { settings.apply(preset, speech: speech) }
                    }
                    Divider()
                    Button(L("Custom…")) { settings.apply(nil, speech: speech) }
                } label: {
                    Text(verbatim: selected?.name ?? L("Custom")).lineLimit(1)
                }.frame(maxWidth: .infinity)
            }
            Divider()
            row("模型名称") {
                TextField(L("Model ID"), text: model).textFieldStyle(.plain)
            }
            Divider()
            row("完整地址") {
                TextField(speech ? "https://…/v1/audio/transcriptions" :
                            settings.brain == .realtime ? "wss://…/v1/realtime" : "…/v1/chat/completions",
                          text: url, axis: .vertical)
                    .lineLimit(1...3).font(.system(.callout, design: .monospaced)).textFieldStyle(.plain)
            }
            if speech || settings.brain != .local {
                Divider()
                row("API 密钥") {
                    SecureField(L("If required"), text: key).textFieldStyle(.plain)
                }
            }
        }
    }

    private func checkPermissions() {
        let current = Set(SystemPrivacy.allCases.filter { $0.allowed })
        if permissions != current { permissions = current }
    }

    private var controlPage: some View {
        let disabled = settings.brain == .agent
        return VStack(alignment: .leading, spacing: 13) {
            if !directory.busy.isEmpty {
                Text(L("External agents · Separate consent")).font(.headline)
                card { ForEach(directory.busy) { peer in peerRow(peer) } }
            }
            if !directory.failure.isEmpty { Text(directory.failure).foregroundStyle(.red) }
            if !disabled {
                HStack {
                    Text(L("Floating bar · Next session")).font(.headline)
                    Spacer()
                    Text(L("Up to 120 s or 6 steps")).font(.caption).foregroundStyle(.secondary)
                }
                HStack(spacing: 9) {
                    mode(L("Suggestions only"), "不点击或打字", "eye", !settings.live, false) { settings.live = false }
                    mode(L("Step by step"), "逐个核对动作", "hand.tap", settings.live && !settings.automatic, disabled) {
                        settings.live = true; settings.automatic = false
                    }
                    mode(L("Continuous"), "整轮授权一次", "bolt", settings.automatic, disabled) {
                        settings.live = true; settings.automatic = true
                    }
                }
                if settings.live {
                    card {
                        HStack {
                            Text(L("Allowed input")).fontWeight(.medium)
                            Spacer()
                            Toggle(L("Mouse clicks"), isOn: $settings.allowClick)
                            Toggle(L("Typing"), isOn: $settings.allowType)
                        }.padding(.vertical, 11)
                    }
                    if !settings.allowClick && !settings.allowType {
                        Text(L("No input selected. Suggestions only.")).font(.caption).foregroundStyle(ink)
                    }
                }
            } else {
                Text(L("Local sessions are available directly")).font(.system(size: 20, weight: .semibold))
                Text(L("Codex and Claude Code use Screen Recording and Accessibility while the mic is on. Missing permissions open automatically. Turn off the mic to end control."))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Text(L("macOS permissions")).font(.headline)
                Spacer()
                Button(action: checkPermissions) { Label(L("Check again"), systemImage: "arrow.clockwise") }
                    .buttonStyle(.plain).font(.callout).foregroundStyle(.secondary)
            }.padding(.top, 4)
            card {
                ForEach(SystemPrivacy.allCases, id: \.self) { permission in
                    if permission != .screen { Divider() }
                    HStack(spacing: 10) {
                        Image(systemName: permission.symbol).symbolRenderingMode(.monochrome)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(ink.opacity(0.82)).frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(permission.title).fontWeight(.medium)
                            Text(permission.hint).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if permissions.contains(permission) {
                            HStack(spacing: 5) {
                                Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold))
                                Text(L("Allowed")).font(.callout)
                            }.foregroundStyle(ink.opacity(0.77))
                        } else {
                            Button(L("Open Settings")) { Task { await permission.request(); checkPermissions() } }
                                .buttonBorderShape(.capsule).controlSize(.regular)
                                .accessibilityLabel(L("Enable %@", permission.title))
                        }
                    }.frame(height: 51)
                }
            }
            if !permissions.isSuperset(of: [.screen, .input]) {
                note("若系统开关已开，请先重启。仍未生效时，在对应权限中移除旧版同名条目，再用「＋」添加当前应用。", symbol: "info.circle")
                Button("在访达显示当前应用") {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                }.buttonStyle(.link).help(Bundle.main.bundlePath)
            } else {
                note("电脑操作权限已就绪。外部工具请求共享时仍需单独确认。", symbol: "shield")
            }
        }
    }

    private func mode(_ title: String, _ caption: String, _ symbol: String, _ selected: Bool, _ disabled: Bool,
                      _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: symbol).foregroundStyle(ink)
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? ink : .secondary)
                }
                Text(title).fontWeight(.semibold)
                Text(caption).font(.caption).foregroundStyle(.secondary)
            }.padding(13).frame(maxWidth: .infinity, alignment: .leading)
                .background(selected ? ink.opacity(0.065) : tile, in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(selected ? ink : .primary.opacity(0.08), lineWidth: selected ? 1.4 : 0.7))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(disabled).opacity(disabled ? 0.8 : 1)
    }

    private func row<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(label).frame(width: 74, alignment: .leading)
            content()
        }.frame(maxWidth: .infinity, minHeight: 40, alignment: .leading).padding(.vertical, 3)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .padding(.horizontal, 13).frame(maxWidth: .infinity, alignment: .leading)
            .background(tile, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.primary.opacity(0.09)))
    }

    private func note(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol).font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct WindowMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

enum SystemPrivacy: String, CaseIterable {
    case screen = "ScreenCapture", input = "Accessibility", microphone = "Microphone", speech = "SpeechRecognition"

    var title: String {
        switch self {
        case .screen: L("Screen Recording")
        case .input: L("Accessibility")
        case .microphone: L("Microphone")
        case .speech: L("Speech Recognition")
        }
    }

    var symbol: String {
        switch self {
        case .screen: "display"
        case .input: "cursorarrow.click"
        case .microphone: "mic"
        case .speech: "waveform"
        }
    }

    var hint: String {
        switch self {
        case .screen: L("Let the agent view your main display")
        case .input: L("Click and type in the target app")
        case .microphone: L("Speak commands")
        case .speech: L("Required for system dictation")
        }
    }

    @MainActor static var microphoneDenied: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .denied
    }

    @MainActor var allowed: Bool {
        switch self {
        case .screen: CGPreflightScreenCaptureAccess()
        case .input: AXIsProcessTrusted()
        case .microphone: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        case .speech: SFSpeechRecognizer.authorizationStatus() == .authorized
        }
    }

    @MainActor static func missing(forControl control: Bool) -> Self? {
        if !screen.allowed { return .screen }
        return control && !input.allowed ? .input : nil
    }

    // Requested from a user gesture, including the start of a managed mic session.
    @MainActor func request() async {
        guard !allowed else { return }
        switch self {
        case .screen:
            if CGRequestScreenCaptureAccess() { return }
        case .input:
            if AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) { return }
        case .microphone:
            if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                _ = await AVCaptureDevice.requestAccess(for: .audio)
                return
            }
        case .speech:
            if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    SFSpeechRecognizer.requestAuthorization { @Sendable _ in continuation.resume() }
                }
                return
            }
        }
        if !Task.isCancelled && !allowed { openSettings() }
    }

    @MainActor func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + rawValue) {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Recheck on return from Settings, and at the point of use even if focus never changed.
struct DesktopPermissionButton: View {
    let control: Bool
    let title: String
    let action: () -> Void
    @State private var missing: SystemPrivacy?

    var body: some View {
        Button(missing.map { L("Check %@", $0.title) } ?? title) {
            guard let needed = SystemPrivacy.missing(forControl: control) else {
                if missing == nil { action() } else { refresh() }
                return
            }
            Task {
                await needed.request()
                refresh()
            }
        }
        .task {
            while !Task.isCancelled {
                refresh()
                do { try await Task.sleep(for: .seconds(1)) } catch { break }
            }
        }
        .onChange(of: control) { _, _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func refresh() { missing = SystemPrivacy.missing(forControl: control) }
}

private struct GraphiteButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 13 : 14, weight: .medium))
            .padding(.horizontal, compact ? 17 : 13)
            .frame(height: compact ? 31 : 42)
            .foregroundStyle(Studio.paper)
            .background(Studio.graphite, in: Capsule())
            .contentShape(Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.72 : 1) : 0.45)
    }
}

/// Opening one agent loads only its local history. The selection stays in memory.
struct SessionPicker: View {
    let engine: LocalSession.Engine
    let initial: UUID?
    var compact = false
    let choose: (LocalSession) -> Void
    @State private var request: UUID?
    @State private var rows: [LocalSession] = []
    @State private var filter = ""
    @State private var loading = false
    @State private var error = ""
    @State private var limit = 5

    private var matches: [LocalSession] {
        rows.filter { filter.isEmpty || $0.title.localizedCaseInsensitiveContains(filter)
            || $0.project.localizedCaseInsensitiveContains(filter) || $0.id.localizedCaseInsensitiveContains(filter) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(L("Resume local session"), systemImage: "bubble.left.and.bubble.right").font(.headline)
                Spacer()
                Button(L("Refresh")) {
                    request = UUID()
                }.disabled(loading)
            }
            Text(L("The list stays on this Mac. Finish the original task first. Voice messages and replies go into the selected conversation."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if loading {
                ProgressView(L("Loading sessions…")).controlSize(.small)
            } else if !error.isEmpty {
                Text(error).foregroundStyle(.orange)
            } else if request != nil {
                TextField(L("Search recent sessions or enter a full ID"), text: $filter)
                    .onSubmit { request = UUID() }
                    .onChange(of: filter) { _, _ in limit = 5 }
                if rows.isEmpty {
                    Text(L("No sessions available. Start a new chat or refresh.")).font(.callout)
                } else if matches.isEmpty {
                    Text(L("No matching sessions.")).font(.callout)
                }
                ForEach(matches.prefix(limit)) { row in
                    Divider()
                    Button { choose(row) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: row.title).fontWeight(.medium).lineLimit(1)
                                Text(verbatim: "#" + row.code + " · " + URL(fileURLWithPath: row.project).lastPathComponent
                                     + " · " + row.modified.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Text(L("Resume")).foregroundStyle(Color.accentColor).fixedSize()
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help(row.id + "\n" + row.project)
                        .accessibilityLabel(L("Resume") + " " + row.title + " " + row.code)
                }
                if matches.count > limit { Button(L("Show more")) { limit += 10 } }
            }
        }
        .padding(.vertical, compact ? 2 : 12)
        .onAppear {
            guard request == nil else { return }
            filter = initial?.uuidString ?? ""
            request = UUID()
        }
        .task(id: request) {
            guard let current = request else { return }
            loading = true
            rows = []
            error = ""
            let engine = engine
            let key = UUID(uuidString: filter.trimmingCharacters(in: .whitespacesAndNewlines))
            let scan = Task.detached(priority: .userInitiated) {
                try SessionCatalog.local.recent(engine, matching: key)
            }
            let result = await withTaskCancellationHandler { await scan.result } onCancel: { scan.cancel() }
            guard !Task.isCancelled, current == request else { return }
            loading = false
            switch result {
            case .success(let sessions): rows = sessions
            case .failure: error = L("Cannot read local sessions. Check access and refresh.")
            }
        }
    }
}
