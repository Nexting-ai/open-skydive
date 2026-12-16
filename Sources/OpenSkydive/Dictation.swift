import AVFoundation
import AssistantCore
import Observation
import Speech

/// The tap runs on an audio thread. Its only client is Speech's buffer consumer.
private final class AudioSink: @unchecked Sendable {
    private let lock = NSLock()
    private var request = SFSpeechAudioBufferRecognitionRequest()
    @MainActor private(set) var evidence = SpeechEvidence()
    @MainActor private(set) var activity = VoiceActivity(adaptive: true)
    @MainActor func newRequest() -> SFSpeechAudioBufferRecognitionRequest {
        evidence = SpeechEvidence()
        activity.reset() // SFSpeech timestamps restart with each request.
        let next = SFSpeechAudioBufferRecognitionRequest()
        next.requiresOnDeviceRecognition = true
        next.shouldReportPartialResults = true
        lock.withLock { request = next }
        return next
    }
    func finish() { lock.withLock { request }.endAudio() }
    @MainActor func append(_ data: Data, onActivity: () -> Void) throws {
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
        lock.withLock { request }.append(buffer)
    }

    func install(on node: AVAudioInputNode, format: AVAudioFormat, meter: @escaping @Sendable (Double) -> Void) {
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { [self] buffer, _ in
            lock.withLock { request }.append(buffer)
            if let channel = buffer.floatChannelData?[0] {
                let values = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
                let peak = values.reduce(Float.zero) { max($0, abs($1)) }
                meter(min(1, Double(peak) * 6))
            }
        }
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
    private var engine: AVAudioEngine?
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
    @ObservationIgnored private var configurationObserver: NSObjectProtocol?

    private var mediaSink: (@MainActor (Data) -> Void)?
    private var earlyActivity: (@MainActor () -> Void)?

    func stop() {
        earlyActivity = nil
        mediaSink = nil
        generation = UUID()
        startup?.cancel()
        startup = nil
        failure = nil
        let streaming = continuous != nil
        continuous?.cancel()
        continuous = nil
        closeStream?()
        closeStream = nil
        if let configurationObserver {
            NotificationCenter.default.removeObserver(configurationObserver)
            self.configurationObserver = nil
        }
        turns?.cancel()
        turns = nil
        draftText = nil
        level = 0
        echoCancellation = false
        engine?.stop()
        if streaming, let engine { engine.disconnectNodeOutput(engine.inputNode) }
        else { engine?.inputNode.removeTap(onBus: 0) }
        engine = nil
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
            if #available(macOS 26.0, *), let locale = await LocalTranscriber.installed(language) {
                guard generation == id else { return }
                defer { if generation == id { startup = nil } }
                do {
                    let fail: @MainActor (String) -> Void = { [weak self] message in
                        guard let self, self.generation == id else { return }
                        self.failed(message)
                    }
                    let turns = ContinuousTurns(requireFinal: true, onSpeechBegan: onSpeechBegan, onChange: onChange, onEarlierFinal: onEarlierFinal, onStable: onStable, onStop: stopped)
                    continuous = turns
                    let stream = try await LocalTranscriber(locale: locale, turns: turns, onActivity: onActivity, clips: clips,
                                                           fastEnabled: fastEnabled, fastCommand: fastCommand,
                                                           onFastBrake: onFastBrake, onPrepareFrame: onPrepareFrame, failed: fail)
                    guard generation == id else { stream.cancel(); return }
                    let mic = RealtimeMic()
                    closeStream = { mic.stop(); stream.cancel() }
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
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                guard id == generation else { return }
                guard granted else {
                    throw AssistantError(L("Allow OpenSkydive in System Settings → Privacy & Security → Microphone."))
                }
                let (engine, selected) = try await RealtimeMic.inputEngine(requested, echoCancellation: continuous != nil)
                let node = engine.inputNode
                guard generation == id else { return }
                let format = try RealtimeMic.captureFormat(node)
                self.recognizer = recognizer
                self.engine = engine
                let sink = AudioSink()
                legacySink = sink
                if continuous != nil {
                    // Use the same 24 kHz front end on Macs without SpeechAnalyzer.
                    var foreground = ForegroundAudio()
                    let pipe = try MicPipe(format: format, onPCM: { [weak self, weak engine] data in
                        guard let self, self.generation == id else { return }
                        guard RealtimeMic.usesDevice(selected, engine: engine),
                              AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
                            self.failed("麦克风设备或权限已改变，请重新开始。")
                            return
                        }
                        self.level = Self.meter(data)
                        do {
                            let pcm = try foreground.process(data)
                            try sink.append(pcm) {
                                self.continuous?.speechActivity()
                                self.earlyActivity?()
                            }
                            self.mediaSink?(pcm)
                        }
                        catch { self.failed(error.localizedDescription) }
                    }, onError: { [weak self] message in
                        guard let self, self.generation == id else { return }
                        self.failed(message)
                    })
                    pipe.install(on: node, engine: engine, format: format)
                } else {
                    sink.install(on: node, format: format) { [weak self] level in
                        Task { @MainActor in
                            guard let self, self.generation == id else { return }
                            self.level = level
                        }
                    }
                }
                configurationObserver = NotificationCenter.default.addObserver(
                    forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
                ) { [weak owner = self] _ in
                    Task { @MainActor in
                        guard let owner, owner.generation == id else { return }
                        owner.failed("音频设备发生变化，听写已停止。请检查麦克风后重试。")
                    }
                }
                recognize(sink, recognizer: recognizer, selected: selected)
                engine.prepare()
                try engine.start()
                guard RealtimeMic.usesDevice(selected, engine: engine) else {
                    throw AssistantError("未能启动选定的麦克风。")
                }
                echoCancellation = node.isVoiceProcessingEnabled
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
    private func recognize(_ sink: AudioSink, recognizer: SFSpeechRecognizer, selected: UInt32) {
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
                guard RealtimeMic.usesDevice(selected, engine: self.engine),
                      AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
                      SFSpeechRecognizer.authorizationStatus() == .authorized else {
                    self.failed("麦克风或听写权限发生变化，请检查设置后重试。")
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
                self.recognize(sink, recognizer: recognizer, selected: selected)
            }
        }
    }
}

#if compiler(>=6.2)
/// RealtimeMic delivers mono 24 kHz PCM. Use the same streaming converter and
/// recognizer for recorded test audio, and never install assets on the user's behalf.
@available(macOS 26.0, *)
@MainActor private final class LocalTranscriber {
    private let module: SpeechTranscriber
    private let analyzer: SpeechAnalyzer
    private let converter: AVAudioConverter
    private let stream = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingOldest(128))
    private var reading: Task<Void, Error>?
    private var foreground = ForegroundAudio()
    private var evidence = SpeechEvidence()
    private var endpoint = VoiceActivity()
    private var activity = VoiceActivity(adaptive: true)
    private let onActivity: @MainActor () -> Void
    private let clips: SpeechClips?
    private var samplesSeen: Int64 = 0
    private let failed: @MainActor (String) -> Void
    private var finalizing: Task<Void, Never>?
    private let fastEnabled: @MainActor () -> Bool
    private let fastCommand: (@MainActor (String) -> Bool)?
    private let turns: ContinuousTurns
    private var shortPause: Int?
    private let onFastBrake: @MainActor (String) -> Void
    private let onPrepareFrame: @MainActor () -> Void
    private var preparingPause: Int?
    private var brake = VoiceActivity.CommandBrake()
    private var held: (text: String, range: CMTimeRange, awaitingQuiet: Bool)?

    static func installed(_ language: String) async -> Locale? {
        let requested = language.isEmpty ? Locale.current : Locale(identifier: language)
        guard SpeechTranscriber.isAvailable,
              let supported = await SpeechTranscriber.supportedLocale(equivalentTo: requested) else { return nil }
        return await SpeechTranscriber.installedLocales.first { $0.identifier == supported.identifier }
    }

    init(locale: Locale, turns: ContinuousTurns, onActivity: @escaping @MainActor () -> Void, clips: SpeechClips? = nil,
         fastEnabled: @escaping @MainActor () -> Bool, fastCommand: (@MainActor (String) -> Bool)?,
         onFastBrake: @escaping @MainActor (String) -> Void,
         onPrepareFrame: @escaping @MainActor () -> Void,
         failed: @escaping @MainActor (String) -> Void) async throws {
        let module = SpeechTranscriber(locale: locale, preset: .timeIndexedProgressiveTranscription)
        guard let source = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: PCMConverter.sampleRate,
                                          channels: 1, interleaved: false),
              let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]),
              let converter = AVAudioConverter(from: source, to: target) else {
            throw AssistantError("无法转换本机听写音频。")
        }
        self.onFastBrake = onFastBrake
        self.onPrepareFrame = onPrepareFrame
        self.fastEnabled = fastEnabled
        self.fastCommand = fastCommand
        self.turns = turns
        self.clips = clips
        self.converter = converter
        self.onActivity = {
            turns.speechActivity()
            onActivity()
        }
        self.failed = failed
        self.module = module
        analyzer = SpeechAnalyzer(modules: [module])
        try await analyzer.start(inputSequence: stream.stream)
        reading = Task { [weak self] in
            do {
                for try await result in module.results {
                    try Task.checkCancellation()
                    guard let self else { return }
                    guard evidence.overlaps(start: result.range.start.seconds, duration: result.range.duration.seconds) else {
                        if result.isFinal { turns.beginRecognition() }
                        continue
                    }
                    let phrase = String(result.text.characters)
                    let newer = result.isFinal && activity.supersedes(
                        start: result.range.start.seconds, end: result.range.end.seconds,
                        lastWordEnd: Self.lastWordEnd(result.text))
                    if result.isFinal {
                        accept(phrase, range: result.range, newer: newer)
                    } else {
                        turns.receive(phrase)
                    }
                }
            } catch {
                if !Task.isCancelled { failed("本机听写中断。请检查听写语言后重试。") }
                throw error
            }
        }
    }

    private func accept(_ text: String, range: CMTimeRange, newer: Bool) {
        // A partial never reaches this method. A speculative final may be
        // used early only for an exact match in the still-live policy.
        flushHeld(newer: true)
        if let shortPause {
            if newer || endpoint.recognitionPause != shortPause {
                commit(text, range: range, newer: true)
                return
            }
            let awaitingQuiet = endpoint.commandPause == nil
            if awaitingQuiet || !fastEnabled() || fastCommand?(text) != true {
                held = (text, range, awaitingQuiet)
                return
            }
            brake.arm(text)
        }
        commit(text, range: range, newer: newer)
    }

    private func flushHeld(newer: Bool) {
        guard let pending = held else { return }
        held = nil
        commit(pending.text, range: pending.range, newer: newer)
    }

    private func commit(_ text: String, range: CMTimeRange, newer: Bool) {
        // A joined negative command has no single exact clip.
        if let clips, !turns.hasPendingPrefix {
            clips.withFinal(start: range.start.seconds, duration: range.duration.seconds) {
                turns.receive(text, final: true, newerActivity: newer)
            }
        } else {
            turns.receive(text, final: true, newerActivity: newer)
        }
        turns.beginRecognition()
    }

    private static func lastWordEnd(_ text: AttributedString) -> Double? {
        for run in text.runs.reversed() {
            if text[run.range].characters.contains(where: { !$0.isWhitespace && !$0.isPunctuation }) {
                return run.audioTimeRange?.end.seconds
            }
        }
        return nil
    }

    // AVAudioConverter's pull callback is synchronous. This cursor belongs to
    // one call and is never accessed from the tap or another conversion.
    private final class Pull: @unchecked Sendable {
        var input: AVAudioPCMBuffer?
        init(_ input: AVAudioPCMBuffer?) { self.input = input }
    }

    func feed(_ pcm: Data, onMedia: (@MainActor (Data) -> Void)? = nil) throws {
        let filtered = try foreground.process(pcm)
        for case .began in try activity.push(filtered) {
            // Consecutive commands need independent pauses even if the
            // ordinary 340 ms speech detector has not released yet.
            if let command = brake.take() { onFastBrake(command) }
            shortPause = nil
            flushHeld(newer: true)
            onActivity()
        }
        try deliver(filtered)
        onMedia?(filtered)
    }

    private func deliver(_ pcm: Data) throws {
        guard !pcm.isEmpty else { return }
        let frames = AVAudioFrameCount(pcm.count / 2)
        guard let audio = AVAudioPCMBuffer(pcmFormat: converter.inputFormat, frameCapacity: frames),
              let samples = audio.int16ChannelData else { throw AssistantError("无法创建听写音频。") }
        audio.frameLength = frames
        pcm.copyBytes(to: UnsafeMutableRawBufferPointer(start: samples[0], count: Int(frames) * 2))
        evidence.append(pcm)
        clips?.append(pcm)
        try convert(audio)
        samplesSeen += Int64(frames)
        let normalPause = try endpoint.endsWithPause(pcm)
        if let pause = endpoint.preparationPause, pause != preparingPause, shortPause == nil,
           fastCommand != nil, !turns.hasPendingPrefix, fastEnabled() {
            preparingPause = pause
            onPrepareFrame()
        }
        if let shortPause, let command = brake.update(endpoint, pause: shortPause, ended: normalPause) {
            onFastBrake(command)
        }
        if normalPause {
            shortPause = nil
            flushHeld(newer: false)
        } else if let shortPause {
            // Even a single non-quiet frame invalidates the earlier command.
            if endpoint.recognitionPause != shortPause {
                flushHeld(newer: true)
            } else if let held, held.awaitingQuiet, endpoint.commandPause == shortPause {
                // Recognition beat the safety window. Check the current
                // policy once at 60 ms. A rejected final stays on slow path.
                self.held = nil
                accept(held.text, range: held.range, newer: false)
            }
            return
        } else {
            guard fastCommand != nil, let pause = endpoint.recognitionPause,
                  !turns.hasPendingPrefix, fastEnabled() else { return }
            shortPause = pause
            activity.rearmAfterPause(at: pause)
        }
        // Allow 40 ms converter latency. A queued request is obsolete if
        // speech has resumed while the preceding finalize was still running.
        let boundary = CMTime(value: samplesSeen - 960, timescale: 24_000)
        let previous = finalizing, onset = activity.latestOnset
        finalizing = Task { [weak self, analyzer, failed] in
            await previous?.value
            guard !Task.isCancelled, let self, self.activity.latestOnset == onset else { return }
            do { try await analyzer.finalize(through: boundary) }
            catch { if !Task.isCancelled { failed("本机听写未能完成分句，请重试。") } }
        }
    }

    private func convert(_ audio: AVAudioPCMBuffer?) throws {
        let source = Pull(audio)
        let finish = audio == nil
        // Input is 24 kHz mono, target is 16 kHz or 8 kHz mono for local speech.
        let capacity = max(1024, audio?.frameLength ?? 0)
        while true {
            guard let out = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity)
            else { throw AssistantError("无法创建语音缓冲区。") }
            var problem: NSError?
            let status = converter.convert(to: out, error: &problem) { _, flag in
                guard let input = source.input else {
                    flag.pointee = finish ? .endOfStream : .noDataNow
                    return nil
                }
                source.input = nil
                flag.pointee = .haveData
                return input
            }
            if let problem { throw problem }
            guard status != .error else { throw AssistantError("语音转换失败。") }
            if out.frameLength > 0 {
                guard case .enqueued = stream.continuation.yield(AnalyzerInput(buffer: out)) else {
                    throw AssistantError("听写未能跟上音频，已停止。")
                }
            }
            if status != .haveData { return }
            guard out.frameLength > 0 else { throw AssistantError("音频转换中断。") }
        }
    }

    func finish() async throws {
        try deliver(foreground.finish())
        try convert(nil)
        stream.continuation.finish()
        await finalizing?.value
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        try await reading?.value
        flushHeld(newer: false)
    }

    func cancel() {
        held = nil
        finalizing?.cancel()
        reading?.cancel()
        stream.continuation.finish()
        Task { [analyzer] in await analyzer.cancelAndFinishNow() }
    }
}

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
        guard let locale = await LocalTranscriber.installed(language) else {
            throw AssistantError("没有已安装的听写语言。")
        }
        var stopped = false
        let turns = ContinuousTurns(requireFinal: true, onSpeechBegan: onSpeechBegan, onChange: onChange, onEarlierFinal: onEarlierFinal, onStable: onStable) { stopped = true; onStop() }
        var problem: String?
        let stream = try await LocalTranscriber(locale: locale, turns: turns, onActivity: onActivity, clips: clips,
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
