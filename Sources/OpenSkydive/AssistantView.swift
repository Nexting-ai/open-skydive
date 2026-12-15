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
        case .idle: L("Ready")
        case .capturing: L("Capturing display")
        case .consent: L("Awaiting permission to send")
        case .planning: L("Planning")
        case .approval: L("Awaiting approval")
        case .acting: L("Acting")
        case .finished: L("Finished")
        case .stopped: L("Stopped")
        case .failed: L("Task interrupted")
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
                        Label(L("Stop  Esc"), systemImage: "stop.fill")
                    }.buttonStyle(.borderedProminent).tint(.red)
                } else if voice.busy {
                    Button(L("End dictation")) { voice.stop() }.buttonStyle(.borderedProminent)
                } else {
                    Button { error = ""; live = false; loop.previewScreen() } label: {
                        Label(L("Preview display"), systemImage: "viewfinder")
                    }.help(L("Local screenshot excluding this window"))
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
                    Label(L("Send the screenshot, task and previous actions?"), systemImage: "arrow.up.circle")
                        .font(.headline)
                    Text(verbatim: destination).font(.callout).textSelection(.enabled)
                    Text(L("Includes notifications and other apps on the main display.")).font(.caption)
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
        if voice.busy { return L("Speech stays on this Mac") }
        if !loop.phase.running && loop.phase != .finished {
            return remote ? L("Approve each image · Preview by default") : L("Offline simulation · No Mac input")
        }
        switch loop.mode {
        case .demo: return L("Offline simulation · Virtual note")
        case .local: return L("Local preview only")
        case .remote(_, let enabled):
            return enabled ? L("Real input · %@ / %@ steps sent", loop.history.count, TaskLoop.maxActions) : L("Model preview · No actions")
        }
    }

    @ViewBuilder private var editor: some View {
        Picker(L("Mode"), selection: $remote) {
            Text(L("Offline simulation")).tag(false)
            Text(L("Vision model")).tag(true)
        }.labelsHidden().pickerStyle(.segmented).disabled(voice.busy)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(remote ? L("Describe the task") : L("What should the note say?")).font(.headline)
                Spacer()
                Button {
                    error = ""
                    voice.busy ? voice.stop() : voice.start()
                } label: {
                    Label(voice.busy ? L("End") : L("Dictate"), systemImage: voice.busy ? "stop.circle.fill" : "mic")
                }.buttonStyle(.borderless)
            }
            TextField(remote ? L("Find the search field and click it") : L("Walk by the sea on Saturday morning"), text: $voice.text, axis: .vertical)
                .lineLimit(3...6).font(.body).textFieldStyle(.plain).disabled(voice.busy)
            if !voice.hint.isEmpty { Text(voice.hint).font(.callout).foregroundStyle(.secondary) }
        }.padding(14).background(.background, in: RoundedRectangle(cornerRadius: 12))
        if remote {
            VStack(alignment: .leading, spacing: 9) {
                Text(L("Chat Completions endpoint")).font(.headline)
                TextField("https://…/v1/chat/completions", text: $endpoint)
                HStack {
                    TextField(L("Vision model name"), text: $model)
                    SecureField(L("Optional token"), text: $token)
                }
                Text(L("Kept for this session only. Check the server address.")).font(.caption).foregroundStyle(.secondary)
            }.textFieldStyle(.roundedBorder)
            Toggle(L("Enable real input for this task. Confirm every step."), isOn: $live).toggleStyle(.checkbox)
            if live {
                Text(L("Open the target app first. Clicks and typing can change data. Avoid sensitive tasks."))
                    .font(.callout).foregroundStyle(.orange)
            }
        } else {
            note
            Text(L("The simulator types into a virtual note. No network, screen capture or Accessibility access needed."))
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private var note: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L("Virtual note"), systemImage: "note.text").font(.caption.bold()).foregroundStyle(.secondary)
            ZStack {
                if case .type(let value) = loop.history.last, loop.mode == .demo {
                    Text(value).font(.title3).textSelection(.enabled)
                } else if loop.history.count == 1 && loop.mode == .demo {
                    Label(L("Field selected"), systemImage: "cursorarrow.click.2").foregroundStyle(accent)
                } else {
                    Text(L("Awaiting input")).foregroundStyle(.secondary)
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
                Label(L("Main display · Assistant excluded"), systemImage: "display").font(.caption)
                Spacer()
                Button(zoom ? L("Fit to window") : L("Zoom in")) { zoom.toggle() }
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
            DisclosureGroup(L("Sent actions (%@)", loop.history.count)) {
                ForEach(loop.history.indices, id: \.self) { i in
                    Text("\(i + 1). \(loop.history[i].displayText)").frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        if case .remote(_, let live) = loop.mode {
            if let action = loop.proposal {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("Model suggestion")).font(.caption.bold()).foregroundStyle(.secondary)
                    Text(action.displayText).font(.headline).textSelection(.enabled)
                    if live {
                        Text(L("Screenshot expires in 30 s. Activating “%@”. Clicks use screen coordinates. Typing goes to the focused field.", loop.frame?.targetName ?? L("Unknown app")))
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
            Button(remote ? L("Capture and review") : L("Start simulation"), action: start)
                .disabled(voice.busy || voice.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .buttonStyle(.borderedProminent)
        case .consent, .approval:
            Button(L("Capture again")) { loop.recapture() }
            Spacer()
            if loop.phase == .consent {
                Button(L("Send this image only")) { loop.consentToSend() }.buttonStyle(.borderedProminent)
            } else {
                Button(L("Approve this step")) { loop.approveAction() }.buttonStyle(.borderedProminent).tint(.orange)
            }
        case .finished:
            Spacer()
            Button(L("Back to editing")) { loop.reset() }.buttonStyle(.borderedProminent)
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
