import Foundation

/// A single preceding, explicit checkbox command may supply the missing verb
/// of the very next final transcript. The owner must discard this on any other
/// turn, revoke, focus change or strategy change. There is no access grant here.
public struct VoiceCorrection: Sendable {
    public static let lifetime: Duration = .seconds(4)
    public let previous: String
    private let created: ContinuousClock.Instant
    private let target: String
    private let checked: Bool

    public init?(previous: String, now: ContinuousClock.Instant = .now) {
        guard VoiceIntent(previous) == .visual else { return nil }
        for direction in [true, false] {
            if let name = VoiceBindings.singleCommand(previous, checked: direction) {
                self.previous = previous
                created = now
                target = name
                checked = direction
                return
            }
        }
        return nil
    }

    public func isCurrent(now: ContinuousClock.Instant = .now) -> Bool {
        now >= created && now - created < Self.lifetime
    }

    /// Only explicitly marked substitutions. A bare noun, question, second
    /// clause, opposite verb, or partial hypothesis cannot request a correction.
    public func replacement(_ phrase: String, endpoint: VoiceStrategy.Endpoint,
                            now: ContinuousClock.Instant = .now) -> String? {
        guard isCurrent(now: now), endpoint.matches(previous), phrase.utf8.count <= 1024,
              phrase.rangeOfCharacter(from: .controlCharacters) == nil,
              let match = phrase.wholeMatch(of: /[ ]*(?:不对[，,。！! ]*)?(?:改成|换成|改为) *([^，,。！!？?、]+?)[。.!！]? */)
        else { return nil }
        let verb = checked ? "勾选" : "取消勾选"
        let body = String(match.1).trimmingCharacters(in: .whitespaces)
        let command = body.hasPrefix(verb) ? body : verb + body
        guard let name = VoiceBindings.singleCommand(command, checked: checked),
              name != target, !name.contains(/改成|改为|换成|再点|再发|并且|接着|以及|还是/),
              endpoint.matches(command) else { return nil }
        return command
    }

    public enum Effect: Sendable {
        /// Cancellation before dispatch. Still require the opposite state in
        /// the live window. An ambiguous cancellation must use .uncertain.
        case cancelled
        case verified(VoiceDesktopTurn.Receipt)
        case uncertain
    }

    public struct Plan: Sendable {
        public let replacement: String
        public let restore: String?
        fileprivate let oldID, newID: String
        fileprivate let oldFinal, newInitial: Bool
    }

    public struct Result: Sendable {
        public let plan: Plan
        public let receipt: VoiceDesktopTurn.Receipt
        public let restored: VoiceDesktopTurn.Receipt?
    }

    /// Resolve both ends before changing either. A no-op had no effect to
    /// reverse. A verified transition additionally needs inverse permission.
    public func resolve(_ phrase: String, effect: Effect, bindings: VoiceBindings,
                        items: [WindowItem], now: ContinuousClock.Instant = .now) throws -> Plan? {
        guard let endpoint = bindings.endpoint,
              let replacement = replacement(phrase, endpoint: endpoint, now: now) else { return nil }
        func checkedID(_ text: String, _ state: Bool) throws -> String {
            guard bindings.fastCommand(text, now: now),
                  case .setChecked(let ids, let desired) = try bindings.resolve(text, items: items, now: now),
                  desired == state, ids.count == 1 else { throw CancellationError() }
            return ids[0]
        }
        let oldID = try checkedID(previous, checked)
        let newID = try checkedID(replacement, checked)
        guard oldID != newID,
              let oldState = items.first(where: { $0.id == oldID })?.checked,
              let newState = items.first(where: { $0.id == newID })?.checked else { throw CancellationError() }
        var restore: String?
        switch effect {
        case .cancelled:
            guard oldState != checked else { throw CancellationError() }
        case .uncertain:
            throw CancellationError()
        case .verified(let receipt):
            guard receipt.verifiedIDs == [oldID], receipt.state == checked,
                  oldState == checked, receipt.before.count == 1 else { throw CancellationError() }
            if receipt.before[0] != checked {
                let inverse = (checked ? "取消勾选" : "勾选") + target
                guard try checkedID(inverse, !checked) == oldID else { throw CancellationError() }
                restore = inverse
            }
        }
        return Plan(replacement: replacement, restore: restore, oldID: oldID, newID: newID,
                    oldFinal: restore == nil ? oldState : !checked, newInitial: newState)
    }
}

/// Each input depends on two controls. Pin the passive peer as well as the
/// active target at the device boundary. Reordering between clicks is fine.
@MainActor private final class CorrectionWindow: WindowSource {
    let source: any WindowSource
    let peerID: String
    let peerState: Bool
    let verifyRows: ([WindowItem]) throws -> Void
    private var peer: WindowItem?

    init(_ source: any WindowSource, peerID: String, peerState: Bool,
         verifyRows: @escaping ([WindowItem]) throws -> Void) {
        self.source = source
        self.peerID = peerID
        self.peerState = peerState
        self.verifyRows = verifyRows
    }

    func snapshot(bounds: CGRect) throws -> [WindowItem] {
        let items = try source.snapshot(bounds: bounds)
        try verifyRows(items)
        guard let item = items.first(where: { $0.id == peerID }),
              item.checked == peerState else { throw CancellationError() }
        peer = item
        return items
    }

    func verify(_ id: String, at point: CGPoint) throws { throw CancellationError() }

    func verifySelection(_ selection: [WindowItem], clicking id: String, at point: CGPoint, bounds: CGRect) throws {
        guard let peer, peer.id != id, selection.count == 1, selection[0].id == id else { throw CancellationError() }
        try source.verifySelection([peer] + selection, clicking: id, at: point, bounds: bounds)
    }
}

public extension VoiceDesktopTurn {
    /// A fresh single-use observation and a checked receipt for each action.
    /// Failure after the first action must not retry either action implicitly.
    static func performCorrection(_ phrase: String, previous: VoiceCorrection, effect: VoiceCorrection.Effect,
                                  bindings: VoiceBindings, access: AgentAccess, source: any WindowSource,
                                  rows: @escaping @MainActor () throws -> [WindowItem],
                                  validate: @escaping @MainActor (String) throws -> Void) async throws -> VoiceCorrection.Result {
        try Task.checkCancellation()
        guard access.authorized, let endpoint = bindings.endpoint,
              previous.replacement(phrase, endpoint: endpoint) != nil,
              bindings.fastCommand(previous.previous) else { throw CancellationError() }
        if case .uncertain = effect { throw CancellationError() }
        let initial = try rows()
        guard let plan = try previous.resolve(phrase, effect: effect, bindings: bindings, items: initial)
        else { throw CancellationError() }
        func verify(_ items: [WindowItem]) throws {
            try bindings.validate(previous.previous, items: items)
            try bindings.validate(plan.replacement, items: items)
        }
        func apply(_ action: String, target: String, items: [WindowItem],
                   peer: String, state: Bool) async throws -> Receipt {
            try verify(items)
            guard items.first(where: { $0.id == peer })?.checked == state else { throw CancellationError() }
            let window = CorrectionWindow(source, peerID: peer, peerState: state, verifyRows: verify)
            let receipt = try await perform(action, bindings: bindings, rows: items,
                                            access: access, source: window) {
                try Task.checkCancellation()
                guard previous.isCurrent() else { throw CancellationError() }
                try validate(action)
            }
            guard let receipt, receipt.verifiedIDs == [target] else { throw CancellationError() }
            return receipt
        }
        var restored: Receipt?
        if let inverse = plan.restore {
            let receipt = try await apply(inverse, target: plan.oldID, items: initial,
                                          peer: plan.newID, state: plan.newInitial)
            guard receipt.state == plan.oldFinal, receipt.before == [!plan.oldFinal] else { throw CancellationError() }
            restored = receipt
        }
        let receipt = try await apply(plan.replacement, target: plan.newID,
                                      items: restored == nil ? initial : try rows(),
                                      peer: plan.oldID, state: plan.oldFinal)
        return VoiceCorrection.Result(plan: plan, receipt: receipt, restored: restored)
    }
}
