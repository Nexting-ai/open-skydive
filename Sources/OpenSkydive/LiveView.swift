import SwiftUI
import AssistantCore

struct LiveView: View {
    let session: LiveSession
    private var loop: LiveLoop { session.loop }
    private enum Mode: CaseIterable {
        case commands, local, cloud, socket, single

        var title: String {
            switch self {
            case .commands: L("Local commands")
            case .local: L("Local multimodal")
            case .cloud: L("Cloud multimodal")
            case .socket: "Realtime"
            case .single: L("Single-frame SSE")
            }
        }
    }
    // These optional launch defaults describe a destination, never consent or a token.
    private enum CloudPreset {
        static let address = ProcessInfo.processInfo.environment["OPENSKY_CLOUD_ENDPOINT"] ?? ""
        static let model = ProcessInfo.processInfo.environment["OPENSKY_CLOUD_MODEL"] ?? ""
        static let provider = ProcessInfo.processInfo.environment["OPENSKY_CLOUD_PROVIDER"] ?? ""
        static var available: Bool { !address.isEmpty || !model.isEmpty || !provider.isEmpty }
    }
    private enum Access: CaseIterable {
        case preview, confirm, automatic

        var title: String {
            switch self {
            case .preview: L("Preview only")
            case .confirm: L("Step by step")
            case .automatic: L("Continuous")
            }
        }
    }
    @State private var mode: Mode = CloudPreset.available ? .cloud : .commands
    @State private var access = Access.preview
    @State private var allowVoice = false
    @State private var endpoint = CloudPreset.address
    @State private var model = CloudPreset.model
    @State private var provider = CloudPreset.provider
    @State private var token = ""
    @State private var editCloud = false
    @State private var shareAudio = false
    @State private var error = ""
    @State private var zoom = false
    @State private var draft = ""
    @State private var typing = false
    private var continuous: Bool { mode == .socket || mode == .local || mode == .cloud }
    private var remote: Bool { mode != .commands }
    private var live: Bool { access != .preview }
    private var automatic: Bool { continuous && access == .automatic }
    private var connected: Bool { session.conversation == nil || session.conversation?.state == .connected }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if loop.active {
                header
                GeometryReader { bounds in
                    VStack(alignment: .leading, spacing: 10) {
                        if bounds.size.height < 330 || (mode == .cloud && !connected) {
                            ScrollView {
                                conversationContent
                                prompts
                            }
                        } else {
                            ScrollView { conversationContent }
                            prompts
                        }
                    }.frame(width: bounds.size.width, height: bounds.size.height, alignment: .topLeading)
                }
                if connected { composer }
            } else {
                settings
            }
        }.padding(.horizontal, 20).padding(.vertical, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onChange(of: session.conversation?.state) { _, state in
                if state == .connected, shareAudio {
                    shareAudio = false
                    session.startMic()
                }
                if state == nil { shareAudio = false }
            }
            .onChange(of: loop.proposal) { _, _ in session.mark() }
            .onChange(of: session.conversation?.speaking) { _, speaking in
                if speaking == true { typing = false }
            }
            .onChange(of: loop.phase) { _, phase in
                session.mark()
                zoom = false
                if phase != .ready { typing = false }
            }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(L("Live")).font(.system(size: 22, weight: .semibold))
                Spacer()
                Label("麦克风默认关闭", systemImage: "mic.slash").font(.callout).foregroundStyle(.secondary)
            }
            ViewThatFits(in: .horizontal) {
                modePicker.pickerStyle(.segmented).fixedSize(horizontal: true, vertical: false)
                modePicker.pickerStyle(.menu).controlSize(.large)
            }.frame(maxWidth: .infinity)
                .onChange(of: mode) { _, value in
                    token = ""
                    editCloud = false
                    shareAudio = false
                    error = ""
                    allowVoice = false
                    access = .preview
                    switch value {
                    case .local:
                        endpoint = "http://127.0.0.1:18941/v1/chat/completions"
                        model = "gemma-4-E2B"
                    case .cloud:
                        endpoint = CloudPreset.address
                        model = CloudPreset.model
                        provider = CloudPreset.provider
                    case .socket:
                        endpoint = "wss://api.openai.com/v1/realtime"
                        model = "gpt-realtime-2.1"
                    default:
                        endpoint = ""
                        model = ""
                    }
                }
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if !error.isEmpty || loop.message != L("Not started") {
                        Label(error.isEmpty ? loop.message : error, systemImage: "info.circle")
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    modelSettings
                    Divider()
                    VStack(alignment: .leading, spacing: 9) {
                        Label("操作权限", systemImage: "cursorarrow.click").font(.headline)
                        Picker("操作权限", selection: $access) {
                            ForEach(Access.allCases.filter { continuous || $0 != .automatic }, id: \.self) {
                                Text($0.title).tag($0)
                            }
                        }.pickerStyle(.segmented).labelsHidden()
                            .onChange(of: access) { _, _ in allowVoice = false }
                        Text(accessInfo).font(.callout)
                            .foregroundStyle(automatic ? Color.orange : Color.secondary)
                        if live && !continuous {
                            Toggle("允许用「执行这一步」确认当前动作", isOn: $allowVoice)
                                .toggleStyle(.checkbox)
                            if allowVoice {
                                Text("周围的声音也可能被识别成确认，请在安静环境下使用。")
                                    .font(.callout).foregroundStyle(.orange)
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("任务草稿").font(.headline)
                        TextField(remote ? "想完成什么？连接后手动发送" : "例如，指向 搜索", text: $draft)
                            .textFieldStyle(.plain).font(.system(size: 14)).padding(13)
                            .background(Sky.paper, in: RoundedRectangle(cornerRadius: 13))
                            .overlay(RoundedRectangle(cornerRadius: 13).stroke(Sky.line))
                        Text("可先留空。启动后可以打字、说话或随时改口。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 3)
            }
            VStack(alignment: .leading, spacing: 9) {
                Text(mode == .socket && automatic
                     ? "连续读取主屏，排除助手窗口。最长 120 秒，默认 6 步。共享前可改为仅连续点击。"
                     : "连续读取主屏，排除助手窗口。最长 120 秒，最多 6 步，停止或切换页面即结束。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button(action: start) {
                    HStack {
                        Image(systemName: live ? "cursorarrow.click" : "eye")
                        Text(startTitle)
                    }.frame(maxWidth: .infinity).padding(.vertical, 3)
                }.buttonStyle(SkyButton(primary: true, danger: automatic))
            }
        }
    }

    private var modePicker: some View {
        Picker(L("Planner"), selection: $mode) {
            ForEach(Mode.allCases, id: \.self) { Text($0.title).tag($0) }
        }.labelsHidden()
    }

    @ViewBuilder private var modelSettings: some View {
        if remote {
            VStack(alignment: .leading, spacing: 9) {
                if mode == .cloud, CloudPreset.available, !editCloud {
                    HStack {
                        Label(provider, systemImage: "cloud").font(.headline)
                        Spacer()
                        Button("更改") { editCloud = true }.buttonStyle(.plain).foregroundStyle(Sky.accent)
                    }
                    Text(verbatim: model).font(.system(.body, design: .monospaced))
                    Text(verbatim: endpoint).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                } else {
                    Label("模型与接收地址", systemImage: "cpu").font(.headline)
                    if mode == .cloud { TextField("云服务商名称", text: $provider) }
                    HStack {
                        TextField("模型名称", text: $model)
                        if mode != .local { SecureField(L("Optional token"), text: $token).frame(maxWidth: 140) }
                    }
                    TextField(mode == .socket ? "wss://…/v1/realtime" : "https://…/v1/chat/completions", text: $endpoint, axis: .vertical)
                        .lineLimit(1...4)
                }
                if continuous { microphonePicker }
                Text(modeInfo).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }.textFieldStyle(.roundedBorder).controlSize(.large)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Label("本机识别，无需联网", systemImage: "text.viewfinder").font(.headline)
                commandExample("指向 搜索", "圈出屏幕上的文字", "scope")
                commandExample("点击 搜索", "只选择唯一匹配项", "cursorarrow.click")
                commandExample("输入 你好", "在焦点所在位置打字", "keyboard")
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(Sky.accent.opacity(0.065), in: RoundedRectangle(cornerRadius: 15))
        }
    }

    @ViewBuilder private var microphonePicker: some View {
        let devices = RealtimeMic.devices
        if devices.isEmpty {
            Label("没有可用的麦克风，可使用文字输入。", systemImage: "mic.slash")
                .font(.callout).foregroundStyle(.secondary)
        } else {
            Picker(L("Microphone"), selection: Binding(
                get: { session.micDeviceID },
                set: { session.micDeviceID = $0 }
            )) {
                ForEach(devices) { device in Text(device.name).tag(device.id) }
            }.pickerStyle(.menu).controlSize(.regular)
                .help("选择本次协作的输入设备。只有点击「共享麦克风」才会采音。")
                .onAppear {
                    if !devices.contains(where: { $0.id == session.micDeviceID }), let first = devices.first {
                        session.micDeviceID = first.id
                    }
                }
        }
    }

    private func commandExample(_ example: String, _ hint: String, _ icon: String) -> some View {
        Button { draft = example } label: {
            HStack {
                Image(systemName: icon).foregroundStyle(Sky.accent).frame(width: 18)
                Text(example).fontWeight(.medium).frame(width: 90, alignment: .leading)
                Text(hint).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "arrow.down.left").font(.caption2).foregroundStyle(.secondary)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).help("填入任务草稿")
    }

    private var modeInfo: String {
        switch mode {
        case .commands: return L("Local commands")
        case .local: return "先运行 Support/local-model。共享后，指令、主屏和动作交给本机服务，开麦后按句提交声音。"
        case .cloud: return "通过 HTTPS 或本机中继按次请求云服务，上传最新主屏、指令和近期记录。开麦后按句上传，后续步骤可能重复提交本句语音。无 Realtime 双向音频流。"
        case .socket: return "同意共享后，持续发送变化的主屏、指令和动作。开麦后实时发送环境声音，服务方可能计费。"
        case .single: return "使用支持 SSE 的 Chat Completions 接口。每张主屏截图发送前单独确认，语音只在本机转文字。"
        }
    }

    private var accessInfo: String {
        switch access {
        case .preview: return "只展示位置和动作建议，不会点击或打字。"
        case .confirm: return "请先切到目标应用再返回。只在绑定的前台应用点击或打字，每步需确认。"
        case .automatic: return "只绑定最近的前台应用。授权后将依据最新画面连续点击或打字，不再逐步询问。请勿处理敏感操作。"
        }
    }

    private var startTitle: String {
        switch access {
        case .preview: return L("Allow screen reading · Preview only")
        case .confirm: return "同意读取主屏并逐步确认操作"
        case .automatic: return "同意读取主屏并允许连续操作"
        }
    }

    private func start() {
        error = ""
        do {
            switch mode {
            case .socket:
                let link = try RealtimeSocket(endpoint: endpoint, model: model, bearer: token)
                session.start(planner: nil, live: live, voiceApproval: false,
                              backend: .socket(link), address: link.destination, automatic: automatic)
            case .local:
                let client = try LocalOmni(endpoint: endpoint, model: model)
                session.start(planner: nil, live: live, voiceApproval: false, backend: .local(client),
                              address: client.endpoint.absoluteString + " · " + client.model, automatic: automatic)
            case .cloud:
                let name = provider.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { throw AssistantError("请填写接收画面和声音的云服务商名称。") }
                let client = try LocalOmni(cloudEndpoint: endpoint, model: model, bearer: token)
                session.start(planner: nil, live: live, voiceApproval: false, backend: .local(client),
                              address: name + " · " + client.model + "\n" + client.endpoint.absoluteString,
                              automatic: automatic)
            default:
                let planner = remote ? try ChatPlanner(endpoint: endpoint, model: model, bearer: token) : nil
                session.start(planner: planner, live: live, voiceApproval: live && allowVoice)
            }
            if loop.active {
                session.input = draft
                draft = ""
                typing = false
                access = .preview
                allowVoice = false
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                Circle().fill(loop.live ? Color.orange : Sky.accent).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 3) {
                    Text(loop.live ? (loop.automatic ? "连续操作 · " : "逐步确认 · ") + session.targetName : L("Preview only · No input"))
                        .font(.headline).lineLimit(1)
                    Text("\(mode.title) · 正在读取主屏 · 剩余 \(session.seconds) 秒")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                }
                Spacer(minLength: 2)
                if connected {
                    Button("中断") { interrupt() }.buttonStyle(SkyButton())
                        .help("中断当前动作，保留会话")
                }
                Button(L("Stop  Esc")) { loop.stop() }.buttonStyle(SkyButton(primary: true, danger: true))
                    .help("结束协作并停止共享")
            }
            if loop.live {
                Text(loop.continuousClicks ? L("Clicks only · %@ left", loop.remainingInputs)
                     : "仅限绑定应用 · 最多 6 步 · 键鼠接管保留会话")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var prompts: some View {
        if let conversation = session.conversation, !connected {
            sharePanel(conversation)
        }
        if connected { decisions }
    }

    private var conversationContent: some View {
        VStack(alignment: .leading, spacing: 11) {
            if let conversation = session.conversation, connected {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: session.destination).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("已发送 \(conversation.imageCount) 张 · \(session.micActive ? "麦克风共享中" : "麦克风未共享")")
                }.font(.caption).foregroundStyle(.secondary)
            }
            preview
            if !loop.goal.isEmpty && loop.phase != .consent {
                HStack {
                    Spacer(minLength: 40)
                    Text(verbatim: loop.goal).textSelection(.enabled).padding(.horizontal, 13).padding(.vertical, 9)
                        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 15))
                }
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "paperplane.fill").foregroundStyle(Sky.accent)
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: loop.message).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    if let conversation = session.conversation, conversation.state == .connected {
                        Text(conversation.status).font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            if loop.phase == .streaming && !loop.draft.isEmpty {
                Text(verbatim: loop.draft).font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary).lineLimit(4)
            }
            if !loop.history.isEmpty {
                DisclosureGroup("已发出的动作（\(loop.history.count)）") {
                    ForEach(loop.history.indices, id: \.self) { i in
                        Text(loop.history[i].displayText).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.font(.callout)
            }
            metrics
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 2)
    }

    @ViewBuilder private var preview: some View {
        if let sample = loop.frozen ?? loop.latest, let image = NSImage(data: sample.frame.jpeg) {
            HStack {
                Text(loop.frozen == nil ? L("Main display · Live") : "已冻结当前画面，后台继续观察").font(.caption.bold())
                Spacer()
                Button(zoom ? L("Zoom out") : L("Zoom in")) { zoom.toggle() }.controlSize(.small)
            }
            let picture = Image(nsImage: image).resizable().scaledToFit().overlay {
                if case .click(let point) = loop.proposal {
                    GeometryReader { proxy in
                        Circle().stroke(.orange, lineWidth: 3).frame(width: 22, height: 22)
                            .position(x: proxy.size.width * point.x, y: proxy.size.height * point.y)
                    }
                }
            }
            if zoom {
                ScrollView([.horizontal, .vertical]) {
                    picture.frame(width: image.size.width, height: image.size.height)
                }.frame(height: 250)
            } else {
                picture.clipShape(RoundedRectangle(cornerRadius: 10))
                    .frame(maxWidth: .infinity, maxHeight: 184)
            }
        } else {
            HStack {
                ProgressView().controlSize(.small)
                Text("正在读取首帧…").foregroundStyle(.secondary)
            }
        }
    }

    private var metrics: some View {
        HStack(spacing: 9) {
            Text(L("%@ frames", loop.frames))
            Text(L("Encode %@ ms", session.captureMS))
            if let value = session.ocrMS { Text(L("OCR %@ ms", value)) }
            if let value = loop.firstDeltaMS { Text(L("First chunk %@ ms", value)) }
            if let value = loop.completionMS { Text(L("Total %@ ms", value)) }
        }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
    }

    @ViewBuilder private func sharePanel(_ conversation: RealtimeConversation) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if conversation.state == .preview {
                Text(mode == .cloud ? "允许按次向下列云服务上传主屏和近期记录？" :
                        mode == .local ? "允许向本机模型共享画面、文字和动作？" : "允许持续发送主屏变化、文字和动作？").font(.headline)
                Text(verbatim: session.destination).textSelection(.enabled).font(.callout)
                if mode == .cloud {
                    Text("每次请求包含最新主屏、任务和近期动作。开麦后按句上传语音，多步任务可能重复上传本句。即使使用本机中继，内容也会转发到云端。")
                        .font(.callout)
                }
                Text("画面包含通知和其他应用。麦克风默认关闭，切换页面或停止即结束共享。").font(.callout)
                if loop.automatic {
                    Text(session.wantsContinuousClicks
                         ? "仅在「\(session.targetName)」内根据最新画面连续点击，无需逐步确认。"
                         : "模型会根据最新画面自动执行后续步骤。仅限「\(session.targetName)」，最长 120 秒、最多 6 步，无需逐步确认。")
                    RealtimeClickOption(session: session)
                    if mode == .local {
                        Text("开麦后，本机模型可能反复接收本句语音，直到当前任务结束。")
                    }
                }
                if let device = RealtimeMic.devices.first(where: { $0.id == session.micDeviceID }) {
                    Toggle("同时共享麦克风和环境音 · " + device.name, isOn: $shareAudio)
                        .toggleStyle(.checkbox)
                }
                Button(loop.automatic ? "同意共享并允许连续操作" : "同意本次共享并连接") {
                    session.consentToSharing()
                }.buttonStyle(SkyButton(primary: true, danger: loop.automatic)).disabled(loop.latest == nil)
            } else {
                Text(conversation.status).font(.callout)
            }
        }.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            .padding(12).background(Color.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder private var decisions: some View {
        if loop.phase == .consent {
            VStack(alignment: .leading, spacing: 6) {
                Text("发送本张主屏、任务文字和本轮已发出的动作？").font(.headline)
                Text(verbatim: session.destination).font(.caption).textSelection(.enabled)
                ScrollView { Text(verbatim: loop.goal).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: 46)
                HStack {
                    Button(L("Refresh preview")) { loop.refresh() }.buttonStyle(SkyButton())
                    Spacer()
                    Button(L("Send this image only")) { loop.sendFrozen() }.buttonStyle(SkyButton(primary: true))
                }
            }.padding(11).background(Sky.accent.opacity(0.075), in: RoundedRectangle(cornerRadius: 13))
        } else if let action = loop.proposal {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: loop.phase == .ready ? L("Point only · %@", loop.goal) : action.displayText)
                    .font(.headline).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                if loop.phase == .proposed && loop.live && !loop.automatic {
                    HStack {
                        Button(L("Discard")) { interrupt() }.buttonStyle(SkyButton())
                        if loop.voiceApproval { Text(L("Or say “执行这一步”")).font(.caption) }
                        Spacer()
                        Button(L("Approve this step")) { loop.approve() }.buttonStyle(SkyButton(primary: true))
                    }
                }
            }.padding(11).frame(maxWidth: .infinity, alignment: .leading)
                .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 13))
        } else if !continuous && !loop.goal.isEmpty && loop.phase == .ready {
            Button(L("Replan using the latest frame")) { loop.refresh() }.buttonStyle(SkyButton())
        }
    }

    private func interrupt() {
        if let conversation = session.conversation { conversation.interrupt() } else { loop.interrupt() }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !session.voice.hint.isEmpty {
                Text(session.voice.hint).font(.caption).foregroundStyle(.secondary)
            }
            SkyComposer(text: Binding(get: { session.input }, set: { value in
                guard value != session.input else { return }
                if session.voice.busy { session.voice.stop() }
                if !typing || loop.phase != .ready || session.conversation?.speaking == true { interrupt() }
                typing = true
                session.input = value
            }), placeholder: remote ? "说说你想做什么…" : L("Point, click or type…"),
                        inputDisabled: false, canSend: !session.voice.busy && loop.latest != nil, submit: submit) {
                if continuous {
                    Button {
                        typing = false
                        if session.micActive { session.stopMic() } else { session.startMic() }
                    } label: {
                        Label(session.micActive ? L("Turn off mic") : "共享麦克风", systemImage: session.micActive ? "mic.slash.fill" : "mic")
                            .foregroundStyle(session.micActive ? Color.red : Sky.accent)
                    }.buttonStyle(.plain)
                    if session.micActive {
                        HStack(spacing: 3) {
                            ForEach(0..<10, id: \.self) { i in
                                Capsule().fill(session.micLevel * 10 > Double(i) ? Sky.accent : Sky.line)
                                    .frame(width: 3, height: CGFloat(6 + i))
                            }
                        }.accessibilityLabel("麦克风电平")
                    } else {
                        Text(mode == .cloud ? "按句上传到云端" : mode == .local ? "按句发送给本机模型" : "实时发送环境声音")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Button {
                        typing = false
                        session.toggleSpeech()
                    } label: {
                        Label(session.voice.busy ? L("End dictation") : "语音指令", systemImage: session.voice.busy ? "stop.circle.fill" : "mic")
                            .foregroundStyle(session.voice.busy ? Color.red : Sky.accent)
                    }.buttonStyle(.plain)
                    Text("换成…可改口，说「停止」结束").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func submit() {
        guard !session.voice.busy, loop.latest != nil else { return }
        typing = false
        if let conversation = session.conversation {
            conversation.submit(session.input)
            session.input = ""
        } else { loop.submit(session.input) }
    }
}
