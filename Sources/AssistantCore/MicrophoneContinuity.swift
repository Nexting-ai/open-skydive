/// Classifies the *current* capture route. A configuration notification may
/// refer to setup work that completed before audio even started.
public struct MicrophoneContinuity: Sendable {
    public enum Decision: Equatable, Sendable {
        case keep, rebuild, unauthorized, unavailable, differentInput, interrupted
    }

    private let selected: UInt32
    private var mayRebuild = true

    public init(selected: UInt32) { self.selected = selected }

    /// Rebuild at most once, before delivering any PCM. Reconnecting mid-stream
    /// can join the two sides of a missing phrase into a new command.
    public mutating func check(input: UInt32?, authorized: Bool, running: Bool,
                               compatible: Bool, delivering: Bool) -> Decision {
        guard authorized else { return .unauthorized }
        guard let input, input != 0, selected != 0 else { return .unavailable }
        guard input == selected else { return .differentInput }
        if running && compatible {
            if delivering { mayRebuild = false }
            return .keep
        }
        guard mayRebuild else { return .interrupted }
        mayRebuild = false
        return .rebuild
    }
}
