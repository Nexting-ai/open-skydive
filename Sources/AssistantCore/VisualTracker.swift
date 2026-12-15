import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Matches a fixed-size, distinctive patch by translation anywhere on the same
/// size display image. Include the icon's edges and a little stable background.
/// The normalized region uses the original image's top left as its origin.
/// Each edge of the patch must cover 12...256 pixels in the decoded JPEG.
/// Only the original patch is retained. No adaptation to a new appearance.
public struct VisualTracker: Sendable {
    private let frameWidth, frameHeight, width, height: Int
    private let patch: [UInt8]
    private let dark, light: Int
    private let maxDark, minLight: Int
    private let maxError: Int

    private static var ambiguous: AssistantError { AssistantError(L("No unique target. No click sent.")) }

    public init(jpeg: Data, region: CGRect) throws {
        guard region.size.width > 0, region.size.height > 0,
              region.origin.x >= 0, region.origin.y >= 0,
              region.maxX <= 1, region.maxY <= 1 else {
            throw AssistantError(L("Click outside image."))
        }
        let image = try Self.decode(jpeg)
        frameWidth = image.width
        frameHeight = image.height
        let x = Int((region.minX * CGFloat(frameWidth)).rounded())
        let y = Int((region.minY * CGFloat(frameHeight)).rounded())
        width = Int((region.maxX * CGFloat(frameWidth)).rounded()) - x
        height = Int((region.maxY * CGFloat(frameHeight)).rounded()) - y
        guard (12...256).contains(width), (12...256).contains(height) else { throw Self.ambiguous }

        var bytes = [UInt8]()
        bytes.reserveCapacity(width * height * 4)
        for row in y..<(y + height) {
            let start = (row * frameWidth + x) * 4
            bytes.append(contentsOf: image.bytes[start..<(start + width * 4)])
        }
        patch = bytes
        // Use the channel with the most variation to reject flat patches and
        // quickly skip unrelated positions, including on monochrome screens.
        let count = width * height
        var variance = 0, channel = 0, totalVariance = 0
        for c in 0..<3 {
            var sum = 0, squares = 0
            for i in stride(from: c, to: bytes.count, by: 4) {
                let value = Int(bytes[i])
                sum += value
                squares += value * value
            }
            let v = (squares - sum * sum / count) / count
            totalVariance += v
            if v > variance { variance = v; channel = c }
        }
        guard variance >= 22 * 22 else { throw Self.ambiguous }
        // Bound both the absolute RGB error and error relative to the patch's
        // contrast. A blank background cannot stand in for a small icon.
        maxError = min(3 * 20 * 20, totalVariance / 6)

        // Pick contrasting interiors by 3x3 average, avoiding single-pixel
        // JPEG ringing at edges. Offsets below use the full frame's stride.
        var low = Int.max, high = Int.min, a = 0, b = 0
        for row in 1..<(height - 1) {
            for col in 1..<(width - 1) {
                let i = (row * width + col) * 4 + channel
                var sum = 0
                for j in [i - 4 * width, i, i + 4 * width] {
                    sum += Int(bytes[j - 4]) + Int(bytes[j]) + Int(bytes[j + 4])
                }
                let offset = (row * frameWidth + col) * 4 + channel
                if sum < low { low = sum; a = offset }
                if sum > high { high = sum; b = offset }
            }
        }
        guard high - low >= 9 * 60 else { throw Self.ambiguous }
        dark = a
        light = b
        maxDark = low / 9 + 55
        minLight = high / 9 - 55
        // The source must itself identify just this target.
        guard try match(image.bytes) == (x, y) else { throw Self.ambiguous }
    }

    public func locate(in jpeg: Data) throws -> Position {
        let image = try Self.decode(jpeg)
        guard image.width == frameWidth, image.height == frameHeight else {
            throw AssistantError(L("Invalid screen size. Capture again."))
        }
        let (x, y) = try match(image.bytes)
        return try Position(x: (Double(x) + Double(width) / 2) / Double(frameWidth),
                            y: (Double(y) + Double(height) / 2) / Double(frameHeight))
    }

    private func match(_ pixels: [UInt8]) throws -> (Int, Int) {
        var best: (x: Int, y: Int, error: Int)?
        let step = max(1, min(width, height) / 8)
        let samples = ((width + step - 1) / step) * ((height + step - 1) / step)
        let sparseLimit = maxError * 3 * samples
        let limit = maxError * width * height
        for y in 0...(frameHeight - height) {
            if y.isMultiple(of: 16) { try Task.checkCancellation() }
            for x in 0...(frameWidth - width) {
                let base = (y * frameWidth + x) * 4
                let lo = Int(pixels[base + dark])
                guard lo <= maxDark else { continue }
                let hi = Int(pixels[base + light])
                guard hi >= minLight, hi - lo >= 32 else { continue }
                // A sparse pass saves work on text and other busy images.
                guard error(pixels, base, step, sparseLimit) <= sparseLimit else { continue }
                let score = error(pixels, base, 1, limit)
                guard score <= limit else { continue }
                if let best {
                    // Adjacent offsets describe one peak. Never choose between
                    // two plausible targets by score or distance travelled.
                    guard abs(x - best.x) <= 2, abs(y - best.y) <= 2 else { throw Self.ambiguous }
                    if score >= best.error { continue }
                }
                best = (x, y, score)
            }
        }
        guard let best else { throw Self.ambiguous }
        return (best.x, best.y)
    }

    private func error(_ pixels: [UInt8], _ base: Int, _ step: Int, _ limit: Int) -> Int {
        var sum = 0, y = 0
        while y < height {
            var x = 0
            while x < width {
                let src = (y * width + x) * 4
                let dst = base + (y * frameWidth + x) * 4
                let r = Int(patch[src]) - Int(pixels[dst])
                let g = Int(patch[src + 1]) - Int(pixels[dst + 1])
                let b = Int(patch[src + 2]) - Int(pixels[dst + 2])
                sum += r * r + g * g + b * b
                if sum > limit { return sum }
                x += step
            }
            y += step
        }
        return sum
    }

    private static func decode(_ jpeg: Data) throws -> (width: Int, height: Int, bytes: [UInt8]) {
        let invalid = AssistantError(L("Screenshot preview unavailable."))
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              CGImageSourceGetType(source) == UTType.jpeg.identifier as CFString,
              CGImageSourceGetStatus(source) == .statusComplete,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int,
              let h = info[kCGImagePropertyPixelHeight] as? Int,
              (12...4096).contains(w), (12...4096).contains(h),
              (info[kCGImagePropertyOrientation] as? Int ?? 1) == 1,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == w, image.height == h else { throw invalid }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h,
                                          bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw invalid }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return (w, h, bytes)
    }
}
