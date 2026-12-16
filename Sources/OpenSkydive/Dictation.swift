import AVFoundation
import AssistantCore
import Observation
import Speech

/// RealtimeMic delivers ordered, route-checked PCM on the main actor.
@MainActor private final class AudioSink {
    private var request = SFSpeechAudioBufferRecognitionRequest()
    private(set) var evidence = SpeechEvidence()
    private(set) var activity = VoiceActivity(adaptive: true)
    func newRequest() -> SFSpeechAudioBufferRecognitionRequest {
        evidence = SpeechEvidence()
        activity.reset() // SFSpeech timestamps restart with each request.
        let next = SFSpeechAudioBufferRecognitionRequest()
        next.requiresOnDeviceRecognition = true
        next.shouldReportPartialResults = true
        request = next
        return next
    }
    func finish() { request.endAudio() }
    func append(_ data: Data, onActivity: () -> Void) throws {
        let count = AVAudioFrameCount(data.count / 2)
        guard count > 0 else { return }
        guard let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: PCMConverter.sampleRate,
                                         channels: 1, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count),
              let samples = buffer.int16ChannelData else { throw AssistantError("无法创建听写音频。") }
        buffer.frameLength = count
        data.copyBytes(to: UnsafeMutableRawBufferPointer(start: samples[0], count: data.count))
        for case .began in try activity.push(data) { onActivity() }
        evidence.append(data)
        request.append(buffer)
    }
}

@MainActor @Observable final class Dictation {
    var text = ""
    var language = ""
    private(set) var level: Double = 0
    private(set) var echoCancellation = false
    @ObservationIgnored private var draftText: (@MainActor (String) -> Void)?
    var deviceID: UInt32 = 0 {
        didSet {
            if deviceID != oldValue && busy {
                failed("麦克风选择已改变，请重新开始听写。")
            }
        }
    }
    private(set) var busy = false
    private(set) var hint = ""
    private var generation = UUID()
    @ObservationIgnored private var microphone: RealtimeMic?
    private var recognizer: SFSpeechRecognizer?
    private var task: SFSpeechRecognitionTask?
    private var prefix = ""
    @ObservationIgnored private var failure: (@MainActor (String) -> Void)?
    @ObservationIgnored private var continuous: ContinuousTurns?
    var finalTranscriptsOnly: Bool { continuous?.requireFinal == true }
    @ObservationIgnored private var closeStream: (@MainActor () -> Void)?
    @ObservationIgnored private var legacySink: AudioSink?
    @ObservationIgnored private var round = UUID()
    @ObservationIgnored private var turns: VoiceTurns?
    @ObservationIgnored private var startup: Task<Void, Never>?

    private var mediaSink: (@MainActor (Data) -> Void)?
    private var earlyActivity: (@MainActor () -> Void)?

    func stop() {
        earlyActivity = nil
        mediaSink = nil
        generation = UUID()
        startup?.cancel()
        startup = nil
        failure = nil
        microphone?.stop()
        microphone = nil
        continuous?.cancel()
        continuous = nil
        closeStream?()
        closeStream = nil
        turns?.cancel()
        turns = nil
        draftText = nil
        level = 0
        echoCancellation = false
        legacySink?.finish()
        legacySink = nil
        task?.cancel()
        task = nil
        recognizer = nil
        busy = false
        hint = ""
    }

    func start() {
        begin()
    }

    func startDraft(language: String, onText: @escaping @MainActor (String) -> Void,
                    onStop: @escaping @MainActor () -> Void) {
        guard !busy else { return }
        self.language = language
        draftText = onText
        startLive(onChange: { _ in }, onStable: { _ in }, onStop: onStop)
    }

    func startLive(onChange: @escaping @MainActor (String) -> Void,
                   onStable: @escaping @MainActor (String) -> Void,
                   onStop: @escaping @MainActor () -> Void) {
        guard !busy else { return }
        turns = VoiceTurns(onChange: onChange, onStable: onStable) { [weak self] in
            self?.stop()
            onStop()
        }
        begin()
    }

    func startContinuous(language: String,
                         clips: SpeechClips? = nil,
                         fastEnabled: @escaping @MainActor () -> Bool = { true },
                         fastCommand: (@MainActor (String) -> Bool)? = nil,
                         onFastBrake: @escaping @MainActor (String) -> Void = { _ in },
                         onPrepareFrame: @escaping @MainActor () -> Void = {},
                         onMedia: (@MainActor (Data) -> Void)? = nil,
                         onStarted: @escaping @MainActor () -> Void = {},
                         onSpeechDenied: @escaping @MainActor () -> Void = {},
                         onActivity: @escaping @MainActor () -> Void = {},
                         onSpeechBegan: @escaping @MainActor () -> Void = {},
                         onChange: @escaping @MainActor (String) -> Void,
                         onEarlierFinal: (@MainActor (String) -> Void)? = nil,
                         onStable: @escaping @MainActor (String) -> Void,
                         onStop: @escaping @MainActor () -> Void,
                         onFailure: @escaping @MainActor (String) -> Void) {
        guard !busy else { onFailure("已有听写任务，请先结束。"); return }
        self.language = language
        earlyActivity = onActivity
        mediaSink = onMedia
        failure = onFailure
        let stopped: @MainActor () -> Void = { [weak self] in
            self?.stop()
            onStop()
        }
        busy = true
        hint = L("Checking dictation and microphone permissions…")
        let id = generation
        startup = Task { [self] in
            #if compiler(>=6.2)
            if #available(macOS 26.0, *), let locale = await LocalSpeechStream.installed(language) {
                guard generation == id else { return }
                defer { if generation == id { startup = nil } }
                do {
                    let fail: @MainActor (String) -> Void = { [weak self] message in
                        guard let self, self.generation == id else { return }
                        self.failed(message)
                    }
                    let turns = ContinuousTurns(requireFinal: true, onSpeechBegan: onSpeechBegan, onChange: onChange, onEarlierFinal: onEarlierFinal, onStable: onStable, onStop: stopped)
                    continuous = turns
                    let stream = try await LocalSpeechStream(locale: locale, turns: turns, onActivity: onActivity, clips: clips,
                                                           fastEnabled: fastEnabled, fastCommand: fastCommand,
                                                           onFastBrake: onFastBrake, onPrepareFrame: onPrepareFrame, failed: fail)
                    guard generation == id else { stream.cancel(); return }
                    let mic = RealtimeMic()
                    microphone = mic
                    closeStream = { stream.cancel() }
                    try await mic.start(deviceID: deviceID, echoCancellation: true, onPCM: { [weak self] pcm in
                        guard let self, self.generation == id else { return }
                        self.level = Self.meter(pcm)
                        do { try stream.feed(pcm, onMedia: self.mediaSink) }
                        catch { fail(error.localizedDescription) }
                    }, onError: fail)
                    guard generation == id else { return }
                    echoCancellation = mic.echoCancellationActive
                    hint = L("Dictating locally. Say “stop” to end.")
                    onStarted()
                } catch {
                    if generation == id { failed(error.localizedDescription) }
                }
                return
            }
            #endif
            guard generation == id else { return }
            continuous = ContinuousTurns(onSpeechBegan: onSpeechBegan, onChange: onChange, onEarlierFinal: onEarlierFinal, onStable: onStable, onStop: stopped)
            busy = false
            begin(onStarted: onStarted, onSpeechDenied: onSpeechDenied)
        }
    }

    private static func meter(_ pcm: Data) -> Double {
        let peak = pcm.withUnsafeBytes { bytes in
            bytes.bindMemory(to: Int16.self).reduce(0) { max($0, abs(Int($1))) }
        }
        return min(1, Double(peak) / 5500)
    }

    private func failed(_ message: String) {
        let report = failure
        stop()
        hint = message
        report?(message)
    }

    private func begin(onStarted: @escaping @MainActor () -> Void = {},
                       onSpeechDenied: @escaping @MainActor () -> Void = {}) {
        guard !busy else { return }
        busy = true
        prefix = text
        hint = L("Checking dictation and microphone permissions…")
        let id = generation
        let requested = deviceID
        startup = Task { [self] in
            defer { if generation == id { startup = nil } }
            do {
                guard generation == id else { return }
                guard Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil,
                      Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil else {
                    throw AssistantError(L("Open OpenSkydive.app to dictate. The command line cannot use dictation."))
                }
                // The local SpeechAnalyzer path never needs this permission.
                let previouslyDenied = SFSpeechRecognizer.authorizationStatus() == .denied
                let status = await withCheckedContinuation { continuation in
                    SFSpeechRecognizer.requestAuthorization { @Sendable status in
                        continuation.resume(returning: status)
                    }
                }
                guard id == generation else { return }
                guard status == .authorized else {
                    if previouslyDenied { onSpeechDenied() }
                    throw AssistantError(L("Allow OpenSkydive in System Settings → Privacy & Security → Speech Recognition."))
                }
                guard let recognizer = SFSpeechRecognizer(locale: language.isEmpty ? .current : Locale(identifier: language)),
                      recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
                    throw AssistantError(L("On-device recognition unavailable for this language. Use the keyboard."))
                }
                let mic = RealtimeMic()
                microphone = mic
                let sink = AudioSink()
                var foreground = ForegroundAudio()
                try await mic.start(deviceID: requested, echoCancellation: continuous != nil, onPCM: { [weak self] data in
                    guard let self, self.generation == id else { return }
                    self.level = Self.meter(data)
                    do {
                        if let continuous = self.continuous {
                            let pcm = try foreground.process(data)
                            try sink.append(pcm) {
                                continuous.speechActivity()
                                self.earlyActivity?()
                            }
                            self.mediaSink?(pcm)
                        } else {
                            // Draft dictation does not filter out quiet speech.
                            try sink.append(data) {}
                        }
                    } catch { self.failed(error.localizedDescription) }
                }, onError: { [weak self] message in
                    guard let self, self.generation == id else { return }
                    self.failed(message)
                })
                guard generation == id else { return }
                self.recognizer = recognizer
                legacySink = sink
                recognize(sink, recognizer: recognizer)
                echoCancellation = mic.echoCancellationActive
                hint = continuous == nil && turns == nil ? L("Dictating locally. Edit when finished.") : L("Dictating locally. Say “stop” to end.")
                onStarted()
            } catch {
                guard generation == id else { return }
                failed(error.localizedDescription)
            }
        }
    }

    // Rotate only the recognition request. The original audio engine, selected
    // device, permission and stop lifetime span all consecutive utterances.
    private func recognize(_ sink: AudioSink, recognizer: SFSpeechRecognizer) {
        let id = generation
        let pass = UUID()
        round = pass
        let started = ContinuousClock.now
        task = recognizer.recognitionTask(with: sink.newRequest()) { @Sendable [weak self] result, error in
            let phrase = result?.bestTranscription.formattedString
            let segment = result?.bestTranscription.segments.last
            let timestamp = segment?.timestamp ?? .nan
            let duration = segment?.duration ?? .nan
            let final = result?.isFinal == true
            let problem = error as NSError?
            let silence = problem?.domain == "kAFAssistantErrorDomain" && problem?.code == 1110
            Task { @MainActor in
                guard let self, self.generation == id, self.round == pass else { return }
                guard self.microphone?.isListening == true,
                      SFSpeechRecognizer.authorizationStatus() == .authorized else {
                    self.failed("听写中断，请检查麦克风和听写权限后重试。")
                    return
                }
                if problem != nil && !(silence && self.continuous != nil && started.duration(to: .now) > .seconds(1)) {
                    self.failed(L("Recognition interrupted. Retry or type."))
                    return
                }
                if let phrase, problem == nil {
                    if let continuous = self.continuous {
                        if sink.evidence.overlaps(start: timestamp, duration: duration) {
                            let end = timestamp + duration
                            let newer = sink.activity.supersedes(start: timestamp, end: end, lastWordEnd: end)
                            continuous.receive(phrase, final: final, newerActivity: newer)
                        }
                    } else if let turns = self.turns {
                        turns.receive(phrase, final: final)
                        if self.generation == id { self.draftText?(phrase) }
                    } else {
                        self.text = self.prefix + phrase
                    }
                }
                guard self.generation == id, final || silence else { return }
                guard let continuous = self.continuous, let sink = self.legacySink,
                      let recognizer = self.recognizer else { self.stop(); return }
                guard recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
                    self.failed("本机听写已不可用，请稍后重试。")
                    return
                }
                continuous.beginRecognition()
                self.recognize(sink, recognizer: recognizer)
            }
        }
    }
}

#if compiler(>=6.2)
@available(macOS 26.0, *)
extension Dictation {
    /// Replay clips through a single recognizer at microphone speed. No microphone,
    /// system input or desktop permissions are involved.
    static func replay(files: [AVAudioFile], language: String, clips: SpeechClips? = nil,
                       fastEnabled: @escaping @MainActor () -> Bool = { true },
                       fastCommand: (@MainActor (String) -> Bool)? = nil,
                       onFastBrake: @escaping @MainActor (String) -> Void = { _ in },
                         onPrepareFrame: @escaping @MainActor () -> Void = {},
                       advance: @escaping @MainActor (Int) throws -> Bool,
                       onActivity: @escaping @MainActor () -> Void = {},
                       onSpeechBegan: @escaping @MainActor () -> Void = {},
                       onChange: @escaping @MainActor (String) -> Void,
                       onEarlierFinal: (@MainActor (String) -> Void)? = nil,
                       onStable: @escaping @MainActor (String) -> Void,
                       onStop: @escaping @MainActor () -> Void) async throws {
        guard let locale = await LocalSpeechStream.installed(language) else {
            throw AssistantError("没有已安装的听写语言。")
        }
        var stopped = false
        let turns = ContinuousTurns(requireFinal: true, onSpeechBegan: onSpeechBegan, onChange: onChange, onEarlierFinal: onEarlierFinal, onStable: onStable) { stopped = true; onStop() }
        var problem: String?
        let stream = try await LocalSpeechStream(locale: locale, turns: turns, onActivity: onActivity, clips: clips,
                                                 fastEnabled: fastEnabled, fastCommand: fastCommand,
                                                 onFastBrake: onFastBrake, onPrepareFrame: onPrepareFrame) { problem = $0 }
        defer { turns.cancel(); stream.cancel() }
        var filter = MicrophoneFilter()
        var next = ContinuousClock.now
        for (index, file) in files.enumerated() {
            guard !stopped else { break }
            let format = file.processingFormat
            let converter = try PCMConverter(inputFormat: format)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate / 50))
            else { throw AssistantError("无法读取语音样本。") }
            while !stopped, file.framePosition < file.length {
                try Task.checkCancellation()
                if let problem { throw AssistantError(problem) }
                let count = min(AVAudioFramePosition(buffer.frameCapacity), file.length - file.framePosition)
                try file.read(into: buffer, frameCount: AVAudioFrameCount(count))
                guard buffer.frameLength > 0 else { throw AssistantError("语音文件提前结束。") }
                var pcm = try converter.convert(buffer)
                filter.process(&pcm)
                // A microphone cannot deliver a packet before its last sample.
                // Anchor the end marker to delivery, including between clips.
                next += .seconds(Double(buffer.frameLength) / format.sampleRate)
                try await Task.sleep(until: next, clock: .continuous)
                if !stopped { try stream.feed(pcm) }
            }
            if !stopped {
                var pcm = try converter.finish()
                filter.process(&pcm)
                try stream.feed(pcm)
                // Do not finalize or recreate the analyzer at clip boundaries.
                // Simulate an open microphone while the agent is responding.
                let timeout = ContinuousClock.now + .seconds(65)
                while !stopped {
                    if let problem { throw AssistantError(problem) }
                    guard ContinuousClock.now < timeout else { throw AssistantError("等待下一段语音超时。") }
                    if try advance(index) { break }
                    var silence = Data(count: 960)
                    filter.process(&silence)
                    next += .milliseconds(20)
                    try await Task.sleep(until: next, clock: .continuous)
                    if !stopped { try stream.feed(silence) }
                }
            }
        }
        if !stopped {
            try await stream.finish()
            turns.finishPendingStop()
        }
        if let problem { throw AssistantError(problem) }
    }
}
#endif
