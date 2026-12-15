import AssistantCore
import CoreGraphics
import CoreText
import Foundation
import Testing

@Test func guideMatchesOnlyVisibleNormalizedBoxes() {
    let region = TextRegion(label: "设 置", box: CGRect(x: 0.25, y: 0.75, width: 0.125, height: 0.0625))
    let partial = TextRegion(label: "打开设置", box: region.box)
    let duplicate = TextRegion(label: "设置", box: CGRect(x: 0, y: 0, width: 0.2, height: 0.1))
    let offscreen = TextRegion(label: "设置", box: CGRect(x: 0.9, y: 0.2, width: 0.5, height: 0.2))
    let labels = [region, partial, duplicate, offscreen]
    #expect(TextRegion.matching(" 设置 ", in: labels) == [region, duplicate])
    #expect(TextRegion.matching("打开", in: labels) == [partial])
    #expect(TextRegion.matching("不存在", in: labels).isEmpty)
    #expect(TextRegion.matching("  ", in: labels).isEmpty)
    #expect(region.onScreen(CGRect(x: -800, y: 0, width: 800, height: 640)) ==
            CGRect(x: -600, y: 480, width: 100, height: 40))
}

private func fixture(_ index: Int) throws -> (CGImage, CGRect) {
    let context = try #require(CGContext(data: nil, width: 1280, height: 720, bitsPerComponent: 8,
                                         bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 1280, height: 720))
    let x = 70 + 155 * (index % 6)
    let y = 80 + 110 * (index % 5)
    func label(_ value: String, at position: CGPoint) {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 32, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.05, alpha: 1)
        ]
        context.textPosition = position
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: attributes)), context)
    }
    label("Settings", at: CGPoint(x: x, y: y))
    label("Messages", at: CGPoint(x: 850, y: 640))
    return (try #require(context.makeImage()), CGRect(x: x - 3, y: y - 8, width: 130, height: 40))
}

@Test func localVisionFindsKnownSyntheticTarget() throws {
    // Opt in to the longer sweep. This only exercises generated, in-memory pixels.
    let rounds = ProcessInfo.processInfo.environment["GUIDE_BENCH"] == "1" ? 30 : 1
    var times: [Int] = []
    let screen = CGRect(x: 0, y: 0, width: 1280, height: 720)
    var hits = 0
    for index in 0..<rounds {
        let (image, expected) = try fixture(index)
        let start = ContinuousClock.now
        let regions = try LocalTextReader.read(image)
        let matches = TextRegion.matching("settings", in: regions)
        let interval = start.duration(to: .now).components
        times.append(Int(interval.seconds * 1000 + interval.attoseconds / 1_000_000_000_000_000))
        if matches.count == 1, let item = matches.first {
            let rect = item.onScreen(screen)
            if expected.contains(CGPoint(x: rect.midX, y: rect.midY)) { hits += 1 }
        }
        #expect(TextRegion.matching("Unlisted", in: regions).isEmpty)
    }
    let sorted = times.sorted()
    print("Vision fixture hits=\(hits)/\(rounds) first=\(times[0])ms p50=\(sorted[(rounds-1)/2])ms p95=\(sorted[Int(ceil(Double(rounds)*0.95))-1])ms")
    #expect(hits == rounds)
}
