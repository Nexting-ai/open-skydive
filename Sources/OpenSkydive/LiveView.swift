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
                            DisclosureGroup(L("Sent actions (%@)", loop.history.count)) {
                                ForEach(loop.history.indices, id: \.self) { i in
                                    Text(loop.history[i].displayText).frame(maxWidth: .infinity, alignment: .leading)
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
            Label(L("Live"), systemImage: "cursorarrow.motionlines").font(.title2.bold())
            Picker(L("Planner"), selection: $remote) {
                Text(L("Local commands")).tag(false)
                Text(L("Streaming vision")).tag(true)
            }.labelsHidden().pickerStyle(.segmented)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !error.isEmpty || loop.message != L("Not started") {
                        Text(error.isEmpty ? loop.message : error).foregroundStyle(.orange)
                    }
                    if remote {
                        Text(L("Chat Completions endpoint with SSE")).font(.headline)
                        TextField("https://…/v1/chat/completions", text: $endpoint)
                        HStack {
                            TextField(L("Vision model name"), text: $model)
                            SecureField(L("Optional token"), text: $token)
                        }
                        Text(L("Each request needs approval to share one frozen frame, the command and previous actions. Speech is transcribed locally."))
                    } else {
                        Text(L("On this Mac · Offline")).font(.headline)
                        VStack(alignment: .leading, spacing: 12) {
                            Label(L("指向 Search · Highlight text"), systemImage: "scope")
                            Label(L("点击 Search · Click one unique match"), systemImage: "cursorarrow.click")
                            Label(L("输入 Hello · Type in the focused field"), systemImage: "keyboard")
                        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(.blue.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                    }
                    Text(L("Tap the mic. Say “换成…” to revise or “stop” to end.")).foregroundStyle(.secondary)
                    Divider()
                    Toggle(L("Allow real clicks and typing this session"), isOn: $allowInput)
                    if allowInput {
                        Text(L("Switch to the test app and back. Approve each step here. Use a window without sensitive data."))
                        Toggle(L("Also accept “执行这一步” as approval"), isOn: $allowVoice)
                        if allowVoice {
                            Text(L("Background speech can approve a step. Use a quiet space and avoid sensitive tasks.")).foregroundStyle(.orange)
                        }
                    }
                }.fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading).textFieldStyle(.roundedBorder)
            }
            Text(L("Read the main display continuously, excluding this window. Up to 2 minutes or 6 steps. Stop or switch tabs anytime."))
                .font(.callout).foregroundStyle(.secondary)
            Button(action: start) {
                Text(allowInput ? L("Allow screen reading and step-by-step control") : L("Allow screen reading · Preview only"))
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
                Text(loop.live ? L("Real input · %@", session.targetName) : L("Preview only · No input"))
                    .font(.headline).lineLimit(1)
                Text(L("%@ · Reading display · %@ s", loop.remote ? L("Streaming model") : L("Local commands"), session.seconds))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            Button(L("Stop  Esc"), role: .destructive) { loop.stop() }
                .buttonStyle(.borderedProminent).tint(.red)
        }
    }

    @ViewBuilder private var preview: some View {
        if let sample = loop.frozen ?? loop.latest, let image = NSImage(data: sample.frame.jpeg) {
            HStack {
                Text(loop.frozen == nil ? L("Main display · Live") : L("Frozen preview · Still observing")).font(.caption.bold())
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
                }.frame(height: 260)
            } else {
                picture.frame(maxWidth: .infinity, maxHeight: 184).clipShape(RoundedRectangle(cornerRadius: 10))
            }
        } else { ProgressView().controlSize(.small) }
    }

    private var metrics: some View {
        HStack(spacing: 10) {
            Text(L("%@ frames", loop.frames))
            Text(L("Encode %@ ms", session.captureMS))
            if let value = session.ocrMS { Text(L("OCR %@ ms", value)) }
            if let value = loop.firstDeltaMS { Text(L("First chunk %@ ms", value)) }
            if let value = loop.completionMS { Text(L("Total %@ ms", value)) }
        }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
    }

    @ViewBuilder private var decisions: some View {
        if loop.phase == .consent {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Send the screenshot, task and previous actions?")).font(.headline)
                Text(verbatim: session.destination).font(.caption).textSelection(.enabled)
                ScrollView { Text(verbatim: loop.goal).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 48)
                HStack {
                    Button(L("Refresh preview")) { loop.refresh() }
                    Spacer()
                    Button(L("Send this image only")) { loop.sendFrozen() }.buttonStyle(.borderedProminent)
                }
            }.padding(10).background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        } else if let action = loop.proposal {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: loop.phase == .ready ? L("Point only · %@", loop.goal) : action.displayText).font(.headline).fixedSize(horizontal: false, vertical: true)
                if loop.phase == .proposed && loop.live {
                    HStack {
                        Button(L("Discard")) { loop.interrupt() }
                        if loop.voiceApproval { Text(L("Or say “执行这一步”")).font(.caption) }
                        Spacer()
                        Button(L("Approve this step")) { loop.approve() }.buttonStyle(.borderedProminent).tint(.orange)
                    }
                }
            }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
        } else if loop.phase == .streaming || loop.phase == .executing {
            Button(L("Interrupt this action and stay live")) { loop.interrupt() }
        } else if !loop.goal.isEmpty && loop.phase == .ready {
            Button(L("Replan using the latest frame")) { loop.refresh() }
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
                }.help(session.voice.busy ? L("End dictation") : L("Live on-device dictation"))
                TextField(loop.remote ? L("Enter or revise a task") : L("Point, click or type…"), text: Binding(
                    get: { session.input },
                    set: { value in
                        if session.voice.busy { session.voice.stop() }
                        loop.interrupt()
                        session.input = value
                    }
                )).textFieldStyle(.roundedBorder).onSubmit(submit)
                Button(L("Submit"), action: submit).disabled(session.input.isEmpty || session.voice.busy)
            }.controlSize(.large)
        }
    }

    private func submit() {
        guard !session.voice.busy else { return }
        loop.submit(session.input)
    }
}
