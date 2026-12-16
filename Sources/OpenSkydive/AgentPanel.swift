import AssistantCore
import SwiftUI

@MainActor @Observable final class AgentPanel {
    let desktop: MacDesktop
    let session: LiveSession
    private(set) var access: AgentAccess?
    private(set) var task = ""
    private(set) var client = ""
    private(set) var wantsControl = false
    private(set) var approved = false
    private(set) var localLaunch: QuickLaunch?
    private(set) var launchConfirmed = false
    var identity = AgentIdentity()
    var control = false
    var click = true
    var type = true
    let connectionID = UUID()
    var connectionCode: String { String(connectionID.uuidString.prefix(8)) }
    private(set) var requestID = UUID()
    var problem = ""
    var dismiss: (() -> Void)?

    init() {
        let device = MacDesktop()
        desktop = device
        session = LiveSession(desktop: device)
        device.takeover = { [weak self] in self?.session.userTookOver() }
    }

    var status: String {
        if task.isEmpty { return "idle" }
        if localLaunch != nil { return launchConfirmed ? "opening application" : "waiting for app launch confirmation" }
        if !approved { return "waiting for user consent" }
        if !session.loop.active { return "stopped" }
        return (session.loop.live ? "control · " + session.scope.label : "preview") + " · \(session.seconds)s · \(session.loop.phase)"
    }

    func request(client: String, goal: String, control: Bool, allowLocalLaunch: Bool = false) throws {
        guard task.isEmpty else { throw AssistantError("已有请求或会话。请先结束。") }
        requestID = UUID()
        click = true
        type = true
        self.client = client
        task = goal
        localLaunch = control && allowLocalLaunch ? QuickLaunch.parse(goal) : nil
        wantsControl = control && localLaunch == nil
        self.control = false
        problem = ""
    }

    /// Only the managed bridge calls this, after verifying the host, target and
    /// single-use ticket. A preview or a mismatched goal never opens an app.
    func launchOnce(scope: String, request: UUID,
                    launch: (QuickLaunch) async throws -> String = LocalAppLauncher.open) async throws -> String {
        guard requestID == request, wantsControl, !approved, access == nil,
              let command = QuickLaunch.spoken(task), scope == "launch=" + command.rawValue else {
            throw AssistantError("Invalid application request. No desktop access.")
        }
        wantsControl = false
        try Task.checkCancellation()
        let name = try await launch(command)
        try Task.checkCancellation()
        guard requestID == request, !task.isEmpty else { throw CancellationError() }
        return "Opened " + name + ". Task complete. No desktop session. Do not call observe or act."
    }

    func confirmLaunch(_ id: UUID) {
        guard requestID == id, localLaunch != nil else { return }
        launchConfirmed = true
    }

    func preview(prepared: VoiceDisplayPreparation? = nil) {
        guard localLaunch == nil, !task.isEmpty, !session.loop.active, !approved else { return }
        let live = control && wantsControl
        session.start(planner: nil, live: live, voiceApproval: false, automatic: live, agent: true, scope: InputScope(click: click, type: type), prepared: prepared)
        guard session.loop.active else { problem = session.loop.message; return }
        access = AgentAccess(loop: session.loop, scope: session.scope)
    }

    func grant() {
        guard let access, !task.isEmpty else { return }
        do {
            try access.grant()
            approved = true
        } catch { problem = error.localizedDescription }
    }

    func waitForConsent(launch: (QuickLaunch) async throws -> String = LocalAppLauncher.open) async throws -> String {
        let request = requestID
        let deadline = ContinuousClock.now + .seconds(45)
        while requestID == request && !task.isEmpty && ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if let localLaunch, launchConfirmed {
                defer { if requestID == request { stop() } }
                let name = try await launch(localLaunch)
                guard requestID == request, launchConfirmed else { throw CancellationError() }
                return "Opened " + name + ". Task complete. No desktop session. Do not call observe or act."
            }
            if approved && session.loop.active { return status }
            if access != nil && !session.loop.active { break }
            try await Task.sleep(for: .milliseconds(60))
        }
        let isLaunch = localLaunch != nil
        if requestID == request { stop() }
        throw AssistantError(isLaunch ? "未确认打开应用。" : "请求已取消或超时。")
    }

    func stop() {
        if session.loop.active { session.loop.stop() }
        access = nil
        task = ""
        localLaunch = nil
        launchConfirmed = false
        approved = false
        control = false
        dismiss?()
    }
}

struct AgentPanelView: View {
    @Bindable var controller: AgentPanel
    private var session: LiveSession { controller.session }
    private var loop: LiveLoop { session.loop }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                AgentMark(name: InstalledAgent.display(controller.client), size: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text(controller.localLaunch != nil ? "Agent 请求打开应用" : controller.approved ? "Agent 会话" : "Agent 请求访问主屏").font(.headline)
                    Text(verbatim: controller.client + " · 客户端自报  #" + controller.connectionCode).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if loop.active { Text("\(session.seconds) 秒").monospacedDigit().foregroundStyle(.secondary) }
            }
            if controller.identity != AgentIdentity() {
                Text(verbatim: (controller.identity.model ?? "模型未报告") + " · " + controller.identity.billing.label)
                    .font(.callout).lineLimit(1)
            }
            Divider()
            if let command = controller.localLaunch {
                Text(verbatim: controller.task).lineLimit(3)
                let name = LocalAppLauncher.resolve(command)?.deletingPathExtension().lastPathComponent
                Text("仅打开「" + (name ?? command.rawValue) + "」。不会共享屏幕、点击或打字。")
                    .font(.callout).foregroundStyle(.secondary)
            } else if loop.active {
                Text(verbatim: controller.task).font(.callout).lineLimit(2)
                if !controller.approved, let jpeg = loop.latest?.frame.jpeg, let image = NSImage(data: jpeg) {
                    Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: .infinity).frame(height: 100)
                }
                Text(loop.live ? "「\(session.targetName)」· \(session.scope.label) · 最多 6 步" : "仅共享主屏，禁止真实输入")
                    .fontWeight(.medium).foregroundStyle(loop.live ? Color.orange : .primary)
                if controller.approved {
                    Text("本次授权将在计时结束时失效。").font(.caption)
                    Text("按 Esc 或下方结束按钮，随时撤销共享。").font(.callout).foregroundStyle(.secondary)
                    Text(loop.message).foregroundStyle(.secondary)
                } else {
                    Text("整个主屏将按请求发给此客户端及其模型。请核对接收方和屏幕内容。").font(.callout)
                }
            } else if controller.access != nil {
                Text(loop.message)
            } else {
                ScrollView { Text(verbatim: controller.task).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: 75)
                Text("先切到要操作的应用，再回这里核对画面。只在信任这个 Agent 时共享主屏。")
                    .font(.callout).foregroundStyle(.secondary)
                if controller.wantsControl {
                    Toggle("允许本次连续操作 · 最多 6 步", isOn: $controller.control)
                    if controller.control {
                        HStack {
                            Toggle("点击", isOn: $controller.click)
                            Toggle("打字", isOn: $controller.type)
                        }
                    }
                }
            }
            if !controller.problem.isEmpty {
                Text(controller.problem).font(.caption).foregroundStyle(.orange)
            }
            Spacer(minLength: 0)
            HStack {
                Button(controller.approved ? "结束会话" : "拒绝") { controller.stop() }
                    .keyboardShortcut(.cancelAction).foregroundStyle(.red)
                Spacer()
                if controller.localLaunch != nil {
                    let request = controller.requestID
                    Button(controller.launchConfirmed ? "正在打开…" : "打开应用") { controller.confirmLaunch(request) }
                        .buttonStyle(.borderedProminent).disabled(controller.launchConfirmed)
                } else if !loop.active && controller.access == nil {
                    DesktopPermissionButton(control: controller.control, title: "核对屏幕与应用") { controller.preview() }
                        .buttonStyle(.borderedProminent)
                        .disabled(controller.control && !controller.click && !controller.type)
                } else if loop.active && !controller.approved {
                    Button(loop.live ? "同意共享并连续操作" : "同意本次共享") { controller.grant() }
                        .buttonStyle(.borderedProminent).disabled(loop.latest == nil)
                }
            }
        }.padding(20).frame(width: 368, height: controller.localLaunch == nil ? 408 : 254).tint(Studio.graphite)
            .onChange(of: loop.active) { _, running in
                if !running && controller.approved { controller.stop() }
            }
    }
}
