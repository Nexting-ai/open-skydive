import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import AssistantCore

@Suite struct VisualGuideTests {
    @Test func keepsInnerImageOrientationAndBounds() throws {
        #expect(VisualGuide.render(Data()) == nil)
        let space = CGColorSpaceCreateDeviceRGB()
        func canvas(_ w: Int, _ h: Int) throws -> CGContext {
            try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        }
        let original = try canvas(400, 320)
        original.setFillColor(gray: 1, alpha: 1)
        original.fill(CGRect(x: 0, y: 260, width: 60, height: 60))
        let bytes = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, try #require(original.makeImage()), nil)
        try #require(CGImageDestinationFinalize(dest))
        let result = try #require(VisualGuide.render(bytes as Data))
        let source = try #require(CGImageSourceCreateWithData(result as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 464 && image.height == 384)
        let decoded = try canvas(image.width, image.height)
        decoded.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let rgb = try #require(decoded.data).assumingMemoryBound(to: UInt8.self)
        #expect(rgb[(48 * image.width + 48) * 4] > 235)
        #expect(rgb[(336 * image.width + 48) * 4] < 20)
        #expect(rgb[(48 * image.width + 416) * 4] < 20)
    }
}
