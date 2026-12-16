import Foundation

/// Streaming level gate for local 24 kHz PCM16 recognition. The rolling
/// levels belong to one microphone session. They do not identify a speaker.
public struct ForegroundAudio: Sendable {
    private static let bytes = 480 * 2   // 20 ms
    private static let silence = Data(count: bytes)
    private var partial = Data()
    private var lead: [Data] = []
    private var trailingSilence = 0
    private var rising = 0
    private var quiet = 0
    private var open = false
    private var ambient = 420.0
    private var reference = 0.0

    public init() {}

    /// Preserve the recognizer's clock. Hold a short lead-in while closed
    /// and replace rejected audio with silence. No delay during speech.
    public mutating func process(_ pcm: Data) throws -> Data {
        guard pcm.count.isMultiple(of: 2) else {
            self = Self()
            throw AssistantError("麦克风音频不完整，已停止听写。")
        }
        var output = Data()
        var cursor = pcm.startIndex
        while cursor < pcm.endIndex {
            let end = min(pcm.endIndex, cursor + Self.bytes - partial.count)
            partial.append(pcm[cursor..<end])
            cursor = end
            if partial.count == Self.bytes {
                let frame = partial
                partial = Data()
                consume(frame, into: &output)
            }
        }
        return output
    }

    public mutating func finish() -> Data {
        defer { self = Self() }
        return open ? partial : Data(count: lead.count * Self.bytes + partial.count)
    }

    private mutating func consume(_ frame: Data, into output: inout Data) {
        let rms = frame.withUnsafeBytes { raw -> Double in
            var energy = 0.0
            for value in raw.bindMemory(to: Int16.self) {
                let x = Double(Int16(littleEndian: value))
                energy += x * x
            }
            return (energy / 480).squareRoot()
        }
        if open {
            output.append(frame)
            // Keep soft syllables and short hesitations in a single turn.
            quiet = rms < max(420, ambient * 1.7, reference * 0.08) ? quiet + 1 : 0
            reference = max(reference * 0.995, min(9000, rms))
            if quiet >= 17 {
                open = false
                quiet = 0
            }
            return
        }

        lead.append(frame)
        // Keep a correction window after speech. An entirely quiet lead
        // needs only 160 ms, but do not drop any possible syllable to get
        // there. Mixed audio retains the standard 240 ms pre-roll.
        trailingSilence = rms < 200 ? min(13, trailingSilence + 1) : 0
        let limit = reference > 0 && trailingSilence >= lead.count ? 8 : 12
        while lead.count > limit {
            lead.removeFirst()
            output.append(Self.silence)
        }
        // Adapt to the room and the recent foreground volume. Cap the
        // influence of a loud utterance, then relax it while the room is quiet.
        reference *= 0.997
        let threshold = max(650, min(2200, ambient * 2.7), reference * 0.22)
        if rms < threshold {
            ambient += 0.045 * (min(ambient * 1.5, rms) - ambient)
            ambient = min(900, max(160, ambient))
            rising = 0
            return
        }
        rising += 1
        guard rising >= 3 else { return }
        open = true
        rising = 0
        for chunk in lead { output.append(chunk) }
        lead.removeAll(keepingCapacity: true)
        trailingSilence = 0
    }
}

/// A recognizer can invent text even for an all-zero stream. Bind its
/// timestamps to audio that actually passed the gate in this request.
public struct SpeechEvidence: Sendable {
    private var samples = 0
    private var intervals: [ClosedRange<Double>] = []
    public init() {}

    public mutating func append(_ filtered: Data) {
        let start = Double(samples) / 24_000
        samples += filtered.count / 2
        guard filtered.contains(where: { $0 != 0 }) else { return }
        let end = Double(samples) / 24_000
        if let last = intervals.last, last.upperBound == start {
            intervals[intervals.count - 1] = last.lowerBound...end
        } else {
            intervals.append(start...end)
            if intervals.count > 128 { intervals.removeFirst() }
        }
    }

    public func overlaps(start: Double, duration: Double) -> Bool {
        guard start.isFinite, duration.isFinite, duration >= 0 else { return false }
        // Allow two frames of resampling and timestamp rounding.
        return intervals.contains { $0.lowerBound <= start + duration + 0.04 && $0.upperBound >= start - 0.04 }
    }
}
