import AppKit
import AssistantCore
import ImageIO
import Observation
import ScreenCaptureKit
import UniformTypeIdentifiers

/// Encode and compare the same complete display sample off the main actor.
private enum CaptureEncoder {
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

@MainActor @Observable final class LiveSession {
    let loop: LiveLoop
    let voice = Dictation()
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

    func start(planner: ChatPlanner?, live: Bool, voiceApproval: Bool) {
        guard !loop.active else { return }
        guard CGPreflightScreenCaptureAccess() else { loop.stop(MacDesktop.screenHelp); return }
        if live && !AXIsProcessTrusted() { loop.stop(MacDesktop.inputHelp); return }
        let target = desktop.bindLiveTarget()
        if live && target == nil { loop.stop(L("Switch to the target app, then return here to start.")); return }
        targetName = target?.name ?? L("Preview only")
        destination = planner.map { $0.endpoint.absoluteString + " · " + $0.model } ?? ""
        let display = CGMainDisplayID()
        let screen = CGDisplayBounds(display)
        let id = UUID()
        generation = id
        captureMS = 0
        ocrMS = nil
        seconds = 120
        loop.start(planner: planner, live: live, voiceApproval: voiceApproval)
        if live {
            let mask: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
            handover = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
                guard let self, self.generation == id, !self.desktop.isOwnEvent(event) else { return }
                if event.type == .keyDown && event.keyCode == 53 {
                    self.loop.stop()
                } else if self.loop.phase != .ready {
                    self.loop.stop(L("Activity in another app. Session stopped."))
                }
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
                let (stream, source) = try await DisplayFrames.open(display, screen, edge: 1600, rate: 8)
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
                if planner == nil {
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
                    if planner == nil { ocr.continuation.yield((item.image, sample)) }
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
        generation = UUID()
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
