import AVFoundation
import AudioToolbox
import CoreAudio
import AssistantCore

/// Single producer (the input tap), serial conversion, ordered main-thread
/// delivery. Each slot remains reserved until its callback has returned.
final class MicPipe: @unchecked Sendable {
    private static let depth = 12
    private let available = DispatchSemaphore(value: MicPipe.depth)
    private let queue = DispatchQueue(label: "org.openskydive.pcm", qos: .userInitiated)
    private let slots: [AVAudioPCMBuffer]
    private let converter: PCMConverter
    private var filter = MicrophoneFilter() // Only used on the serial conversion queue.
    private let onPCM: @MainActor (Data) -> Void
    private let onError: @MainActor (String) -> Void

    // Only the tap may access these fields.
    private var writeIndex = 0
    private var nextSample: AVAudioFramePosition?
    private var failed = false

    init(format: AVAudioFormat, onPCM: @escaping @MainActor (Data) -> Void,
         onError: @escaping @MainActor (String) -> Void) throws {
        converter = try PCMConverter(inputFormat: format)
        self.onPCM = onPCM
        self.onError = onError
        // A tap can deliver more than the requested number of frames.
        let capacity = AVAudioFrameCount(max(8192, ceil(format.sampleRate * 0.2)))
        slots = try (0..<Self.depth).map { _ in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
                throw AssistantError("无法分配麦克风缓冲区。")
            }
            return buffer
        }
    }

    // Sink callbacks follow the audio unit's buffer cadence. A regular tap on
    // macOS may deliver 100 ms at once even when asked for a 20 ms buffer.
    func install(on node: AVAudioInputNode, engine: AVAudioEngine, format: AVAudioFormat) -> AVAudioSinkNode {
        let sink = AVAudioSinkNode { [self] time, frames, audio in
            receive(audio, frames: frames, time: time.pointee)
            return noErr
        }
        engine.attach(sink)
        engine.connect(node, to: sink, format: format)
        return sink
    }

    private func fail(_ reason: String) {
        failed = true
        DispatchQueue.main.async { [self] in onError(reason) }
    }

    private func receive(_ audio: UnsafePointer<AudioBufferList>, frames: AVAudioFrameCount, time: AudioTimeStamp) {
        guard !failed, frames > 0 else { return }
        if time.mFlags.contains(.sampleTimeValid) {
            let position = Int64(time.mSampleTime)
            if let nextSample, nextSample != position {
                fail("麦克风采样中断，请重新开始。")
                return
            }
            nextSample = position + Int64(frames)
        }
        // Never wait on the render thread. Overload ends the turn visibly
        // instead of splicing together non-contiguous audio.
        guard available.wait(timeout: .now()) == .success else {
            fail("音频处理跟不上麦克风采样，已停止。请稍后重试。")
            return
        }
        let index = writeIndex
        let slot = slots[index]
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: audio))
        guard buffers.count == Int(slot.format.channelCount), frames <= slot.frameCapacity,
              let dst = slot.floatChannelData else {
            fail("麦克风采样格式发生变化，请重新开始。")
            return
        }
        slot.frameLength = frames
        for channel in buffers.indices {
            let src = buffers[channel]
            guard src.mNumberChannels == 1, Int(src.mDataByteSize) >= Int(frames) * MemoryLayout<Float>.size,
                  let data = src.mData else { fail("麦克风缓冲区不完整。"); return }
            dst[channel].update(from: data.assumingMemoryBound(to: Float.self), count: Int(frames))
        }
        writeIndex = (index + 1) % slots.count
        queue.async { [self] in
            do {
                var data = try converter.convert(slots[index])
                filter.process(&data)
                let pcm = data
                DispatchQueue.main.async { [self] in
                    if !pcm.isEmpty { onPCM(pcm) }
                    available.signal()
                }
            } catch {
                let reason = error.localizedDescription
                DispatchQueue.main.async { [self] in
                    onError(reason)
                    available.signal()
                }
            }
        }
    }
}

struct MicDevice: Identifiable, Sendable {
    let id: AudioDeviceID
    let name: String
    let virtual: Bool
}

@MainActor final class RealtimeMic {
    static var devices: [MicDevice] {
        func uint(_ obj: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32 {
            var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                  mElement: kAudioObjectPropertyElementMain)
            var size: UInt32 = 4, value: UInt32 = 0
            guard AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, &value) == noErr else { return 0 }
            return value
        }
        let system = AudioObjectID(kAudioObjectSystemObject)
        let standard = uint(system, kAudioHardwarePropertyDefaultInputDevice)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var count: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &count) == noErr, count > 0 else { return [] }
        var ids = Array(repeating: AudioDeviceID(0), count: Int(count) / 4)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &count, &ids) == noErr else { return [] }
        return ids.compactMap { id -> MicDevice? in
            var input = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeInput,
                                                   mElement: kAudioObjectPropertyElementMain)
            var size: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &input, 0, nil, &size) == noErr, size > 0,
                  uint(id, kAudioDevicePropertyDeviceIsAlive) != 0 else { return nil }
            var name = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal,
                                                  mElement: kAudioObjectPropertyElementMain)
            var raw: Unmanaged<CFString>?
            size = UInt32(MemoryLayout.size(ofValue: raw))
            guard AudioObjectGetPropertyData(id, &name, 0, nil, &size, &raw) == noErr, let raw else { return nil }
            let type = uint(id, kAudioDevicePropertyTransportType)
            return MicDevice(id: id, name: raw.takeRetainedValue() as String,
                             virtual: type == kAudioDeviceTransportTypeVirtual || type == kAudioDeviceTransportTypeAggregate)
        }.sorted { a, b in
            if a.virtual != b.virtual { return !a.virtual }
            return a.id == standard && b.id != standard
        }
    }

    // This selects an input for this unit alone. Never change the system default.
    private static func bind(_ deviceID: AudioDeviceID?, to node: AVAudioInputNode) async throws -> AudioDeviceID {
        try Task.checkCancellation()
        let available = devices
        let requested = deviceID ?? 0
        guard let selected = (requested == 0 ? available.first(where: { !$0.virtual })?.id : requested),
              available.contains(where: { $0.id == selected }) else {
            throw AssistantError(requested == 0 ? "没有可用的物理麦克风。请在语音设置中选择输入设备。" : "找不到选定的麦克风，请重新选择。")
        }
        guard let unit = node.audioUnit else { throw AssistantError("无法打开音频输入单元。") }
        var id = selected
        var size = UInt32(MemoryLayout.size(ofValue: id))
        let property = kAudioOutputUnitProperty_CurrentDevice
        guard AudioUnitSetProperty(unit, property, kAudioUnitScope_Global, 0, &id, size) == noErr,
              AudioUnitGetProperty(unit, property, kAudioUnitScope_Global, 0, &id, &size) == noErr,
              id == selected else { throw AssistantError("无法选用该麦克风，请检查输入设备。") }
        // Recheck the microphone session after the engine settles.
        try await Task.sleep(for: .milliseconds(100))
        return selected
    }

    private static func inputDevice(_ node: AVAudioInputNode) -> AudioDeviceID? {
        guard let unit = node.audioUnit else { return nil }
        var device: AudioDeviceID = 0
        var size: UInt32 = 4
        // With VoiceProcessingIO bus 0 is the speaker. The mic is bus 1.
        let bus: UInt32 = node.isVoiceProcessingEnabled ? 1 : 0
        guard AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global,
                                   bus, &device, &size) == noErr else { return nil }
        return device
    }

    // Voice processing can rebuild both I/O units and silently change the
    // microphone. Keep the already-bound engine as a fallback. Never change
    // the system device or accept a different input to get echo cancellation.
    private static func inputEngine(_ deviceID: AudioDeviceID?, echoCancellation: Bool) async throws -> (AVAudioEngine, AudioDeviceID) {
        let plain = AVAudioEngine()
        let selected = try await bind(deviceID, to: plain.inputNode)
        guard echoCancellation, devices.contains(where: { $0.id == selected && !$0.virtual }) else {
            return (plain, selected)
        }
        let processed = AVAudioEngine()
        let node = processed.inputNode
        do {
            try node.setVoiceProcessingEnabled(true)
        } catch {
            return (plain, selected)
        }
        try Task.checkCancellation()
        guard node.isVoiceProcessingEnabled, let unit = node.audioUnit else { return (plain, selected) }
        if inputDevice(node) != selected {
            var input = selected
            guard AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice,
                                       kAudioUnitScope_Global, 1, &input, 4) == noErr else { return (plain, selected) }
            try await Task.sleep(for: .milliseconds(100))
            guard inputDevice(node) == selected else { return (plain, selected) }
        }
        node.isVoiceProcessingAGCEnabled = false
        node.voiceProcessingOtherAudioDuckingConfiguration =
            .init(enableAdvancedDucking: false, duckingLevel: .min)
        return (processed, selected)
    }

    private static func captureFormat(_ node: AVAudioInputNode) throws -> AVAudioFormat {
        let format = node.outputFormat(forBus: 0)
        guard format.isStandard, format.channelCount > 0, format.sampleRate > 0 else {
            throw AssistantError("没有可用的麦克风，请检查系统输入设备。")
        }
        if !node.isVoiceProcessingEnabled { return format }
        // Ask the voice processor for one processed uplink, never mix an
        // aggregate device's additional channels into recognition.
        guard let mono = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1) else {
            throw AssistantError("无法设置单声道语音输入。")
        }
        return mono
    }

    var echoCancellationActive: Bool { engine?.inputNode.isVoiceProcessingEnabled == true }

    var isListening: Bool {
        guard let engine, engine.isRunning, let selected else { return false }
        return Self.inputDevice(engine.inputNode) == selected && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    private var engine: AVAudioEngine?
    private var selected: AudioDeviceID?
    private var sink: AVAudioSinkNode?
    private var configurationObserver: NSObjectProtocol?
    private var generation = UUID()
    private var graphID = UUID()

    func start(deviceID: AudioDeviceID? = nil, echoCancellation: Bool = false, onPCM: @escaping @MainActor (Data) -> Void,
               onError: @escaping @MainActor (String) -> Void) async throws {
        stop()
        try Task.checkCancellation()
        let id = generation
        guard Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil else {
            throw AssistantError("请从 OpenSkydive.app 启动麦克风。")
        }
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        try Task.checkCancellation()
        guard generation == id else { throw CancellationError() }
        let permissionHelp = "请在「系统设置 → 隐私与安全性 → 麦克风」允许 OpenSkydive。"
        guard granted else { throw AssistantError(permissionHelp) }
        let (engine, selected) = try await Self.inputEngine(deviceID, echoCancellation: echoCancellation)
        guard generation == id else { throw CancellationError() }
        try Task.checkCancellation()
        self.engine = engine
        self.selected = selected
        do {
            try connect(engine, route: MicrophoneContinuity(selected: selected), onPCM: onPCM, onError: onError)
            try Task.checkCancellation()
        } catch {
            stop()
            throw error
        }
    }

    private func connect(_ engine: AVAudioEngine, route: MicrophoneContinuity,
                         onPCM: @escaping @MainActor (Data) -> Void,
                         onError: @escaping @MainActor (String) -> Void) throws {
        let id = generation, graph = graphID
        let node = engine.inputNode
        let format = try Self.captureFormat(node)
        let processed = node.isVoiceProcessingEnabled
        var route = route
        let fail: @MainActor (String) -> Void = { [weak self] reason in
            guard let self, self.generation == id else { return }
            self.stop()
            onError(reason)
        }
        let check: @MainActor (Bool) throws -> Bool = { [weak self] delivering in
            guard let self, self.graphID == graph, let current = self.engine else { return false }
            let input = current.inputNode
            // Only query the graph format at startup and on reconfiguration.
            // MicPipe checks each render buffer and its sample clock independently.
            let compatible = input.isVoiceProcessingEnabled == processed &&
                (delivering || (try? Self.captureFormat(input)) == format)
            switch route.check(input: Self.inputDevice(input),
                               authorized: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
                               running: current.isRunning, compatible: compatible, delivering: delivering) {
            case .keep:
                return true
            case .rebuild:
                // The engine is still bound to the selected input. Retire the
                // entire sink and all queued callbacks before using the new format.
                self.disconnect()
                try self.connect(current, route: route, onPCM: onPCM, onError: onError)
                return false
            case .unauthorized:
                throw AssistantError(L("Allow OpenSkydive in System Settings → Privacy & Security → Microphone."))
            case .differentInput:
                throw AssistantError("麦克风设备已改变，已停止共享。")
            case .unavailable:
                throw AssistantError("无法确认选定的麦克风，已停止收音。")
            case .interrupted:
                throw AssistantError("麦克风采样中断，请重新开始。")
            }
        }
        let pipe = try MicPipe(format: format, onPCM: { data in
            do { if try check(true) { onPCM(data) } }
            catch { fail(error.localizedDescription) }
        }, onError: { [weak self] reason in
            guard self?.graphID == graph else { return }
            fail(reason)
        })
        sink = pipe.install(on: node, engine: engine, format: format)
        engine.prepare()
        try engine.start()
        // Binding the physical input for echo cancellation can post a delayed
        // configuration notification. Check live state, even on the first one.
        // Never tear down an engine synchronously on its notification queue.
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { _ in
            Task { @MainActor in
                do { _ = try check(false) }
                catch { fail(error.localizedDescription) }
            }
        }
        _ = try check(false)
    }

    private func disconnect() {
        graphID = UUID()
        if let configurationObserver {
            NotificationCenter.default.removeObserver(configurationObserver)
            self.configurationObserver = nil
        }
        if let engine, let sink {
            engine.stop()
            engine.disconnectNodeOutput(engine.inputNode)
            engine.detach(sink)
            self.sink = nil
        }
    }

    func stop() {
        generation = UUID()
        disconnect()
        engine = nil
        selected = nil
    }
}
