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
    public private(set) var message = L("Write a sentence in the virtual note.")
    public private(set) var mode: Mode = .demo
    public private(set) var goal = ""
    public private(set) var history: [Action] = []
    public private(set) var frame: Frame?
    public private(set) var proposal: Action?
    public nonisolated static let maxActions = 6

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
            finish(.failed, L("Enter a task of 1–1000 UTF-16 units."))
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
        finish(.stopped, L("Mouse or keyboard detected. Stopped. Check previous input."))
    }

    public func stop() {
        guard phase.running else { return }
        finish(.stopped, L("Stopped. Sent data and input cannot be recalled."))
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
        message = L("Ready")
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
        message = L("Capturing the main display locally…")
        frame = nil
        proposal = nil
        launch { [self] token in
            let image = try await desktop.capture()
            guard token == generation else { return }
            frame = image
            if mode == .local {
                finish(.finished, L("Local screenshot only. Nothing sent."))
                return
            }
            phase = .consent
            message = L("Local preview. Check for sensitive information.")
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
        message = mode == .demo ? L("Simulating step %@…", history.count + 1) : L("Waiting for the vision model…")
        let input = PlannerInput(goal: goal, frame: image, history: history)
        launch { [self] token in
            let action = try await planner.next(input)
            guard token == generation else { return }
            try action.validate()
            if case .done(let summary) = action {
                finish(.finished, mode == .demo ? summary : L("Model finished · %@", summary))
                return
            }
            proposal = action
            switch mode {
            case .local: return
            case .demo:
                history.append(action)
                if history.count >= Self.maxActions {
                    finish(.finished, L("Simulation step limit reached."))
                } else {
                    plan()
                }
            case .remote(_, false):
                finish(.finished, L("Preview finished. No action taken."))
            case .remote(_, true):
                phase = .approval
                message = L("Check the suggestion and window. Recapture if the screen changed.")
            }
        }
    }

    public func approveAction() {
        guard phase == .approval, case .remote(_, true) = mode,
              let action = proposal, let frame else { return }
        phase = .acting
        message = L("Running the approved action…")
        launch { [self] token in
            try frame.requireFresh()
            try await desktop.perform(action, on: frame)
            guard token == generation else { return }
            history.append(action)
            proposal = nil
            if history.count >= Self.maxActions {
                finish(.finished, L("Limit of %@ steps reached. Check results.", Self.maxActions))
            } else {
                capture()
            }
        }
    }
}
