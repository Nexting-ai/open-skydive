#if compiler(>=6.2)
import AVFoundation
import Speech

/// RealtimeMic delivers mono 24 kHz PCM. Use the same streaming converter and
/// recognizer for recorded test audio, and never install assets on the user's behalf.
@available(macOS 26.0, *)
@MainActor public final class LocalSpeechStream {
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
    private var ended = false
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

    public static func installed(_ language: String) async -> Locale? {
        let requested = language.isEmpty ? Locale.current : Locale(identifier: language)
        guard SpeechTranscriber.isAvailable,
              let supported = await SpeechTranscriber.supportedLocale(equivalentTo: requested) else { return nil }
        return await SpeechTranscriber.installedLocales.first { $0.identifier == supported.identifier }
    }

    public init(locale: Locale, turns: ContinuousTurns, onActivity: @escaping @MainActor () -> Void, clips: SpeechClips? = nil,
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

    public func feed(_ pcm: Data, onMedia: (@MainActor (Data) -> Void)? = nil) throws {
        guard !ended else { throw CancellationError() }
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

    public func finish() async throws {
        guard !ended else { return }
        ended = true
        try deliver(foreground.finish())
        try convert(nil)
        stream.continuation.finish()
        await finalizing?.value
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        try await reading?.value
        flushHeld(newer: false)
    }

    public func cancel() {
        ended = true
        turns.cancel()
        held = nil
        finalizing?.cancel()
        reading?.cancel()
        stream.continuation.finish()
        Task { [analyzer] in await analyzer.cancelAndFinishNow() }
    }
}
#endif
