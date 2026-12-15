import Foundation

/// Experimental managed ACP / MCP extension. This identifier correlates two
/// pipes. It is public to the client and is never a desktop credential.
public enum AgentMedia {
    public static let key = "org.openskydive/live-v1"

    public static func offer(_ stream: UUID) -> [String: Any] {
        [key: ["streamId": stream.uuidString, "mode": "same-session",
               "audio": "pcm16le-24000-mono", "frames": "image/jpeg"]]
    }

    public static func accepted(_ meta: Any?, stream: UUID) -> Bool {
        guard let dictionary = meta as? [String: Any],
              let reply = dictionary[key] as? [String: String],
              let expected = offer(stream)[key] as? [String: String] else { return false }
        return reply == expected
    }

    public static func frameSubscription(_ params: [String: Any]) -> UUID? {
        guard let capabilities = params["capabilities"] as? [String: Any],
              let experimental = capabilities["experimental"] as? [String: Any],
              let fields = experimental[key] as? [String: Any],
              let id = fields["streamId"] as? String, let stream = UUID(uuidString: id),
              accepted(experimental, stream: stream) else { return nil }
        return stream
    }

    /// Same monotonic clock in the host and its local MCP child.
    public static var uptimeMS: Int { Int(ProcessInfo.processInfo.systemUptime * 1000) }
}

/// The writer never queues more than four short audio packets. Missing
/// sample ranges are explicit, including drops just before a prompt.
@MainActor public final class AgentAudioStream {
    public let stream: UUID
    public let session: String
    public private(set) var samples = 0
    private var outstanding = 0

    public init(stream: UUID, session: String) {
        self.stream = stream
        self.session = session
    }

    public func append(_ pcm: Data, send: ([String: Any]) -> Void) {
        guard !session.isEmpty, !pcm.isEmpty, pcm.count.isMultiple(of: 2) else { return }
        let end = AgentMedia.uptimeMS
        var start = pcm.startIndex
        while start < pcm.endIndex {
            let count = min(1920, pcm.endIndex - start)
            let offset = samples
            samples += count / 2
            start += count
            guard outstanding < 4 else { continue }
            outstanding += 1
            let params: [String: Any] = [
                "sessionId": session, "streamId": stream.uuidString, "sampleOffset": offset,
                "uptimeMs": end - (pcm.endIndex - start) / 48,
                "data": pcm[(start-count)..<start].base64EncodedString()
            ]
            send(["jsonrpc": "2.0", "method": "_openskydive/audio", "params": params])
        }
    }

    public func written() { outstanding = max(0, outstanding - 1) }
}

/// The stream is for perception only. Images never issue or replace action
/// tickets. Slow readers skip frames rather than building a replay queue.
@MainActor public final class AgentFrameStream {
    private let stream: UUID
    private let grant: UUID
    private var busy = false
    private var last: ContinuousClock.Instant?

    public init(stream: UUID, grant: UUID) {
        self.stream = stream
        self.grant = grant
    }

    public func packet(_ frame: Frame, now: ContinuousClock.Instant = .now) -> [String: Any]? {
        guard !busy, !frame.jpeg.isEmpty, frame.jpeg.count <= 2_097_152,
              now >= frame.capturedAt, now - frame.capturedAt < .milliseconds(350),
              last.map({ frame.capturedAt - $0 >= .milliseconds(200) }) ?? true else { return nil }
        last = frame.capturedAt
        busy = true
        let age = (now - frame.capturedAt).components.attoseconds / 1_000_000_000_000_000
        let params: [String: Any] = [
            "streamId": stream.uuidString, "grantId": grant.uuidString,
            "uptimeMs": AgentMedia.uptimeMS - Int(age), "mimeType": "image/jpeg",
            "data": frame.jpeg.base64EncodedString()
        ]
        return ["jsonrpc": "2.0", "method": "notifications/org.openskydive/frame", "params": params]
    }

    public func written() { busy = false }
}

/// The analyzer and this buffer both start at sample zero. Only an exact,
/// finalized range can become an attachment. Never substitute nearby audio.
@MainActor public final class SpeechClips {
    private var pcm = Data()
    private var total = 0
    private var consumed = 0
    public private(set) var current: Data?

    public init() {}

    public func append(_ data: Data) {
        total += data.count
        pcm.append(data)
        if pcm.count > 16 * 48000 { pcm.removeFirst(pcm.count - 16 * 48000) }
    }

    public func withFinal(start: Double, duration: Double, deliver: () -> Void) {
        defer { current = nil }
        if start >= 0, duration > 0, duration <= 15, start + duration <= Double(total) / 48000 {
            let from = Int((start * 24000).rounded()) * 2
            let to = Int(((start + duration) * 24000).rounded()) * 2
            let oldest = total - pcm.count
            if from >= max(oldest, consumed), to > from, to <= total {
                current = pcm.subdata(in: (pcm.startIndex + from - oldest)..<(pcm.startIndex + to - oldest))
                consumed = to
            }
        }
        deliver()
    }
}
