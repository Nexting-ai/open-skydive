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
            Picker(L("Workspace"), selection: $tab) {
                Text(L("Practice")).tag(0)
                Text(L("Live")).tag(3)
                Text(L("Find text")).tag(1)
                Text(L("Tasks")).tag(2)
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
    private let examples = [
        (title: L("Point to task"), command: "point to todo"),
        (title: L("Click task"), command: "click todo"),
        (title: L("Click Focus"), command: "click focus"),
        (title: L("Write a long note"), command: "type " + L("Take a walk by the sea today and pick up milk and bread on the way home."))
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(L("Virtual desktop"), systemImage: "rectangle.on.rectangle").font(.headline)
                Text(L("Offline · No Mac input")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if lab.running {
                    Button(L("Stop  Esc"), role: .destructive) { lab.stop() }
                        .buttonStyle(.borderedProminent).tint(.red)
                } else {
                    Button(L("Reset")) { lab.reset(); voice.text = "" }.disabled(voice.busy)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    desktop
                    Text(lab.message).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 2)) {
                        ForEach(examples.indices, id: \.self) { index in
                            Button(examples[index].title) {
                                lab.submit(examples[index].command)
                            }.controlSize(.small)
                        }
                    }.disabled(voice.busy)
                    Text(L("Start a long note, then click Focus while it types to switch tasks."))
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
                }.buttonStyle(.plain).help(voice.busy ? L("End dictation") : L("On-device dictation"))
                TextField(L("Try “click todo”"), text: $voice.text)
                    .textFieldStyle(.plain).focused($editing).onSubmit(run).disabled(voice.busy)
                Button(action: run) {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 26))
                }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
                    .disabled(voice.text.isEmpty || voice.busy).help(L("Run on the virtual desktop"))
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
                Text(L("My desk")).font(.headline)
                Spacer()
                Text(lab.todoDone ? L("Task  1 / 1") : L("Task  0 / 1")).monospacedDigit().font(.caption)
            }.foregroundStyle(.white).padding(.bottom, 14)
            VStack(spacing: 8) {
                tile(.note, icon: "note.text", color: .orange,
                     value: lab.note.isEmpty ? L("Empty note") : lab.note)
                tile(.todo, icon: lab.todoDone ? "checkmark.circle.fill" : "circle", color: .teal,
                     value: lab.todoDone ? L("Done · Tidy the desk") : L("Tidy the desk"))
                tile(.focus, icon: lab.focusOn ? "moon.fill" : "moon", color: .indigo,
                     value: lab.focusOn ? L("On") : L("Off"))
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
                Text(target.displayName).font(.caption.bold()).foregroundStyle(.secondary)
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
                Label(guide.running ? L("Reading the main display locally") : L("Find text on screen"), systemImage: "text.viewfinder")
                    .font(.headline)
                Spacer()
                if guide.running {
                    Button(L("Stop  Esc"), role: .destructive) { guide.stop() }
                        .buttonStyle(.borderedProminent).tint(.red)
                }
            }
            TextField(L("Text to highlight"), text: $guide.query)
                .controlSize(.large).textFieldStyle(.roundedBorder)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(guide.message).font(.body).fixedSize(horizontal: false, vertical: true)
                    if let time = guide.milliseconds {
                        Text(L("Frames %@ · Latest %@ ms", guide.count, time))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Divider()
                    Label(L("Apple Vision reads Chinese and English locally for up to 60 seconds, excluding this window."), systemImage: "display")
                    Label(L("No uploads, clicks or typing. The orange markers let clicks through."), systemImage: "lock")
                    Label(L("Change the query anytime. Leaving this tab stops recognition and clears markers."), systemImage: "rectangle.dashed")
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !guide.running {
                Button(L("Allow continuous local reading of the main display")) { guide.start() }
                    .controlSize(.large).buttonStyle(.borderedProminent)
                    .disabled(guide.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(20)
    }
}
