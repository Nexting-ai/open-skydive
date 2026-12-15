import AssistantCore
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@Suite struct VisualTrackerTests {
    enum Icon: CaseIterable { case ring, arrow, tiles }

    // Draw in top-left pixel coordinates, then compress at the live stream's quality.
    private func frame(_ icons: [(Icon, Int, Int)], width: Int = 400, height: Int = 320,
                       ringRed: CGFloat = 0.8) throws -> Data {
        let canvas = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        canvas.setFillColor(gray: 0.95, alpha: 1)
        canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
        canvas.translateBy(x: 0, y: CGFloat(height))
        canvas.scaleBy(x: 1, y: -1)
        for (icon, x, y) in icons {
            canvas.saveGState()
            canvas.translateBy(x: CGFloat(x), y: CGFloat(y))
            switch icon {
            case .ring:
                canvas.setStrokeColor(red: ringRed, green: 0.1, blue: 0.4, alpha: 1)
                canvas.setLineWidth(6)
                canvas.strokeEllipse(in: CGRect(x: 7, y: 7, width: 26, height: 26))
            case .arrow:
                canvas.setFillColor(gray: 0.1, alpha: 1)
                canvas.addLines(between: [CGPoint(x: 6, y: 4), CGPoint(x: 35, y: 20), CGPoint(x: 6, y: 36)])
                canvas.fillPath()
            case .tiles:
                canvas.setFillColor(red: 0.1, green: 0.3, blue: 0.95, alpha: 1)
                canvas.fill(CGRect(x: 5, y: 5, width: 19, height: 18))
                canvas.setFillColor(red: 0.1, green: 0.6, blue: 0.2, alpha: 1)
                canvas.fill(CGRect(x: 17, y: 17, width: 18, height: 18))
            }
            canvas.restoreGState()
        }
        let bytes = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(canvas.makeImage()),
                                   [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        try #require(CGImageDestinationFinalize(destination))
        return bytes as Data
    }

    private let region = CGRect(x: 0.1, y: 0.2, width: 0.1, height: 0.125)

    @Test(arguments: Icon.allCases)
    func followsMovesWithoutDrift(_ icon: Icon) throws {
        let tracker = try VisualTracker(jpeg: frame([(icon, 40, 64)]), region: region)
        for (x, y) in [(317, 245), (0, 0), (360, 280), (55, 7)] {
            let others = Icon.allCases.filter { $0 != icon }
            let next = try frame([(others[0], 40, 64), (others[1], 150, 100), (icon, x, y)])
            let point = try tracker.locate(in: next)
            #expect(abs(point.x * 400 - Double(x + 20)) <= 1)
            #expect(abs(point.y * 320 - Double(y + 20)) <= 1)
        }
    }

    @Test func refusesAmbiguityOnEitherFrame() throws {
        let pair = try frame([(.ring, 40, 64), (.ring, 279, 213)])
        #expect(throws: AssistantError.self) { try VisualTracker(jpeg: pair, region: region) }
        let tracker = try VisualTracker(jpeg: frame([(.ring, 40, 64)]), region: region)
        #expect(throws: AssistantError.self) { try tracker.locate(in: pair) }
    }

    @Test func rejectsMissingClippedChangedAndInvalidFrames() throws {
        let tracker = try VisualTracker(jpeg: frame([(.tiles, 40, 64)]), region: region)
        for next in [try frame([]), try frame([(.tiles, -15, 10)]), try frame([(.arrow, 40, 64)]),
                     try frame([(.tiles, 40, 64)], width: 401), Data([1, 2, 3])] {
            #expect(throws: AssistantError.self) { try tracker.locate(in: next) }
        }
    }

    @Test func sameShapeWithDifferentColorIsRejected() throws {
        let tracker = try VisualTracker(jpeg: frame([(.ring, 40, 64)]), region: region)
        let changed = try frame([(.ring, 40, 64)], ringRed: 0.1)
        #expect(throws: AssistantError.self) { try tracker.locate(in: changed) }
    }

    @Test func rejectsBadSelections() throws {
        let image = try frame([(.ring, 40, 64)])
        for box in [CGRect.zero, CGRect(x: 0.5, y: 0.5, width: 0.1, height: 0.1),
                    CGRect(x: -0.01, y: 0, width: 0.2, height: 0.3),
                    CGRect(x: 0.9, y: 0.9, width: 0.2, height: 0.2),
                    CGRect(x: 0.2, y: 0.2, width: -0.1, height: 0.125),
                    CGRect(x: CGFloat.nan, y: 0, width: 0.2, height: 0.2),
                    CGRect(x: 0.1, y: 0.2, width: 0.02, height: 0.01)] {
            #expect(throws: AssistantError.self) { try VisualTracker(jpeg: image, region: box) }
        }
        #expect(throws: AssistantError.self) { try VisualTracker(jpeg: Data(), region: region) }
    }

    @Test func fullFrameSearchTime() throws {
        let start = try frame([(.arrow, 40, 64)], width: 1600, height: 1000)
        let tracker = try VisualTracker(jpeg: start, region: CGRect(x: 0.025, y: 0.064, width: 0.025, height: 0.04))
        var icons: [(Icon, Int, Int)] = [(.arrow, 1521, 917)]
        for row in 0..<18 {
            for col in 0..<32 {
                icons.append((col.isMultiple(of: 2) ? .tiles : .ring, col * 50, row * 50))
            }
        }
        let next = try frame(icons, width: 1600, height: 1000)
        let elapsed = try ContinuousClock().measure {
            let point = try tracker.locate(in: next)
            #expect(abs(point.x * 1600 - 1541) <= 1)
            #expect(abs(point.y * 1000 - 937) <= 1)
        }
        print("1600×1000 JPEG decode and search: \(elapsed)")
        #if !DEBUG
        #expect(elapsed < .milliseconds(500))
        #endif
    }
}

// Exercise the production observation ticket, input validation, feedback and
// repeat budget. The only device is an in-memory sequence of synthetic JPEGs.
@MainActor private final class TrackingBoard: LiveDevice {
    weak var loop: LiveLoop?
    var clicks: [Position] = []
    var feedback: [Data] = []
    var beforeValidation: Data?

    func show(_ jpeg: Data) throws {
        let frame = Frame(jpeg: jpeg, bounds: CGRect(x: 0, y: 0, width: 400, height: 320), targetPID: 42)
        // Keep coarse luminance unchanged so that only full-image validation
        // can detect a second copy outside the proposed click's neighborhood.
        let scene = try Scene(Array(repeating: 200, count: Scene.width * Scene.height))
        loop?.ingest(LiveSample(frame: frame, scene: scene))
    }

    func performLive(_ action: Action, on frame: Frame,
                     validate: @escaping @MainActor () throws -> Void) async throws {
        guard case .click(let point) = action else { throw AssistantError("Expected a click") }
        if let beforeValidation { try show(beforeValidation) }
        try validate()
        clicks.append(point)
        if !feedback.isEmpty { try show(feedback.removeFirst()) }
    }

    func run(_ initial: Data, policy: DesktopPolicy) async throws {
        let loop = LiveLoop(device: self)
        self.loop = loop
        loop.start(planner: nil, live: true, automatic: true)
        defer { loop.stop() }
        let access = AgentAccess(loop: loop)
        try show(initial)
        try access.grant()
        let ticket = try access.observe()
        _ = try await access.perform(id: ticket.id, policy: policy, source: nil)
    }
}

extension VisualTrackerTests {
    @MainActor @Test func followClicksTwoMovesAndStopsAtBudget() async throws {
        let board = TrackingBoard()
        let first = try frame([(.ring, 40, 64)])
        board.feedback = [try frame([(.ring, 200, 21)]), try frame([(.ring, 319, 245)]),
                          try frame([(.ring, 20, 189)])]
        try await board.run(first, policy: .follow(region, 3))
        let expected = [(60, 84), (220, 41), (339, 265)]
        try #require(board.clicks.count == expected.count)
        for (point, (x, y)) in zip(board.clicks, expected) {
            #expect(abs(point.x * 400 - Double(x)) <= 1)
            #expect(abs(point.y * 320 - Double(y)) <= 1)
        }
    }

    @MainActor @Test func followStopsOnAmbiguousMissingOrStationaryFeedback() async throws {
        let first = try frame([(.arrow, 40, 64)])
        for updated in [try frame([(.arrow, 70, 150), (.arrow, 280, 70)]), try frame([]),
                        try frame([(.arrow, 40, 64), (.ring, 220, 20)])] {
            let board = TrackingBoard()
            board.feedback = [updated]
            await #expect(throws: AssistantError.self) {
                try await board.run(first, policy: .follow(region, 2))
            }
            #expect(board.clicks.count == 1)
        }
    }

    @MainActor @Test func followDoesNotClickIfDuplicateAppearsBeforeInput() async throws {
        let first = try frame([(.tiles, 40, 64)])
        let board = TrackingBoard()
        board.beforeValidation = try frame([(.tiles, 40, 64), (.tiles, 301, 191)])
        board.feedback = [try frame([])]
        await #expect(throws: AssistantError.self) {
            try await board.run(first, policy: .follow(region, 1))
        }
        #expect(board.clicks.isEmpty)
    }
}
