import AssistantCore
import SwiftUI

private let accent = Color(red: 0.12, green: 0.44, blue: 0.89)

struct TaskAssistantView: View {
    let loop: TaskLoop
    @Bindable var voice: Dictation
    @State private var remote = false
    @State private var live = false
    @State private var endpoint = ""
    @State private var model = ""
    @State private var token = ""
    @State private var error = ""
    @State private var zoom = false

    private var stage: String {
        switch loop.phase {
        case .idle: "准备就绪"
        case .capturing: "截取主屏"
        case .consent: "等待发送许可"
        case .planning: "规划中"
        case .approval: "等待动作确认"
        case .acting: "正在操作"
        case .finished: "已结束"
        case .stopped: "已停止"
        case .failed: "任务中断"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "paperplane.fill")
                    .font(.title2).foregroundStyle(.white)
                    .frame(width: 34, height: 34).background(accent.gradient, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    Text(stage).font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if loop.phase.running {
                    Button(role: .destructive) { loop.stop() } label: {
                        Label("停止  Esc", systemImage: "stop.fill")
                    }.buttonStyle(.borderedProminent).tint(.red)
                } else if voice.busy {
                    Button("结束听写") { voice.stop() }.buttonStyle(.borderedProminent)
                } else {
                    Button { error = ""; live = false; loop.previewScreen() } label: {
                        Label("主屏预览", systemImage: "viewfinder")
                    }.help("仅在本地截图，排除助手窗口")
                }
            }.padding(.horizontal, 20).padding(.vertical, 12)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !loop.phase.running && loop.phase != .finished {
                        if !error.isEmpty {
                            notice(error, failed: true)
                        } else if loop.phase != .idle {
                            notice(loop.message, failed: loop.phase == .failed)
                        }
                        editor
                    } else {
                        review
                        notice(loop.message, failed: false)
                    }
                }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            if case .remote(let destination, _) = loop.mode, loop.phase == .consent {
                VStack(alignment: .leading, spacing: 4) {
                    Label("发送主屏截图、任务文字和已发出动作？", systemImage: "arrow.up.circle")
                        .font(.headline)
                    Text(verbatim: destination).font(.callout).textSelection(.enabled)
                    Text("包括主屏上的通知和其他应用内容。").font(.caption)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.vertical, 10)
                .background(accent.opacity(0.09))
            }
            HStack(spacing: 10) { controls }
                .controlSize(.large).padding(.horizontal, 20).padding(.vertical, 14)
        }
        .background(.regularMaterial)
        .tint(accent)
        .onChange(of: loop.phase) { _, _ in zoom = false }
    }

    private var subtitle: String {
        if voice.busy { return "语音只在本机识别" }
        if !loop.phase.running && loop.phase != .finished {
            return remote ? "逐张确认发送 · 默认只预览" : "离线模拟 · 不会操作电脑"
        }
        switch loop.mode {
        case .demo: return "离线模拟 · 虚拟便签"
        case .local: return "仅本地预览"
        case .remote(_, let enabled):
            return enabled ? "真实输入 · 已发出 \(loop.history.count) / \(TaskLoop.maxActions) 步" : "模型预览 · 不执行动作"
        }
    }

    @ViewBuilder private var editor: some View {
        Picker("工作模式", selection: $remote) {
            Text("离线模拟").tag(false)
            Text("视觉模型").tag(true)
        }.labelsHidden().pickerStyle(.segmented).disabled(voice.busy)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(remote ? "描述任务" : "想在便签上写什么？").font(.headline)
                Spacer()
                Button {
                    error = ""
                    voice.busy ? voice.stop() : voice.start()
                } label: {
                    Label(voice.busy ? "结束" : "听写", systemImage: voice.busy ? "stop.circle.fill" : "mic")
                }.buttonStyle(.borderless)
            }
            TextField(remote ? "例如：找到搜索框并点击" : "例如：周六早上去海边散步", text: $voice.text, axis: .vertical)
                .lineLimit(3...6).font(.body).textFieldStyle(.plain).disabled(voice.busy)
            if !voice.hint.isEmpty { Text(voice.hint).font(.callout).foregroundStyle(.secondary) }
        }.padding(14).background(.background, in: RoundedRectangle(cornerRadius: 12))
        if remote {
            VStack(alignment: .leading, spacing: 9) {
                Text("Chat Completions 接口").font(.headline)
                TextField("https://…/v1/chat/completions", text: $endpoint)
                HStack {
                    TextField("视觉模型名称", text: $model)
                    SecureField("令牌（可选）", text: $token)
                }
                Text("仅在本次打开期间保留。请核实服务地址。").font(.caption).foregroundStyle(.secondary)
            }.textFieldStyle(.roundedBorder)
            Toggle("为本次任务启用真实输入，每步都需确认", isOn: $live).toggleStyle(.checkbox)
            if live {
                Text("请先打开目标应用。点击和打字可能改变数据，请勿用于敏感操作。")
                    .font(.callout).foregroundStyle(.orange)
            }
        } else {
            note
            Text("模拟器会点击虚拟便签，再写下你的原文。无需联网、录屏或辅助功能权限。")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private var note: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("虚拟便签", systemImage: "note.text").font(.caption.bold()).foregroundStyle(.secondary)
            ZStack {
                if case .type(let value) = loop.history.last, loop.mode == .demo {
                    Text(value).font(.title3).textSelection(.enabled)
                } else if loop.history.count == 1 && loop.mode == .demo {
                    Label("已选中输入区", systemImage: "cursorarrow.click.2").foregroundStyle(accent)
                } else {
                    Text("等待输入").foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, minHeight: 65)
        }.padding(14).background(.yellow.opacity(0.11), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private var review: some View {
        if !loop.goal.isEmpty {
            Text(loop.goal).font(.headline).lineLimit(3).textSelection(.enabled)
        }
        if loop.mode == .demo { note }
        if let frame = loop.frame, let image = NSImage(data: frame.jpeg) {
            HStack {
                Label("主显示器 · 已排除助手", systemImage: "display").font(.caption)
                Spacer()
                Button(zoom ? "适合窗口" : "放大检查") { zoom.toggle() }
            }
            let preview = Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                .overlay {
                    if case .click(let p) = loop.proposal {
                        GeometryReader { geo in
                            Circle().stroke(.red, lineWidth: 3).frame(width: 18, height: 18)
                                .shadow(color: .white, radius: 1)
                                .position(x: geo.size.width * p.x, y: geo.size.height * p.y)
                        }
                    }
                }
            if zoom {
                ScrollView([.horizontal, .vertical]) {
                    preview.frame(width: image.size.width, height: image.size.height)
                }.frame(height: 300)
            } else {
                preview.clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        if !loop.history.isEmpty {
            DisclosureGroup("已发出动作（\(loop.history.count)）") {
                ForEach(loop.history.indices, id: \.self) { i in
                    Text("\(i + 1). \(loop.history[i].description)").frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        if case .remote(_, let live) = loop.mode {
            if let action = loop.proposal {
                VStack(alignment: .leading, spacing: 6) {
                    Text("模型建议").font(.caption.bold()).foregroundStyle(.secondary)
                    Text(action.description).font(.headline).textSelection(.enabled)
                    if live {
                        Text("截图 30 秒后失效。将尝试激活「\(loop.frame?.targetName ?? "未知应用")」。点击按屏幕位置执行，输入发往焦点所在处。")
                    }
                }.padding(12).background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private func notice(_ message: String, failed: Bool) -> some View {
        Label(message, systemImage: failed ? "exclamationmark.triangle" : "info.circle")
            .font(.callout).foregroundStyle(failed ? Color.orange : Color.secondary)
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }

    @ViewBuilder private var controls: some View {
        switch loop.phase {
        case .idle, .failed, .stopped:
            Spacer()
            Button(remote ? "截图并检查" : "开始模拟", action: start)
                .disabled(voice.busy || voice.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .buttonStyle(.borderedProminent)
        case .consent, .approval:
            Button("重新截图") { loop.recapture() }
            Spacer()
            if loop.phase == .consent {
                Button("同意发送这一张") { loop.consentToSend() }.buttonStyle(.borderedProminent)
            } else {
                Button("确认执行这一步") { loop.approveAction() }.buttonStyle(.borderedProminent).tint(.orange)
            }
        case .finished:
            Spacer()
            Button("返回编辑") { loop.reset() }.buttonStyle(.borderedProminent)
        default:
            ProgressView().controlSize(.small)
            Text(stage).foregroundStyle(.secondary)
            Spacer()
        }
    }

    private func start() {
        error = ""
        voice.stop()
        if remote {
            do {
                let planner = try ChatPlanner(endpoint: endpoint, model: model, bearer: token)
                if live && !AXIsProcessTrusted() { throw AssistantError(MacDesktop.inputHelp) }
                loop.startRemote(voice.text, planner: planner,
                                 destination: planner.endpoint.absoluteString + " · " + planner.model, live: live)
                live = false
            } catch {
                self.error = error.localizedDescription
            }
        } else {
            loop.startDemo(voice.text)
        }
    }
}
