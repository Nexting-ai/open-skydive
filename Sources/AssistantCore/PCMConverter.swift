import AVFoundation

/// One continuous input stream. Use from a single serial queue. Returned Data is
/// headerless 24 kHz, mono, signed 16-bit little-endian PCM on supported Macs.
public final class PCMConverter {
    public static let sampleRate = 24_000.0
    private let converter: AVAudioConverter
    private let output: AVAudioPCMBuffer
    private var finished = false

    public init(inputFormat: AVAudioFormat) throws {
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0,
              inputFormat.streamDescription.pointee.mBytesPerFrame > 0,
              let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Self.sampleRate,
                                         channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: inputFormat, to: format),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2048)
        else { throw AssistantError("无法建立麦克风音频转换器。") }
        converter.downmix = inputFormat.channelCount > 1
        self.converter = converter
        self.output = buffer
    }

    public func convert(_ buffer: AVAudioPCMBuffer) throws -> Data {
        guard !finished, buffer.format == converter.inputFormat else {
            throw AssistantError("音频流已关闭或输入格式已改变。")
        }
        guard buffer.frameLength > 0 else { return Data() }
        return try drain(Input(buffer))
    }

    /// For a normal end of stream only. Cancellation must discard delayed audio.
    public func finish() throws -> Data {
        guard !finished else { return Data() }
        finished = true
        return try drain(Input(nil))
    }

    private func drain(_ input: Input) throws -> Data {
        var data = Data()
        while true {
            output.frameLength = 0
            var error: NSError?
            let status = converter.convert(to: output, error: &error) { count, state in
                input.read(count, status: state)
            }
            if let error { throw error }
            guard !input.failed, status != .error else { throw AssistantError("音频转换失败。") }
            let frames = Int(output.frameLength)
            if frames > 0 {
                guard let samples = output.int16ChannelData else { throw AssistantError("无法读取音频样本。") }
                data.append(UnsafeRawPointer(samples[0]).assumingMemoryBound(to: UInt8.self), count: frames * 2)
            }
            switch status {
            case .haveData:
                guard frames > 0 else { throw AssistantError("音频转换器未产生样本。") }
            case .inputRanDry, .endOfStream:
                guard input.exhausted else { throw AssistantError("音频转换器未读完输入。") }
                return data
            default: throw AssistantError("音频转换器返回未知状态。")
            }
        }
    }

    // AVAudioConverter requests a synchronous @Sendable pull closure. Only the
    // serial converter mutates this cursor, and it never outlives drain(_:).
    private final class Input: @unchecked Sendable {
        let buffer: AVAudioPCMBuffer?
        private var offset: AVAudioFrameCount = 0
        private(set) var failed = false
        var exhausted: Bool { offset == (buffer?.frameLength ?? 0) }

        init(_ buffer: AVAudioPCMBuffer?) { self.buffer = buffer }

        func read(_ requested: AVAudioPacketCount,
                  status: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
            guard let buffer else { status.pointee = .endOfStream; return nil }
            guard !exhausted, requested > 0 else { status.pointee = .noDataNow; return nil }
            let length = min(requested, buffer.frameLength - offset)
            status.pointee = .haveData
            defer { offset += length }
            if length == buffer.frameLength { return buffer }
            guard let slice = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: length) else {
                failed = true
                status.pointee = .noDataNow
                return nil
            }
            slice.frameLength = length
            let bytes = Int(buffer.format.streamDescription.pointee.mBytesPerFrame)
            let source = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
            let target = UnsafeMutableAudioBufferListPointer(slice.mutableAudioBufferList)
            for channel in source.indices {
                guard let src = source[channel].mData, let dst = target[channel].mData else {
                    failed = true
                    status.pointee = .noDataNow
                    return nil
                }
                memcpy(dst, src.advanced(by: Int(offset) * bytes), Int(length) * bytes)
            }
            return slice
        }
    }
}
