import AppKit
import AVFoundation
import AssistantCore

@main @MainActor final class OmniAcceptance: NSObject, NSApplicationDelegate, LiveDevice {
    private let target = AcceptanceTarget()
    private let driver = MacDesktop()
    private let panel = NSPanel(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    private lazy var loop = LiveLoop(device: self)
    private var watch: Task<Void, Never>?
    private var passed = false
    private var clicks = 0
    private var typed = false

    static func main() {
        guard CommandLine.arguments.dropFirst().first == "--operate-test-window" else { exit(2) }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let controller = OmniAcceptance()
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
        exit(controller.passed ? 0 : 1)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task {
            do {
                try await verify()
                passed = true
            } catch {
                print("ABORT", error.localizedDescription, loop.message)
            }
            watch?.cancel()
            loop.stop()
            target.close()
            NSApp.stop(nil)
            if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [],
                                               timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
                NSApp.postEvent(event, atStart: true)
            }
        }
    }

    func performLive(_ action: Action, on frame: Frame, validate: @escaping @MainActor () throws -> Void) async throws {
        print("validated model step", action.description, "first", loop.firstDeltaMS ?? -1, "complete", loop.completionMS ?? -1)
        let mapped = try target.map(action)
        try await driver.performLive(mapped, on: frame) {
            try self.target.validate()
            try validate()
        }
        if case .click = mapped { try await target.verifyClick(); clicks += 1 }
        if case .type = mapped { try await target.verify(); typed = true }
    }

    private func sample() async throws -> LiveSample {
        let frame = try await target.frame()
        guard let rep = NSBitmapImageRep(data: frame.jpeg), let image = rep.cgImage else {
            throw AssistantError("无法解码测试窗口。")
        }
        let (_, scene) = try CaptureEncoder.encode(image)
        return LiveSample(frame: frame, scene: scene)
    }

    private func voice(_ name: String) throws -> Data {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: ".build/omni/\(name).aiff"))
        let format = file.processingFormat
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw AssistantError("无法准备测试音频。")
        }
        try file.read(into: buffer)
        let converter = try PCMConverter(inputFormat: format)
        var audio = try converter.convert(buffer)
        audio.append(try converter.finish())
        audio.append(Data(repeating: 0, count: 24000))
        return audio
    }

    private func verify() async throws {
        guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else { throw AssistantError(MacDesktop.inputHelp) }
        let cloud = CommandLine.arguments.contains("--cloud")
        let env = ProcessInfo.processInfo.environment
        let model = cloud ? try LocalOmni(cloudEndpoint: env["OPENSKY_CLOUD_ENDPOINT"] ?? "", model: env["OPENSKY_CLOUD_MODEL"] ?? "") : try LocalOmni(endpoint: "http://127.0.0.1:18941/v1/chat/completions", model: "gemma-4-E2B")
        let child = try await target.start()
        guard driver.bindLiveTarget()?.pid == child.pid else { throw AssistantError("无法绑定测试窗口。") }
        driver.panel = panel
        driver.takeover = { [weak self] in self?.loop.stop("用户接管。") }
        loop.start(planner: nil, live: true, automatic: cloud)
        let conversation = RealtimeConversation(loop: loop, backend: .local(model))
        loop.onEnd = { [weak conversation] in conversation?.close() }
        loop.ingest(try await sample())
        conversation.consent(audio: true)
        watch = Task {
            do {
                while loop.active {
                    try await Task.sleep(for: .milliseconds(200))
                    loop.ingest(try await sample())
                    conversation.observe()
                }
            } catch {
                if !Task.isCancelled { loop.stop(error.localizedDescription) }
            }
        }
        if cloud {
            conversation.calibrateMicrophone()
            let pcm = try voice("combined")
            let start = ContinuousClock.now
            for offset in stride(from: 0, to: pcm.count, by: 960) {
                try await Task.sleep(until: start + .milliseconds(offset / 48), clock: .continuous)
                try target.validate()
                guard loop.active else { throw AssistantError("会话中断。") }
                conversation.audio(pcm.subdata(in: offset..<min(pcm.count, offset + 960)))
            }
            let end = ContinuousClock.now
            let deadline = end + .seconds(65)
            while !typed && loop.active && ContinuousClock.now < deadline {
                if loop.phase == .ready && !conversation.speaking { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            guard clicks == 1 && typed else {
                print("cloud", conversation.status, clicks, typed)
                throw AssistantError("未收到两项系统回执。")
            }
            print("verified ready / clicked / matched", "automatic", loop.automatic, "frames", loop.frames,
                  "requests", conversation.imageCount, "after audio", end.duration(to: .now))
            return
        }
        for name in ["button", "type"] {
            let pcm = try voice(name)
            let baseline = conversation.imageCount
            let start = ContinuousClock.now
            var firstSound: ContinuousClock.Instant?
            var lastSound: ContinuousClock.Instant?
            var endOfSpeech: ContinuousClock.Instant?
            var interrupted = false
            if name == "button" {
                conversation.submit("Describe the application without interacting with it.")
            }
            for offset in stride(from: 0, to: pcm.count, by: 960) {
                try await Task.sleep(until: start + .milliseconds(offset / 48), clock: .continuous)
                try target.validate()
                guard loop.active else { throw AssistantError("会话中断。") }
                let chunk = pcm.subdata(in: offset..<min(pcm.count,offset + 960))
                let loud = chunk.withUnsafeBytes { bytes in
                    bytes.bindMemory(to: Int16.self).contains { abs(Int($0)) > 800 }
                }
                if loud {
                    if firstSound == nil { firstSound = .now }
                    lastSound = .now
                }
                let wasSpeaking = conversation.speaking
                let wasPlanning = loop.phase == .streaming
                conversation.audio(chunk)
                if !wasSpeaking && conversation.speaking && wasPlanning && loop.phase == .ready {
                    interrupted = true
                    print("interruption from first sound:", firstSound?.duration(to: .now) ?? .zero)
                }
                if wasSpeaking && !conversation.speaking { endOfSpeech = .now }
            }
            let deadline = ContinuousClock.now + .seconds(35)
            while loop.phase == .streaming && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            print(name, "turns", conversation.imageCount - baseline, "interrupted", interrupted,
                  "first ms", loop.firstDeltaMS ?? -1, "complete ms", loop.completionMS ?? -1,
                  "action", loop.proposal?.description ?? loop.message, "status", conversation.status)
            guard name != "button" || interrupted else { throw AssistantError("没有验证到发声打断。") }
            guard loop.phase == .proposed, let proposal = loop.proposal, endOfSpeech != nil else {
                throw AssistantError("没有收到可验证的模型建议。")
            }
            guard (name == "button" && loop.history.isEmpty) || (name == "type" && !loop.history.isEmpty) else {
                throw AssistantError("会话步骤不符。")
            }
            _ = try target.map(proposal)
            let before = ContinuousClock.now
            loop.approve()
            while loop.phase == .executing && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(3))
            }
            guard loop.active else { throw AssistantError("系统输入未完成。") }
            if name == "button" {
                try await target.verifyClick()
            } else {
                try await target.verify()
            }
            let receipt = ContinuousClock.now
            print("receipt", name, "action", before.duration(to: receipt),
                  "after speech", (lastSound ?? start).duration(to: receipt), "from start", start.duration(to: receipt))
            while loop.phase == .observing { try await Task.sleep(for: .milliseconds(15)) }
            loop.ingest(try await sample())
        }
        print("verified ready / clicked / matched · frames", loop.frames, "requests", conversation.imageCount)
    }
}
