import Foundation

/// DC and low-frequency rumble removal for a 24 kHz microphone only.
/// State crosses render buffers, but not microphone sessions.
public struct MicrophoneFilter: Sendable {
    private var prior = 0.0
    private var output = 0.0
    private let coefficient = exp(-2 * Double.pi * 70 / 24_000)
    public init() {}

    public mutating func process(_ bytes: inout Data) {
        guard bytes.count.isMultiple(of: 2) else { return }
        bytes.withUnsafeMutableBytes { raw in
            let pcm = raw.bindMemory(to: Int16.self)
            for i in pcm.indices {
                let input = Double(pcm[i])
                output = coefficient * (output + input - prior)
                prior = input
                pcm[i] = Int16(clamping: Int(output.rounded()))
            }
        }
    }
}
