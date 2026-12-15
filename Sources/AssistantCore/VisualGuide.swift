import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A display-independent coordinate reference for a model choosing its own
/// targets. No detection, cropping or input. The original frame remains the
/// only authority for checks and input. Coordinates exclude the margins.
public enum VisualGuide {
    public static let margin = 32
    public static let instruction = "Use the outside percentage rulers to measure x and y from the top-left of the inner image. Divide percent by 100. Never click a ruler."

    public static func render(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = properties[kCGImagePropertyPixelWidth] as? Int,
              let h = properties[kCGImagePropertyPixelHeight] as? Int,
              (320...4096).contains(w), (320...4096).contains(h),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let width = w + 2 * margin, height = h + 2 * margin
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(gray: 0.09, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: margin, y: margin, width: w, height: h))
        let m = CGFloat(margin)
        let font = CTFontCreateWithName("Menlo-Bold" as CFString, 12, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): font,
            .init(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)
        ]
        context.setFillColor(gray: 0.9, alpha: 1)
        for i in 0...20 {
            let x = m + (CGFloat(w * i) / 20).rounded()
            let y = m + CGFloat(h) - (CGFloat(h * i) / 20).rounded()
            let major = i.isMultiple(of: 2)
            let tick: CGFloat = major ? 8 : 4
            context.fill(CGRect(x: x, y: m - tick, width: 1, height: tick))
            context.fill(CGRect(x: x, y: m + CGFloat(h), width: 1, height: tick))
            context.fill(CGRect(x: m - tick, y: y, width: tick, height: 1))
            context.fill(CGRect(x: m + CGFloat(w), y: y, width: tick, height: 1))
            guard major else { continue }
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(i * 5), attributes: attrs))
            let half = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) / 2
            for (cx, cy) in [(x, 12.0), (x, CGFloat(height)-12), (12.0, y), (CGFloat(width)-12, y)] {
                context.textPosition = CGPoint(x: cx-half, y: cy-4)
                CTLineDraw(line, context)
            }
        }
        let bytes = NSMutableData()
        guard let output = context.makeImage(),
              let dest = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(dest, output, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(dest), bytes.length <= 2 * 1024 * 1024 else { return nil }
        return bytes as Data
    }
}
