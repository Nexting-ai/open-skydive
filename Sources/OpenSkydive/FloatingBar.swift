import AppKit
import SwiftUI
import AssistantCore

enum Studio {
    static let graphite = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 0.92, alpha: 1) : NSColor(white: 0.14, alpha: 1)
    })
    static let paper = Color(nsColor: .windowBackgroundColor)
    static let width: CGFloat = 420
    static let height: CGFloat = 96
    static let contextHeight: CGFloat = 46
    static let settingsSize = CGSize(width: 624, height: 564)
}

/// The installed application's icon stays local. CLI-only providers have
/// small vector badges so the bar doesn't need to load images over the web.
struct AgentMark: View {
    let name: String
    var size: CGFloat = 32
    private static let claude = NSImage(named: "Claude")
    private static let chat = installed("/Applications/ChatGPT.app")
    private static let cursor = installed("/Applications/Cursor.app")
    private static func installed(_ path: String) -> NSImage? {
        FileManager.default.fileExists(atPath: path) ? NSWorkspace.shared.icon(forFile: path) : nil
    }

    var body: some View {
        ZStack {
            if name == "Claude Code" || name.lowercased().contains("anthropic") {
                if let logo = Self.claude {
                    Image(nsImage: logo).renderingMode(.original).resizable().scaledToFit()
                        .padding(size * 0.05)
                } else {
                    Text("C").font(.system(size: size * 0.78, weight: .semibold, design: .serif))
                        .foregroundStyle(Color(red: 0.85, green: 0.46, blue: 0.34))
                }
            } else if name.hasPrefix("Gemini") {
                Color.white
                Image(systemName: "sparkle").font(.system(size: size * 0.8))
                    .foregroundStyle(LinearGradient(colors: [.pink, .indigo, .blue], startPoint: .topLeading, endPoint: .bottom))
            } else if name.hasPrefix("OpenCode") {
                Color.white
                Rectangle().strokeBorder(.black, lineWidth: size * 0.13).padding(size * 0.17)
                Rectangle().fill(.gray).frame(width: size * 0.4, height: size * 0.17).offset(y: size * 0.11)
            } else if name.hasPrefix("Cursor"), let logo = Self.cursor {
                Image(nsImage: logo).resizable().scaledToFit()
            } else if (name.hasPrefix("Codex") || name.hasPrefix("OpenAI")), let logo = Self.chat {
                Image(nsImage: logo).resizable().scaledToFit()
            } else if name == "OpenSkydive", let mark = NSImage(named: "Mark") {
                Image(nsImage: mark).resizable().scaledToFit()
            } else {
                Color(white: 0.22)
                Text(String(name.prefix(1)).uppercased()).font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(.white)
            }
        }.frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityLabel(name)
    }
}

/// Use the system's backdrop sampling and accessibility contrast. Older
/// SDKs keep the same geometry using the macOS HUD material.
extension View {
    @ViewBuilder func floatingGlass<S: Shape>(_ shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
        #else
        background(.regularMaterial, in: shape)
        #endif
    }
}

struct FloatingBar: View {
    let bar: BarController
    @Binding var text: String
    let listening: Bool
    let working: Bool
    let level: Double
    let hint: String
    let submit: () -> Void
    let mic: () -> Void
    let settings: () -> Void
    let stop: () -> Void
    let close: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var options: ModelSettings { bar.settings }
    private var directory: AgentDirectory { options.directory }
    private var peer: AgentPeer? { (working || listening) && expanded ? nil : directory.focus }
    private var active: Bool { bar.talk.active || listening || working || !directory.busy.isEmpty }
    @Environment(\.colorScheme) private var scheme
    private var expanded: Bool { bar.showsContext }
    private var secondaryInk: Color { scheme == .dark ? .white.opacity(0.79) : .black.opacity(0.66) }
    private var accent: Color { Studio.graphite }
    private var strength: Double { level.isFinite ? min(1, max(0, level)) : 0 }
    private var rights: String {
        if let peer { return peer.phase }
        if bar.loop.active { return bar.preview ? "待确认" : bar.mode }
        return options.live && (options.allowClick || options.allowType) ? "待授权" : "只给建议"
    }
    private var source: String {
        if let peer { return peer.name }
        return options.provider
    }
    private var billing: String {
        if let peer { return peer.detail }
        let model = options.model.isEmpty ? "默认模型" : options.model
        let audio = options.voice == .transcription ? " · 独立转写" : ""
        switch options.brain {
        case .agent: return ""
        case .local: return model + "  ·  本机推理" + audio
        case .codex: return model + "  ·  ChatGPT 订阅" + (bar.usage.map { "  ·  \($0) tokens" } ?? "") + audio
        default: return model + (options.endpoint.contains("127.0.0.1") && options.brain != .cloud ? "  ·  本机接口" : "  ·  API") + audio
        }
    }
    private var state: String {
        if let peer {
            let count = directory.peers.count
            return (peer.shared ? "共享中" : "已连接") + (count > 1 ? " +\(count - 1)" : "")
        }
        if listening { return "正在收听" }
        if working { return bar.preview ? "待共享" : "协作中" }
        return "已选择"
    }

    var body: some View {
        VStack(spacing: 0) {
            if expanded { context }
            HStack(spacing: 9) {
                AgentMark(name: "OpenSkydive", size: expanded ? 34 : 46)
                    .shadow(color: accent.opacity(listening ? 0.3 : 0), radius: 6)
                    .scaleEffect(listening && !reduceMotion ? 1.04 + strength * 0.12 : 1)
                    .animation(reduceMotion ? nil : .spring(duration: 0.24), value: listening)
                    .overlay { BarDragRegion() }.help("拖动悬浮窗")
                if !expanded {
                    if let route = bar.talk.route {
                        AgentMark(name: route.name, size: 28)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(bar.talk.desktopPending ? (bar.talk.desktopAllowed ? "正在连接桌面" : "等待你的授权") : bar.talk.desktopSharing ? "正在操作" : bar.talk.status).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            Text(bar.talk.desktopSharing ? "主屏共享中  ·  可随时停止" : options.inputMode.prompt).font(.caption).foregroundStyle(secondaryInk)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    } else { agentControl }
                } else {
                    TextField("输入指令", text: $text, prompt: Text(prompt).foregroundColor(secondaryInk))
                        .font(.system(size: 16, weight: .medium)).textFieldStyle(.plain)
                        .onSubmit { if !text.isEmpty { submit() } }.help(hint)
                }
                if !active || (peer != nil && !bar.drafting && !bar.talk.active) {
                    Button(action: settings) {
                        Image(systemName: "slider.horizontal.3").font(.system(size: 16, weight: .medium))
                            .foregroundStyle(secondaryInk).frame(width: 30, height: 34).contentShape(Rectangle())
                    }.help("模型、Agent 与操作权限  ⌘,").accessibilityLabel("设置")
                }
                microphone.disabled(bar.sending)
                if expanded && !text.isEmpty {
                    Button(action: submit) {
                        Image(systemName: "arrow.up").font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Studio.paper).frame(width: 36, height: 36).background(accent, in: Circle())
                    }.accessibilityLabel("提交")
                }
                if active {
                    Button {
                        let scoped = bar.talk.active
                        stop()
                        if !scoped { for agent in directory.busy { directory.revoke(agent) } }
                    } label: {
                        ZStack {
                            Circle().fill(Color(nsColor: .systemRed))
                            RoundedRectangle(cornerRadius: 2.5).fill(.white).frame(width: 13, height: 13)
                        }.frame(width: 37, height: 37)
                    }.help("停止本机和 Agent 会话").accessibilityLabel("停止")
                }
            }.padding(.horizontal, 12).frame(height: 64)
        }
        .buttonStyle(.plain)
        .frame(width: Studio.width - 32)
        .floatingGlass(RoundedRectangle(cornerRadius: 32, style: .continuous))
        .shadow(color: .black.opacity(0.13), radius: 8, y: 4)
        .overlay(alignment: .topLeading) {
            Button(action: close) {
                ZStack {
                    if hovering {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                            .frame(width: 20, height: 20).floatingGlass(Circle())
                    }
                }.frame(width: 20, height: 20)
            }.buttonStyle(.plain).accessibilityLabel("收起到菜单栏")
                .help("停止任务并收起到菜单栏 · 点纸飞机重新打开")
                .allowsHitTesting(hovering)
        }
        .onHover { value in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { hovering = value }
        }
        .tint(accent)
        .frame(width: Studio.width, height: Studio.height + (expanded ? Studio.contextHeight : 0))
    }

    private var prompt: String {
        if listening { return "正在聆听…" }
        if peer != nil { return "向\(options.provider)输入指令" }
        return working ? "输入新指令…" : "控制电脑…"
    }

    private var agentControl: some View {
        Button {
            directory.showConnections = UUID()
            settings()
        } label: {
            HStack(spacing: 9) {
                if let route = options.voiceRoute, !options.draftOnly {
                    AgentMark(name: route.name, size: 29)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(route.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        if let peer, peer.busy {
                            Text(peer.name + " · " + peer.phase).font(.caption).foregroundStyle(.orange).lineLimit(1)
                        } else {
                            Text("点麦克风  ·  " + route.label).font(.caption).foregroundStyle(secondaryInk).lineLimit(1)
                        }
                    }
                } else if let peer {
                    AgentMark(name: peer.name, size: 29)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(peer.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            Text(peer.busy ? peer.phase : state).font(.caption)
                                .foregroundStyle(peer.control ? .orange : accent)
                        }
                        HStack(spacing: 5) {
                            Text(verbatim: peer.code).monospaced().fixedSize()
                            Text(verbatim: agentDetail(peer))
                                .lineLimit(1)
                        }.font(.system(size: 11)).foregroundStyle(secondaryInk)
                    }
                } else {
                    Text("连接 Agent").font(.system(size: 15, weight: .semibold))
                    Spacer(minLength: 0)
                    HStack(spacing: 6) {
                        ForEach(directory.installed.prefix(2)) { item in
                            AgentMark(name: item.name, size: 21).accessibilityHidden(true)
                        }
                    }
                }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(secondaryInk)
            }.frame(maxWidth: .infinity, alignment: .leading).frame(height: 42).contentShape(Capsule())
        }.help("选择 Agent 或查看当前工具连接")
        .accessibilityLabel(agentLabel)
    }

    private var agentLabel: String {
        if !options.draftOnly, let route = options.voiceRoute { return route.name + " " + route.label }
        if let peer { return peer.name + " " + peer.phase + " " + peer.code }
        return "连接 Agent"
    }

    private func agentDetail(_ peer: AgentPeer) -> String {
        if peer.busy { return peer.activity }
        if options.draftOnly { return "仅听写" }
        if peer.pushTicket != nil { return "语音直连" }
        return bar.voiceRoute?.label ?? "仅工具"
    }

    private var context: some View {
        HStack(spacing: 9) {
            AgentMark(name: source, size: 31)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(verbatim: source).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(state).foregroundStyle(accent).font(.caption).fixedSize()
                    Spacer()
                    Label(rights, systemImage: (peer?.control ?? bar.loop.live) ? "cursorarrow.click" : "shield")
                        .font(.caption).foregroundStyle((peer?.control ?? bar.loop.live) ? Color.orange : secondaryInk)
                }
                Text(verbatim: billing).font(.system(size: 12)).foregroundStyle(secondaryInk)
                    .lineLimit(1).minimumScaleFactor(0.88)
            }
        }.padding(.horizontal, 20).padding(.top, 13)
            .frame(height: Studio.contextHeight).overlay { BarDragRegion() }.help(billing)
    }

    private var microphone: some View {
        Button(action: mic) {
            ZStack {
                if listening {
                    HStack(spacing: 2.5) {
                        ForEach(0..<5, id: \.self) { i in
                            let scale = CGFloat(2 - abs(i - 2))
                            Capsule().fill(accent)
                                .frame(width: 2.5, height: 5 + 4 * scale + CGFloat(strength) * (5 + 4 * scale))
                        }
                    }.animation(reduceMotion ? nil : .linear(duration: 0.07), value: strength)
                } else {
                    Circle().fill(scheme == .dark ? Color.white : Color(white: 0.1))
                    Image(systemName: "mic.fill").font(.system(size: 17))
                        .foregroundStyle(scheme == .dark ? Color.black : .white)
                }
            }.frame(width: 38, height: 38).contentShape(Circle())
        }.help(bar.talk.active ? "结束持续对话" : expanded ? "语音输入" :
            options.draftOnly ? "本机听写草稿" : options.inputMode.prompt + " · 将文字交给所选 Agent，使用其额度")
            .accessibilityLabel(listening ? "关闭麦克风" : "麦克风")
    }
}

private struct BarDragRegion: NSViewRepresentable {
    final class Grip: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }

    func makeNSView(context: Context) -> Grip { Grip() }
    func updateNSView(_ nsView: Grip, context: Context) {}
}
