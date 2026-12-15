import SwiftUI
import AssistantCore

struct LiveView: View {
    let session: LiveSession
    private var loop: LiveLoop { session.loop }
    @State private var remote = false
    @State private var allowInput = false
    @State private var allowVoice = false
    @State private var endpoint = ""
    @State private var model = ""
    @State private var token = ""
    @State private var error = ""
    @State private var zoom = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if loop.active {
                header
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        preview
                        Text(loop.message).font(.callout).fixedSize(horizontal: false, vertical: true)
                        metrics
                        if loop.phase == .streaming && !loop.draft.isEmpty {
                            Text(verbatim: loop.draft).font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary).lineLimit(4)
                        }
                        if !loop.history.isEmpty {
                            DisclosureGroup("本次任务已发出的动作（\(loop.history.count)）") {
                                ForEach(loop.history.indices, id: \.self) { i in
                                    Text(loop.history[i].description).frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }.font(.callout)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                decisions
                composer
            } else {
                settings
            }
        }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onChange(of: loop.proposal) { _, _ in session.mark() }
            .onChange(of: loop.phase) { _, _ in session.mark(); zoom = false }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("实时协作", systemImage: "cursorarrow.motionlines").font(.title2.bold())
            Picker("规划方式", selection: $remote) {
                Text("本机口令").tag(false)
                Text("流式视觉模型").tag(true)
            }.labelsHidden().pickerStyle(.segmented)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !error.isEmpty || loop.message != "尚未开始" {
                        Text(error.isEmpty ? loop.message : error).foregroundStyle(.orange)
                    }
                    if remote {
                        Text("支持 SSE 的 Chat Completions 接口").font(.headline)
                        TextField("https://…/v1/chat/completions", text: $endpoint)
                        HStack {
                            TextField("视觉模型名称", text: $model)
                            SecureField("可选令牌", text: $token)
                        }
                        Text("发送前会冻结画面。逐张确认后，模型才能看到该图、指令和本任务已发出的动作。语音只在本机转文字。")
                    } else {
                        Text("本机识别 · 不联网").font(.headline)
                        VStack(alignment: .leading, spacing: 12) {
                            Label("指向 搜索　只在屏幕上圈出文字", systemImage: "scope")
                            Label("点击 搜索　只匹配唯一目标", systemImage: "cursorarrow.click")
                            Label("输入 你好　在已选文本框里打字", systemImage: "keyboard")
                        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(.blue.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                    }
                    Text("点麦克风说出指令，用「换成…」改口，说「停止」结束。").foregroundStyle(.secondary)
                    Divider()
                    Toggle("本次允许真实点击和打字", isOn: $allowInput)
                    if allowInput {
                        Text("请先切到目标应用，再回到助手。将绑定最近的外部应用，每一步需单独确认。请使用无敏感信息的测试窗口。")
                        Toggle("也允许用「执行这一步」确认当前动作", isOn: $allowVoice)
                        if allowVoice {
                            Text("周围声音也可能被识别为确认。请在安静环境使用，切勿处理敏感操作。").foregroundStyle(.orange)
                        }
                    }
                }.fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading).textFieldStyle(.roundedBorder)
            }
            Text("开启后连续读取主屏，排除助手窗口。最长 2 分钟，最多 6 步。可以随时停止或切走。")
                .font(.callout).foregroundStyle(.secondary)
            Button(action: start) {
                Text(allowInput ? "同意读取主屏并开启逐步操作" : "同意读取主屏 · 仅预览")
                    .frame(maxWidth: .infinity)
            }.buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    private func start() {
        error = ""
        do {
            let planner = remote ? try ChatPlanner(endpoint: endpoint, model: model, bearer: token) : nil
            session.start(planner: planner, live: allowInput, voiceApproval: allowVoice)
            if loop.active { allowInput = false; allowVoice = false }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private var header: some View {
        HStack {
            Circle().fill(loop.live ? Color.orange : Color.green).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 3) {
                Text(loop.live ? "真实输入 · " + session.targetName : "仅预览 · 不操作电脑")
                    .font(.headline).lineLimit(1)
                Text("\(loop.remote ? "流式模型" : "本机口令") · 正在读取主屏 · \(session.seconds) 秒")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            Button("停止  Esc", role: .destructive) { loop.stop() }
                .buttonStyle(.borderedProminent).tint(.red)
        }
    }

    @ViewBuilder private var preview: some View {
        if let sample = loop.frozen ?? loop.latest, let image = NSImage(data: sample.frame.jpeg) {
            HStack {
                Text(loop.frozen == nil ? "实时主屏" : "冻结预览 · 后台继续观察").font(.caption.bold())
                Spacer()
                Button(zoom ? "缩小" : "放大检查") { zoom.toggle() }.controlSize(.small)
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
                }.frame(height: 260)
            } else {
                picture.frame(maxWidth: .infinity, maxHeight: 184).clipShape(RoundedRectangle(cornerRadius: 10))
            }
        } else { ProgressView().controlSize(.small) }
    }

    private var metrics: some View {
        HStack(spacing: 10) {
            Text("\(loop.frames) 帧")
            Text("编码 \(session.captureMS) ms")
            if let value = session.ocrMS { Text("识别 \(value) ms") }
            if let value = loop.firstDeltaMS { Text("首段 \(value) ms") }
            if let value = loop.completionMS { Text("完整 \(value) ms") }
        }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
    }

    @ViewBuilder private var decisions: some View {
        if loop.phase == .consent {
            VStack(alignment: .leading, spacing: 6) {
                Text("发送本张主屏、以下文字和本任务已发出的动作？").font(.headline)
                Text(verbatim: session.destination).font(.caption).textSelection(.enabled)
                ScrollView { Text(verbatim: loop.goal).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 48)
                HStack {
                    Button("更新预览") { loop.refresh() }
                    Spacer()
                    Button("同意发送这一张") { loop.sendFrozen() }.buttonStyle(.borderedProminent)
                }
            }.padding(10).background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        } else if let action = loop.proposal {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: loop.phase == .ready ? "仅指向 · " + loop.goal : action.description).font(.headline).fixedSize(horizontal: false, vertical: true)
                if loop.phase == .proposed && loop.live {
                    HStack {
                        Button("放弃") { loop.interrupt() }
                        if loop.voiceApproval { Text("或说「执行这一步」").font(.caption) }
                        Spacer()
                        Button("确认执行这一步") { loop.approve() }.buttonStyle(.borderedProminent).tint(.orange)
                    }
                }
            }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
        } else if loop.phase == .streaming || loop.phase == .executing {
            Button("中断当前动作，继续协作") { loop.interrupt() }
        } else if !loop.goal.isEmpty && loop.phase == .ready {
            Button("用最新画面重新规划") { loop.refresh() }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !session.voice.hint.isEmpty {
                Text(session.voice.hint).font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button { session.toggleSpeech() } label: {
                    Image(systemName: session.voice.busy ? "stop.circle.fill" : "mic.fill")
                }.help(session.voice.busy ? "结束听写" : "本机实时听写")
                TextField(loop.remote ? "输入任务或改口" : "指向、点击或输入…", text: Binding(
                    get: { session.input },
                    set: { value in
                        if session.voice.busy { session.voice.stop() }
                        loop.interrupt()
                        session.input = value
                    }
                )).textFieldStyle(.roundedBorder).onSubmit(submit)
                Button("提交", action: submit).disabled(session.input.isEmpty || session.voice.busy)
            }.controlSize(.large)
        }
    }

    private func submit() {
        guard !session.voice.busy else { return }
        loop.submit(session.input)
    }
}
