import CoreGraphics
import Foundation
import Vision

/// Both Vision and AppKit measure rectangles upwards from the lower left.
public struct TextRegion: Sendable, Equatable {
    public let label: String
    public let box: CGRect

    public init(label: String, box: CGRect) {
        self.label = label
        self.box = box
    }

    public func onScreen(_ screen: CGRect) -> CGRect {
        CGRect(x: screen.minX + screen.width * box.minX, y: screen.minY + screen.height * box.minY,
               width: screen.width * box.width, height: screen.height * box.height)
    }

    public static func matching(_ query: String, in regions: [Self]) -> [Self] {
        func key(_ string: String) -> String {
            string.folding(options: [.caseInsensitive, .widthInsensitive], locale: .current)
                .filter { !$0.isWhitespace }
        }
        let needle = key(query)
        guard !needle.isEmpty else { return [] }
        let valid = regions.filter { !$0.box.isEmpty && CGRect(x: 0, y: 0, width: 1, height: 1).contains($0.box) }
        let exact = valid.filter { key($0.label) == needle }
        return exact.isEmpty ? valid.filter { key($0.label).contains(needle) } : exact
    }
}

public enum LocalTextReader {
    /// Runs off the UI thread. Do not forward these observations to a model.
    public static func read(_ image: CGImage) throws -> [TextRegion] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { result in
            guard let best = result.topCandidates(1).first, best.confidence >= 0.4 else { return nil }
            return TextRegion(label: best.string, box: result.boundingBox)
        }
    }
}
