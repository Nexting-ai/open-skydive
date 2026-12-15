import CoreGraphics
import Foundation
import Observation

@MainActor public protocol LiveDevice: AnyObject {
    func performLive(_ action: Action, on frame: Frame,
                     validate: @escaping @MainActor () throws -> Void) async throws
}

/// Low-resolution luminance samples in Quartz (top-left) order. Only used locally.
public struct Scene: Sendable {
    public static let width = 192
    public static let height = 108
    private let pixels: [UInt8]

    public init(_ pixels: [UInt8]) throws {
        guard pixels.count == Self.width * Self.height else { throw AssistantError("画面校验数据不完整。") }
        self.pixels = pixels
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
    public private(set) var phase = LivePhase.off
    public private(set) var message = "尚未开始"
    public private(set) var goal = ""
    public private(set) var draft = ""
    public private(set) var proposal: Action?
    public private(set) var frozen: LiveSample?
    public private(set) var latest: LiveSample?
    public private(set) var history: [Action] = []
    public private(set) var live = false
    public private(set) var voiceApproval = false
    public private(set) var firstDeltaMS: Int?
    public private(set) var completionMS: Int?
    public private(set) var frames = 0
    public private(set) var remote = false
    public var active: Bool { phase != .off }
    @ObservationIgnored public var onEnd: (() -> Void)?
    @ObservationIgnored private let device: any LiveDevice
    @ObservationIgnored private var planner: (any StreamingPlanner)?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var regions: [TextRegion] = []
    @ObservationIgnored private var recognized: LiveSample?
    @ObservationIgnored private var waitingForText = false
    @ObservationIgnored private var pendingConfirmation = false
    @ObservationIgnored private var actionStarted: ContinuousClock.Instant?
    @ObservationIgnored private var emitted = 0

    public init(device: any LiveDevice) { self.device = device }

    public func start(planner: (any StreamingPlanner)?, live: Bool, voiceApproval: Bool = false) {
        if active { stop() }
        self.planner = planner
        remote = planner != nil
        self.live = live
        self.voiceApproval = live && voiceApproval
        frames = 0
        emitted = 0
        phase = .ready
        message = "正在等待主屏画面…"
    }

    private func invalidate() {
        generation = UUID()
        worker?.cancel()
        worker = nil
        frozen = nil
        proposal = nil
        pendingConfirmation = false
        waitingForText = false
        draft = ""
        firstDeltaMS = nil
        completionMS = nil
        actionStarted = nil
    }

    public func stop(_ reason: String = "已停止。已发送的内容和输入无法撤回。") {
        invalidate()
        goal = ""
        latest = nil
        recognized = nil
        regions = []
        history = []
        live = false
        voiceApproval = false
        planner = nil
        remote = false
        phase = .off
        message = reason
        onEnd?()
    }

    private func resetTurn(_ text: String) {
        invalidate()
        phase = .ready
        message = text
    }

    public func ingest(_ sample: LiveSample) {
        guard active else { return }
        if let old = latest {
            guard old.frame.displayID == sample.frame.displayID, old.frame.bounds == sample.frame.bounds,
                  old.frame.targetPID == sample.frame.targetPID else {
                stop("显示器或绑定的应用发生变化，已停止。")
                return
            }
            guard sample.frame.capturedAt >= old.frame.capturedAt else { return }
        }
        latest = sample
        frames += 1
        if frames == 1 { message = "已连接主屏，可输入或说出指令。" }
        if phase == .observing {
            checkFeedback()
        } else if phase == .proposed || phase == .streaming || (phase == .ready && proposal != nil) {
            if changed(near: proposal) { resetTurn("画面发生变化，旧建议已作废。请重新提交。") }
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

    public func interrupt() {
        guard active else { return }
        let partial = phase == .executing
        resetTurn(partial ? "已中断，部分输入可能已发出。" : "已放弃旧指令，等待新指令。")
        goal = ""
        history = []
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
        guard !next.isEmpty, next.utf16.count <= 1000 else { message = "请输入 1–1000 个 UTF-16 单元的指令。"; return }
        goal = next
        guard let latest else { message = "首帧尚未到达，请稍后重试。"; return }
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
                throw AssistantError("本机支持「指向 文件」「点击 搜索」「输入 你好」。其他任务可切换到模型。")
            }
            let label = String(goal.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard !label.isEmpty else { throw AssistantError("请说出目标文字。") }
            guard let recognized, !latest.scene.differs(from: recognized.scene) else {
                waitingForText = true
                message = "正在本机定位「\(label)」…"
                return
            }
            let matches = TextRegion.matching(label, in: regions)
            guard matches.count == 1, let match = matches.first else {
                throw AssistantError(matches.isEmpty ? "没有找到「\(label)」，请换词或重试。" : "匹配了多处，请给出更具体的目标。")
            }
            let position = try Position(x: match.box.midX, y: 1 - match.box.midY)
            frozen = recognized
            guard !changed(near: .click(position)) else {
                frozen = nil
                waitingForText = true
                message = "目标位置有变化，正在重新定位…"
                return
            }
            // Use the newest still-matching pixels for confirmation.
            frozen = latest
            if pointOnly {
                proposal = .click(position)
                phase = .ready
                message = "已标出「\(label)」，仅指向。"
            } else {
                propose(.click(position))
            }
        } catch { resetTurn(error.localizedDescription) }
    }

    private func freeze(_ sample: LiveSample) {
        frozen = sample
        proposal = nil
        phase = .consent
        message = "已冻结本张画面。新画面只在本机处理。"
    }

    public func refresh() {
        guard active, let latest, !goal.isEmpty, phase != .executing else { return }
        invalidate()
        phase = .ready
        if remote { freeze(latest) } else { local() }
    }

    private static func elapsed(since start: ContinuousClock.Instant) -> Int {
        let delta = start.duration(to: .now).components
        return Int(delta.seconds * 1000 + delta.attoseconds / 1_000_000_000_000_000)
    }

    public func sendFrozen() {
        guard phase == .consent, let frozen, let planner else { return }
        guard !changed(near: nil) else { resetTurn("画面已变化，请刷新预览后再发送。"); return }
        let token = generation
        let input = PlannerInput(goal: goal, frame: frozen.frame, history: history)
        draft = ""
        firstDeltaMS = nil
        completionMS = nil
        phase = .streaming
        message = "正在等待流式回复…"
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
        message = "模型正在生成建议，尚不可执行。"
    }

    private func propose(_ action: Action) {
        if case .done(let text) = action {
            proposal = nil
            frozen = nil
            phase = .ready
            message = "模型报告结束：\(text)"
            return
        }
        guard !changed(near: action) else { resetTurn("目标已变，建议已作废。"); return }
        proposal = action
        phase = .proposed
        message = live ? "请核对目标和动作，确认后只执行一次。" : "仅预览，未发出任何输入。"
    }

    public func approve() {
        guard phase == .proposed, live, let proposal, let frozen else { return }
        guard emitted < TaskLoop.maxActions else { stop("已达到本轮操作上限。"); return }
        do { try frozen.frame.requireFresh() } catch { resetTurn(error.localizedDescription); return }
        guard !changed(near: proposal) else { resetTurn("画面已变化，请重新定位。"); return }
        let token = generation
        phase = .executing
        actionStarted = .now
        emitted += 1
        message = "正在执行，可随时停止或改口。"
        worker = Task { [weak self] in
            guard let self, token == self.generation else { return }
            do {
                try await self.device.performLive(proposal, on: frozen.frame) { [weak self] in
                    guard let self, self.generation == token, self.phase == .executing else { throw CancellationError() }
                    if case .click = proposal, self.changed(near: proposal) {
                        throw AssistantError("点击目标已变化，已中止。")
                    }
                }
                guard token == self.generation else { return }
                self.history.append(proposal)
                if self.emitted >= TaskLoop.maxActions {
                    self.stop("已发出第 6 步，协作已结束。请核对实际结果。")
                    return
                }
                self.proposal = nil
                self.phase = .observing
                self.message = "已发出输入，等待屏幕反馈…"
                self.checkFeedback()
                guard self.phase == .observing else { return }
                try await Task.sleep(for: .milliseconds(900))
                guard token == self.generation, self.phase == .observing else { return }
                self.phase = .ready
                self.frozen = nil
                self.message = "未检测到明显变化，请自行核对，未自动重试。"
            } catch {
                guard token == self.generation else { return }
                self.stop(error.localizedDescription)
            }
        }
    }

    private func checkFeedback() {
        guard phase == .observing, let latest, let actionStarted, latest.frame.capturedAt > actionStarted,
              let frozen, latest.frame.jpeg != frozen.frame.jpeg else { return }
        phase = .ready
        self.frozen = nil
        message = "输入已发出，屏幕有更新，请核对结果。"
        if remote && emitted < TaskLoop.maxActions {
            invalidate()
            freeze(latest)
        }
    }
}
