import Foundation

/// Only used when the socket owns speech segmentation. A local energy rise
/// can brake input, never create a response. The server must start and commit
/// the same item before it can be used as a new instruction.
struct RealtimeSpeech {
    private enum Start: Equatable {
        case anonymous
        case identified(String)
    }

    private var server: Start?
    private var retired = Set<String>()
    private var unpairedLegacyStart = false
    private var waitingForStart = false
    private var buffered = false
    private var clears = 0
    var clearing: Bool { clears > 0 }
    var expecting: Bool { server != nil }

    // Unlike local transcription, this detector needs neither a recording nor
    // a lookback. Check 20 ms frames independently of microphone tap size.
    var adaptive = false
    private var floor = 600.0
    private var power: Int64 = 0
    private var samples = 0
    private var quiet = 0
    private var localVoice = false
    private var serverOnlyVoice = false
    var speaking: Bool { localVoice || serverOnlyVoice }

    struct Activity {
        var began = false
        var ended = false
        var clearBefore: Int?
    }

    mutating func accept(_ pcm: Data) throws -> Activity {
        guard !pcm.isEmpty, pcm.count.isMultiple(of: 2) else {
            throw AssistantError("语音数据必须是完整的 PCM16 采样。")
        }
        var state = Activity()
        pcm.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            for offset in stride(from: 0, to: buffer.count, by: 2) {
                let value = Int64(Int16(littleEndian: buffer.loadUnaligned(fromByteOffset: offset, as: Int16.self)))
                power += value * value
                samples += 1
                guard samples == 480 else { continue }
                let rms = (Double(power) / 480).squareRoot()
                power = 0
                samples = 0
                let onset = adaptive ? max(800, floor * 2.8) : 350
                if !localVoice && rms >= onset {
                    if serverOnlyVoice, case .identified = server {
                        // The server heard the quiet beginning of this item.
                        // Until the silence window ends, getting louder is
                        // still the same utterance and needs no second brake.
                        serverOnlyVoice = false
                        localVoice = true
                        quiet = 0
                        continue
                    }
                    if waitingForStart {
                        // Two local utterances before the first remote start.
                        // No item ID exists to retire. Fence the older audio on
                        // the ordered socket before sending the new onset.
                        state.clearBefore = max(0, offset + 2 - 960)
                    }
                    retireStart()
                    waitingForStart = true
                    localVoice = true
                    quiet = 0
                    state.began = true
                } else if speaking {
                    quiet = rms < (adaptive ? max(550, floor * 2.35) : 200) ? quiet + 1 : 0
                    if quiet == 10 { // Match the 200 ms server VAD silence window.
                        localVoice = false
                        serverOnlyVoice = false
                        state.ended = true
                    }
                } else if adaptive {
                    let sample = min(rms, floor * 1.6)
                    floor = max(250, floor + (sample > floor ? 0.12 : 0.04) * (sample - floor))
                }
            }
        }
        if state.clearBefore != nil { clears += 1 }
        buffered = true
        return state
    }

    private mutating func retireStart() {
        if case .identified(let id) = server { retired.insert(id) }
        if server == .anonymous { unpairedLegacyStart = true }
        serverOnlyVoice = false
        server = nil
    }

    mutating func start(_ id: String?) -> Bool {
        // Enabling the mic alone is not evidence of audio. Require PCM
        // both on first connection and after a pause or takeover.
        guard buffered, !clearing else {
            if let id { retired.insert(id) }
            return false
        }
        if let id, retired.contains(id) || id.isEmpty { return false }
        let next = id.map(Start.identified) ?? .anonymous
        if next != .anonymous && next == server { return false }
        retireStart()
        // An older server without start IDs cannot prove which speech
        // committed if two starts overlap. Do not act on either one.
        if next == .anonymous && unpairedLegacyStart { return false }
        server = next
        // A soft onset may be noticed only by the server. Reuse the local
        // silence window in that case so a false start cannot stay speaking.
        // If we already observed this phrase ending, never extend the window.
        if !waitingForStart && !speaking {
            serverOnlyVoice = true
            quiet = 0
        }
        waitingForStart = false
        return true
    }

    mutating func commit(_ id: String) -> Bool {
        guard !id.isEmpty, retired.insert(id).inserted, !clearing else { return false }
        guard server == .identified(id) || server == .anonymous else {
            unpairedLegacyStart = false
            return false
        }
        server = nil
        localVoice = false
        serverOnlyVoice = false
        return true
    }

    mutating func discard() -> Bool {
        let clear = buffered || expecting
        retireStart()
        waitingForStart = false
        buffered = false
        localVoice = false
        samples = 0
        quiet = 0
        power = 0
        if clear { clears += 1 }
        return clear
    }

    mutating func cleared() {
        guard clears > 0 else { return }
        clears -= 1
        if !clearing { unpairedLegacyStart = false }
    }
}
