import AVFoundation
import AssistantCore
import Foundation

@main @MainActor enum MicCheck {
    static func main() async {
        do { try await measure() }
        catch { print(error.localizedDescription); exit(1) }
    }

    static func measure() async throws {
        guard CommandLine.arguments.dropFirst().first == "--local-meter" else { exit(2) }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw AssistantError("测试宿主尚未获麦克风授权，未启动收音。")
        }
        print("mic", RealtimeMic.devices.map { ($0.name, $0.virtual) })
        let source = RealtimeMic()
        var chunks = 0, samples = 0, peak = 0
        var error: String?
        var vad = VoiceActivity(adaptive: true)
        var levels: [Int] = []
        var onsets = 0
        let start = ContinuousClock.now
        var first: Duration?
        try await source.start(echoCancellation: true, onPCM: { bytes in
            if first == nil { first = start.duration(to: .now) }
            chunks += 1
            samples += bytes.count / 2
            bytes.withUnsafeBytes { buffer in
                var total = 0.0
                for sample in buffer.bindMemory(to: Int16.self) {
                    total += Double(sample) * Double(sample)
                    peak = max(peak, abs(Int(sample)))
                }
                levels.append(Int(sqrt(total / Double(bytes.count / 2))))
            }
            do {
                for event in try vad.push(bytes) {
                    if case .began = event { onsets += 1 }
                }
            } catch let failure { error = failure.localizedDescription }
        }, onError: { error = $0 })
        try await Task.sleep(for: .seconds(3))
        print("echo cancellation", source.echoCancellationActive)
        source.stop()
        levels.sort()
        if !levels.isEmpty { print("rms p10/p50/p95/max", [10,50,95,100].map { levels[$0 * (levels.count - 1) / 100] }) }
        let afterStop = samples
        try await Task.sleep(for: .milliseconds(250))
        print("mic buffers", chunks, "samples", samples, "rate 24000 first", first ?? .zero,
              "peak", peak, "activity onsets", onsets, "samples after stop", samples - afterStop)
        if let error { throw AssistantError(error) }
        guard chunks > 0, samples > 48_000, peak > 0, afterStop == samples else {
            print("未收到足量非静音数据，或停止后仍有采样。")
            exit(1)
        }
    }
}
