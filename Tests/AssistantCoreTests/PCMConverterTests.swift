import AssistantCore
import AVFoundation
import Testing

struct PCMConverterTests {
    /// A 440 Hz tone in the last channel. Stereo must preserve the right channel.
    private func tone(_ format: AVAudioFormat, start: Int, count: Int) throws -> AVAudioPCMBuffer {
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)))
        buffer.frameLength = AVAudioFrameCount(count)
        let channels = try #require(buffer.floatChannelData)
        for c in 0..<Int(format.channelCount) {
            for i in 0..<count {
                let phase = 2 * Double.pi * 440 * Double(start + i) / format.sampleRate
                channels[c][i] = c == Int(format.channelCount) - 1 ? Float(0.6 * sin(phase)) : 0
            }
        }
        return buffer
    }

    private func render(_ format: AVAudioFormat, block: Int) throws -> [Int] {
        let converter = try PCMConverter(inputFormat: format)
        let count = Int(format.sampleRate / 4)
        var data = Data()
        for start in stride(from: 0, to: count, by: block) {
            let input = try tone(format, start: start, count: min(count - start, block))
            data.append(try converter.convert(input))
        }
        #expect(!data.isEmpty)
        data.append(try converter.finish())
        #expect(try converter.finish().isEmpty)
        try #require(data.count.isMultiple(of: 2))
        return stride(from: 0, to: data.count, by: 2).map { offset in
            let bits = UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
            return Int(Int16(bitPattern: bits))
        }
    }

    @Test func stereoDownmixResampleAndLittleEndian() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        let samples = try render(format, block: 960)
        // 250 ms at 24 kHz mono, allowing the converter's short filter tail.
        try #require(abs(samples.count - 6000) < 64)
        let steady = samples.dropFirst(120).prefix(5400)
        let peak = try #require(steady.max())
        #expect((3000...24000).contains(peak))
        let rising = zip(steady, steady.dropFirst()).filter { $0.0 <= 0 && $0.1 > 0 }
        // 5400 samples at 24 kHz cover 99 periods of a 440 Hz sine.
        #expect(abs(rising.count - 99) <= 1)
    }

    @Test func irregularBuffersMatchContinuousResampling() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let continuous = try render(format, block: 11_025)
        let fragmented = try render(format, block: 317)
        try #require(continuous.count == fragmented.count)
        try #require(abs(continuous.count - 6000) < 64)
        let worstDifference = zip(continuous, fragmented).map { abs($0.0 - $0.1) }.max() ?? 0
        #expect(worstDifference <= 4)
    }

    @Test func formatChangeAndPostFinishInputAreRejected() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1))
        let other = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        let converter = try PCMConverter(inputFormat: format)
        let wrong = try tone(other, start: 0, count: 480)
        #expect(throws: AssistantError.self) { try converter.convert(wrong) }
        let input = try tone(format, start: 0, count: 480)
        let data = try converter.convert(input)
        let tail = try converter.finish()
        #expect(data.count + tail.count == 960)
        #expect(throws: AssistantError.self) { try converter.convert(input) }
    }
}
