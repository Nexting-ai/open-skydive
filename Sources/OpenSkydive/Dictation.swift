import AVFoundation
import AssistantCore
import Observation
import Speech

/// The tap runs on an audio thread. Its only client is Speech's buffer consumer.
private final class AudioSink: @unchecked Sendable {
    let request = SFSpeechAudioBufferRecognitionRequest()
    func install(on node: AVAudioInputNode, format: AVAudioFormat) {
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { [self] buffer, _ in
            request.append(buffer)
        }
    }
}

@MainActor @Observable final class Dictation {
    var text = ""
    private(set) var busy = false
    private(set) var hint = ""
    private var generation = UUID()
    private var engine: AVAudioEngine?
    private var recognizer: SFSpeechRecognizer?
    private var task: SFSpeechRecognitionTask?
    private var prefix = ""
    @ObservationIgnored private var turns: VoiceTurns?

    func stop() {
        generation = UUID()
        turns?.cancel()
        turns = nil
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        task?.cancel()
        task = nil
        recognizer = nil
        busy = false
        hint = ""
    }

    func start() {
        begin()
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

    private func begin() {
        guard !busy else { return }
        busy = true
        prefix = text
        hint = L("Checking dictation and microphone permissions…")
        let id = generation
        Task {
            do {
                guard Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil else {
                    throw AssistantError(L("Open OpenSkydive.app to dictate. The command line cannot use dictation."))
                }
                let status = await withCheckedContinuation { continuation in
                    SFSpeechRecognizer.requestAuthorization { @Sendable status in
                        continuation.resume(returning: status)
                    }
                }
                guard id == generation else { return }
                guard status == .authorized else {
                    throw AssistantError(L("Allow OpenSkydive in System Settings → Privacy & Security → Speech Recognition."))
                }
                guard let recognizer = SFSpeechRecognizer(locale: .current),
                      recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
                    throw AssistantError(L("On-device recognition unavailable for this language. Use the keyboard."))
                }
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                guard id == generation else { return }
                guard granted else {
                    throw AssistantError(L("Allow OpenSkydive in System Settings → Privacy & Security → Microphone."))
                }
                let engine = AVAudioEngine()
                let node = engine.inputNode
                let format = node.outputFormat(forBus: 0)
                guard format.sampleRate > 0, format.channelCount > 0 else {
                    throw AssistantError(L("No microphone. Check your input device."))
                }
                self.recognizer = recognizer
                self.engine = engine
                let sink = AudioSink()
                sink.request.requiresOnDeviceRecognition = true
                sink.request.shouldReportPartialResults = true
                sink.install(on: node, format: format)
                task = recognizer.recognitionTask(with: sink.request) { @Sendable [weak owner = self] result, error in
                    let phrase = result?.bestTranscription.formattedString
                    let final = result?.isFinal == true
                    let failed = error != nil
                    Task { @MainActor in
                        guard let owner, owner.generation == id else { return }
                        if failed {
                            owner.stop()
                            owner.hint = L("Recognition interrupted. Retry or type.")
                            return
                        }
                        if let phrase {
                            if let turns = owner.turns {
                                turns.receive(phrase, final: final)
                            } else {
                                owner.text = owner.prefix + phrase
                            }
                        }
                        if final && owner.generation == id { owner.stop() }
                    }
                }
                engine.prepare()
                try engine.start()
                hint = turns == nil ? L("Dictating locally. Edit when finished.") : L("Dictating locally. Say “stop” to end.")
            } catch {
                guard generation == id else { return }
                stop()
                hint = error.localizedDescription
            }
        }
    }
}
