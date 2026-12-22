import AssistantCore
import SwiftUI

/// One pass per successful microphone start. Only unmet permissions can open
/// Settings. Finishing the pass leaves no timer that can undo a later revoke.
@MainActor @Observable final class MicAccess {
    private(set) var started = false
    private(set) var openedSettings = false
    private(set) var missing: SystemPrivacy?
    @ObservationIgnored private var task: Task<Void, Never>?

    func stop() {
        task?.cancel()
        task = nil
        started = false
        openedSettings = false
        missing = nil
    }

    func start(for route: VoiceRoute, current: @escaping @MainActor () -> Bool,
               check: @escaping @MainActor () -> SystemPrivacy? = { SystemPrivacy.missing(forControl: true) },
               request: @escaping @MainActor (SystemPrivacy) async -> Void = { await $0.request() },
               ready: @escaping @MainActor () -> Void) {
        stop()
        guard route.usesMicAccess, current() else { return }
        started = true
        guard let first = check() else { ready(); return }
        openedSettings = true
        missing = first
        task = Task { [weak self] in
            var prompted = Set<SystemPrivacy>()
            while !Task.isCancelled, current(), let self {
                let needed = check()
                self.missing = needed
                guard let needed else { ready(); return }
                if prompted.insert(needed).inserted { await request(needed) }
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            }
        }
    }
}

@MainActor @Observable final class BarController {
    let micAccess = MicAccess()
    let settings = ModelSettings()
    let session: LiveSession
    let talk = VoiceAgent()
    var choosingAgent = false

    // Picking a destination only changes the next voice session. Never
    // redirect a live turn or send a pending draft to another connection.
    func selectVoice(_ route: VoiceRoute?) {
        guard choosingAgent, !busy, settings.brain == .agent else { return }
        if case .linked(let peer) = route {
            guard let token = peer.pushTicket, settings.directory.peers.contains(where: {
                !$0.busy && $0.connectionKey == peer.connectionKey && $0.pushTicket == token
            }) else { return }
        }
        settings.chooseVoice(route)
        notice = ""
        choosingAgent = false
    }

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
        if SystemPrivacy.microphoneDenied {
            notice = L("Allow OpenSkydive in System Settings → Privacy & Security → Microphone.")
            SystemPrivacy.microphone.openSettings()
            return
        }
        talk.onFailure = { [weak self] error in
            self?.micAccess.stop()
            self?.session.voice.stop()
            self?.notice = error
        }
        talk.connect(route, directory: settings.directory, quick: settings.quickTurns)
        guard talk.active else { return }
        session.voice.deviceID = settings.deviceID
        let owner = talk.owner
        let clips = route.sendClips ? SpeechClips() : nil
        session.voice.startContinuous(language: settings.language, clips: clips,
            fastEnabled: { [weak self] in self?.talk.owner == owner && self?.talk.fastEnabled == true },
            fastCommand: { [weak self] in self?.talk.owner == owner && self?.talk.fastCommand($0) == true },
            onFastBrake: { [weak self] original in
                guard let self, self.talk.owner == owner else { return }
                self.talk.brakeFastCommand(original)
            },
            onPrepareFrame: { [weak self] in
                guard let self, self.talk.owner == owner else { return }
                self.talk.prepareVoiceFrame()
            },
            onMedia: { [weak self] in self?.talk.microphone($0, owner: owner) },
            onStarted: { [weak self] in
                guard let self, self.talk.owner == owner else { return }
                self.micAccess.start(for: route, current: { [weak self] in
                    guard let self else { return false }
                    return self.talk.owner == owner && self.talk.active && self.session.voice.busy
                }, ready: { [weak self] in self?.talk.setDesktopAllowed(true) })
            },
            onSpeechDenied: { SystemPrivacy.speech.openSettings() },
            onActivity: { [weak self] in
                guard let self, self.talk.owner == owner else { return }
                self.talk.voiceActivity()
            },
            onSpeechBegan: { [weak self] in
                guard let self, self.talk.owner == owner else { return }
                self.talk.speechBegan()
            },
            onChange: { [weak self] in
                guard let self, self.talk.owner == owner else { return }
                self.talk.change($0)
            },
            onEarlierFinal: { [weak self] in
                guard let self, self.talk.owner == owner else { return }
                self.talk.stable($0, clip: clips?.current, final: true, newerActivity: true)
            },
            onStable: { [weak self] in
                guard let self, self.talk.owner == owner else { return }
                self.talk.stable($0, clip: clips?.current, final: self.session.voice.finalTranscriptsOnly)
            },
            onStop: { [weak self] in
                guard let self, self.talk.owner == owner else { return }
                self.stop()
            },
            onFailure: { [weak self] reason in
                guard let self, self.talk.owner == owner else { return }
                self.stop()
                self.notice = reason
            })
    }
    private(set) var commands = CommandDraft()
    private(set) var transcript = ""
    func forgetCommands() {
        commands = CommandDraft()
        transcript = ""
    }

    func recall(older: Bool) -> Bool {
        guard showsContext else { return false }
        return commands.recall(older: older)
    }
    var usage: Int?
    var notice = ""
    var pendingMic = false
    private var waitingForEnd = false
    private var approved = false

    init(desktop: MacDesktop) {
        session = LiveSession(desktop: desktop)
        settings.onDestinationChange = { [weak self] in
            guard let self else { return }
            if self.loop.active { self.stop() }
            self.forgetCommands()
        }
        talk.control = SessionControl(desktop: desktop)
        talk.targetProvider = { [weak desktop, weak micAccess] in
            guard let pid = desktop?.bindLiveTarget()?.pid, let app = NSRunningApplication(processIdentifier: pid) else { return nil }
            // Opening the privacy pane must never select it for pending input.
            if micAccess?.openedSettings == true && app.bundleIdentifier == "com.apple.systempreferences" { return nil }
            return app
        }
    }

    var loop: LiveLoop { session.loop }
    var listening: Bool { session.voice.busy || session.micActive }
    var busy: Bool { talk.active || loop.active || listening || drafting }
    var showsContext: Bool { settings.brain != .agent }
    var preview: Bool { session.conversation?.state == .preview }
    var asking: Bool { preview || (pendingMic && !approved && session.conversation?.state == .connected) }
    var mode: String {
        if loop.continuousClicks { return L("Clicks only · %@ left", loop.remainingInputs) }
        return loop.automatic ? L("Continuous") : loop.live ? L("Step by step") : L("Suggestions only")
    }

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
        feedback = board.setString(draft, forType: .string) ? L("Copied. Paste into the chat with ⌘V.") : L("Copy failed")
    }

    func submitDraft() {
        guard drafting, !sending, let peer = waitingPeer, VoiceReceiver.valid(draft) else { return }
        session.voice.stop()
        let message = draft
        sending = true
        feedback = L("Sending to %@ %@", peer.name, peer.code)
        delivery = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            do {
                guard self.waitingPeer?.voiceTicket == peer.voiceTicket else {
                    throw AssistantError(L("Request changed. Nothing sent."))
                }
                try await VoiceReceiver.deliver(message, to: peer)
                guard !Task.isCancelled else { return }
                self.feedback = L("Sent to %@ %@", peer.name, peer.code)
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
            self.feedback = L("Microphone off after one minute of dictation.")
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
        choosingAgent = false
        micAccess.stop()
        if talk.active { talk.stop() }
        if drafting { finishDraft() }
        usage = nil
        waitingForEnd = false
        if loop.active { settings.live = false; loop.stop() }
        session.voice.stop()
        commands.cancel()
        transcript = ""
        pendingMic = false
        approved = false
        notice = ""
    }

    func submit() {
        let task = commands.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !task.isEmpty, showsContext else { return }
        if ["停止", "stop"].contains(task.lowercased()) {
            stop()
            commands.edit("")
            return
        }
        commands.queue()
        if let link = session.conversation, link.state == .connected {
            if let task = commands.take() { link.submit(task) }
        } else if !loop.active {
            begin(mic: false)
        }
    }

    func microphone() {
        if talk.active { stop(); return }
        if listening {
            session.voice.stop()
            transcript = ""
            session.stopMic()
        } else if settings.brain == .agent {
            if drafting || (settings.voiceRoute == nil && settings.directory.focus?.voiceTicket != nil) { agentMic() }
            else if let voiceRoute { converse(voiceRoute) }
            else { choosingAgent = true }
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
                ? "Codex CLI → ChatGPT · \(name.isEmpty ? L("Default model") : name)"
                : "\(settings.provider) · \(name)\n\(url)"
            session.start(planner: nil, live: settings.live && (settings.allowType || settings.allowClick), voiceApproval: false, backend: backend,
                          address: destination, automatic: settings.automatic,
                          transcriber: recognizer, scope: settings.scope)
            if !loop.active { ended() }
        } catch {
            notice = error.localizedDescription
            pendingMic = false
            commands.cancel()
        }
    }

    func edit(_ value: String) {
        guard value != commands.text else { return }
        commands.edit(value)
        // Typing is a takeover. Only an explicit submission can start a new turn.
        session.conversation?.interrupt()
    }

    func authorize() {
        guard asking, loop.latest != nil else { return }
        approved = true
        settings.live = false
        if preview { session.consentToSharing() }
        else { connected() }
    }

    func connected() {
        guard approved, let link = session.conversation, link.state == .connected else { return }
        if pendingMic { startVoice() }
        pendingMic = false
        if let task = commands.take() { link.submit(task) }
    }

    private func startVoice() {
        if settings.voice != .system {
            session.micDeviceID = settings.deviceID
            session.startMic()
            return
        }
        session.voice.language = settings.language
        session.voice.deviceID = settings.deviceID
        // The streaming recognizer reports an onset before the first word.
        // The transcript callback also covers the legacy recognizer.
        let brake: @MainActor () -> Void = { [weak self] in
            self?.session.conversation?.interrupt()
        }
        session.voice.startContinuous(language: settings.language, onActivity: brake, onSpeechBegan: brake, onChange: { [weak self] phrase in
            guard let self else { return }
            self.session.conversation?.interrupt()
            self.transcript = phrase
        }, onStable: { [weak self] phrase in
            guard let self, self.showsContext, self.session.voice.busy else { return }
            self.transcript = ""
            self.session.conversation?.submit(phrase)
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
        commands.cancel()
        transcript = ""
        notice = loop.message
    }
}

struct RealtimeClickOption: View {
    @Bindable var session: LiveSession

    var body: some View {
        if session.offersContinuousClicks {
            Toggle(L("Continuous clicks only · 120 s or %@ clicks", LiveLoop.continuousClickLimit),
                   isOn: $session.wantsContinuousClicks)
                .toggleStyle(.checkbox)
            if session.wantsContinuousClicks {
                Text(L("Allow returning to changed targets. No typing. Stop with Esc."))
                    .font(.caption).foregroundStyle(.orange)
            }
        }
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
            return base + (bar.talk.managed ? 66 : 0) + (bar.talk.desktopMessage.isEmpty ? 0 : 50)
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
                            let textOnly = route.sendClips && bar.talk.submitted > 0 && !bar.talk.sentClip
                            Text(textOnly ? L("Text only") : route.label).foregroundStyle(.secondary)
                            Spacer()
                            Text(session.voice.echoCancellation ? L("Echo cancellation on") : L("Headphones recommended"))
                                .font(.caption).foregroundStyle(.secondary)
                        }.lineLimit(1)
                        let hint = route.liveMedia && bar.talk.ready ? L("Live audio") : session.voice.hint
                        Text(verbatim: bar.talk.heard.isEmpty ? (hint.isEmpty ? L("Preparing microphone…") : hint) : bar.talk.heard)
                            .font(.system(size: 15, weight: .medium)).lineLimit(2)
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
                .barSurface(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .compositingGroup()
                .shadow(color: .black.opacity(0.10), radius: 6, y: 3)
                .frame(height: extra, alignment: .bottom)
            }
            FloatingBar(bar: bar, text: Binding(get: { bar.commands.text }, set: bar.edit), listening: bar.listening, level: session.voice.busy ? session.voice.level : session.micLevel,
                        hint: L("%@ · Model settings ⌘,", options.provider), submit: bar.submit, mic: bar.microphone,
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
                    Text(talk.desktopSharing ? L("Sharing main display") : L("Automation allowed this session")).fontWeight(.semibold)
                    Text(talk.quickTurns ? L("Screen, clicks, typing and navigation keys until mic is off")
                         : talk.selectedSession == nil ? L("View screen, click and type as needed until mic is off")
                         : L("Local shortcuts · “Click label Help” or “Type text Hello”"))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                Button(L("Revoke")) { talk.setDesktopAllowed(false) }.buttonStyle(.bordered)
            } else if talk.route?.usesMicAccess == true {
                if let missing = bar.micAccess.missing {
                    Text(L("Enable %@", missing.title)).frame(maxWidth: .infinity, alignment: .leading)
                    Button(L("Open Settings")) { missing.openSettings() }.buttonStyle(.bordered)
                } else {
                    Text(bar.micAccess.started ? L("Desktop control is off.") : L("Preparing microphone…"))
                }
            } else {
                Text(L("Allow %@ and its model to see the full main display, click and type in the active app until you turn off the mic.", talk.route?.name ?? "Agent"))
                    .font(.system(size: 12)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                DesktopPermissionButton(control: true, title: L("Allow this session")) { talk.setDesktopAllowed(true) }.buttonStyle(.borderedProminent)
            }
        }
        if !talk.desktopMessage.isEmpty {
            Text(talk.desktopMessage).font(.caption).foregroundStyle(.secondary).lineLimit(3)
        }
    }

    private var draftHint: String {
        if !bar.feedback.isEmpty { return bar.feedback }
        if !session.voice.hint.isEmpty && !session.voice.busy { return session.voice.hint }
        if bar.draft.count > 500 { return L("Over 500 characters. Shorten or copy to chat.") }
        if let peer = bar.waitingPeer {
            return L("Only text goes to %@ %@. Audio stays on your Mac.", peer.name, peer.code)
        }
        if let peer = bar.recipient {
            if peer.supportsVoice != true { return L("Older connection. Copy to chat or reconnect to receive voice drafts.") }
            if peer.voiceTicket != nil { return L("Request ended or connection changed. Draft saved locally.") }
            return L("Dictate on your Mac, edit, then copy to any chat.")
        }
        return L("Dictate on your Mac, edit, then copy to any chat.")
    }

    @ViewBuilder private var agentDraft: some View {
        HStack {
            Image(systemName: "waveform")
            Text(bar.listening ? L("On-device dictation") : L("Voice draft")).font(.headline)
            Spacer()
            if bar.listening { Text(L("Say “停止” to cancel")).foregroundStyle(.secondary) }
            Button(action: bar.finishDraft) { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(L("Cancel voice draft"))
        }
        TextField(bar.listening ? L("Speak now…") : L("Edit your message here"), text: Binding(get: { bar.draft }, set: bar.editDraft), axis: .vertical)
            .textFieldStyle(.plain).lineLimit(2...2).font(.system(size: 15))
            .padding(10).background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
            .disabled(bar.sending)
        Text(verbatim: draftHint).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
        HStack {
            if !bar.listening && !session.voice.hint.isEmpty {
                Button(L("Voice settings")) { options.showSpeech = UUID(); configure() }.buttonStyle(.plain)
            } else if bar.listening {
                Button(L("End dictation"), action: bar.microphone).buttonStyle(.plain)
            }
            Spacer()
            Button(L("Copy"), action: bar.copyDraft).disabled(bar.draft.isEmpty || bar.sending)
            if let peer = bar.waitingPeer {
                Button(L("Send %@", peer.code), action: bar.submitDraft)
                    .buttonStyle(.borderedProminent).disabled(!VoiceReceiver.valid(bar.draft) || bar.sending)
            }
        }
    }

    private var header: some View {
        HStack {
            Circle().fill(loop.live ? Color.orange : Studio.graphite).frame(width: 7, height: 7)
            Text(bar.asking ? (bar.preview ? L("Preview before sharing") : L("Enable voice")) : options.provider)
                .font(.headline).lineLimit(1)
            Spacer()
            if loop.active {
                Text(L("%@ · %@ s", bar.mode, session.seconds)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            } else {
                Button(action: configure) { Text(options.brain == .agent ? L("Connection settings") : L("Model settings")).font(.caption) }.buttonStyle(.plain).foregroundStyle(Studio.graphite)
                Button(action: bar.stop) { Image(systemName: "xmark").font(.caption) }.buttonStyle(.plain)
            }
        }
    }

    private var audioInfo: String {
        switch options.voice {
        case .system: L("Local dictation. Text goes to the task model.")
        case .transcription: L("Mic → %@ · %@. Transcript goes to the task model.", options.speechModel, options.speechEndpoint)
        case .native: L("Mic and background sound → %@", options.provider) + (options.brain == .realtime ? L("(continuous)") : L("(per sentence)"))
        }
    }

    private var approvalTitle: String {
        if !bar.preview { return L("Allow and turn on mic") }
        if loop.automatic { return bar.pendingMic ? L("Share, enable mic and automate") : L("Share and automate") }
        return bar.pendingMic ? L("Share and enable mic") : L("Allow sharing this time")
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
                    Text(options.brain == .text ? L("Send task and text found on screen, without images.") :
                         options.brain == .realtime ? L("Continuously send screen changes and task.") : L("Send screenshot and task on each model call."))
                    if loop.live { Text(L("In “%@”, allow %@.", session.targetName, AgentPeer.localizedStatus(session.proposedScope.label))).foregroundStyle(.orange) }
                    RealtimeClickOption(session: session)
                }
                if bar.pendingMic { Text(verbatim: audioInfo) }
                Text(verbatim: session.destination).fontWeight(.medium)
            }.frame(maxWidth: .infinity, alignment: .leading).font(.callout).textSelection(.enabled)
        }
        HStack {
            Button(L("Cancel")) { if bar.preview { bar.stop() } else { bar.pendingMic = false } }
            Spacer()
            Button(approvalTitle, action: bar.authorize)
                .buttonStyle(.borderedProminent).disabled(loop.latest == nil)
        }
    }

    @ViewBuilder private var details: some View {
        let info = session.voice.hint
        if loop.active {
            if let proposal {
                ScrollView { Text(verbatim: proposal.displayText).frame(maxWidth: .infinity, alignment: .leading) }
                if loop.live && !loop.automatic {
                    Button(L("Approve this step")) { loop.approve() }.buttonStyle(.borderedProminent)
                } else { Text(loop.message).foregroundStyle(.secondary) }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        if !bar.transcript.isEmpty { Text(verbatim: bar.transcript) }
                        else { Text(verbatim: !info.isEmpty ? info : (link?.status ?? L("Connecting…"))) }
                        Text(verbatim: loop.message).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } else {
            ScrollView { Text(verbatim: bar.notice).frame(maxWidth: .infinity, alignment: .leading) }
        }
    }
}
