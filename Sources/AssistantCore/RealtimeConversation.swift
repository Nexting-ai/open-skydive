import Foundation
import Observation

@MainActor public protocol RealtimeTransport: AnyObject {
    func open(onEvent: @escaping @MainActor (RealtimeEvent) -> Void,
              onFailure: @escaping @MainActor (String) -> Void) throws
    func send(_ line: String) throws
    func close()
}

public protocol OmniInference: Sendable {
    func reply(jpeg: Data, pcm: Data?, text: String?, history: [String],
               onDelta: @escaping @Sendable (String) async -> Void) async throws -> Action
}

extension LocalOmni: OmniInference {}

public protocol SpeechTranscribing: Sendable {
    func transcribe(_ pcm: Data) async throws -> String
}

extension SpeechEndpoint: SpeechTranscribing {}

/// One instance per explicitly authorized session. WebSocket sessions push changed
/// screens and raw audio unless a separate transcriber owns the microphone data.
@MainActor @Observable public final class RealtimeConversation {
    public enum Backend {
        case socket(any RealtimeTransport)
        case local(any OmniInference)
    }
    public enum State { case preview, connecting, connected, closed }
    public let loop: LiveLoop
    public let backend: Backend
    private let transcriber: (any SpeechTranscribing)?
    public private(set) var state = State.preview
    public private(set) var imageCount = 0
    public private(set) var audioBytes = 0
    public private(set) var speaking = false
    public private(set) var audioEnabled = false
    public private(set) var status = "仅本机预览，尚未连接"
    @ObservationIgnored private var speech = VoiceActivity()
    @ObservationIgnored private var transcription: Task<Void, Never>?
    @ObservationIgnored private var lastImage: LiveSample?
    @ObservationIgnored private var flush: Task<Void, Never>?
    @ObservationIgnored private var lastPush: ContinuousClock.Instant?
    @ObservationIgnored private var memory = [String]()
    @ObservationIgnored private var active: Turn?
    @ObservationIgnored private var pending: String?
    @ObservationIgnored private var refreshedDecision = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var socketSpeech = RealtimeSpeech()
    @ObservationIgnored private var clearTimeout: Task<Void, Never>?
    private var expectingAudio: Bool { socketSpeech.expecting }
    @ObservationIgnored private var ongoing: (pcm: Data?, text: String?)?
    private var service: String {
        if case .local(let model) = backend, model is CodexPlanner { return "Codex" }
        if case .local(let model) = backend, (model as? LocalOmni)?.cloud == true { return "云端模型" }
        return "本机模型"
    }
    private struct Turn {
        let token: UUID
        let started: ContinuousClock.Instant
        var response: String?
        var retired = false
    }

    public init(loop: LiveLoop, backend: Backend, transcriber: (any SpeechTranscribing)? = nil) {
        self.loop = loop
        self.backend = backend
        self.transcriber = transcriber
        loop.useContinuousModel()
        loop.onDisconnect = { [weak self] in self?.disconnect() }
        loop.onInvalidate = { [weak self] in self?.retire() }
        loop.onFeedback = { [weak self] action in self?.feedback(action) }
        loop.onStaleDecision = { [weak self] in self?.refreshDecision() }
    }

    public func calibrateMicrophone() {
        speech = VoiceActivity(adaptive: true)
        socketSpeech.adaptive = true
    }

    public func consent(audio: Bool, continuousClicks: Bool = false) {
        guard state == .preview, loop.active, loop.latest != nil else { return }
        if continuousClicks {
            guard case .socket = backend, loop.allowContinuousClicks() else {
                fail(L("Continuous clicks require a bound app and automatic Realtime control."))
                return
            }
        }
        audioEnabled = audio
        state = .connecting
        status = "连接中…"
        do {
            switch backend {
            case .socket(let link):
                try link.open(onEvent: { [weak self] event in self?.receive(event) },
                              onFailure: { [weak self] message in self?.fail(message) })
                try link.send(RealtimeWire.configure(clicksOnly: continuousClicks))
                armTimeout(12, "会话配置超时，已停止共享。")
            case .local:
                connected()
            }
        } catch { fail(error.localizedDescription) }
    }

    private func connected() {
        timeout?.cancel()
        state = .connected
        if case .local = backend {
            status = service + "已配置，提交后发起请求"
        } else {
            status = "已连接，等候指令"
        }
        loop.continuousReady()
        observe()
    }

    private func armTimeout(_ seconds: Int, _ message: String) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.fail(message)
        }
    }

    public func close() {
        guard state != .closed else { return }
        // A click may still be waiting for the dispatch window. Revoke its
        // generation even when the embedding host closes the session first.
        if loop.active { loop.stop() }
        disconnect()
    }

    private func disconnect() {
        guard state != .closed else { return }
        state = .closed
        flush?.cancel()
        flush = nil
        task?.cancel()
        cancelTranscription()
        timeout?.cancel()
        if case .socket(let link) = backend { link.close() }
        active = nil
        pending = nil
        speech.reset()
        clearTimeout?.cancel()
        socketSpeech = RealtimeSpeech()
        lastImage = nil
        lastPush = nil
        memory = []
        ongoing = nil
        audioEnabled = false
        speaking = false
        status = "已断开"
    }

    private func fail(_ reason: String) {
        guard state != .closed else { return }
        disconnect()
        loop.stop(reason)
    }

    /// Never replay a backlog of frames. An instruction always uses the latest
    /// sample, even if the periodic sampler is currently rate limited.
    public func observe() {
        guard state == .connected, loop.active, case .socket(let link) = backend,
              let sample = loop.latest else { return }
        if let lastImage, let lastPush {
            // A live microphone alone doesn't mean the user is speaking. Small
            // changes (e.g. one changed label) matter while working on a task.
            let busy = speaking || transcription != nil || pending != nil
                || active?.retired == false || loop.phase == .executing || loop.phase == .observing
            guard sample.frame.jpeg != lastImage.frame.jpeg,
                  busy || sample.scene.differs(from: lastImage.scene) else {
                flush?.cancel()
                flush = nil
                return
            }
            let now = ContinuousClock.now
            let next = lastPush + .milliseconds(busy ? 125 : 850)
            if now < next {
                schedulePreview(at: min(next, now + .milliseconds(125)))
                return
            }
            if let flow = link as? any RealtimeFrameTransport, !flow.canQueuePreview {
                schedulePreview(at: now + .milliseconds(125))
                return
            }
        }
        do { try sendImage(sample, to: link) } catch { fail(error.localizedDescription) }
    }

    // A static desktop may never deliver another frame. Keep a single wakeup,
    // not a sample: recheck activity, transport and the newest frame on wake.
    private func schedulePreview(at deadline: ContinuousClock.Instant) {
        guard flush == nil else { return }
        flush = Task { [weak self] in
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            guard !Task.isCancelled else { return }
            self?.flush = nil
            self?.observe()
        }
    }

    private func sendImage(_ sample: LiveSample, to link: any RealtimeTransport) throws {
        flush?.cancel()
        flush = nil
        guard lastImage?.frame.jpeg != sample.frame.jpeg else { return }
        let message = try RealtimeWire.image(sample.frame.jpeg)
        if let flow = link as? any RealtimeFrameTransport {
            try flow.sendFrame(message)
        } else {
            try link.send(message)
        }
        lastImage = sample
        lastPush = .now
        imageCount += 1
    }

    public func audio(_ bytes: Data) {
        guard state == .connected, loop.active, audioEnabled else { return }
        do {
            if transcriber == nil, case .socket(let link) = backend {
                let activity = try socketSpeech.accept(bytes)
                if activity.began {
                    interruptTurn()
                    guard state == .connected, loop.active else { return }
                    status = "正在听 · 已中断旧指令"
                }
                if activity.began || activity.ended {
                    speaking = socketSpeech.speaking
                    if !speaking { status = expectingAudio ? "等待语音提交" : "已连接，等候指令" }
                }
                if let offset = activity.clearBefore {
                    if offset > 0 { try link.send(RealtimeWire.audio(bytes.prefix(offset))) }
                    try clearSocketAudio(link)
                    try link.send(RealtimeWire.audio(bytes.dropFirst(offset)))
                } else {
                    try link.send(RealtimeWire.audio(bytes))
                }
                audioBytes += bytes.count
                return
            }
            let events = try speech.push(bytes)
            for event in events {
                guard state == .connected, loop.active else { return }
                switch event {
                case .began:
                    speaking = true
                    interruptTurn()
                    status = "正在听 · 已中断旧指令"
                case .ended(let pcm):
                    speaking = false
                    if let transcriber {
                        transcribe(pcm, using: transcriber)
                    } else if case .local(let model) = backend {
                        startLocal(model, pcm: pcm, text: nil)
                    }
                }
            }
            guard state == .connected else { return }
            audioBytes += bytes.count
        } catch { fail(error.localizedDescription) }
    }

    private func cancelTranscription() {
        transcription?.cancel()
        transcription = nil
    }

    private func transcribe(_ pcm: Data, using recognizer: any SpeechTranscribing) {
        cancelTranscription()
        let deadline = ContinuousClock.now + .seconds(30)
        status = "正在转写语音…"
        transcription = Task { [weak self] in
            do {
                try Task.checkCancellation()
                let result = try await recognizer.transcribe(pcm)
                // A third-party transcriber can return successfully even after cancellation.
                try Task.checkCancellation()
                guard let self, self.state == .connected, self.audioEnabled,
                      self.loop.active, !self.speaking else { return }
                self.transcription = nil
                guard ContinuousClock.now < deadline else {
                    self.status = "语音转写已过期，请重新说出指令。"
                    return
                }
                let text = result.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { self.status = "没有识别到文字，请重试。"; return }
                let command = text.trimmingCharacters(in: .punctuationCharacters).lowercased()
                // The onset already interrupted the previous turn. Don't reset
                // the microphone's lookback buffer during the next utterance.
                self.routeText(["停止", "stop"].contains(command) ? "停止" : text, interruptFirst: false)
            } catch {
                guard !Task.isCancelled, let self, self.state == .connected else { return }
                self.transcription = nil
                self.status = (error as? AssistantError)?.errorDescription ?? "语音转写失败，请检查语音模型配置。"
            }
        }
    }

    public func mute() {
        guard state == .connected else { return }
        if transcription != nil {
            cancelTranscription()
            status = "麦克风已关闭，已取消语音转写。"
        }
        audioEnabled = false
        ongoing = nil
        if loop.automatic || directAudio { interruptTurn() }
        speech.reset()
        speaking = false
        discardSocketAudio()
    }

    public func enableAudio() {
        if state == .connected { audioEnabled = true }
    }

    private func interruptTurn() {
        refreshedDecision = false
        pending = nil
        ongoing = nil
        loop.interrupt()
    }

    private var directAudio: Bool {
        if case .socket = backend { return transcriber == nil }
        return false
    }

    private func clearSocketAudio(_ link: any RealtimeTransport) throws {
        try link.send(RealtimeWire.clearAudio())
        // Earlier VAD events can still be in flight on this connection.
        // A missing clear receipt must not leave a silently blocked microphone.
        guard socketSpeech.clearing, clearTimeout == nil else { return }
        clearTimeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            guard let self, self.socketSpeech.clearing else { return }
            self.fail("未确认旧语音已清除，已停止共享。")
        }
    }

    private func discardSocketAudio() {
        guard state == .connected, transcriber == nil, case .socket(let link) = backend else { return }
        speaking = false
        guard socketSpeech.discard() else { return }
        do { try clearSocketAudio(link) } catch { fail(error.localizedDescription) }
    }

    private func serverStarted(_ id: String?) {
        guard directAudio, state == .connected, audioEnabled, socketSpeech.start(id) else { return }
        speaking = socketSpeech.speaking
        interruptTurn()
        if state == .connected { status = "正在听 · 旧操作已中止" }
    }

    public func userTookOver() {
        guard state == .connected else { return }
        pending = nil
        ongoing = nil
        loop.userTookOver()
        // Keep a correction already in progress for on-device transcription.
        // Remote VAD has unacknowledged items that could resume old input.
        discardSocketAudio()
        guard state == .connected else { return }
        status = speaking ? "你已接管，正在听新指令" : audioEnabled ? "你已接管，麦克风仍开启" : "你已接管，连接保持中"
    }

    public func interrupt() {
        guard state == .connected else { return }
        interruptTurn()
        guard state == .connected else { return }
        speaking = false
        speech.reset()
        status = "已中断，可继续说或输入"
        discardSocketAudio()
    }

    public func submit(_ text: String) {
        routeText(text, interruptFirst: true)
    }

    private func routeText(_ text: String, interruptFirst: Bool) {
        let goal = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard state == .connected, loop.active, !goal.isEmpty else { return }
        if ["停止", "stop"].contains(goal.lowercased()) { fail("已停止实时协作。"); return }
        guard goal.utf16.count <= 1000 else { status = "指令过长，请缩短后提交。"; return }
        if interruptFirst { interrupt() }
        guard state == .connected else { return }
        switch backend {
        case .socket: request(goal)
        case .local(let model): startLocal(model, pcm: nil, text: goal)
        }
    }

    private func startLocal(_ model: any OmniInference, pcm: Data?, text: String?, continuation: String? = nil) {
        guard let sample = loop.latest else { return }
        if loop.automatic { ongoing = (pcm, text) }
        let token = loop.beginModelTurn(text ?? "语音指令", frame: sample)
        let start = ContinuousClock.now
        active = Turn(token: token, started: start)
        let history = memory + [continuation].compactMap { $0 }
        imageCount += 1
        status = service + "正在处理"
        armTimeout(30, service + "响应超时。")
        task = Task { [weak self] in
            do {
                try Task.checkCancellation()
                let result = try await model.reply(jpeg: sample.frame.jpeg, pcm: pcm, text: text, history: history) { [weak self] chunk in
                    await self?.localDelta(chunk, token: token, start: start)
                }
                guard let self, self.active?.token == token else { return }
                try result.validate()
                self.active = nil
                self.timeout?.cancel()
                try self.loop.modelResult(result, start: start, token: token)
                self.remember("Request: " + (text ?? "[spoken]") + " Suggested: " + result.description)
                if self.loop.phase != .executing && self.loop.phase != .proposed { self.ongoing = nil }
                self.status = self.service + "已回复"
            } catch {
                guard let self, self.active?.token == token else { return }
                self.active = nil
                self.timeout?.cancel()
                self.interruptTurn()
                self.status = error.localizedDescription
            }
        }
    }

    private func remember(_ text: String) {
        memory.append(text)
        memory = Array(memory.suffix(8))
    }

    private func localDelta(_ text: String, token: UUID, start: ContinuousClock.Instant) {
        guard active?.token == token else { return }
        loop.modelDelta(text, start: start, token: token)
    }

    // A new frame can invalidate an in-flight prediction. Replace it at
    // most once per instruction or confirmed input. Never retry a dispatch.
    private func refreshDecision() {
        guard state == .connected, loop.continuousClicks, !refreshedDecision,
              active?.retired == true, pending == nil, !speaking, !expectingAudio,
              loop.targetAvailable?() != false else { return }
        refreshedDecision = true
        pending = "The screen changed during prediction. No action was issued. Reassess the unfinished request using the latest image."
    }

    private func feedback(_ action: Action) {
        guard state == .connected else { return }
        refreshedDecision = false
        let report = "Host issued " + action.description + ". Check the new image before suggesting another step."
        remember(report)
        if case .socket = backend {
            request(report)
        } else if loop.automatic, case .local(let model) = backend, let ongoing, !speaking {
            let previous: String
            switch action {
            case .click: previous = "The click has ALREADY been performed. Check whether the field is now focused for any requested typing."
            case .type: previous = "The requested text has ALREADY been typed."
            case .done: return
            }
            let reminder = """
            Host feedback for the original instruction, not a new user command:
            \(previous) Inspect the latest image. Do NOT repeat this action.
            The attached audio, if present, is a replay of the ORIGINAL user instruction.
            Only perform the next unfinished part. If complete or unsure, return done.
            """
            startLocal(model, pcm: ongoing.pcm, text: ongoing.text, continuation: reminder)
        } else {
            status = "已观察到画面更新，可继续下指令"
        }
    }

    private func retire() {
        cancelTranscription()
        guard state == .connected, let turn = active, !turn.retired else { return }
        if case .local = backend {
            task?.cancel()
            timeout?.cancel()
            active = nil
            return
        }
        active?.retired = true
        if let response = turn.response { cancel(response) }
        if state == .closed { return }
        armTimeout(5, "旧回复未确认终止，已断开。")
    }

    private func cancel(_ id: String) {
        guard case .socket(let link) = backend else { return }
        do { try link.send(RealtimeWire.cancel(id)) } catch { fail(error.localizedDescription) }
    }

    private func request(_ text: String) {
        guard state == .connected, case .socket(let link) = backend, let sample = loop.latest else { return }
        if active != nil { pending = text; return }
        let token = loop.beginModelTurn(text.isEmpty ? "语音指令" : text, frame: sample)
        active = Turn(token: token, started: .now)
        do {
            if !text.isEmpty { try link.send(RealtimeWire.text(text)) }
            try sendImage(sample, to: link)
            try link.send(RealtimeWire.respond(token.uuidString))
            status = "等待多模态回复"
            armTimeout(30, "实时回复超时。")
        } catch { fail(error.localizedDescription) }
    }

    private func receive(_ event: RealtimeEvent) {
        guard state != .closed, loop.active else { return }
        do {
            switch event {
            case .ready:
                if state == .connecting { connected() }
            case .speechStarted:
                serverStarted(nil)
            case .speechStartedItem(let item):
                serverStarted(item)
            case .audioCleared:
                socketSpeech.cleared()
                if !socketSpeech.clearing {
                    clearTimeout?.cancel()
                    clearTimeout = nil
                }
            case .speechCommitted(let item):
                guard directAudio, state == .connected, audioEnabled, socketSpeech.commit(item) else { return }
                speaking = false
                request("")
            case .created(let response, let turn):
                guard let current = active, current.response == nil, turn == current.token.uuidString else {
                    fail("回复与当前指令不匹配，已停止。"); return
                }
                active?.response = response
                if current.retired { cancel(response) }
            case .delta(let id, let text):
                guard let turn = active, turn.response == id, !turn.retired else { return }
                loop.modelDelta(text, start: turn.started, token: turn.token)
            case .done(let id, let text):
                guard let turn = active, turn.response == id else { return }
                timeout?.cancel()
                active = nil
                if !turn.retired {
                    try loop.modelResult(Action.parse(text), start: turn.started, token: turn.token)
                    status = "已收到完整回复"
                }
                advance()
            case .failed(let id, let message):
                if let id, let turn = active, turn.response == id, turn.retired {
                    timeout?.cancel()
                    active = nil
                    advance()
                } else { fail(message) }
            case .ignored: break
            }
        } catch { fail(error.localizedDescription) }
    }

    private func advance() {
        if let pending {
            self.pending = nil
            request(pending)
        }
    }
}
