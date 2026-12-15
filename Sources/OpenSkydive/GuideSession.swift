import AppKit
import AssistantCore
import CoreImage
import Observation
import ScreenCaptureKit

/// One frame may be in Vision and at most one more can be waiting.
/// The stream delegate only shares the thread-safe continuation with its consumer.
final class DisplayFrames: NSObject, SCStreamOutput, SCStreamDelegate {
    struct Sample: Sendable {
        let image: CGImage
        let time: ContinuousClock.Instant
    }
    let feed = AsyncThrowingStream<Sample, Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let queue = DispatchQueue(label: "org.openskydive.capture", qos: .userInitiated)
    @MainActor var refresh: (() async throws -> Void)?
    private let lock = NSLock()
    private var latest: ContinuousClock.Instant?
    func hasNewerFrame(than sample: Sample) -> Bool {
        lock.withLock { latest != sample.time }
    }
    private let context = CIContext(options: [.cacheIntermediates: false])

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        feed.continuation.finish(throwing: error)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let items = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let status = items.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue,
              let buffer = sampleBuffer.imageBuffer else { return }
        let start = ContinuousClock.now
        let source = CIImage(cvPixelBuffer: buffer)
        guard let image = context.createCGImage(source, from: source.extent) else {
            feed.continuation.finish(throwing: AssistantError(L("Cannot read the screen image.")))
            return
        }
        publish(image, at: start)
    }

    private func publish(_ image: CGImage, at start: ContinuousClock.Instant) {
        lock.withLock {
            if let latest, latest >= start { return }
            latest = start
            feed.continuation.yield(Sample(image: image, time: start))
        }
    }
}

@MainActor final class HighlightWindow {
    private var window: NSPanel?

    func hide() {
        window?.orderOut(nil)
        window = nil
    }

    func show(_ boxes: [CGRect], screen: CGRect) {
        guard !boxes.isEmpty else { hide(); return }
        let panel = window ?? NSPanel(contentRect: screen, styleMask: [.borderless, .nonactivatingPanel],
                                      backing: .buffered, defer: false)
        if window == nil {
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            panel.contentView?.wantsLayer = true
            window = panel
        }
        guard let layer = panel.contentView?.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.sublayers = boxes.map { rect in
            let ring = CALayer()
            ring.frame = rect.offsetBy(dx: -screen.minX, dy: -screen.minY).insetBy(dx: -6, dy: -4)
            ring.cornerRadius = 7
            ring.borderWidth = 3
            ring.borderColor = NSColor.systemOrange.cgColor
            ring.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.15).cgColor
            ring.shadowColor = NSColor.black.cgColor
            ring.shadowOpacity = 0.4
            ring.shadowRadius = 3
            return ring
        }
        CATransaction.commit()
        if !panel.isVisible { panel.orderFrontRegardless() }
    }
}

@Observable @MainActor final class GuideSession {
    var query = "" { didSet { if running { draw() } } }
    private(set) var running = false
    private(set) var message = L("Enter screen text to find, such as “File”.")
    private(set) var milliseconds: Int?
    private(set) var count = 0
    @ObservationIgnored private var regions: [TextRegion] = []
    @ObservationIgnored private var display: CGDirectDisplayID = 0
    @ObservationIgnored private var screen = CGRect.zero
    @ObservationIgnored private let overlay = HighlightWindow()
    @ObservationIgnored private var session = UUID()
    @ObservationIgnored private var stopSource: (() -> Void)?
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var deadline: Task<Void, Never>?

    private func draw() {
        let hits = TextRegion.matching(query, in: regions)
        overlay.show(hits.prefix(8).map { $0.onScreen(screen) }, screen: screen)
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            message = L("Enter the text to locate.")
        } else if hits.isEmpty {
            message = count == 0 ? L("Reading the main display…") : L("No match. Try different text.")
        } else {
            message = hits.count > 8 ? L("%@ matches. First 8 highlighted.", hits.count) : L("%@ matches highlighted. Try another query anytime.", hits.count)
        }
    }

    func stop(_ text: String = L("Recognition stopped. Markers cleared.")) {
        guard running else { return }
        session = UUID()
        running = false
        stopSource?()
        stopSource = nil
        worker?.cancel()
        deadline?.cancel()
        worker = nil
        deadline = nil
        overlay.hide()
        regions = []
        count = 0
        milliseconds = nil
        message = text
    }

    func start() {
        guard !running else { return }
        guard CGPreflightScreenCaptureAccess() else { message = MacDesktop.screenHelp; return }
        display = CGMainDisplayID()
        screen = CGDisplayBounds(display)
        let token = UUID()
        session = token
        running = true
        draw()
        deadline = Task {
            let end = ContinuousClock.now + .seconds(60)
            while ContinuousClock.now < end {
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                guard token == session else { return }
                if count == 0 && end - ContinuousClock.now < .seconds(58) {
                    message = L("Starting local OCR. First use may take several seconds. Stop anytime.")
                }
                if display != CGMainDisplayID() || screen != CGDisplayBounds(display) {
                    stop(L("Display changed. Restart the session."))
                    return
                }
            }
            stop(L("Recognition ended after 60 seconds."))
        }
        worker = Task {
            do {
                try await observe(token)
                if session == token { stop(L("Screen stream ended.")) }
            } catch {
                if session == token { stop(error.localizedDescription) }
            }
        }
    }

    private func observe(_ token: UUID) async throws {
        let (stream, source) = try await DisplayFrames.open(display, screen, edge: 2200, rate: 4)
        let shutdown = {
            source.feed.continuation.finish()
            stream.stopCapture { error in
                if let error { NSLog("ScreenCaptureKit stop error: %@", error.localizedDescription) }
            }
        }
        guard session == token else { shutdown(); return }
        // Stop the producer immediately even if Vision is still processing a frame.
        stopSource = shutdown
        for try await sample in source.feed.stream {
            try Task.checkCancellation()
            let result = try await Task.detached(priority: .userInitiated) {
                try LocalTextReader.read(sample.image)
            }.value
            guard session == token else { return }
            let elapsed = sample.time.duration(to: .now)
            if elapsed > .milliseconds(500), source.hasNewerFrame(than: sample) {
                overlay.hide()
                regions = []
                message = L("Screen changing quickly. Reading the latest frame…")
                continue
            }
            milliseconds = Int(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
            count += 1
            regions = result
            draw()
        }
    }
}


extension DisplayFrames {
    @MainActor static func open(_ display: CGDirectDisplayID, _ screen: CGRect,
                                edge: CGFloat, rate: Int32) async throws -> (SCStream, DisplayFrames) {
        // A voice-owned MCP bridge has no visible panel. Include hidden apps in
        // discovery so the filter below can still identify and exclude it.
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        try Task.checkCancellation()
        guard let target = content.displays.first(where: { $0.displayID == display }),
              let own = content.applications.first(where: { $0.processID == getpid() }) else {
            throw AssistantError(L("Cannot find the main display or exclude this window."))
        }
        let filter = SCContentFilter(display: target, excludingApplications: content.applications.filter { $0.processID == own.processID || $0.bundleIdentifier == "org.openskydive.desktop" }, exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.minimumFrameInterval = CMTime(value: 1, timescale: rate)
        config.queueDepth = 3
        config.showsCursor = false
        config.scalesToFit = true
        let scale = min(2, edge / max(screen.width, screen.height))
        config.width = Int((screen.width * scale).rounded())
        config.height = Int((screen.height * scale).rounded())
        let source = DisplayFrames()
        // Static screens can stop producing complete frames. Renew the observation
        // from the same filter, never by changing the timestamp on an old image.
        source.refresh = { [weak source] in
            try Task.checkCancellation()
            let start = ContinuousClock.now
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            try Task.checkCancellation()
            source?.publish(image, at: start)
        }
        let stream = SCStream(filter: filter, configuration: config, delegate: source)
        try stream.addStreamOutput(source, type: .screen, sampleHandlerQueue: source.queue)
        try await stream.startCapture()
        return (stream, source)
    }
}
