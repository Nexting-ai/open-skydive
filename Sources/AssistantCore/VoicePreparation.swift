import Foundation

/// A disposable hint for an authenticated follow-up. Never a command, observation
/// ticket or authorization. The host only sees labels already present in its last frame.
public struct VoicePreparation: Sendable {
    public struct Hint: Codable, Sendable {
        let id, name: String
        public init?(_ item: WindowItem) {
            guard item.enabled, item.role == "checkbox", item.checked != nil,
                  !item.id.isEmpty, item.id.utf8.count <= 64,
                  !item.label.isEmpty, item.label.utf8.count <= 160 else { return nil }
            id = item.id
            name = item.label.lowercased().trimmingCharacters(in: .whitespaces)
        }
    }

    private let hints: [Hint]
    private let expires: ContinuousClock.Instant
    private var draft: (hint: Hint, checked: Bool)?

    public init(_ hints: [Hint], now: ContinuousClock.Instant = .now) {
        self.hints = hints.count <= 48 ? hints : []
        expires = now + VoiceBindings.lifetime
    }

    public mutating func brake() { draft = nil }

    /// Recompute from the entire volatile hypothesis. ASR can retract a word
    /// or reverse the verb. Ambiguous and multi-target partials stay cold.
    @discardableResult
    public mutating func update(_ partial: String, now: ContinuousClock.Instant = .now) -> String? {
        draft = nil
        guard now < expires, partial.utf8.count <= 1024, VoiceIntent(partial) == .visual else { return nil }
        for checked in [true, false] {
            guard let names = VoiceBindings.spokenTargets(partial, checked: checked), names.count == 1,
                  let prefix = names.first, !prefix.isEmpty else { continue }
            let matches = hints.filter { $0.name.hasPrefix(prefix) }
            guard matches.count == 1, let hint = matches.first else { return nil }
            draft = (hint, checked)
            return hint.id
        }
        return nil
    }

    /// The bridge must independently match the full command against the
    /// agent's nominations and verify the current native objects.
    public mutating func take(_ final: String, now: ContinuousClock.Instant = .now) -> String? {
        defer { brake() }
        guard let draft, now < expires, VoiceIntent(final) == .visual,
              VoiceBindings.spokenTargets(final, checked: draft.checked) == [draft.hint.name] else { return nil }
        return draft.hint.id
    }
}

/// Shared by the managed desktop and the headless benchmark. Only the owner
/// can grant its own session. A stopped loop or a replacement frame fails closed.
@MainActor public enum VoiceDesktopTurn {
    public static func open(loop: LiveLoop, target: Int32, timeout: Duration = .seconds(5),
                            validate: () throws -> Void,
                            prepare: (() throws -> Void)? = nil,
                            grant: () throws -> AgentAccess) async throws -> AgentAccess {
        try Task.checkCancellation()
        try validate()
        if let prepare, loop.active, loop.latest == nil {
            // The capture task has already been scheduled. Give it a chance
            // to submit the frame request before beginning read-only AX work.
            await Task.yield()
            try Task.checkCancellation()
            try validate()
            if loop.active && loop.latest == nil { try prepare() }
        }
        try await loop.waitForFirstFrame(timeout: timeout)
        try Task.checkCancellation()
        guard loop.active, loop.latest?.frame.targetPID == target else { throw CancellationError() }
        try validate()
        let access = try grant()
        guard access.authorized else { throw CancellationError() }
        return access
    }

    public struct Receipt {
        public let state: Bool
        public let before: [Bool]
    }

    /// Even if a hint was useful, resolve the final transcript again. Keep the
    /// same checks on the initial observation, each device input and the receipt.
    public static func perform(_ phrase: String, bindings: VoiceBindings, rows: [WindowItem],
                               access: AgentAccess, source: any WindowSource,
                               validate: @escaping @MainActor () throws -> Void) async throws -> Receipt? {
        try Task.checkCancellation()
        guard let policy = try bindings.resolve(phrase, items: rows) else { return nil }
        let expected: Int, state: Bool
        switch policy {
        case .setChecked(let ids, let desired): expected = ids.count; state = desired
        case .selectOption: expected = 1; state = true
        default: throw CancellationError()
        }
        try validate()
        let shot = try access.observe(items: rows)
        var before: [Bool] = []
        _ = try await access.perform(id: shot.id, policy: policy, source: source,
                                     validate: validate, checkedInputs: { before = $0 })
        try Task.checkCancellation()
        try validate()
        guard before.count == expected else { throw CancellationError() }
        return Receipt(state: state, before: before)
    }
}
