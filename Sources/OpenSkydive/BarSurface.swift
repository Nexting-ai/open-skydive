import AssistantCore
import SwiftUI

@MainActor @Observable final class BarController {
    let settings = ModelSettings()
    let session: LiveSession
    let talk = VoiceAgent()
    var voiceRoute: VoiceRoute? {
        if let selected = settings.voiceRoute { return selected }
        guard let peer = settings.directory.focus else { return nil }
        if peer.pushTicket != nil { return .linked(peer) }
        guard let client = settings.directory.installed.first(where: { $0.name == peer.name }),
              client.voiceExecutable != nil else { return nil }
        return .managed(client)
    }

    private func converse(_ route: VoiceRoute) {
        notice = ""
        talk.onFailure = { [weak self] error in
            self?.session.voice.stop()
            self?.notice = error
        }
        talk.connect(route, directory: settings.directory)
        guard talk.active else { return }
        session.voice.deviceID = settings.deviceID
        session.voice.startContinuous(language: settings.language, mode: settings.inputMode,
            onReview: { [weak self] in self?.talk.stageReview($0) },
            onSpeechBegan: { [weak self] in self?.talk.speechBegan() },
            onChange: { [weak self] in self?.talk.change($0) },
            onStable: { [weak self] in self?.talk.stable($0) },
            onStop: { [weak self] in self?.stop() },
            onFailure: { [weak self] reason in self?.stop(); self?.notice = reason })
    }
    var text = ""
    var usage: Int?
    var notice = ""
    var pendingMic = false
    private var pendingTask: String?
    private var waitingForEnd = false
    private var approved = false

    init(desktop: MacDesktop) {
        session = LiveSession(desktop: desktop)
        talk.targetProvider = { [weak desktop] in
            guard let pid = desktop?.bindLiveTarget()?.pid else { return nil }
            return NSRunningApplication(processIdentifier: pid)
        }
    }

    var loop: LiveLoop { session.loop }
    var listening: Bool { session.voice.busy || session.micActive }
    var busy: Bool { talk.active || loop.active || listening || drafting }
    var showsContext: Bool { settings.brain != .agent }
    var preview: Bool { session.conversation?.state == .preview }
    var asking: Bool { preview || (pendingMic && !approved && session.conversation?.state == .connected) }
    var mode: String { loop.automatic ? "连续操作" : loop.live ? "逐步确认" : "只给建议" }

    private(set) var drafting = false
    private(set) var draft = ""
    private(set) var recipient: AgentPeer?
    private(set) var feedback = ""
    private(set) var sending = false
    @ObservationIgnored private var draftTimer: Task<Void, Never>?
    @ObservationIgnored private var delivery: Task<Void, Never>?

    var waitingPeer: AgentPeer? {
        guard let recipient, let ticket = recipient.voiceTicket,
              let current = settings.directory.focus, current.connectionID != nil,
              current.connectionID == recipient.connectionID, current.pid == recipient.pid,
              current.voiceTicket == ticket else { return nil }
        return current
    }

    func openDraft() {
        drafting = true
        draft = ""
        recipient = settings.directory.focus
        feedback = ""
    }

    func finishDraft() {
        draftTimer?.cancel()
        draftTimer = nil
        delivery?.cancel()
        delivery = nil
        sending = false
        drafting = false
        recipient = nil
        draft = ""
        feedback = ""
        session.voice.stop()
    }

    func editDraft(_ input: String) {
        guard drafting, !sending else { return }
        if session.voice.busy { session.voice.stop() }
        draft = input
        feedback = ""
    }

    func copyDraft() {
        guard drafting, !sending, !draft.isEmpty else { return }
        session.voice.stop()
        let board = NSPasteboard.general
        board.clearContents()
        feedback = board.setString(draft, forType: .string) ? "已复制，在目标聊天按 ⌘V 粘贴" : "复制失败"
    }

    func submitDraft() {
        guard drafting, !sending, let peer = waitingPeer, VoiceReceiver.valid(draft) else { return }
        session.voice.stop()
        let message = draft
        sending = true
        feedback = "正在发送给 " + peer.name + " " + peer.code
        delivery = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            do {
                guard self.waitingPeer?.voiceTicket == peer.voiceTicket else {
                    throw AssistantError("接收请求已变化，未发送。")
                }
                try await VoiceReceiver.deliver(message, to: peer)
                guard !Task.isCancelled else { return }
                self.feedback = "已送到 " + peer.name + " " + peer.code
                self.draft = ""
            } catch {
                guard !Task.isCancelled else { return }
                self.feedback = error.localizedDescription
            }
            self.sending = false
            self.recipient = nil
            self.delivery = nil
        }
    }

    private func agentMic() {
        guard !sending else { return }
        if !drafting || draft.isEmpty { openDraft() }
        feedback = ""
        let prefix = draft
        let voice = session.voice
        draftTimer?.cancel()
        draftTimer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            guard let self, self.drafting, self.listening else { return }
            self.session.voice.stop()
            self.feedback = "已听写一分钟，麦克风已关闭。"
        }
        voice.deviceID = settings.deviceID
        voice.startDraft(language: settings.language, onText: { [weak self] phrase in
            guard let self, self.drafting else { return }
            self.draft = prefix + phrase
        }, onStop: { [weak self] in
            guard let self else { return }
            if let peer = self.recipient, peer.busy { self.settings.directory.revoke(peer) }
            self.finishDraft()
        })
    }

    func stop() {
        if talk.active { talk.stop() }
        if drafting { finishDraft() }
        usage = nil
        waitingForEnd = false
        if loop.active { settings.live = false; loop.stop() }
        session.voice.stop()
        pendingTask = nil
        pendingMic = false
        approved = false
        notice = ""
    }

    func submit() {
        let task = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !task.isEmpty else { return }
        if ["停止", "stop"].contains(task.lowercased()) { stop(); text = ""; return }
        guard settings.brain != .agent else { return }
        if let link = session.conversation, link.state == .connected {
            link.submit(task)
        } else {
            pendingTask = task
            if !loop.active { begin(mic: false) }
            return
        }
        text = ""
    }

    func microphone() {
        if talk.active { stop(); return }
        if listening {
            session.voice.stop()
            session.stopMic()
        } else if settings.brain == .agent {
            if drafting || settings.draftOnly { agentMic() }
            else if let voiceRoute { converse(voiceRoute) }
            else { notice = "请先在 Agent 页选择语音会话。也可以在语音页选择本机草稿。" }
        } else if !loop.active {
            begin(mic: true)
        } else if session.conversation?.state != .connecting {
            if !pendingMic { session.conversation?.interrupt() }
            pendingMic.toggle()
            approved = false
        }
    }

    private func begin(mic: Bool) {
        pendingMic = mic
        approved = false
        notice = ""
        do {
            let backend: RealtimeConversation.Backend
            let url = settings.endpoint, name = settings.model
            switch settings.brain {
            case .agent: return
            case .codex:
                usage = nil
                backend = .local(try CodexPlanner(model: name) { [weak self] count in
                    guard let self, !Task.isCancelled, self.loop.active else { return }
                    self.usage = (self.usage ?? 0) + count
                })
            case .local: backend = .local(try LocalOmni(endpoint: url, model: name))
            case .cloud, .vision, .text:
                backend = .local(try LocalOmni(cloudEndpoint: url, model: name, bearer: settings.token,
                                               textOnly: settings.brain == .text))
            case .realtime:
                backend = .socket(try RealtimeSocket(endpoint: url, model: name, bearer: settings.token))
            }
            let recognizer = settings.voice == .transcription
                ? try SpeechEndpoint(endpoint: settings.speechEndpoint, model: settings.speechModel, bearer: settings.speechToken)
                : nil
            waitingForEnd = true
            let destination = settings.brain == .codex
                ? "Codex CLI → ChatGPT · \(name.isEmpty ? "默认模型" : name)"
                : "\(settings.provider) · \(name)\n\(url)"
            session.start(planner: nil, live: settings.live && (settings.allowType || settings.allowClick), voiceApproval: false, backend: backend,
                          address: destination, automatic: settings.automatic,
                          transcriber: recognizer, scope: settings.scope)
            if !loop.active { ended() }
        } catch {
            notice = error.localizedDescription
            pendingMic = false
            pendingTask = nil
        }
    }

    func edit(_ value: String) {
        guard value != text else { return }
        if preview || session.conversation?.state == .connecting {
            if pendingTask != nil { pendingTask = value }
        } else { session.conversation?.interrupt() }
        text = value
    }

    func authorize() {
        guard asking, loop.latest != nil else { return }
        approved = true
        settings.live = false
        if preview { session.conversation?.consent(audio: false) }
        else { connected() }
    }

    func connected() {
        guard approved, let link = session.conversation, link.state == .connected else { return }
        if pendingMic { startVoice() }
        pendingMic = false
        if let task = pendingTask {
            text = ""
            pendingTask = nil
            link.submit(task)
        }
    }

    private func startVoice() {
        if settings.voice != .system {
            session.micDeviceID = settings.deviceID
            session.startMic()
            return
        }
        session.voice.language = settings.language
        session.voice.deviceID = settings.deviceID
        session.voice.startContinuous(language: settings.language, onSpeechBegan: { [weak self] in
            self?.session.conversation?.interrupt()
        }, onChange: { [weak self] phrase in
            guard let self else { return }
            self.session.conversation?.interrupt()
            self.text = phrase
        }, onStable: { [weak self] phrase in
            self?.text = phrase
            self?.submit()
        }, onStop: { [weak self] in self?.stop() }, onFailure: { [weak self] reason in
            self?.stop()
            self?.notice = reason
        })
    }

    func ended() {
        guard waitingForEnd else { return }
        waitingForEnd = false
        settings.live = false
        pendingMic = false
        approved = false
        pendingTask = nil
        notice = loop.message
    }
}

struct BarSurface: View {
    let bar: BarController
    let configure: () -> Void
    let dismiss: () -> Void
    let resize: (CGFloat) -> Void
    private var loop: LiveLoop { bar.loop }
    private var session: LiveSession { bar.session }
    private var options: ModelSettings { bar.settings }
    private var link: RealtimeConversation? { session.conversation }
    private var proposal: Action? { loop.phase == .proposed ? loop.proposal : nil }
    private var height: CGFloat { Studio.height + extra + (bar.showsContext ? Studio.contextHeight : 0) }
    private var extra: CGFloat {
        if bar.talk.active {
            let base: CGFloat = bar.talk.answer.isEmpty ? 102 : 174
            return base + (bar.talk.review == nil ? 0 : 116) + (bar.talk.managed ? 66 : 0) + (bar.talk.desktopMessage.isEmpty ? 0 : 50)
        }
        if bar.drafting { return 214 }
        if bar.asking { return bar.preview ? (bar.pendingMic ? 414 : 356) : 240 }
        if loop.active { return proposal == nil ? 108 : 154 }
        if !bar.notice.isEmpty { return 124 }
        return 0
    }

    var body: some View {
        VStack(spacing: 0) {
            if extra > 0 {
                VStack(alignment: .leading, spacing: 8) {
                    if let route = bar.talk.route {
                        HStack(spacing: 6) {
                            Image(systemName: "waveform")
                            Text(route.name).fontWeight(.semibold)
                            Text(route.label).foregroundStyle(.secondary)
                            Spacer()
                            Text(session.voice.echoCancellation ? "已开启回声消除" : "建议使用耳机")
                                .font(.caption).foregroundStyle(.secondary)
                        }.lineLimit(1)
                        Text(verbatim: bar.talk.heard.isEmpty ? (session.voice.hint.isEmpty ? "正在准备麦克风…" : session.voice.hint) : bar.talk.heard)
                            .font(.system(size: 15, weight: .medium)).lineLimit(2)
                        if let review = bar.talk.review {
                            Divider()
                            ScrollView {
                                Text(verbatim: review.text).frame(maxWidth: .infinity, alignment: .leading)
                            }.frame(height: 54)
                            HStack {
                                Text("待确认 · 后续语音忽略").font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Button("丢弃") { bar.talk.resolveReview(review.id, send: false) }
                                Button("确认执行") { bar.talk.resolveReview(review.id, send: true) }
                                    .buttonStyle(.borderedProminent)
                            }
                        }
                        if !bar.talk.answer.isEmpty {
                            Divider()
                            ScrollView {
                                Text(verbatim: bar.talk.answer).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        if bar.talk.managed { voiceAccess }
                    } else if bar.drafting { agentDraft }
                    else {
                        header
                        if bar.asking { consent }
                        else { details }
                    }
                }
                .font(.callout).padding(15)
                .frame(width: Studio.width - 32, height: extra - 10, alignment: .topLeading)
                .floatingGlass(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .shadow(color: .black.opacity(0.10), radius: 6, y: 3)
                .frame(height: extra, alignment: .bottom)
            }
            FloatingBar(bar: bar, text: Binding(get: { bar.text }, set: bar.edit), listening: bar.listening, working: loop.active, level: session.voice.busy ? session.voice.level : session.micLevel,
                        hint: options.provider + " · ⌘, 设置模型", submit: bar.submit, mic: bar.microphone,
                        settings: configure, stop: bar.stop, close: dismiss)
        }
        .frame(width: Studio.width, height: height)
        .tint(Studio.graphite)
        .onChange(of: height, initial: true) { _, value in resize(value) }
        .onChange(of: options.directory.peers) { _, _ in bar.talk.checkConnection() }
        .onChange(of: link?.state) { _, state in
            if state == .connected { bar.connected() }
        }
        .onChange(of: loop.phase) { old, phase in
            session.mark()
            if old != .off && phase == .off { bar.ended() }
        }
        .onChange(of: loop.proposal) { _, _ in session.mark() }
    }

    @ViewBuilder private var voiceAccess: some View {
        let talk = bar.talk
        Divider()
        HStack(spacing: 10) {
            Image(systemName: talk.desktopAllowed ? "hand.raised.fill" : "lock.shield")
                .foregroundStyle(talk.desktopAllowed ? Color.orange : Color.secondary)
            if talk.desktopAllowed {
                VStack(alignment: .leading, spacing: 3) {
                    Text(talk.desktopSharing ? "正在共享主屏" : "本次已允许自动操作").fontWeight(.semibold)
                    Text("按需看屏、点击和输入 · 关麦即撤销").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button("撤销") { talk.setDesktopAllowed(false) }.buttonStyle(.bordered)
            } else {
                Text("允许" + (talk.route?.name ?? "Agent") + "及其模型查看整个主屏，在前台应用点击和输入，直到关麦。")
                    .font(.system(size: 12)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                DesktopPermissionButton(control: true, title: "本次允许") { talk.setDesktopAllowed(true) }.buttonStyle(.borderedProminent)
            }
        }
        if !talk.desktopMessage.isEmpty {
            Text(talk.desktopMessage).font(.caption).foregroundStyle(.secondary).lineLimit(3)
        }
    }

    private var draftHint: String {
        if !bar.feedback.isEmpty { return bar.feedback }
        if !session.voice.hint.isEmpty && !session.voice.busy { return session.voice.hint }
        if bar.draft.count > 500 { return "超过 500 字，请精简或复制到聊天。" }
        if let peer = bar.waitingPeer {
            return "只把文字发给 \(peer.name) \(peer.code)，不会上传录音。"
        }
        if let peer = bar.recipient {
            if peer.supportsVoice != true { return "当前连接为旧版。复制到聊天，或重连以使用语音接收。" }
            if peer.voiceTicket != nil { return "等待已结束或连接已变化。草稿仍在本机。" }
            return "可复制到聊天。要连续对话，请在语音设置中关闭「只在本机听写草稿」。"
        }
        return "在 Mac 上听写，可编辑后复制到任意聊天。"
    }

    @ViewBuilder private var agentDraft: some View {
        HStack {
            Image(systemName: "waveform")
            Text(bar.listening ? "本机听写" : "语音草稿").font(.headline)
            Spacer()
            if bar.listening { Text("说「停止」取消").foregroundStyle(.secondary) }
            Button(action: bar.finishDraft) { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("取消语音草稿")
        }
        TextField(bar.listening ? "请说话…" : "可在这里修改指令", text: Binding(get: { bar.draft }, set: bar.editDraft), axis: .vertical)
            .textFieldStyle(.plain).lineLimit(2...2).font(.system(size: 15))
            .padding(10).background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
            .disabled(bar.sending)
        Text(verbatim: draftHint).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
        HStack {
            if !bar.listening && !session.voice.hint.isEmpty {
                Button("语音设置") { options.showSpeech = UUID(); configure() }.buttonStyle(.plain)
            } else if bar.listening {
                Button("结束听写", action: bar.microphone).buttonStyle(.plain)
            }
            Spacer()
            Button("复制", action: bar.copyDraft).disabled(bar.draft.isEmpty || bar.sending)
            if let peer = bar.waitingPeer {
                Button("发送 " + peer.code, action: bar.submitDraft)
                    .buttonStyle(.borderedProminent).disabled(!VoiceReceiver.valid(bar.draft) || bar.sending)
            }
        }
    }

    private var header: some View {
        HStack {
            Circle().fill(loop.live ? Color.orange : Studio.graphite).frame(width: 7, height: 7)
            Text(bar.asking ? (bar.preview ? "共享前预览" : "开启语音") : options.provider)
                .font(.headline).lineLimit(1)
            Spacer()
            if loop.active {
                Text("\(bar.mode) · \(session.seconds) 秒").font(.caption).monospacedDigit().foregroundStyle(.secondary)
            } else {
                Button(action: configure) { Text(options.brain == .agent ? "连接设置" : "模型设置").font(.caption) }.buttonStyle(.plain).foregroundStyle(Studio.graphite)
                Button(action: bar.stop) { Image(systemName: "xmark").font(.caption) }.buttonStyle(.plain)
            }
        }
    }

    private var audioInfo: String {
        switch options.voice {
        case .system: "本机听写，识别文字发给任务模型"
        case .transcription: "麦克风 → \(options.speechModel) · \(options.speechEndpoint)\n转写文字发送给任务模型"
        case .native: "麦克风及环境音 → \(options.provider)" + (options.brain == .realtime ? "（持续发送）" : "（按句发送）")
        }
    }

    private var approvalTitle: String {
        if !bar.preview { return "同意并开麦" }
        if loop.automatic { return bar.pendingMic ? "共享、开麦并连续操作" : "共享并连续操作" }
        return bar.pendingMic ? "同意共享并开麦" : "同意本次共享"
    }

    @ViewBuilder private var consent: some View {
        if bar.preview {
            Group {
                if let jpeg = loop.latest?.frame.jpeg, let image = NSImage(data: jpeg) {
                    Image(nsImage: image).resizable().scaledToFit()
                } else { ProgressView().controlSize(.small) }
            }.frame(maxWidth: .infinity).frame(height: 122)
                .background(.black.opacity(0.07), in: RoundedRectangle(cornerRadius: 9)).clipped()
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                if bar.preview {
                    Text(options.brain == .text ? "发送主屏识别文字与任务，不发送图片。" :
                         options.brain == .realtime ? "持续发送主屏变化与任务。" : "每次推理发送主屏截图与任务。")
                    if loop.live { Text("允许在「\(session.targetName)」\(session.scope.label)。").foregroundStyle(.orange) }
                }
                if bar.pendingMic { Text(verbatim: audioInfo) }
                Text(verbatim: session.destination).fontWeight(.medium)
            }.frame(maxWidth: .infinity, alignment: .leading).font(.callout).textSelection(.enabled)
        }
        HStack {
            Button("取消") { if bar.preview { bar.stop() } else { bar.pendingMic = false } }
            Spacer()
            Button(approvalTitle, action: bar.authorize)
                .buttonStyle(.borderedProminent).disabled(loop.latest == nil)
        }
    }

    @ViewBuilder private var details: some View {
        let info = session.voice.hint
        if loop.active {
            if let proposal {
                ScrollView { Text(verbatim: proposal.description).frame(maxWidth: .infinity, alignment: .leading) }
                if loop.live && !loop.automatic {
                    Button("确认执行这一步") { loop.approve() }.buttonStyle(.borderedProminent)
                } else { Text(loop.message).foregroundStyle(.secondary) }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: !info.isEmpty ? info : (link?.status ?? "连接中…"))
                        Text(verbatim: loop.message).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } else {
            ScrollView { Text(verbatim: bar.notice).frame(maxWidth: .infinity, alignment: .leading) }
        }
    }
}
