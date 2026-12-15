import Foundation

/// Local energy gate for the 24 kHz mono PCM16 stream. A speech event is
/// activity only, never a transcript, a command, or permission to send data.
public struct VoiceActivity: Sendable {
    public enum Event: Sendable {
        case began
        case ended(Data)
    }

    private static let samples = 480            // 20 ms
    private static let bytes = samples * 2
    private static let attack = 3               // 60 ms
    private static let lookback = 10            // 200 ms before onset
    private static let release = 17             // 340 ms
    private static let maxBytes = 750 * bytes   // 15 s including lookback

    // Both the detector and the transcriber start at sample zero. Preserve
    // the true onset even when one audio buffer spans several 20 ms frames.
    private var processed = 0
    public private(set) var latestOnset: Double?
    private var lastEnd: Double?
    private var previousEnd: Double?

    /// A final's reported range may include punctuation and silence well
    /// into the next utterance. Compare the last spoken word to the same
    /// PCM clock as the brake. Without word times, treat a span covering
    /// the previous speech as context only.
    public func supersedes(start: Double, end: Double, lastWordEnd: Double?) -> Bool {
        guard let onset = latestOnset else { return false }
        guard start.isFinite, end.isFinite, end > onset else { return true }
        if let lastWordEnd, lastWordEnd > start, lastWordEnd <= end { return lastWordEnd <= onset }
        return previousEnd.map { start < $0 } ?? false
    }

    private var partial = Data()
    private var recent: [Data] = []
    private var segment = Data()
    private var loud = 0
    private var quiet = 0
    private let adaptive: Bool
    // Start near the measured ambient median. There is no calibration delay:
    // a command spoken immediately after enabling the microphone is eligible.
    private var noiseRMS = 600.0

    public init(adaptive: Bool = false) { self.adaptive = adaptive }

    public mutating func reset() { self = VoiceActivity(adaptive: adaptive) }

    /// A single foreground buffer can contain a prior pause AND the first
    /// syllable of a correction. Only finalize at its end if speech has
    /// not already resumed, or the recognizer may split that syllable.
    public mutating func endsWithPause(_ pcm: Data) throws -> Bool {
        guard case .ended? = try push(pcm).last else { return false }
        return true
    }

    /// Accept any number of whole samples. Recognition boundaries are independent
    /// of microphone tap size, including multiple complete turns in one buffer.
    public mutating func push(_ pcm: Data) throws -> [Event] {
        guard pcm.count.isMultiple(of: 2) else {
            reset()
            throw AssistantError("麦克风音频含不完整的 16 位样本，已丢弃当前语音段。")
        }
        var events: [Event] = []
        var cursor = pcm.startIndex
        while cursor < pcm.endIndex {
            let count = min(Self.bytes - partial.count, pcm.endIndex - cursor)
            partial.append(pcm[cursor..<(cursor + count)])
            cursor += count
            if partial.count == Self.bytes {
                let frame = partial
                partial = Data()
                processed += Self.samples
                consume(frame, into: &events)
            }
        }
        return events
    }

    private mutating func consume(_ frame: Data, into events: inout [Event]) {
        let energy = frame.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Int64 in
            var sum: Int64 = 0
            for offset in stride(from: 0, to: Self.bytes, by: 2) {
                let sample = Int64(Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: Int16.self)))
                sum += sample * sample
            }
            return sum / Int64(Self.samples)
        }
        let rms = Double(energy).squareRoot()
        let onset = adaptive ? max(800, noiseRMS * 2.8) : 350
        if segment.isEmpty {
            recent.append(frame)
            if recent.count > Self.lookback + Self.attack { recent.removeFirst() }
            if adaptive && rms < onset {
                // Follow rising room noise faster than it falls. Bound the
                // influence of isolated peaks and freeze the estimate in speech.
                let sample = min(rms, noiseRMS * 1.6)
                let weight = sample > noiseRMS ? 0.12 : 0.04
                noiseRMS = max(250, noiseRMS + weight * (sample - noiseRMS))
            }
            loud = rms >= onset ? loud + 1 : 0
            guard loud >= Self.attack else { return }
            for part in recent { segment.append(part) }
            recent.removeAll(keepingCapacity: true)
            loud = 0
            previousEnd = lastEnd
            latestOnset = Double(processed - Self.attack * Self.samples) / 24_000
            events.append(.began)
            return
        }
        segment.append(frame)
        // A lower release threshold keeps soft syllables in the current phrase.
        let release = adaptive ? max(550, noiseRMS * 2.35) : 200
        if rms < release {
            quiet += 1
            loud = 0
        } else if adaptive && loud == 0 {
            // One isolated 20 ms transient should not trap an open turn.
            loud = 1
        } else {
            quiet = 0
        }
        if quiet >= Self.release || segment.count >= Self.maxBytes {
            lastEnd = Double(processed - quiet * Self.samples) / 24_000
            events.append(.ended(segment))
            segment = Data()
            quiet = 0
            loud = 0
        }
    }
}
