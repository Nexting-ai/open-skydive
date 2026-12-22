import CoreGraphics
import Foundation
import Observation

@MainActor public protocol LiveDevice: AnyObject {
    /// Minimum time always spent preparing a click before the final validate().
    /// A device that may dispatch immediately must use the default zero.
    var clickPreparationTime: Duration { get }
    func performLive(_ action: Action, on frame: Frame,
                     validate: @escaping @MainActor () throws -> Void) async throws
}

public extension LiveDevice {
    var clickPreparationTime: Duration { .zero }
}

/// Low-resolution luminance samples in Quartz (top-left) order. Only used locally.
public struct Scene: Sendable {
    public static let width = 192
    public static let height = 108
    private let pixels: [UInt8]

    public init(_ pixels: [UInt8]) throws {
        guard pixels.count == Self.width * Self.height else { throw AssistantError(L("Incomplete screen validation data.")) }
        self.pixels = pixels
    }

    // A change elsewhere (e.g. an animated sidebar) cannot authorize a
    // return to a previously used click target.
    func targetChanged(from old: Scene, at position: Position) -> Bool {
        let x = Int(position.x * Double(Self.width))
        let y = Int(position.y * Double(Self.height))
        var changed = 0
        var centerChanged = false
        for row in max(0, y - 2)...min(Self.height - 1, y + 2) {
            for column in max(0, x - 2)...min(Self.width - 1, x + 2) {
                let i = row * Self.width + column
                guard abs(Int(pixels[i]) - Int(old.pixels[i])) > 18 else { continue }
                if abs(row - y) <= 1 && abs(column - x) <= 1 { centerChanged = true }
                changed += 1
                if changed >= 5 && centerChanged { return true }
            }
        }
        return false
    }

    public func differs(from old: Scene, near position: Position? = nil) -> Bool {
        var changed = 0
        var nearby = 0
        let x = Int((position?.x ?? 0) * Double(Self.width))
        let y = Int((position?.y ?? 0) * Double(Self.height))
        for i in pixels.indices where abs(Int(pixels[i]) - Int(old.pixels[i])) > 18 {
            changed += 1
            if position != nil, abs(i % Self.width - x) <= 6, abs(i / Self.width - y) <= 4 {
                nearby += 1
            }
            if nearby >= 5 || changed > pixels.count / 25 { return true }
        }
        return false
    }
}

public struct LiveSample: Sendable {
    public let frame: Frame
    public let scene: Scene
    public init(frame: Frame, scene: Scene) {
        self.frame = frame
        self.scene = scene
    }
}

public enum LivePhase: Equatable, Sendable {
    case off, ready, consent, streaming, proposed, executing, observing
}

/// Only this controller can turn a frozen observation into a one-shot model request
/// or an approved input. Screen updates never grant either permission.
@Observable @MainActor public final class LiveLoop {
    public private(set) var phase = LivePhase.off {
        didSet { if phase == .ready { signal(.action) } }
    }
    public private(set) var message = L("Not started")
    public private(set) var goal = ""
    public private(set) var draft = ""
    public private(set) var proposal: Action?
    public private(set) var frozen: LiveSample?
    public private(set) var latest: LiveSample?
    public private(set) var history: [Action] = []
    public private(set) var live = false
    public private(set) var automatic = false
    @ObservationIgnored private var connected = false
    typealias Checkbox = (plan: String, control: String)
    @ObservationIgnored private var currentActions: [(action: Action, checkbox: Checkbox?)] = []
    public private(set) var voiceApproval = false
    public private(set) var firstDeltaMS: Int?
    public private(set) var completionMS: Int?
    public private(set) var frames = 0
    public private(set) var remote = false
    public var active: Bool { phase != .off }
    @ObservationIgnored var inputGuard: (@MainActor () throws -> Void)?
    @ObservationIgnored var onInvalidate: (() -> Void)?
    @ObservationIgnored var onFeedback: ((Action) -> Void)?
    @ObservationIgnored var onStaleDecision: (() -> Void)?
    @ObservationIgnored var onSample: ((Frame) -> Void)?
    @ObservationIgnored var onDisconnect: (() -> Void)?
    @ObservationIgnored public var targetAvailable: (() -> Bool)?
    @ObservationIgnored private var handsBusyUntil: ContinuousClock.Instant?
    @ObservationIgnored public var refreshAfterInput: (() async throws -> Void)?
    @ObservationIgnored public var onEnd: (() -> Void)?
    @ObservationIgnored private let device: any LiveDevice
    @ObservationIgnored private var planner: (any StreamingPlanner)?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var regions: [TextRegion] = []
    @ObservationIgnored private var recognized: LiveSample?
    @ObservationIgnored private var waitingForText = false
    @ObservationIgnored private var pendingConfirmation = false
    @ObservationIgnored private var feedbackBaseline: (at: ContinuousClock.Instant, jpeg: Data)?
    @ObservationIgnored private var feedbackObserved = false
    private var emitted = 0
    public static let continuousClickLimit = 480
    private var clickDeadline: ContinuousClock.Instant?
    @ObservationIgnored private var clickExpiry: Task<Void, Never>?
    @ObservationIgnored private var beforeLastClick: Scene?
    public var continuousClicks: Bool { clickDeadline != nil }

    // Only RealtimeConversation can select this option at initial consent.
    // Starting another turn never resets the budget or renews its deadline.
    func allowContinuousClicks() -> Bool {
        guard active, automatic, remote, !connected, emitted == 0, !continuousClicks,
              let pid = latest?.frame.targetPID, pid > 0 else { return false }
        let deadline = ContinuousClock.now + .seconds(120)
        clickDeadline = deadline
        clickExpiry = Task { [weak self] in
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            guard let self, self.clickDeadline == deadline else { return }
            self.stop(L("Session ended after two minutes."))
        }
        return true
    }

    // Start the desktop's mandatory focus settling inside the inter-click
    // window. No device may skip or cache the final verification.
    private var nextClickPreparation: ContinuousClock.Instant? {
        guard continuousClicks, let repeatAfter else { return nil }
        return repeatAfter - min(.milliseconds(30), max(.zero, device.clickPreparationTime))
    }

    private func checkClickGrant(_ action: Action) throws {
        guard let clickDeadline else { return }
        guard case .click = action, ContinuousClock.now < clickDeadline, connected, automatic else {
            throw AssistantError(L("Continuous clicks ended. Only clicks are allowed for up to 120 s."))
        }
    }
    // Local moving-target commands already check that the next location
    // changed. Probe sooner, retaining the normal timeout for static screens.
    @ObservationIgnored var followsMovingTarget = false
    @ObservationIgnored private var repeatAfter: ContinuousClock.Instant?
    @ObservationIgnored private var checkboxRepeat: (plan: String, after: ContinuousClock.Instant)?

    public init(device: any LiveDevice) { self.device = device }

    public func start(planner: (any StreamingPlanner)?, live: Bool, voiceApproval: Bool = false, automatic: Bool = false) {
        if active { stop() }
        self.planner = planner
        remote = planner != nil
        self.live = live
        self.automatic = live && automatic && planner == nil
        self.voiceApproval = live && voiceApproval && !self.automatic
        frames = 0
        emitted = 0
        followsMovingTarget = false
        phase = .ready
        message = L("Waiting for the main display…")
    }

    func useContinuousModel() {
        remote = true
        message = "仅本地预览。核对画面及接收方后才能开始共享。"
    }

    func continuousReady(_ status: String = "可输入任务，或共享麦克风说出指令。") {
        guard active else { return }
        connected = true
        message = status
    }

    func beginModelTurn(_ label: String, frame: LiveSample) -> UUID {
        resetTurn("正在等待多模态模型…")
        goal = label
        frozen = frame
        phase = .streaming
        return generation
    }

    func modelDelta(_ text: String, start: ContinuousClock.Instant, token: UUID) {
        receive(text, start: start, token: token)
    }

    func modelResult(_ action: Action, start: ContinuousClock.Instant, token: UUID) throws {
        try modelResult(action, start: start, token: token, checkbox: nil)
    }

    func modelResult(_ action: Action, start: ContinuousClock.Instant, token: UUID, checkbox: Checkbox?) throws {
        guard generation == token && phase == .streaming else { return }
        try action.validate()
        if continuousClicks, case .type = action {
            stop(L("Continuous clicks ended. Only clicks are allowed for up to 120 s."))
            return
        }
        completionMS = Self.elapsed(since: start)
        draft = ""
        propose(action)
        // This path is entered only by a completed, correlated model reply.
        // Neither incremental text, local commands nor a frame can grant control.
        guard automatic, connected, phase == .proposed, let frame = frozen?.frame else { return }
        guard let pid = frame.targetPID, pid > 0, latest?.frame.targetPID == pid else {
            stop("无法核实绑定的应用，连续操作已停止。")
            return
        }
        guard !currentActions.contains(where: { prior in
            if case .click(let a) = prior.action, case .click(let b) = action {
                // A list may reorder after each verified state change. Only this
                // plan's distinct controls can reuse a point. inputGuard still
                // hit-tests the exact control immediately before each input.
                if let old = prior.checkbox, let checkbox, inputGuard != nil,
                   old.plan == checkbox.plan, old.control != checkbox.control { return false }
                guard hypot((a.x - b.x) * frame.bounds.width, (a.y - b.y) * frame.bounds.height) < 10 else {
                    return false
                }
                if continuousClicks, let beforeLastClick, let frozen,
                   case .click(let last) = history.last,
                   hypot((last.x - b.x) * frame.bounds.width, (last.y - b.y) * frame.bounds.height) >= 10,
                   frozen.scene.targetChanged(from: beforeLastClick, at: b) { return false }
                return true
            }
            return prior.action == action
        }) else {
            resetTurn("模型重复了之前的操作，已暂停。请核对结果或给出新指令。")
            return
        }
        currentActions.append((action, checkbox))
        let samePlan = checkbox != nil && checkbox?.plan == checkboxRepeat?.plan
        let nextRepeat = continuousClicks ? nextClickPreparation :
            (followsMovingTarget ? repeatAfter : (samePlan ? checkboxRepeat?.after : nil))
        if let until = [handsBusyUntil, nextRepeat].compactMap({ $0 }).max(), until > .now {
            message = until == handsBusyUntil ? "你正在操作，等键鼠空闲。" : L("Running. Stop or revise anytime.")
            worker = Task { [weak self] in
                do { try await Task.sleep(until: until, clock: .continuous) } catch { return }
                guard let self, self.generation == token else { return }
                self.approve()
            }
        } else { approve() }
    }

    // Only an event crosses this boundary. The current frame stays in the
    // loop and the caller must still check the target, grant and frame ID.
    private enum Event { case firstFrame, action }
    @ObservationIgnored private var waits: [UUID: (Event, AsyncStream<Void>.Continuation)] = [:]

    private func signal(_ event: Event? = nil) {
        for (kind, continuation) in waits.values where event == nil || event == kind {
            continuation.finish()
        }
    }

    private func wait(_ event: Event, timeout: Duration? = nil) async throws {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        waits[id] = (event, continuation)
        let timer = timeout.map { duration in
            Task {
                do { try await Task.sleep(for: duration) } catch { return }
                continuation.finish()
            }
        }
        defer {
            timer?.cancel()
            waits[id] = nil
        }
        // Finishing the stream wakes the waiter even if it hasn't suspended yet.
        for await _ in stream {}
        try Task.checkCancellation()
    }

    public func waitForFirstFrame(timeout: Duration) async throws {
        try Task.checkCancellation()
        guard active, latest == nil else { return }
        let token = generation
        try await wait(.firstFrame, timeout: timeout)
        guard token == generation else { throw CancellationError() }
    }

    func waitForAction(_ token: UUID) async throws {
        guard token == generation, active, phase != .ready else { return }
        do { try await wait(.action) }
        catch {
            if generation == token && active { interrupt() }
            throw error
        }
    }

    func completedAction(_ token: UUID, requireFeedback: Bool) -> Bool {
        generation == token && phase == .ready && (!requireFeedback || feedbackObserved)
    }

    private func invalidate() {
        generation = UUID()
        signal()
        worker?.cancel()
        worker = nil
        frozen = nil
        proposal = nil
        pendingConfirmation = false
        waitingForText = false
        draft = ""
        firstDeltaMS = nil
        completionMS = nil
        feedbackBaseline = nil
        feedbackObserved = false
        onInvalidate?()
    }

    public func stop(_ reason: String = L("Stopped. Sent data and input cannot be recalled.")) {
        onDisconnect?()
        onDisconnect = nil
        onSample = nil
        invalidate()
        goal = ""
        latest = nil
        recognized = nil
        regions = []
        history = []
        live = false
        automatic = false
        connected = false
        clickExpiry?.cancel()
        clickExpiry = nil
        clickDeadline = nil
        beforeLastClick = nil
        currentActions = []
        voiceApproval = false
        planner = nil
        remote = false
        phase = .off
        message = reason
        onInvalidate = nil
        onFeedback = nil
        onStaleDecision = nil
        refreshAfterInput = nil
        targetAvailable = nil
        handsBusyUntil = nil
        repeatAfter = nil
        checkboxRepeat = nil
        onEnd?()
    }

    private func resetTurn(_ text: String) {
        invalidate()
        guard active else { return }
        phase = .ready
        message = text
    }

    public func ingest(_ sample: LiveSample) {
        guard active else { return }
        if let old = latest {
            guard old.frame.displayID == sample.frame.displayID, old.frame.bounds == sample.frame.bounds,
                  old.frame.targetPID == sample.frame.targetPID else {
                stop(L("Display or target app changed. Stopped."))
                return
            }
            guard sample.frame.capturedAt >= old.frame.capturedAt else { return }
        }
        latest = sample
        frames += 1
        onSample?(sample.frame)
        guard active else { return }
        if frames == 1 { signal(.firstFrame) }
        if frames == 1 && onFeedback == nil { message = L("Display connected. Type or speak a command.") }
        if phase == .observing {
            checkFeedback()
        } else if phase == .proposed || phase == .streaming || (phase == .ready && proposal != nil) {
            if changed(near: proposal) {
                let wasDeciding = phase == .streaming && continuousClicks
                resetTurn(L("Screen changed. Suggestion expired. Submit again."))
                if wasDeciding && active { onStaleDecision?() }
            }
        }
    }

    public func recognize(_ values: [TextRegion], for sample: LiveSample) {
        guard active, !remote, let latest, sample.frame.capturedAt <= latest.frame.capturedAt else { return }
        if let recognized, sample.frame.capturedAt < recognized.frame.capturedAt { return }
        recognized = sample
        regions = values
        if waitingForText { local() }
    }

    private func changed(near action: Action?) -> Bool {
        guard let frozen, let latest else { return true }
        if case .click(let point) = action {
            return latest.scene.differs(from: frozen.scene, near: point)
        }
        return latest.scene.differs(from: frozen.scene)
    }

    /// Hand control back without tearing down the connection or audio stream.
    public func userTookOver() {
        guard active else { return }
        handsBusyUntil = .now + .milliseconds(650)
        let partial = phase == .executing
        interrupt()
        guard active else { return }
        message = partial ? L("Mouse or keyboard detected. Stopped. Check previous input.") : L("Previous command discarded. Ready for a new one.")
    }

    public func interrupt() {
        guard active else { return }
        let partial = phase == .executing
        resetTurn(partial ? L("Interrupted. Some input may have been sent.") : L("Previous command discarded. Ready for a new one."))
        goal = ""
        currentActions = []
        if onFeedback == nil { history = [] }
    }

    /// Recognition may revise the sentence. Only the explicit confirmation phrase
    /// may preserve a pending action; it can never consent to sharing a frame.
    public func hearing(_ words: String) {
        guard active else { return }
        let key = Self.spokenKey(words)
        if phase == .proposed && voiceApproval && !key.isEmpty && "执行这一步".hasPrefix(key) {
            pendingConfirmation = true
            return
        }
        interrupt()
    }

    private static func spokenKey(_ text: String) -> String {
        text.filter { !$0.isWhitespace && !"。！.!".contains($0) }
    }

    public func heard(_ words: String) {
        guard active else { return }
        if pendingConfirmation, Self.spokenKey(words) == "执行这一步", voiceApproval {
            approve()
        } else {
            submit(words)
        }
    }

    public func submit(_ words: String) {
        guard active else { return }
        let next = words.trimmingCharacters(in: .whitespacesAndNewlines)
        if ["停止", "stop", "取消"].contains(next.lowercased()) { stop(); return }
        interrupt()
        guard !next.isEmpty, next.utf16.count <= 1000 else { message = L("Enter a command of 1–1000 UTF-16 units."); return }
        goal = next
        guard let latest else { message = L("First frame not ready. Retry shortly."); return }
        if remote {
            freeze(latest)
        } else {
            local()
        }
    }

    private func local() {
        guard let latest else { return }
        waitingForText = false
        do {
            if goal.hasPrefix("输入") {
                let action = Action.type(String(goal.dropFirst(2)).trimmingCharacters(in: .whitespaces))
                try action.validate()
                frozen = latest
                propose(action)
                return
            }
            let pointOnly = goal.hasPrefix("指向")
            guard pointOnly || goal.hasPrefix("点击") else {
                throw AssistantError(L("Local commands include “指向 File”, “点击 Search” and “输入 Hello”. Use a model for other tasks."))
            }
            let label = String(goal.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard !label.isEmpty else { throw AssistantError(L("Say the target text.")) }
            guard let recognized, !latest.scene.differs(from: recognized.scene) else {
                waitingForText = true
                message = L("Finding “%@” locally…", label)
                return
            }
            let matches = TextRegion.matching(label, in: regions)
            guard matches.count == 1, let match = matches.first else {
                throw AssistantError(matches.isEmpty ? L("“%@” not found. Retry or change the text.", label) : L("Multiple matches. Be more specific."))
            }
            let position = try Position(x: match.box.midX, y: 1 - match.box.midY)
            frozen = recognized
            guard !changed(near: .click(position)) else {
                frozen = nil
                waitingForText = true
                message = L("Target moved. Locating again…")
                return
            }
            // Use the newest still-matching pixels for confirmation.
            frozen = latest
            if pointOnly {
                proposal = .click(position)
                phase = .ready
                message = L("Highlighted “%@”. Point only.", label)
            } else {
                propose(.click(position))
            }
        } catch { resetTurn(error.localizedDescription) }
    }

    private func freeze(_ sample: LiveSample) {
        frozen = sample
        proposal = nil
        phase = .consent
        message = L("Frame frozen. New frames stay local.")
    }

    public func refresh() {
        guard active, let latest, !goal.isEmpty, phase != .executing else { return }
        invalidate()
        guard active else { return }
        phase = .ready
        if remote { freeze(latest) } else { local() }
    }

    private static func elapsed(since start: ContinuousClock.Instant) -> Int {
        let delta = start.duration(to: .now).components
        return Int(delta.seconds * 1000 + delta.attoseconds / 1_000_000_000_000_000)
    }

    public func sendFrozen() {
        guard phase == .consent, let frozen, let planner else { return }
        guard !changed(near: nil) else { resetTurn(L("Screen changed. Refresh before sending.")); return }
        let token = generation
        let input = PlannerInput(goal: goal, frame: frozen.frame, history: history)
        draft = ""
        firstDeltaMS = nil
        completionMS = nil
        phase = .streaming
        message = L("Waiting for a streaming response…")
        worker = Task { [weak self] in
            let start = ContinuousClock.now
            do {
                try Task.checkCancellation()
                let action = try await planner.stream(input) { [weak self] fragment in
                    await self?.receive(fragment, start: start, token: token)
                }
                guard let self, self.generation == token else { return }
                try action.validate()
                self.completionMS = Self.elapsed(since: start)
                self.draft = ""
                self.propose(action)
            } catch {
                guard let self, self.generation == token else { return }
                self.resetTurn(error.localizedDescription)
            }
        }
    }

    private func receive(_ fragment: String, start: ContinuousClock.Instant, token: UUID) {
        guard token == generation, phase == .streaming, !fragment.isEmpty else { return }
        if firstDeltaMS == nil { firstDeltaMS = Self.elapsed(since: start) }
        draft = String((draft + fragment).prefix(512))
        message = L("Model still generating. Cannot act yet.")
    }

    public var remainingInputs: Int {
        max(0, (continuousClicks ? Self.continuousClickLimit : TaskLoop.maxActions) - emitted)
    }

    /// Keep a single bounded plan in flight. Each step consumes one of the
    /// same six inputs as a click. No retry after takeover or ambiguous I/O.
    func navigate(_ plan: NavigationPlan, from sample: LiveSample,
                  validate: @escaping @MainActor () throws -> Void,
                  send: @escaping AgentAccess.KeySender) async throws -> Int {
        try Task.checkCancellation()
        try validate()
        guard active, connected, automatic, !continuousClicks, phase == .ready,
              let pid = sample.frame.targetPID, pid > 0,
              emitted + plan.keys.count <= TaskLoop.maxActions,
              handsBusyUntil.map({ $0 <= .now }) ?? true,
              let current = latest, !current.scene.differs(from: sample.scene) else {
            throw AssistantError("Browser target changed, input busy or insufficient action budget.")
        }
        try sample.frame.requireFresh()
        let token = beginModelTurn("Agent", frame: sample)
        phase = .executing
        message = L("Running. Stop or revise anytime.")
        let check: @MainActor () throws -> Void = { [weak self] in
            try Task.checkCancellation()
            try validate()
            guard let self, self.generation == token, self.phase == .executing,
                  self.targetAvailable?() == true, self.latest?.frame.targetPID == pid else {
                throw CancellationError()
            }
        }
        var sent = 0
        do {
            for key in plan.keys {
                try check()
                guard let frame = latest?.frame else { throw CancellationError() }
                try frame.requireFresh()
                emitted += 1
                let start = try await send(key, frame, check)
                sent += 1
                try check()
                // A no-op arrow may leave the screen perfectly still. Renew
                // from the same capture filter, never reuse a stale picture.
                let deadline = start + .milliseconds(600)
                if ContinuousClock.now < start + .milliseconds(105) {
                    try await Task.sleep(until: start + .milliseconds(105), clock: .continuous)
                }
                try check()
                if let latest, latest.frame.capturedAt <= start { try await refreshAfterInput?() }
                while let latest, latest.frame.capturedAt <= start, ContinuousClock.now < deadline {
                    try check()
                    try await Task.sleep(for: .milliseconds(8))
                }
                try check()
                guard let updated = latest, updated.frame.capturedAt > start, ContinuousClock.now <= deadline else {
                    throw AssistantError("No timely browser frame after input.")
                }
            }
            resetTurn(L("Listening"))
            return sent
        } catch {
            if generation == token { interrupt() }
            throw AssistantError("Browser navigation stopped. Sent \(sent) confirmed key pairs. Check results before continuing. " + error.localizedDescription)
        }
    }

    private func propose(_ action: Action) {
        if case .done(let text) = action {
            proposal = nil
            frozen = nil
            phase = .ready
            message = L("Model finished · %@", text)
            return
        }
        guard !changed(near: action) else { resetTurn(L("Target changed. Suggestion expired.")); return }
        proposal = action
        phase = .proposed
        message = live ? L("Check target and action. Approve to run once.") : L("Preview only. No input sent.")
    }

    public func approve() {
        guard phase == .proposed, live, let proposal, let frozen else { return }
        if targetAvailable?() == false {
            resetTurn("目标应用已切到后台。回到目标后再说新指令，会话保持连接。")
            return
        }
        if continuousClicks, [handsBusyUntil, nextClickPreparation].compactMap({ $0 }).contains(where: { $0 > .now }) {
            return
        }
        guard remainingInputs > 0 else { stop(L("Action limit reached.")); return }
        do { try checkClickGrant(proposal) } catch { stop(error.localizedDescription); return }
        do { try frozen.frame.requireFresh() } catch { resetTurn(error.localizedDescription); return }
        guard !changed(near: proposal) else { resetTurn(L("Screen changed. Locate again.")); return }
        let token = generation
        phase = .executing
        emitted += 1
        message = L("Running. Stop or revise anytime.")
        worker = Task { [weak self] in
            guard let self, token == self.generation else { return }
            do {
                try self.inputGuard?()
                try await self.device.performLive(proposal, on: frozen.frame) { [weak self] in
                    guard let self, self.generation == token, self.phase == .executing else { throw CancellationError() }
                    try self.inputGuard?()
                    guard self.generation == token, self.phase == .executing, let latest = self.latest else {
                        throw CancellationError()
                    }
                    try self.checkClickGrant(proposal)
                    if case .click = proposal, self.changed(near: proposal) {
                        throw AssistantError(L("Click target changed. Canceled."))
                    }
                    // The device validates immediately before posting. Ignore
                    // changes while it waited for focus or checked the target.
                    if case .click = proposal {
                        self.feedbackBaseline = (.now, latest.frame.jpeg)
                    } else if self.feedbackBaseline == nil {
                        self.feedbackBaseline = (.now, frozen.frame.jpeg)
                    }
                }
                guard token == self.generation else { return }
                // Overlap visual feedback with the voice detector's three
                // 20 ms attack frames and one block of scheduling slack.
                // Only repeats wait. Interrupts still invalidate the pending
                // proposal, and approve() rechecks focus and the click target.
                if self.continuousClicks {
                    self.beforeLastClick = frozen.scene
                    // Overlap feedback and inference with the interruption window.
                    self.repeatAfter = (self.feedbackBaseline?.at ?? .now) + .milliseconds(150)
                } else if self.followsMovingTarget, case .click = proposal {
                    self.repeatAfter = .now + .milliseconds(80)
                } else if let checkbox = self.currentActions.last?.checkbox, let sent = self.feedbackBaseline?.at {
                    // Count from the final dispatch check, allowing device and
                    // screen feedback time to overlap the interruption window.
                    self.checkboxRepeat = (checkbox.plan, sent + .milliseconds(80))
                }
                self.history.append(proposal)
                if self.remainingInputs == 0 {
                    self.stop(self.continuousClicks ? L("Action limit reached.") :
                              L("Step 6 sent. Session ended. Verify the result."))
                    return
                }
                self.proposal = nil
                self.phase = .observing
                // A frame sampled during partial typing cannot authorize the next step.
                if self.automatic, case .type = proposal { self.feedbackBaseline?.at = .now }
                self.message = L("Input sent. Waiting for screen update…")
                self.checkFeedback()
                guard self.phase == .observing else { return }
                if self.automatic, let refresh = self.refreshAfterInput {
                    // Static displays often deliver the last frame before the key-up.
                    try await Task.sleep(for: .milliseconds((self.followsMovingTarget || self.continuousClicks) ? 30 : 90))
                    guard token == self.generation, self.phase == .observing else { return }
                    try await refresh()
                }
                try await Task.sleep(for: .milliseconds(900))
                guard token == self.generation, self.phase == .observing else { return }
                self.phase = .ready
                self.frozen = nil
                self.feedbackBaseline = nil
                self.message = L("No visible change. Check manually. No automatic retry.")
            } catch {
                guard token == self.generation else { return }
                self.stop(error.localizedDescription)
            }
        }
    }

    private func checkFeedback() {
        guard phase == .observing, let latest, let frozen, let feedbackBaseline,
              latest.frame.capturedAt > feedbackBaseline.at, latest.frame.jpeg != feedbackBaseline.jpeg,
              latest.frame.jpeg != frozen.frame.jpeg else { return }
        self.feedbackBaseline = nil
        feedbackObserved = true
        phase = .ready
        self.frozen = nil
        message = L("Input sent. Screen changed. Verify the result.")
        if let onFeedback, let last = history.last {
            onFeedback(last)
        } else if remote && emitted < TaskLoop.maxActions {
            invalidate()
            freeze(latest)
        }
    }
}
