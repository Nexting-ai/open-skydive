import AppKit
import AssistantCore
import AVFoundation
import SwiftUI

// Only fixed milestones and numeric durations go to the terminal.
private func report(_ event: StaticString, ms: Int? = nil) {
    let duration = ms.map { " \($0) ms" } ?? ""
    FileHandle.standardOutput.write(Data("\(event)\(duration)\n".utf8))
}

private enum Service: Hashable { case local, realtime, relay }

private struct Relay {
    let endpoint: String
    let model: String
    let provider: String

    init?() {
        func value(_ name: String) -> String? {
            guard let raw = getenv(name) else { return nil }
            let text = String(cString: raw).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, text.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
            return text
        }
        guard let endpoint = value("OPENSKY_CLOUD_ENDPOINT"), let url = URL(string: endpoint),
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              let model = value("OPENSKY_CLOUD_MODEL"), let provider = value("OPENSKY_CLOUD_PROVIDER") else {
            return nil
        }
        self.endpoint = endpoint
        self.model = model
        self.provider = provider
    }
}

@MainActor @Observable private final class VoiceCheck: LiveDevice {
    let relay: Relay?
    var service: Service

    init() {
        let preset = Relay()
        self.relay = preset
        self.service = preset == nil ? .local : .relay
    }
    var useEnvironment = false
    var key = ""
    private(set) var running = false
    private(set) var listening = false
    private(set) var seconds = 90
    private(set) var clicked = false
    private(set) var matched = false
    private(set) var deviceName = RealtimeMic.devices.first?.name ?? "无麦克风"
    private(set) var message = "尚未开始，麦克风和测试窗口均未开启。"
    private(set) var conversation: RealtimeConversation?
    @ObservationIgnored private let driver = MacDesktop()
    @ObservationIgnored private let mic = RealtimeMic()
    @ObservationIgnored private lazy var loop = LiveLoop(device: self)
    @ObservationIgnored private var target: AcceptanceTarget?
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var takeover: Any?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var voiceDetected = false
    @ObservationIgnored private var requestCount = 0
    @ObservationIgnored private var waiting = false
    @ObservationIgnored private var firstDeltaReported = false
    @ObservationIgnored private var firstSegment = false

    func attach(_ window: NSPanel) {
        driver.panel = window
        driver.takeover = { [weak self] in self?.handBack() }
    }

    private func handBack() {
        guard running, let conversation else { return }
        if loop.phase != .ready { report("handed back") }
        waiting = false
        conversation.userTookOver()
        message = "你已接管。麦克风保持开启，回到测试窗口说新指令即可继续。"
    }

    func start() {
        guard !running else { return }
        let id = UUID()
        generation = id
        running = true
        clicked = false
        matched = false
        voiceDetected = false
        requestCount = 0
        waiting = false
        firstDeltaReported = false
        firstSegment = false
        deviceName = RealtimeMic.devices.first?.name ?? "无麦克风"
        seconds = 90
        message = "正在检查录屏、辅助功能和麦克风权限…"
        report("armed")
        worker = Task {
            do { try await run(id) }
            catch {
                if generation == id { stop(error.localizedDescription) }
            }
        }
    }

    func stop(_ reason: String = "已停止。已发出的输入和数据无法撤回。") {
        guard running else { return }
        running = false
        generation = UUID()
        worker?.cancel()
        watchdog?.cancel()
        worker = nil
        watchdog = nil
        mic.stop()
        listening = false
        conversation?.close()
        conversation = nil
        loop.onEnd = nil
        if loop.active { loop.stop() }
        if let takeover { NSEvent.removeMonitor(takeover) }
        takeover = nil
        target?.close()
        target = nil
        key = ""
        message = reason
        report("stopped")
    }

    private func backend() throws -> RealtimeConversation.Backend {
        if service == .relay {
            guard let relay else { throw AssistantError("缺少云模型接收方或中继配置。") }
            return .local(try LocalOmni(cloudEndpoint: relay.endpoint, model: relay.model, bearer: ""))
        }
        if service == .local {
            return .local(try LocalOmni(endpoint: "http://127.0.0.1:18941/v1/chat/completions", model: "gemma-4-E2B"))
        }
        let token = (useEnvironment ? ProcessInfo.processInfo.environment["OPENAI_API_KEY"] ?? "" : key)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        key = ""
        guard !token.isEmpty else { throw AssistantError("未提供 OpenAI API 密钥。请填写后重新开始。") }
        return .socket(try RealtimeSocket(endpoint: "wss://api.openai.com/v1/realtime",
                                          model: "gpt-realtime-2.1", bearer: token))
    }

    private func run(_ id: UUID) async throws {
        try Task.checkCancellation()
        guard CGPreflightScreenCaptureAccess() else {
            report("Screen permission denied")
            throw AssistantError("请在系统设置 → 隐私与安全性 → 屏幕录制中允许当前应用或终端，然后重新打开。")
        }
        guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else {
            report("Accessibility permission denied")
            throw AssistantError("请在系统设置 → 隐私与安全性 → 辅助功能中允许当前应用或终端。")
        }
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            report("Mic permission denied")
            throw AssistantError("请在系统设置 → 隐私与安全性 → 麦克风中允许当前应用或终端。")
        }
        try Task.checkCancellation()
        guard let input = RealtimeMic.devices.first else {
            report("Mic unavailable")
            throw AssistantError("没有可用的麦克风。请检查输入设备后重试。")
        }
        deviceName = input.name
        let backend = try backend()
        let end = ContinuousClock.now + .seconds(90)
        watchdog = Task {
            while generation == id {
                let remaining = ContinuousClock.now.duration(to: end)
                if remaining <= .zero {
                    report("timeout")
                    stop("已到 90 秒上限，未完成全部验收。")
                    return
                }
                seconds = min(90, Int(remaining.components.seconds) + 1)
                if let conversation { track(conversation) }
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
        }
        message = "正在启动独立测试窗口…"
        let target = AcceptanceTarget()
        self.target = target
        let child = try await target.start()
        try Task.checkCancellation()
        guard driver.bindLiveTarget()?.pid == child.pid else { throw AssistantError("未能绑定测试子进程。") }
        takeover = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown,
                                                                .otherMouseDown, .scrollWheel]) { [weak self] event in
            guard let self, self.generation == id, !self.driver.isOwnEvent(event) else { return }
            if event.type == .keyDown && event.keyCode == 53 { self.stop() }
            else { self.handBack() }
        }
        guard takeover != nil else { throw AssistantError("无法监听停止按键。") }
        loop.start(planner: nil, live: true, automatic: true)
        loop.targetAvailable = { [weak target] in target?.isFrontmost == true }
        let session = RealtimeConversation(loop: loop, backend: backend)
        conversation = session
        loop.onEnd = { [weak self] in
            guard let self, self.generation == id else { return }
            if self.waiting || self.conversation?.state == .closed { report("session ended") }
            self.stop(self.loop.message)
        }
        try await observe(target, session)
        message = "正在准备语音会话…"
        session.consent(audio: true)
        while session.state == .connecting {
            try await Task.sleep(for: .milliseconds(40))
            try target.validate(requireFocus: false)
        }
        try Task.checkCancellation()
        guard session.state == .connected else { throw AssistantError("连接未建立。") }
        switch service {
        case .realtime: report("connected")
        case .relay: report("relay session ready")
        case .local: report("local session ready")
        }
        session.calibrateMicrophone()
        try await mic.start(deviceID: input.id, onPCM: { [weak self, weak session] pcm in
            guard let self, self.generation == id, let session else { return }
            let wasSpeaking = session.speaking
            if session.audioBytes == 0 { report("first mic buffer") }
            session.audio(pcm)
            if wasSpeaking && !session.speaking && !self.firstSegment {
                self.firstSegment = true
                report("first speech segment")
            }
            if session.speaking && (!wasSpeaking || !self.voiceDetected) {
                self.voiceDetected = true
                self.waiting = false
                self.message = "正在收听。说完请等候，按 Esc 可停止。"
                report("voice detected")
            }
        }, onError: { [weak self] error in
            guard let self, self.generation == id else { return }
            report("Mic stopped")
            self.stop(error)
        })
        try Task.checkCancellation()
        listening = true
        report("listening")
        message = "请说出上方中文指令，等待两条独立回执。"
        while generation == id {
            try await Task.sleep(for: .milliseconds(180))
            try await observe(target, session)
        }
    }

    private func track(_ session: RealtimeConversation) {
        guard listening, session.state == .connected else { return }
        if service != .realtime, requestCount != session.imageCount {
            requestCount = session.imageCount
            waiting = true
            firstDeltaReported = false
            report("model request")
        } else if service == .realtime && loop.phase == .streaming && !waiting {
            waiting = true
            firstDeltaReported = false
            report("model request")
        }
        guard waiting else { return }
        if !firstDeltaReported, let first = loop.firstDeltaMS {
            report("first model delta", ms: first)
            firstDeltaReported = true
        }
        if loop.phase == .streaming {
            message = "等待模型返回完整动作…"
        } else if loop.phase == .ready && !session.speaking {
            waiting = false
            if let elapsed = loop.completionMS {
                report("model ended without action", ms: elapsed)
            } else {
                report("model error")
            }
            message = clicked ? "尚未收到文字匹配回执。请只重说输入内容。" : "尚未执行，请检查服务状态后重新说出指令。"
        }
    }

    private func observe(_ target: AcceptanceTarget, _ session: RealtimeConversation) async throws {
        let frame = try await target.frame(requireFocus: false)
        guard let image = NSBitmapImageRep(data: frame.jpeg)?.cgImage else {
            throw AssistantError("测试窗口图像解码失败。")
        }
        let (_, scene) = try CaptureEncoder.encode(image)
        loop.ingest(LiveSample(frame: frame, scene: scene))
        session.observe()
    }

    func performLive(_ action: Action, on frame: Frame,
                     validate: @escaping @MainActor () throws -> Void) async throws {
        guard running, listening, voiceDetected, let target else {
            throw AssistantError("尚未收到语音，已拒绝动作。")
        }
        if let conversation { track(conversation) }
        waiting = false
        report("model complete", ms: loop.completionMS)
        let started = ContinuousClock.now
        defer {
            let elapsed = started.duration(to: .now).components
            let ms = Int(elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000)
            report("execution with validation", ms: ms)
        }
        let mapped: Action
        do { mapped = try target.map(action) }
        catch {
            report("model action rejected")
            throw error
        }
        try await driver.performLive(mapped, on: frame) {
            try target.validate()
            try validate()
        }
        switch mapped {
        case .click:
            try await target.verifyClick()
            try Task.checkCancellation()
            clicked = true
            report("clicked")
            message = "已确认点击。等待后续输入，如未继续可单独说输入内容。"
        case .type:
            try await target.verify()
            try Task.checkCancellation()
            guard clicked else { throw AssistantError("缺少本轮点击回执。") }
            matched = true
            report("matched")
            stop("验收通过。独立窗口已确认点击并收到完全匹配的文字。")
        case .done:
            throw AssistantError("结束说明不能执行。")
        }
    }
}

private struct CheckView: View {
    @Bindable var check: VoiceCheck

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("语音实机验收", systemImage: "waveform").font(.title2.bold())
                Spacer()
                if check.running { Text("剩余 \(check.seconds) 秒").monospacedDigit() }
            }
            Picker("模型", selection: $check.service) {
                Text("本机 Gemma").tag(Service.local)
                Text("Realtime").tag(Service.realtime)
                if check.relay != nil { Text("云端中继").tag(Service.relay) }
            }.pickerStyle(.segmented).labelsHidden().disabled(check.running)
            Label(check.deviceName, systemImage: "mic").lineLimit(1).help(check.deviceName)
            if check.service == .realtime && !check.running {
                Toggle("从当前进程读取 OPENAI_API_KEY", isOn: $check.useEnvironment)
                if !check.useEnvironment {
                    SecureField("OpenAI API 密钥，仅用于本次连接", text: $check.key)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    switch check.service {
                    case .relay:
                        if let relay = check.relay {
                            Text(verbatim: "最终接收方（预设）  \(relay.provider) · \(relay.model)").bold()
                            Text(verbatim: "中继地址  \(relay.endpoint)").font(.caption)
                            Text("中继按句转发语音（含环境音）、最新测试窗口截图和近期动作给云模型。连续任务可能重发原句，可能产生费用。")
                        }
                    case .realtime:
                        Text("发送至 api.openai.com · gpt-realtime-2.1。连续上传声音和环境音，上传变化的测试窗口画面及动作反馈。可能产生费用。")
                    case .local:
                        Text("发送至 127.0.0.1:18941 · gemma-4-E2B。本机模型按句接收语音、测试图和近期动作，连续任务可能重发原句。请先启动本机服务。")
                    }
                    Text("只截取专用测试窗口。一次同意后持续监听，最多 90 秒。仅可自动点击 Activate 并输入 Sky42。键鼠接管会取消动作，继续收音。按 Esc 或点停止结束。")
                    Divider()
                    Text("请直接说").foregroundStyle(.secondary)
                    Text("「点击唯一的按钮，然后输入大写 S 小写 k y 数字 4 2，不要空格」").font(.headline)
                    HStack {
                        Label("点击回执", systemImage: check.clicked ? "checkmark.circle.fill" : "circle")
                        Label("文字匹配", systemImage: check.matched ? "checkmark.circle.fill" : "circle")
                    }
                }.font(.callout).frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 2)
            if check.listening {
                Label(check.conversation?.speaking == true ? "检测到说话" : "麦克风已开启", systemImage: "mic.fill")
                    .foregroundStyle(.orange)
                Text(check.conversation?.status ?? "").font(.caption).lineLimit(2)
            }
            Text(check.message).font(.callout).fixedSize(horizontal: false, vertical: true)
            if check.running {
                Button("停止 · Esc", role: .destructive) { check.stop() }
                    .buttonStyle(.borderedProminent).tint(.red)
            } else {
                Button("同意共享并开始真实操作") { check.start() }.buttonStyle(.borderedProminent)
            }
        }
        .controlSize(.large).padding(20)
        .onChange(of: check.service) { _, _ in check.key = "" }
        .onChange(of: check.useEnvironment) { _, _ in check.key = "" }
    }
}

@main @MainActor private final class VoiceAcceptance: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let check = VoiceCheck()
    private var window: NSPanel?
    private var escape: Any?
    private var signals: [DispatchSourceSignal] = []

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = VoiceAcceptance()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let app = NSMenu()
        app.addItem(withTitle: "退出验收", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(withTitle: "验收", action: nil, keyEquivalent: "").submenu = app
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        menu.addItem(withTitle: "编辑", action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = menu
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 370, height: 620),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "OpenSkydive Voice Check"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.delegate = self
        let host = NSHostingView(rootView: CheckView(check: check))
        host.sizingOptions = []
        panel.contentView = host
        if let screen = NSScreen.screens.first {
            let area = screen.visibleFrame
            panel.setFrameTopLeftPoint(CGPoint(x: area.maxX - 380, y: area.maxY - 8))
        }
        window = panel
        check.attach(panel)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate()
        escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53, let self, self.check.running else { return event }
            self.check.stop()
            return nil
        }
        for code in [SIGINT, SIGTERM] {
            signal(code) { _ in }
            let source = DispatchSource.makeSignalSource(signal: code, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            signals.append(source)
        }
        report("ready")
    }

    func windowWillClose(_ notification: Notification) {
        check.stop()
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        check.stop()
        if let escape { NSEvent.removeMonitor(escape) }
    }
}
