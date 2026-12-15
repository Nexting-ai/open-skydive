import AppKit
import SwiftUI
import AssistantCore

enum Studio {
    static let graphite = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 0.92, alpha: 1) : NSColor(white: 0.14, alpha: 1)
    })
    static let paper = Color(nsColor: .windowBackgroundColor)
    static let barBackground = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.14, green: 0.145, blue: 0.16, alpha: 1)
            : NSColor(srgbRed: 0.98, green: 0.985, blue: 0.99, alpha: 1)
    }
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

extension View {
    // Keep the panel transparent outside the shape, but never sample the desktop inside it.
    func barSurface<S: InsettableShape>(_ shape: S) -> some View {
        background {
            shape.fill(Color(nsColor: Studio.barBackground))
                .overlay { shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1) }
        }
    }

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
        if let peer { return AgentPeer.localizedStatus(peer.phase) }
        if bar.loop.active { return bar.preview ? L("Review") : bar.mode }
        return options.live && (options.allowClick || options.allowType) ? L("Permission needed") : L("Suggestions only")
    }
    private var source: String {
        if let peer { return peer.name }
        return options.provider
    }
    private var billing: String {
        if let peer { return peer.detail }
        let model = options.model.isEmpty ? L("Default model") : options.model
        let audio = options.voice == .transcription ? L(" · Transcription") : ""
        switch options.brain {
        case .agent: return ""
        case .local: return model + L(" · Local inference") + audio
        case .codex: return model + L(" · ChatGPT subscription") + (bar.usage.map { "  ·  \($0) tokens" } ?? "") + audio
        default: return model + (options.endpoint.contains("127.0.0.1") && options.brain != .cloud ? L(" · Local endpoint") : "  ·  API") + audio
        }
    }
    private var state: String {
        if let peer {
            let count = directory.peers.count
            return (peer.shared ? L("Sharing") : L("Connected")) + (count > 1 ? " +\(count - 1)" : "")
        }
        if listening { return L("Listening") }
        if working { return bar.preview ? L("Ready to share") : L("Working") }
        return L("Selected")
    }

    var body: some View {
        VStack(spacing: 0) {
            if expanded { context }
            HStack(spacing: 9) {
                AgentMark(name: "OpenSkydive", size: expanded ? 34 : 46)
                    .shadow(color: accent.opacity(listening ? 0.3 : 0), radius: 6)
                    .scaleEffect(listening && !reduceMotion ? 1.04 + strength * 0.12 : 1)
                    .animation(reduceMotion ? nil : .spring(duration: 0.24), value: listening)
                    .overlay { BarDragRegion() }.help(L("Drag floating bar"))
                if !expanded {
                    if let route = bar.talk.route {
                        AgentMark(name: route.name, size: 28)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(bar.talk.desktopPending ? (bar.talk.desktopAllowed ? L("Connecting to desktop") : L("Waiting for permission")) : bar.talk.desktopSharing ? L("Acting") : bar.talk.status).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            Text(bar.talk.desktopSharing ? L("Sharing main display · Stop anytime") : L("Dictating locally. Say “stop” to end.")).font(.caption).foregroundStyle(secondaryInk)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    } else { agentControl }
                } else {
                    TextField(L("Enter command"), text: $text, prompt: Text(prompt).foregroundColor(secondaryInk))
                        .font(.system(size: 16, weight: .medium)).textFieldStyle(.plain)
                        .onSubmit { if !text.isEmpty { submit() } }.help(hint)
                }
                if !active || (peer != nil && !bar.drafting && !bar.talk.active) {
                    Button(action: settings) {
                        Image(systemName: "slider.horizontal.3").font(.system(size: 16, weight: .medium))
                            .foregroundStyle(secondaryInk).frame(width: 30, height: 34).contentShape(Rectangle())
                    }.help(L("Models, agents and permissions ⌘,")).accessibilityLabel(L("Settings"))
                }
                microphone.disabled(bar.sending)
                if expanded && !text.isEmpty {
                    Button(action: submit) {
                        Image(systemName: "arrow.up").font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Studio.paper).frame(width: 36, height: 36).background(accent, in: Circle())
                    }.accessibilityLabel(L("Submit"))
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
                    }.help(L("Stop local and agent sessions")).accessibilityLabel(L("Stop"))
                }
            }.padding(.horizontal, 12).frame(height: 64)
        }
        .buttonStyle(.plain)
        .frame(width: Studio.width - 32)
        .barSurface(RoundedRectangle(cornerRadius: 32, style: .continuous))
        .compositingGroup()
        .shadow(color: .black.opacity(0.13), radius: 8, y: 4)
        .overlay(alignment: .topLeading) {
            Button(action: close) {
                ZStack {
                    if hovering {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                            .frame(width: 20, height: 20).barSurface(Circle())
                    }
                }.frame(width: 20, height: 20)
            }.buttonStyle(.plain).accessibilityLabel(L("Minimize to menu bar"))
                .help(L("Stop and minimize. Click the paper plane to reopen."))
                .allowsHitTesting(hovering)
        }
        .onHover { value in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { hovering = value }
        }
        .tint(accent)
        .frame(width: Studio.width, height: Studio.height + (expanded ? Studio.contextHeight : 0))
    }

    private var prompt: String {
        if listening { return L("Listening…") }
        if peer != nil { return L("Message %@", options.provider) }
        return working ? L("New command…") : L("Control your Mac…")
    }

    private var agentControl: some View {
        Button {
            directory.showConnections = UUID()
            settings()
        } label: {
            HStack(spacing: 9) {
                if let route = options.voiceRoute {
                    AgentMark(name: route.name, size: 29)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(route.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        if let peer, peer.busy {
                            Text(peer.name + " · " + AgentPeer.localizedStatus(peer.phase)).font(.caption).foregroundStyle(.orange).lineLimit(1)
                        } else {
                            Text(L("Tap mic · %@", route.label)).font(.caption).foregroundStyle(secondaryInk).lineLimit(1)
                        }
                    }
                } else if let peer {
                    AgentMark(name: peer.name, size: 29)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(peer.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            Text(peer.busy ? AgentPeer.localizedStatus(peer.phase) : state).font(.caption)
                                .foregroundStyle(peer.control ? .orange : accent)
                        }
                        HStack(spacing: 5) {
                            Text(verbatim: peer.code).monospaced().fixedSize()
                            Text(verbatim: agentDetail(peer))
                                .lineLimit(1)
                        }.font(.system(size: 11)).foregroundStyle(secondaryInk)
                    }
                } else {
                    Text(L("Connect agent")).font(.system(size: 15, weight: .semibold))
                    Spacer(minLength: 0)
                    HStack(spacing: 6) {
                        ForEach(directory.installed.prefix(2)) { item in
                            AgentMark(name: item.name, size: 21).accessibilityHidden(true)
                        }
                    }
                }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(secondaryInk)
            }.frame(maxWidth: .infinity, alignment: .leading).frame(height: 42).contentShape(Capsule())
        }.help(L("Select an agent or inspect connections"))
        .accessibilityLabel(agentLabel)
    }

    private var agentLabel: String {
        if let route = options.voiceRoute { return route.name + " " + route.label }
        if let peer { return peer.name + " " + AgentPeer.localizedStatus(peer.phase) + " " + peer.code }
        return L("Connect agent")
    }

    private func agentDetail(_ peer: AgentPeer) -> String {
        if peer.busy { return AgentPeer.localizedStatus(peer.activity) }
        if peer.pushTicket != nil { return L("Direct voice") }
        return bar.voiceRoute?.label ?? L("Tools only")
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
        }.help(bar.talk.active ? L("End conversation") : expanded ? L("Voice input") :
            bar.waitingPeer != nil || (options.voiceRoute == nil && peer?.voiceTicket != nil) ? L("Local voice draft") : L("Continuous chat sends dictated text to the selected agent and uses its quota."))
            .accessibilityLabel(listening ? L("Turn off mic") : L("Microphone"))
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
