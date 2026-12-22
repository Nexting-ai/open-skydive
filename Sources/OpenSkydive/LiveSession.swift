import AppKit
import AssistantCore
import ImageIO
import Observation
import ScreenCaptureKit
import UniformTypeIdentifiers

/// Encode and compare the same complete display sample off the main actor.
enum CaptureEncoder {
    static func encode(_ image: CGImage) throws -> (Data, Scene) {
        let bytes = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw AssistantError(L("Cannot encode the display image."))
        }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(dest),
              let context = CGContext(data: nil, width: Scene.width, height: Scene.height, bitsPerComponent: 8,
                                      bytesPerRow: Scene.width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue), let base = context.data else {
            throw AssistantError(L("Cannot preview the main display."))
        }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: Scene.width, height: Scene.height))
        let pixels = UnsafeBufferPointer(start: base.assumingMemoryBound(to: UInt8.self), count: Scene.width * Scene.height)
        return (bytes as Data, try Scene(Array(pixels)))
    }
}

/// Held only inside the authenticated bridge. The stream buffers the
/// newest frame locally. Until adoption there is no loop, input or model.
@MainActor final class VoiceDisplayPreparation {
    let display = CGMainDisplayID()
    let screen: CGRect
    let capture: VoiceFramePreparation<(SCStream, DisplayFrames)>

    init() {
        let id = display
        let bounds = CGDisplayBounds(id)
        screen = bounds
        capture = VoiceFramePreparation(load: {
            try await DisplayFrames.open(id, bounds, edge: 1600, rate: 16)
        }, release: { stream, source in
            source.feed.continuation.finish()
            stream.stopCapture { error in
                if let error { NSLog("Unused voice frame stop error: %@", error.localizedDescription) }
            }
        })
    }
}

@MainActor @Observable final class LiveSession {
    var stopOnTakeover = false
    @ObservationIgnored var onLiveEnd: (@MainActor () -> Void)?
    let loop: LiveLoop
    private(set) var scope = InputScope(click: false, type: false)
    @ObservationIgnored private var lease: Int32 = -1
    let voice = Dictation()
    private(set) var conversation: RealtimeConversation?
    // A per-preview choice. A new session always starts with the normal budget.
    var wantsContinuousClicks = false
    var offersContinuousClicks: Bool {
        guard let conversation, conversation.state == .preview,
              case .socket = conversation.backend else { return false }
        return loop.automatic && scope.click
    }

    var proposedScope: InputScope {
        offersContinuousClicks && wantsContinuousClicks ? InputScope(click: true, type: false) : scope
    }

    func consentToSharing() {
        guard let conversation, conversation.state == .preview, loop.latest != nil else { return }
        let clicksOnly = offersContinuousClicks && wantsContinuousClicks
        if clicksOnly {
            scope = proposedScope
            desktop.scope = scope
        }
        conversation.consent(audio: false, continuousClicks: clicksOnly)
    }

    private(set) var micActive = false
    private(set) var micLevel = 0.0
    var micDeviceID = RealtimeMic.devices.first?.id ?? 0
    @ObservationIgnored private let mic = RealtimeMic()
    @ObservationIgnored private var micStart: Task<Void, Never>?
    var input = ""
    private(set) var targetName = ""
    private(set) var destination = ""
    private(set) var captureMS = 0
    private(set) var ocrMS: Int?
    private(set) var seconds = 0
    @ObservationIgnored private let desktop: MacDesktop
    @ObservationIgnored private let overlay = HighlightWindow()
    @ObservationIgnored private var capture: Task<Void, Never>?
    @ObservationIgnored private var read: Task<Void, Never>?
    @ObservationIgnored private var renewal: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var shutdown: (() -> Void)?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var handover: Any?

    init(desktop: MacDesktop) {
        self.desktop = desktop
        loop = LiveLoop(device: desktop)
        loop.onEnd = { [weak self] in self?.releaseResources() }
    }

    func start(planner: ChatPlanner?, live: Bool, voiceApproval: Bool,
               backend: RealtimeConversation.Backend? = nil, address: String = "", automatic: Bool = false,
               transcriber: (any SpeechTranscribing)? = nil, agent: Bool = false,
               scope: InputScope = InputScope(), prepared: VoiceDisplayPreparation? = nil) {
        guard !loop.active else { return }
        guard CGPreflightScreenCaptureAccess() else { loop.stop(MacDesktop.screenHelp); return }
        if live && !AXIsProcessTrusted() { loop.stop(MacDesktop.inputHelp); return }
        let target = desktop.bindLiveTarget()
        if live && target == nil { loop.stop(L("Switch to the target app, then return here to start.")); return }
        if live {
            guard scope.click || scope.type else { loop.stop("请至少选择一种允许的输入。"); return }
            // A non-writing advisory lock on the same app executable spans GUI and MCP processes.
            guard let binary = Bundle.main.executablePath else { loop.stop("无法确认程序路径。"); return }
            let descriptor = open(binary, O_RDONLY | O_CLOEXEC)
            guard descriptor >= 0, flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
                if descriptor >= 0 { close(descriptor) }
                loop.stop("无法独占控制。请先结束其他正在控制电脑的会话。")
                return
            }
            lease = descriptor
        }
        self.scope = live ? scope : InputScope(click: false, type: false)
        desktop.scope = self.scope
        targetName = target?.name ?? L("Preview only")
        destination = planner.map { $0.endpoint.absoluteString + " · " + $0.model } ?? address
        let display = CGMainDisplayID()
        let screen = CGDisplayBounds(display)
        let id = UUID()
        generation = id
        captureMS = 0
        ocrMS = nil
        seconds = 120
        loop.start(planner: planner, live: live, voiceApproval: backend == nil && voiceApproval,
                   automatic: (backend != nil || agent) && automatic)
        if let backend { conversation = RealtimeConversation(loop: loop, backend: backend, transcriber: transcriber) }
        let wantsOCR = planner == nil && backend == nil && !agent
        if live {
            loop.targetAvailable = { [weak desktop] in desktop?.targetAvailable() == true }
            let mask: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
            handover = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
                guard let self, self.generation == id, !self.desktop.isOwnEvent(event) else { return }
                if event.type == .keyDown && event.keyCode == 53 {
                    self.loop.stop()
                } else { self.userTookOver() }
            }
            guard handover != nil else { loop.stop(L("Cannot detect manual takeover. Session stopped.")); return }
        }
        timer = Task {
            let end = ContinuousClock.now + .seconds(120)
            while id == generation && !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                guard generation == id else { return }
                if display != CGMainDisplayID() || screen != CGDisplayBounds(display) {
                    loop.stop(L("Display changed. Restart the session."))
                    return
                }
                seconds = max(0, Int((end - ContinuousClock.now).components.seconds) + 1)
                if ContinuousClock.now >= end { loop.stop(L("Session ended after two minutes.")); return }
            }
        }
        capture = Task {
            do {
                let stream: SCStream, source: DisplayFrames
                if let prepared {
                    guard agent, live, stopOnTakeover, prepared.display == display, prepared.screen == screen else {
                        throw CancellationError()
                    }
                    (stream, source) = try await prepared.capture.take()
                } else {
                    (stream, source) = try await DisplayFrames.open(display, screen, edge: 1600, rate: stopOnTakeover ? 16 : 8)
                }
                let ocr = AsyncStream<(CGImage, LiveSample)>.makeStream(bufferingPolicy: .bufferingNewest(1))
                let close = {
                    source.feed.continuation.finish()
                    ocr.continuation.finish()
                    stream.stopCapture { error in
                        if let error { NSLog("ScreenCaptureKit stop error: %@", error.localizedDescription) }
                    }
                }
                guard id == generation else { close(); return }
                shutdown = close
                loop.refreshAfterInput = source.refresh
                renewal = Task {
                    do {
                        while generation == id {
                            try await Task.sleep(for: .seconds(5))
                            guard generation == id else { return }
                            if let latest = loop.latest, latest.frame.capturedAt.duration(to: .now) < .seconds(15) {
                                continue
                            }
                            try await source.refresh?()
                        }
                    } catch {
                        if generation == id { loop.stop(L("Refresh failed. %@", error.localizedDescription)) }
                    }
                }
                if wantsOCR {
                    read = Task {
                        do {
                            for await (image, sample) in ocr.stream {
                                try Task.checkCancellation()
                                let results = try await Task.detached(priority: .userInitiated) {
                                    try LocalTextReader.read(image)
                                }.value
                                guard id == generation else { return }
                                ocrMS = Self.elapsed(sample.frame.capturedAt)
                                loop.recognize(results, for: sample)
                            }
                        } catch {
                            if generation == id { loop.stop(L("OCR interrupted. %@", error.localizedDescription)) }
                        }
                    }
                }
                for try await item in source.feed.stream {
                    try Task.checkCancellation()
                    let (jpeg, scene) = try await Task.detached(priority: .userInitiated) {
                        try CaptureEncoder.encode(item.image)
                    }.value
                    guard generation == id else { return }
                    let frame = Frame(jpeg: jpeg, bounds: screen, displayID: display,
                                      targetPID: target?.pid, targetName: targetName, capturedAt: item.time)
                    let sample = LiveSample(frame: frame, scene: scene)
                    captureMS = Self.elapsed(item.time)
                    loop.ingest(sample)
                    conversation?.observe()
                    if wantsOCR { ocr.continuation.yield((item.image, sample)) }
                }
                if generation == id { loop.stop(L("Screen stream ended.")) }
            } catch {
                if generation == id { loop.stop(L("Screen capture interrupted. %@", error.localizedDescription)) }
            }
        }
    }

    private static func elapsed(_ start: ContinuousClock.Instant) -> Int {
        let parts = start.duration(to: .now).components
        return Int(parts.seconds * 1000 + parts.attoseconds / 1_000_000_000_000_000)
    }

    func mark() {
        guard loop.active, loop.phase != .executing, case .click(let point) = loop.proposal,
              let bounds = loop.frozen?.frame.bounds else { overlay.hide(); return }
        let rect = CGRect(x: point.x * bounds.width - 10, y: (1 - point.y) * bounds.height - 12, width: 20, height: 24)
        overlay.show([rect], screen: bounds)
    }

    func userTookOver() {
        guard loop.active else { return }
        if stopOnTakeover { loop.stop(L("Manual takeover. Input stopped.")); return }
        if let conversation { conversation.userTookOver() }
        else { loop.userTookOver() }
    }

    func startMic() {
        guard let conversation, conversation.state == .connected, !micActive else { return }
        let id = generation
        micActive = true
        conversation.enableAudio()
        conversation.calibrateMicrophone()
        micStart = Task { [self] in
            do {
                try await mic.start(deviceID: micDeviceID, onPCM: { [weak self = self, weak relay = conversation] pcm in
                    guard let self, self.generation == id, self.micActive else { return }
                    let peak = pcm.withUnsafeBytes { bytes in
                        bytes.bindMemory(to: Int16.self).reduce(0) { max($0, abs(Int($1))) }
                    }
                    self.micLevel = max(self.micLevel * 0.68, min(1, Double(peak) / 8500))
                    relay?.audio(pcm)
                },
                onError: { [weak owner = self] error in
                    guard let owner, owner.generation == id else { return }
                    owner.loop.stop(error)
                })
            } catch {
                if generation == id && !Task.isCancelled { loop.stop(error.localizedDescription) }
            }
        }
    }

    func stopMic() {
        micStart?.cancel()
        micStart = nil
        mic.stop()
        micActive = false
        micLevel = 0
        conversation?.mute()
    }

    func toggleSpeech() {
        guard loop.active else { return }
        if voice.busy { voice.stop(); return }
        voice.startLive(onChange: { [weak self] phrase in
            self?.loop.hearing(phrase)
            self?.input = phrase
        }, onStable: { [weak self] phrase in
            self?.loop.heard(phrase)
        }, onStop: { [weak self] in
            self?.loop.stop(L("Stop command heard. Session ended."))
        })
    }

    private func releaseResources() {
        onLiveEnd?()
        if lease >= 0 { close(lease); lease = -1 }
        desktop.scope = InputScope()
        scope = InputScope(click: false, type: false)
        wantsContinuousClicks = false
        generation = UUID()
        conversation?.close()
        conversation = nil
        stopMic()
        shutdown?()
        shutdown = nil
        read?.cancel()
        capture?.cancel()
        timer?.cancel()
        renewal?.cancel()
        renewal = nil
        read = nil
        capture = nil
        timer = nil
        if let handover { NSEvent.removeMonitor(handover) }
        handover = nil
        voice.stop()
        overlay.hide()
        input = ""
    }
}
