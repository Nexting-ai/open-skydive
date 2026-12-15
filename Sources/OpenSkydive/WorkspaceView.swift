import SwiftUI
import AssistantCore

struct WorkspaceView: View {
    let loop: TaskLoop
    let voice: Dictation
    let practiceVoice: Dictation
    let lab: Playground
    let guide: GuideSession
    let live: LiveSession
    @State private var tab = 0
    @State private var enteredTask = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("工作区", selection: $tab) {
                Text("实时演练").tag(0)
                Text("实时协作").tag(3)
                Text("本机指路").tag(1)
                Text("任务助手").tag(2)
            }.pickerStyle(.segmented).labelsHidden()
                .padding(.horizontal, 20).padding(.vertical, 10)
                .disabled(loop.phase.running || voice.busy || practiceVoice.busy)
            Divider()
            ZStack {
                if tab == 0 {
                    PracticeView(lab: lab, voice: practiceVoice)
                } else if tab == 3 {
                    LiveView(session: live)
                } else if tab == 1 {
                    GuideView(guide: guide)
                }
                // Keep the in-memory model settings while the user switches tabs.
                if tab == 2 || enteredTask {
                    TaskAssistantView(loop: loop, voice: voice)
                        .opacity(tab == 2 ? 1 : 0)
                        .allowsHitTesting(tab == 2)
                        .accessibilityHidden(tab != 2)
                        .disabled(tab != 2)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: tab) { _, newTab in
            if newTab != 3 && live.loop.active { live.loop.stop() }
            if newTab == 2 { enteredTask = true }
            if lab.running { lab.stop() }
            guide.stop()
        }
    }
}

private struct PracticeView: View {
    let lab: Playground
    @Bindable var voice: Dictation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var editing: Bool
    private let examples = ["指向待办", "点击待办", "点击专注", "输入 今天想去海边散步，回家之前记得买牛奶和面包。"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("虚拟桌面", systemImage: "rectangle.on.rectangle").font(.headline)
                Text("离线 · 无系统输入").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if lab.running {
                    Button("停止  Esc", role: .destructive) { lab.stop() }
                        .buttonStyle(.borderedProminent).tint(.red)
                } else {
                    Button("重置") { lab.reset(); voice.text = "" }.disabled(voice.busy)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    desktop
                    Text(lab.message).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        ForEach(examples.indices, id: \.self) { index in
                            Button(index == 3 ? "写长便签" : examples[index]) {
                                lab.submit(examples[index])
                            }.controlSize(.small)
                        }
                    }.disabled(voice.busy)
                    Text("试试先写长便签，在打字时点「点击专注」。助手会立刻改做新任务。")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if !voice.hint.isEmpty { Text(voice.hint).font(.caption) }
            HStack(spacing: 10) {
                Button {
                    if voice.busy {
                        voice.stop()
                    } else {
                        if lab.running { lab.stop() }
                        voice.start()
                    }
                } label: {
                    Image(systemName: voice.busy ? "stop.circle.fill" : "mic.fill")
                        .font(.title3).foregroundStyle(voice.busy ? Color.red : Color.secondary)
                }.buttonStyle(.plain).help(voice.busy ? "结束听写" : "本机听写")
                TextField("输入指令，如「点击待办」", text: $voice.text)
                    .textFieldStyle(.plain).focused($editing).onSubmit(run).disabled(voice.busy)
                Button(action: run) {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 26))
                }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
                    .disabled(voice.text.isEmpty || voice.busy).help("在虚拟桌面运行")
            }.padding(12).background(.background, in: RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).stroke(.secondary.opacity(0.22)))
        }.padding(20).onAppear { editing = true }
    }

    private func run() {
        guard !voice.busy else { return }
        lab.submit(voice.text)
        voice.text = ""
        editing = true
    }

    private var desktop: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "paperplane.fill")
                Text("我的工作台").font(.headline)
                Spacer()
                Text(lab.todoDone ? "待办  1 / 1" : "待办  0 / 1").monospacedDigit().font(.caption)
            }.foregroundStyle(.white).padding(.bottom, 14)
            VStack(spacing: 8) {
                tile(.note, icon: "note.text", color: .orange,
                     value: lab.note.isEmpty ? "还没有内容" : lab.note)
                tile(.todo, icon: lab.todoDone ? "checkmark.circle.fill" : "circle", color: .teal,
                     value: lab.todoDone ? "已完成 · 整理桌面" : "整理桌面")
                tile(.focus, icon: lab.focusOn ? "moon.fill" : "moon", color: .indigo,
                     value: lab.focusOn ? "已开启" : "已关闭")
            }.overlay(alignment: .topTrailing) {
                if lab.pointer != nil {
                    Image(systemName: "cursorarrow").font(.system(size: 23, weight: .bold))
                        .foregroundStyle(.white).shadow(color: .black.opacity(0.8), radius: 2)
                        .padding(7).background(.blue, in: Circle())
                        .offset(x: -14, y: CGFloat(lab.scrollIndex) * 74 + 14)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: lab.scrollIndex)
                        .allowsHitTesting(false)
                }
            }
        }.padding(16).background(
            LinearGradient(colors: [Color(red: 0.10, green: 0.16, blue: 0.33),
                                    Color(red: 0.18, green: 0.40, blue: 0.52)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 19))
    }

    private func tile(_ target: Playground.Target, icon: String, color: Color, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title2).foregroundStyle(color).frame(width: 27)
            VStack(alignment: .leading, spacing: 3) {
                Text(target.rawValue).font(.caption.bold()).foregroundStyle(.secondary)
                Text(value).lineLimit(2).truncationMode(.head)
            }
            Spacer(minLength: 42)
        }.padding(.horizontal, 14).frame(height: 66)
            .background(.background, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(lab.selected == target ? color : .clear, lineWidth: 2))
            .help(value)
    }
}

private struct GuideView: View {
    @Bindable var guide: GuideSession

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label(guide.running ? "正在本机识别主屏" : "在屏幕上找文字", systemImage: "text.viewfinder")
                    .font(.headline)
                Spacer()
                if guide.running {
                    Button("停止  Esc", role: .destructive) { guide.stop() }
                        .buttonStyle(.borderedProminent).tint(.red)
                }
            }
            TextField("输入要标记的文字", text: $guide.query)
                .controlSize(.large).textFieldStyle(.roundedBorder)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(guide.message).font(.body).fixedSize(horizontal: false, vertical: true)
                    if let time = guide.milliseconds {
                        Text("已识别 \(guide.count) 帧 · 最近一帧处理耗时 \(time) ms")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Divider()
                    Label("最多连续读取主屏 60 秒。使用 Apple Vision 在本机识别中英文，排除助手窗口。", systemImage: "display")
                    Label("屏幕画面和文字不上传，不点击、不打字。橙色框不会挡住鼠标。", systemImage: "lock")
                    Label("可随时改词。切走此页会停止识别并清除标记。", systemImage: "rectangle.dashed")
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !guide.running {
                Button("同意在本机连续识别主屏") { guide.start() }
                    .controlSize(.large).buttonStyle(.borderedProminent)
                    .disabled(guide.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(20)
    }
}
