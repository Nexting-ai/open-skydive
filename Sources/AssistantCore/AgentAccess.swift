import Foundation
import os

/// One stdio client owns one permission grant. Each observation is an
/// expiring, single-use reference to the exact frame shown to that client.
@MainActor public final class AgentAccess {
    private let loop: LiveLoop
    private let scope: InputScope
    public private(set) var authorized = false
    private typealias Observation = (id: String, sample: LiveSample, items: [WindowItem])
    private var ticket: Observation?
    // The worker can be cancelled before its closure ever runs. The writer's
    // lifetime, not a defer inside that closure, releases the reservation.
    private weak var reservation: DesktopJobs?
    private var available: Bool { !executing && reservation?.busy != true }
    private var executing = false
    private var revision = 0
    public init(loop: LiveLoop, scope: InputScope = InputScope()) {
        self.scope = scope
        self.loop = loop
        loop.useContinuousModel()
        loop.onInvalidate = { [weak self] in self?.ticket = nil; self?.revision += 1 }
        loop.onDisconnect = { [weak self] in self?.revoke() }
        loop.onFeedback = { _ in } // wait for an explicit new observation
    }

    private func revoke() {
        authorized = false
        ticket = nil
    }

    /// Only the local, user-operated panel calls this. No RPC grants consent.
    public func grant() throws {
        guard loop.active, !authorized, loop.latest != nil, !loop.live || loop.automatic else {
            throw AssistantError("当前无法授权。")
        }
        loop.continuousReady("已授权，等待 Agent 调用。")
        authorized = true
    }

    /// Subscribe only inside the current grant. The server also checks the
    /// live host and frontmost target at delivery time.
    public func previewFrames(_ send: @escaping @MainActor (Frame) -> Void) throws {
        guard authorized, loop.active, let pid = loop.latest?.frame.targetPID else {
            throw AssistantError("尚未授权或已停止。")
        }
        loop.onSample = { [weak self] frame in
            guard let self, self.authorized, self.loop.active, frame.targetPID == pid else { return }
            send(frame)
        }
    }

    public func observe(items: [WindowItem] = []) throws -> (id: String, jpeg: Data) {
        guard authorized, available, loop.phase == .ready, let sample = loop.latest else {
            throw AssistantError("尚未授权、已停止或正在执行。")
        }
        try sample.frame.requireFresh()
        let id = UUID().uuidString
        ticket = (id, sample, Array(items.prefix(48)))
        return (id, sample.frame.jpeg)
    }

    /// Resolve proposed names against the exact observation given to the agent.
    /// The caller may retain the map only after that action succeeds.
    public func bindings(id: String, ids: [String]) -> VoiceBindings? {
        guard authorized, available, let ticket, ticket.id == id else { return nil }
        return VoiceBindings(ids: ids, items: ticket.items)
    }

    public func bindings(id: String, strategy: VoiceStrategy) -> VoiceBindings? {
        guard authorized, available, let ticket, ticket.id == id else { return nil }
        return VoiceBindings(strategy: strategy, items: ticket.items)
    }

    public func navigate(id: String, plan: NavigationPlan,
                         validate: @escaping @MainActor () throws -> Void,
                         send: @escaping KeySender) async throws -> Int {
        guard authorized, available, loop.live, loop.automatic, loop.phase == .ready,
              scope.type, let view = ticket, view.id == id else {
            throw AssistantError("Browser keys require typing permission and an unused observation.")
        }
        ticket = nil
        executing = true
        defer { executing = false }
        return try await loop.navigate(plan, from: view.sample, validate: { [weak self] in
            guard self?.authorized == true else { throw CancellationError() }
            try validate()
        }, send: send)
    }

    /// All coordinates must already be visible on one observation. No typing,
    /// navigation-dependent plans, automatic retries or new action budget.
    public func perform(id: String, action: Action, following: [Position] = [],
                        validate: @escaping @MainActor () throws -> Void = {}) async throws -> String {
        guard authorized, available, loop.live, loop.automatic, loop.phase == .ready,
              let current = ticket, id == current.id else {
            throw AssistantError("需要本轮控制授权和最新的未使用画面编号。")
        }
        ticket = nil
        executing = true
        defer { executing = false }
        if case .done = action { throw AssistantError("仅支持单击或单行输入。") }
        try action.validate()
        try scope.validate(action)
        var actions = [action]
        if !following.isEmpty {
            guard case .click(let first) = action, following.count <= 2 else {
                throw AssistantError("Only 2–3 independent clicks may be grouped.")
            }
            var points = [try first.point(in: current.sample.frame.bounds)]
            for position in following {
                let point = try position.point(in: current.sample.frame.bounds)
                guard points.allSatisfy({ hypot($0.x-point.x, $0.y-point.y) >= 10 }) else {
                    throw AssistantError("Repeated target in click plan.")
                }
                points.append(point)
                actions.append(.click(position))
            }
        }
        let original = current.sample
        let count = loop.history.count
        guard actions.count <= loop.remainingInputs else { throw AssistantError("Action limit reached.") }
        let prior = loop.inputGuard
        loop.inputGuard = validate
        defer { loop.inputGuard = prior }
        var sample = original
        for (index, step) in actions.enumerated() {
            do {
                try Task.checkCancellation()
                try validate()
                try original.frame.requireFresh()
                if index > 0 {
                    guard authorized, loop.phase == .ready, let fresh = loop.latest,
                          fresh.frame.capturedAt > sample.frame.capturedAt,
                          fresh.frame.jpeg != sample.frame.jpeg,
                          case .click(let point) = step,
                          !fresh.scene.differs(from: original.scene, near: point) else {
                        throw AssistantError("Next target changed or no visual feedback.")
                    }
                    sample = fresh
                }
                try await issue(step, sample: sample, requireFeedback: index + 1 < actions.count)
            } catch {
                if actions.count == 1 { throw error }
                let issued = max(0, loop.history.count - count)
                throw AssistantError("Plan stopped. Recorded inputs: \(issued). Verify screen before continuing. Do not retry. " + error.localizedDescription)
            }
        }
        if actions.count == 1 { return "系统已发出输入。请用新画面检查结果。" }
        return "Inputs sent: \(actions.count). Verify the new image."
    }

    private func issue(_ action: Action, sample: LiveSample, checkbox: LiveLoop.Checkbox? = nil,
                       requireFeedback: Bool = false) async throws {
        try sample.frame.requireFresh()
        try Task.checkCancellation()
        let count = loop.history.count
        // The device runs in a separate task. A queued device callback may
        // resume before waitForAction observes cancellation and interrupts it.
        // Revoke synchronously, including while a device is checking its target.
        let revoked = OSAllocatedUnfairLock(initialState: false)
        let prior = loop.inputGuard
        loop.inputGuard = { [weak loop] in
            if !revoked.withLock({ $0 }) { try prior?() }
            if revoked.withLock({ $0 }) {
                loop?.interrupt()
                throw CancellationError()
            }
        }
        defer { loop.inputGuard = prior }
        let token = try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let token = loop.beginModelTurn("Agent", frame: sample)
            try loop.modelResult(action, start: .now, token: token, checkbox: checkbox)
            try await loop.waitForAction(token)
            return token
        } onCancel: {
            revoked.withLock { $0 = true }
        }
        try Task.checkCancellation()
        guard loop.completedAction(token, requireFeedback: requireFeedback || checkbox != nil),
              authorized, loop.history.count == count + 1 else {
            throw AssistantError(loop.message + " 请重新检查实际结果，勿自动重试。")
        }
    }
}

extension AgentAccess {
    /// Consume the ticket synchronously when accepted, even if the job never
    /// starts. The worker can only use the private snapshot it reserved.
    public func enqueueChecked(id: String, policy: DesktopPolicy, source: any WindowSource,
                               jobs: DesktopJobs, validate: @escaping @MainActor () throws -> Void,
                               verified: @escaping @MainActor () -> Void = {}) throws -> UUID {
        guard authorized, available, loop.live, loop.automatic, loop.phase == .ready,
              let observed = ticket, observed.id == id, case .setChecked(let ids, _) = policy,
              (1...5).contains(ids.count), Set(ids).count == ids.count else {
            throw AssistantError("A current live frame and an explicit checkbox selection are required.")
        }
        for key in ids {
            let matches = observed.items.filter { $0.id == key }
            guard matches.count == 1, let item = matches.first, item.enabled,
                  item.role == "checkbox", item.checked != nil else {
                throw AssistantError("Control missing, disabled or ambiguous.")
            }
        }
        let expected = revision
        try observed.sample.frame.requireFresh()
        try validate()
        guard authorized, available, ticket?.id == id, revision == expected,
              let queuedAt = loop.latest?.frame.capturedAt else { throw CancellationError() }
        let job = try jobs.start(frame: id) { [weak self] in
            guard let self, self.authorized, self.revision == expected,
                  self.loop.latest?.frame.capturedAt == queuedAt else { throw CancellationError() }
            let result = try await self.execute(observed, policy: policy, source: source, validate: validate)
            try Task.checkCancellation()
            let completed = self.revision
            try validate()
            try Task.checkCancellation()
            guard self.authorized, self.revision == completed else { throw CancellationError() }
            verified()
            return result
        }
        ticket = nil
        reservation = jobs
        return job
    }

    public func perform(id: String, policy: DesktopPolicy, source: (any WindowSource)?,
                        validate: @escaping @MainActor () throws -> Void = {},
                        checkedInputs: (@MainActor ([Bool]) -> Void)? = nil) async throws -> String {
        guard authorized, available, loop.live, loop.automatic, loop.phase == .ready,
              let observed = ticket, id == observed.id else { throw AssistantError("Expired frame or grant.") }
        ticket = nil
        return try await execute(observed, policy: policy, source: source, checkedInputs: checkedInputs, validate: validate)
    }

    private func execute(_ observed: Observation, policy: DesktopPolicy, source: (any WindowSource)?,
                         checkedInputs: (@MainActor ([Bool]) -> Void)? = nil,
                         validate: @escaping @MainActor () throws -> Void) async throws -> String {
        executing = true
        let prior = loop.inputGuard
        defer { executing = false; loop.inputGuard = prior }
        let original = observed.sample.frame
        let budget = loop.remainingInputs
        func check() throws {
            try Task.checkCancellation()
            try original.requireFresh()
            let expected = revision
            try validate()
            guard authorized, revision == expected, loop.active, loop.live, loop.automatic,
                  loop.phase == .ready else { throw CancellationError() }
        }
        try check()
        var confirmed = 0
        do {
            switch policy {
            case .selectOption(let id):
                guard let source else { throw AssistantError("Control list unavailable.") }
                let peers = try WindowItem.options(containing: id, in: observed.items)
                func readOptions() throws -> [WindowItem] {
                    let expected = revision
                    let rows = try source.snapshot(bounds: original.bounds)
                    guard revision == expected else { throw CancellationError() }
                    let fresh = try WindowItem.options(containing: id, in: rows)
                    guard fresh.count == peers.count, zip(fresh, peers).allSatisfy({ now, old in
                        now.id == old.id && now.optionGroup == old.optionGroup &&
                        now.label == old.label && now.role == old.role
                    }) else { throw AssistantError("Choice group changed.") }
                    return fresh
                }
                // A relative target was computed from this exact layout and selection.
                // Neither the anchor nor another group member may move before dispatch.
                guard let target = peers.first(where: { $0.id == id }), let before = target.checked,
                      try readOptions() == peers else { throw AssistantError("Selection changed before input.") }
                try check()
                if !before {
                    guard budget > 1, let sample = loop.latest else { throw AssistantError("Cannot verify this input.") }
                    let position = try target.position(in: original.bounds)
                    let point = try position.point(in: original.bounds)
                    try scope.validate(.click(position))
                    loop.inputGuard = {
                        try validate()
                        try source.verifySelection(peers, clicking: id, at: point, bounds: original.bounds)
                        try validate()
                    }
                    try await issue(.click(position), sample: sample, requireFeedback: true)
                    confirmed += 1
                }
                try check()
                let after = try readOptions()
                guard after.contains(where: { $0.id == id && $0.checked == true }),
                      try readOptions() == after else { throw AssistantError("Option selection not verified.") }
                try check()
                checkedInputs?([before])
                return "Verified single selection. Clicks sent: \(confirmed)."
            case .press, .setChecked:
                let ids: [String], desired: Bool?
                switch policy {
                case .press(let id): ids = [id]; desired = nil
                case .setChecked(let list, let value): ids = list; desired = value
                default: throw AssistantError("Invalid control request.")
                }
                guard let source, (1...5).contains(ids.count), Set(ids).count == ids.count else {
                    throw AssistantError("Invalid control selection.")
                }
                func find(_ id: String, in rows: [WindowItem]) throws -> WindowItem {
                    let matches = rows.filter { $0.id == id }
                    guard matches.count == 1, let item = matches.first, item.enabled,
                          desired == nil || (item.role == "checkbox" && item.checked != nil) else {
                        throw AssistantError("Control missing, disabled or ambiguous.")
                    }
                    return item
                }
                let selected = try ids.map { try find($0, in: observed.items) }
                func refreshed(_ item: WindowItem, in rows: [WindowItem]) throws -> WindowItem {
                    let now = try find(item.id, in: rows)
                    guard now.role == item.role, now.label == item.label else {
                        throw AssistantError("Control identity changed.")
                    }
                    _ = try now.position(in: original.bounds)
                    return now
                }
                func readSelection() throws -> [WindowItem] {
                    let expected = revision
                    let rows = try source.snapshot(bounds: original.bounds)
                    guard revision == expected else { throw CancellationError() }
                    return try selected.map { try refreshed($0, in: rows) }
                }
                var selection = try readSelection()
                // Record only verified transitions. An externally satisfied
                // checkbox must never look like a change that can be undone.
                var before = Array(repeating: desired ?? false, count: selection.count)
                let needed = selection.indices.filter { desired == nil || selection[$0].checked != desired }
                guard needed.count < budget else { throw AssistantError("Insufficient steps left to verify this plan.") }
                for index in needed {
                    try check()
                    let current = selection[index]
                    if let desired, current.checked == desired { continue }
                    let point = try current.position(in: original.bounds)
                    let absolute = try point.point(in: original.bounds)
                    guard let sample = loop.latest else { throw CancellationError() }
                    loop.inputGuard = { [selection] in
                        try validate()
                        if desired != nil {
                            try source.verifySelection(selection, clicking: current.id, at: absolute, bounds: original.bounds)
                        } else {
                            try source.verify(current.id, at: absolute)
                        }
                        try validate()
                    }
                    try scope.validate(.click(point))
                    let checkbox: LiveLoop.Checkbox? = desired == nil ? nil : (observed.id, current.id)
                    try await issue(.click(point), sample: sample, checkbox: checkbox)
                    try check()
                    if let desired {
                        // Re-resolve every ID before continuing. Reordering is OK,
                        // losing a target or a previously satisfied state is not.
                        let after = try readSelection()
                        for i in selection.indices where i == index || selection[i].checked == desired {
                            guard after[i].checked == desired else { throw AssistantError("Change not verified.") }
                        }
                        before[index] = !desired
                        selection = after
                    }
                    confirmed += 1
                }
                if let desired {
                    try check()
                    // AX reads controls sequentially. A single scan can mix two
                    // layouts, even when no click was needed. Require agreement.
                    guard selection.allSatisfy({ $0.checked == desired }), try readSelection() == selection else {
                        throw AssistantError("Checkbox states could not be confirmed together.")
                    }
                    try check()
                    checkedInputs?(before)
                    return "Verified \(selected.count) checkbox states. Clicks sent: \(confirmed)."
                }
                return "One control clicked. Inspect the resulting frame."
            case .follow(let box, let count):
                guard (1...5).contains(count), count < budget else { throw AssistantError("Invalid tracking budget.") }
                let expected = revision
                let tracker = try await Task.detached(priority: .userInitiated) {
                    try VisualTracker(jpeg: original.jpeg, region: box)
                }.value
                guard revision == expected else { throw CancellationError() }
                let priorTracking = loop.followsMovingTarget
                loop.followsMovingTarget = true
                defer { loop.followsMovingTarget = priorTracking }
                var visited = [CGPoint]()
                var last: Frame?
                for index in 0..<count {
                    try check()
                    guard let sample = loop.latest else { throw CancellationError() }
                    if let last {
                        guard sample.frame.capturedAt > last.capturedAt, sample.frame.jpeg != last.jpeg else {
                            throw AssistantError("Missing screen update.")
                        }
                    }
                    let token = revision
                    let point = try await Task.detached(priority: .userInitiated) {
                        try tracker.locate(in: sample.frame.jpeg)
                    }.value
                    try check()
                    guard token == revision else { throw CancellationError() }
                    let absolute = try point.point(in: original.bounds)
                    guard !visited.contains(where: { hypot($0.x-absolute.x, $0.y-absolute.y) < 10 }) else {
                        throw AssistantError("Stationary or repeated target.")
                    }
                    try scope.validate(.click(point))
                    loop.inputGuard = { [weak self] in
                        try validate()
                        guard let self, self.loop.latest?.frame.jpeg == sample.frame.jpeg else {
                            throw AssistantError("Screen changed during tracking.")
                        }
                    }
                    try await issue(.click(point), sample: sample, requireFeedback: index + 1 < count)
                    visited.append(absolute)
                    last = sample.frame
                    confirmed += 1
                }
                return "Tracked clicks sent: \(confirmed). Inspect the resulting frame."
            }
        } catch {
            throw AssistantError("Policy stopped after \(confirmed) completed steps. Further input may have been sent. Check current state and do not retry. " + error.localizedDescription)
        }
    }
}
