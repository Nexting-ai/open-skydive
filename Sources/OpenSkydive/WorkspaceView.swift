import SwiftUI
import AssistantCore

enum Sky {
    static let accent = Studio.graphite
    static let paper = Color(nsColor: .textBackgroundColor)
    static let ink = Color.primary
    static let line = Color.primary.opacity(0.10)
}

struct SkyButton: ButtonStyle {
    var primary = false
    var danger = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .medium))
            .foregroundStyle(primary ? (danger ? Color.white : Sky.paper) : Sky.ink)
            .padding(.horizontal, 13).padding(.vertical, 8)
            .background(primary ? (danger ? Color(red: 0.78, green: 0.17, blue: 0.16) : Sky.ink)
                        : Color.primary.opacity(0.055), in: Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.68 : 1) : 0.42)
            .contentShape(Capsule())
    }
}

struct SkyComposer<Accessory: View>: View {
    @Binding var text: String
    let placeholder: String
    let inputDisabled: Bool
    let canSend: Bool
    let submit: () -> Void
    @ViewBuilder var accessory: () -> Accessory
    @FocusState private var editing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(placeholder, text: $text)
                .font(.system(size: 15)).textFieldStyle(.plain)
                .focused($editing).onSubmit(send).disabled(inputDisabled)
                .padding(.horizontal, 4).padding(.top, 3)
            HStack(spacing: 10) {
                accessory()
                Spacer(minLength: 2)
                Button(action: send) {
                    Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Sky.paper).frame(width: 31, height: 31)
                        .background(Sky.ink.opacity(ready ? 1 : 0.25), in: Circle())
                }.buttonStyle(.plain).disabled(!ready).help("发送指令（回车）")
                    .accessibilityLabel("发送指令")
            }
        }.padding(12)
            .background(Sky.paper, in: RoundedRectangle(cornerRadius: 21))
            .overlay(RoundedRectangle(cornerRadius: 21).stroke(editing ? Sky.accent.opacity(0.6) : Sky.line))
            .shadow(color: .black.opacity(0.055), radius: 8, y: 3)
            .onAppear { if !inputDisabled { editing = true } }
    }

    private var ready: Bool {
        canSend && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send() {
        guard ready else { return }
        submit()
        editing = true
    }
}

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
            HStack(spacing: 3) {
                page(0, "离线演练", "square.on.square")
                page(3, "实时协作", "waveform")
                page(1, "本机指路", "scope")
                page(2, "任务助手", "checklist")
            }.padding(.horizontal, 12).padding(.vertical, 9)
                .disabled(loop.phase.running || voice.busy || practiceVoice.busy)
            Divider()
            ZStack {
                if tab == 0 {
                    PracticeView(lab: lab, voice: practiceVoice) { tab = 3 }
                } else if tab == 3 {
                    LiveView(session: live)
                } else if tab == 1 {
                    GuideView(guide: guide)
                }
                if tab == 2 || enteredTask {
                    TaskAssistantView(loop: loop, voice: voice)
                        .opacity(tab == 2 ? 1 : 0)
                        .allowsHitTesting(tab == 2)
                        .accessibilityHidden(tab != 2)
                        .disabled(tab != 2)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Sky.paper.opacity(0.72))
        }.tint(Sky.accent)
        .onChange(of: tab) { _, newTab in
            if newTab != 3 && live.loop.active { live.loop.stop() }
            if newTab == 2 { enteredTask = true }
            if lab.running { lab.stop() }
            guide.stop()
        }
    }

    private func page(_ index: Int, _ label: String, _ icon: String) -> some View {
        let selected = tab == index
        return Button { tab = index } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(index == 3 || selected ? Sky.accent : .secondary)
                Text(label).lineLimit(1)
            }.font(.system(size: 13, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Sky.accent : .primary)
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .background(selected ? Sky.accent.opacity(0.11) : .clear, in: Capsule())
                .contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct PracticeView: View {
    let lab: Playground
    @Bindable var voice: Dictation
    let openLive: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lastCommand = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "paperplane.fill").foregroundStyle(Sky.accent)
                Text("虚拟桌面").font(.headline)
                Spacer()
                if lab.running {
                    Button("停止  Esc") { lab.stop() }.buttonStyle(SkyButton(primary: true, danger: true))
                } else {
                    Button { lab.reset(); voice.text = ""; lastCommand = "" } label: {
                        Label("重置", systemImage: "arrow.counterclockwise")
                    }.buttonStyle(.plain).foregroundStyle(.secondary).disabled(voice.busy)
                }
            }.frame(height: 32)
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if lastCommand.isEmpty {
                        Text("想让电脑做点什么？").font(.system(size: 24, weight: .semibold))
                        Text("先在这里试试。不会读取屏幕，也不会操作你的电脑。")
                            .foregroundStyle(.secondary).padding(.top, -8)
                    } else {
                        HStack {
                            Spacer(minLength: 36)
                            Text(verbatim: lastCommand).lineLimit(2)
                                .padding(.horizontal, 14).padding(.vertical, 9)
                                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
                        }
                    }
                    desktop
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: lab.running ? "ellipsis.circle" : "cursorarrow.rays")
                            .foregroundStyle(Sky.accent)
                        Text(lab.running ? "正在演练，随时可以换一条指令。" : lab.message)
                            .fixedSize(horizontal: false, vertical: true)
                    }.font(.callout)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 2)
            }
            if !voice.hint.isEmpty { Text(voice.hint).font(.caption).foregroundStyle(.secondary) }
            HStack(spacing: 7) {
                example("写一张便签", "输入 今天去海边散步，回家前记得买牛奶和面包。")
                example("点击待办", "点击待办")
                example("指向专注", "指向专注")
            }.disabled(voice.busy)
            SkyComposer(text: $voice.text, placeholder: "输入指令，或用麦克风听写", inputDisabled: voice.busy,
                        canSend: !voice.busy, submit: { run(voice.text); voice.text = "" }) {
                Button {
                    if voice.busy { voice.stop() }
                    else {
                        if lab.running { lab.stop() }
                        voice.start()
                    }
                } label: {
                    Label(voice.busy ? "结束听写" : "本机听写", systemImage: voice.busy ? "stop.circle.fill" : "mic")
                        .foregroundStyle(voice.busy ? Color.red : Color.secondary)
                }.buttonStyle(.plain)
                Divider().frame(height: 14)
                Button(action: openLive) {
                    HStack(spacing: 5) {
                        Text("进入实时协作")
                        Image(systemName: "arrow.up.right").font(.caption)
                    }.foregroundStyle(Sky.accent).fontWeight(.medium)
                }.buttonStyle(.plain).disabled(voice.busy)
            }
        }.padding(.horizontal, 20).padding(.vertical, 16)
    }

    private func example(_ title: String, _ command: String) -> some View {
        Button(title) { run(command) }.buttonStyle(SkyButton())
    }

    private func run(_ command: String) {
        guard !voice.busy else { return }
        lastCommand = command
        lab.submit(command)
    }

    private var desktop: some View {
        VStack(spacing: 10) {
            tile(.note, "note.text", .orange, lab.note.isEmpty ? "等待写入…" : lab.note)
            HStack(spacing: 10) {
                tile(.todo, lab.todoDone ? "checkmark.circle.fill" : "circle", Sky.accent,
                     lab.todoDone ? "整理桌面 · 已完成" : "整理桌面")
                tile(.focus, lab.focusOn ? "moon.fill" : "moon", .indigo,
                     lab.focusOn ? "专注已开启" : "专注已关闭")
            }
        }.padding(17)
            .background {
                ZStack {
                    Sky.accent.opacity(0.075)
                    Canvas { context, size in
                        for x in stride(from: CGFloat(6), to: size.width, by: 12) {
                            for y in stride(from: CGFloat(6), to: size.height, by: 12) {
                                let path = Path(ellipseIn: CGRect(x: x, y: y, width: 1.3, height: 1.3))
                                context.fill(path, with: .color(Sky.accent.opacity(0.18)))
                            }
                        }
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 20))
            }
            .overlay {
                if let pointer = lab.pointer {
                    GeometryReader { area in
                        Image(systemName: "cursorarrow").font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(Sky.paper).frame(width: 32, height: 32)
                            .background(Sky.accent, in: Circle()).shadow(color: .black.opacity(0.14), radius: 4)
                            .position(x: pointer == .todo ? area.size.width / 2 - 28 : area.size.width - 39,
                                      y: pointer == .note ? 42 : area.size.height - 69)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: pointer)
                    }.allowsHitTesting(false)
                }
            }.disabled(voice.busy)
    }

    private func tile(_ target: Playground.Target, _ icon: String, _ color: Color, _ value: String) -> some View {
        Button { run("点击" + target.rawValue) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: icon).foregroundStyle(color)
                    Text(target.rawValue).font(.system(size: 13, weight: .semibold))
                }
                Text(verbatim: value).foregroundStyle(.secondary).lineLimit(target == .note ? 2 : 1)
                    .truncationMode(.head)
            }.padding(13).frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: target == .note ? 86 : 76, alignment: .topLeading)
                .background(Sky.paper, in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(lab.selected == target ? Sky.accent : Sky.line))
                .shadow(color: .black.opacity(0.04), radius: 3, y: 2)
        }.buttonStyle(.plain).help(value)
    }
}

private struct GuideView: View {
    @Bindable var guide: GuideSession

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Label(guide.running ? "正在本机识别主屏" : "在屏幕上找文字", systemImage: "scope")
                    .font(.title3.bold())
                Spacer()
                if guide.running {
                    Button("停止  Esc") { guide.stop() }.buttonStyle(SkyButton(primary: true, danger: true))
                }
            }
            TextField("输入要标记的文字", text: $guide.query).controlSize(.large).textFieldStyle(.roundedBorder)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(guide.message)
                    if let time = guide.milliseconds {
                        Text("已识别 \(guide.count) 帧 · 最近一帧处理耗时 \(time) ms").font(.caption.monospacedDigit())
                    }
                    Divider()
                    Label("只在本机读取主屏，排除助手窗口，最长 60 秒。", systemImage: "display")
                    Label("不上传画面或文字，不点击或打字。", systemImage: "lock")
                    Label("换词即可重新定位，切走此页会停止识别。", systemImage: "text.cursor")
                }.frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            }
            if !guide.running {
                Button("同意在本机连续识别主屏") { guide.start() }
                    .buttonStyle(SkyButton(primary: true))
                    .disabled(guide.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(20)
    }
}
