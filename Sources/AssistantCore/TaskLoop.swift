import CoreGraphics
import Foundation
import Observation

@MainActor public protocol Desktop: AnyObject {
    func capture() async throws -> Frame
    func perform(_ action: Action, on frame: Frame) async throws
}

public enum Phase: Equatable, Sendable {
    case idle, capturing, consent, planning, approval, acting
    case finished, stopped, failed

    public var running: Bool {
        switch self {
        case .capturing, .consent, .planning, .approval, .acting: true
        default: false
        }
    }
}

public enum Mode: Equatable, Sendable {
    case demo, local
    case remote(destination: String, live: Bool)
}

/// Every transition and cancellation is serialized on the main actor. Async work
/// must still own the current generation before it can publish or start a step.
@Observable @MainActor public final class TaskLoop {
    public private(set) var phase: Phase = .idle
    public private(set) var message = "试试把一句话写进虚拟便签。"
    public private(set) var mode: Mode = .demo
    public private(set) var goal = ""
    public private(set) var history: [Action] = []
    public private(set) var frame: Frame?
    public private(set) var proposal: Action?
    public static let maxActions = 6

    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var planner: (any VisionPlanner)?
    @ObservationIgnored private let desktop: any Desktop
    public init(desktop: any Desktop) { self.desktop = desktop }

    public func previewScreen() {
        guard !phase.running else { return }
        reset()
        mode = .local
        capture()
    }

    public func startDemo(_ input: String) {
        start(goal: input, mode: .demo, planner: DemoPlanner())
    }

    public func startRemote(_ input: String, planner: any VisionPlanner, destination: String, live: Bool) {
        start(goal: input, mode: .remote(destination: destination, live: live), planner: planner)
    }

    private func start(goal input: String, mode: Mode, planner: any VisionPlanner) {
        guard !phase.running else { return }
        reset()
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if mode == .demo {
            do { try Action.type(trimmed).validate() }
            catch { finish(.failed, error.localizedDescription); return }
        }
        guard !trimmed.isEmpty, trimmed.utf16.count <= 1000 else {
            finish(.failed, "请填写任务，最多 1000 个 UTF-16 单元。")
            return
        }
        self.goal = trimmed
        self.mode = mode
        self.planner = planner
        if mode == .demo {
            plan()
        } else {
            capture()
        }
    }

    public func userTookOver() {
        guard phase == .acting else { return }
        finish(.stopped, "检测到你正在使用鼠标或键盘，已停止。请检查已发出的输入。")
    }

    public func stop() {
        guard phase.running else { return }
        finish(.stopped, "已停止。已发送的内容和已发出的输入无法撤回。")
    }

    public func reset() {
        guard !phase.running else { return }
        generation = UUID()
        frame = nil
        proposal = nil
        history = []
        goal = ""
        mode = .demo
        phase = .idle
        message = "准备就绪"
    }

    private func finish(_ state: Phase, _ text: String) {
        generation = UUID()
        work?.cancel()
        work = nil
        planner = nil
        phase = state
        message = text
        if state != .finished {
            frame = nil
            proposal = nil
            history = []
        }
    }

    private func launch(_ body: @escaping @MainActor (UUID) async throws -> Void) {
        let token = generation
        work = Task {
            do {
                try Task.checkCancellation()
                try await body(token)
            } catch {
                guard token == generation else { return }
                finish(.failed, error.localizedDescription)
            }
        }
    }

    public func recapture() {
        guard phase == .consent || phase == .approval else { return }
        capture()
    }

    private func capture() {
        phase = .capturing
        message = "正在本地截取主显示器…"
        frame = nil
        proposal = nil
        launch { [self] token in
            let image = try await desktop.capture()
            guard token == generation else { return }
            frame = image
            if mode == .local {
                finish(.finished, "主屏截图仅在本地显示，未发送。")
                return
            }
            phase = .consent
            message = "仅在本地预览。请检查画面中的敏感信息。"
        }
    }

    /// Consent covers exactly one frozen frame. No background resends or retries.
    public func consentToSend() {
        guard phase == .consent, frame != nil else { return }
        plan()
    }

    private func plan() {
        guard let planner else { return }
        let image: Frame
        if mode == .demo {
            image = Frame(jpeg: Data(), bounds: CGRect(x: 0, y: 0, width: 600, height: 300))
        } else if let frame, phase == .consent {
            image = frame
        } else { return }
        phase = .planning
        proposal = nil
        message = mode == .demo ? "正在模拟第 \(history.count + 1) 步…" : "正在等待视觉模型返回下一步…"
        let input = PlannerInput(goal: goal, frame: image, history: history)
        launch { [self] token in
            let action = try await planner.next(input)
            guard token == generation else { return }
            try action.validate()
            if case .done(let summary) = action {
                finish(.finished, mode == .demo ? summary : "模型报告结束：\(summary)")
                return
            }
            proposal = action
            switch mode {
            case .local: return
            case .demo:
                history.append(action)
                if history.count >= Self.maxActions {
                    finish(.finished, "已达到模拟步数上限。")
                } else {
                    plan()
                }
            case .remote(_, false):
                finish(.finished, "预览结束。没有执行建议的动作。")
            case .remote(_, true):
                phase = .approval
                message = "请核对建议和当前窗口。屏幕有变化时请重新截图。"
            }
        }
    }

    public func approveAction() {
        guard phase == .approval, case .remote(_, true) = mode,
              let action = proposal, let frame else { return }
        phase = .acting
        message = "正在执行本次确认的动作…"
        launch { [self] token in
            try frame.requireFresh()
            try await desktop.perform(action, on: frame)
            guard token == generation else { return }
            history.append(action)
            proposal = nil
            if history.count >= Self.maxActions {
                finish(.finished, "已达到 \(Self.maxActions) 步上限，请自行检查结果。")
            } else {
                capture()
            }
        }
    }
}
